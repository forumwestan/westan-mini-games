# frozen_string_literal: true

module DiscourseMiniGames
  class GamesController < ::ApplicationController
    requires_plugin PLUGIN_NAME

    skip_before_action :check_xhr, only: :index
    before_action :ensure_logged_in, except: :index
    before_action :ensure_admin, only: :grant
    before_action :rate_limit!, except: %i[index state rocket_status]
    before_action :rate_limit_polling!, only: :rocket_status

    rescue_from Errors::Base do |e|
      render_json_error(e.message, status: e.status)
    end

    rescue_from ActiveRecord::RecordNotUnique do
      render_json_error(I18n.t("mini_games.errors.conflict"), status: 409)
    end

    # Página HTML: o Ember assume a partir daqui.
    def index
      render "default/empty"
    end

    def state
      render json: State.for(current_user)
    end

    def rps
      respond Games::RockPaperScissors.play!(
                user: current_user,
                choice: params.require(:choice),
                idempotency_key: params.require(:idempotency_key),
              )
    end

    def wheel
      respond Games::PrizeWheel.spin!(
                user: current_user,
                idempotency_key: params.require(:idempotency_key),
              )
    end

    def rocket_launch
      respond Games::Rocket.launch!(
                user: current_user,
                idempotency_key: params.require(:idempotency_key),
              )
    end

    def rocket_cashout
      respond Games::Rocket.cashout!(user: current_user, round_id: params.require(:round_id))
    end

    def rocket_status
      respond Games::Rocket.status!(user: current_user, round_id: params.require(:round_id))
    end

    def word_start
      respond Games::WordOfTheDay.start!(
                user: current_user,
                idempotency_key: params.require(:idempotency_key),
              )
    end

    def word_guess
      respond Games::WordOfTheDay.guess!(
                user: current_user,
                round_id: params.require(:round_id),
                guess: params.require(:guess),
              )
    end

    def scratch
      respond Games::ScratchCard.buy!(
                user: current_user,
                idempotency_key: params.require(:idempotency_key),
              )
    end

    def draw_start
      respond Games::DrawingGuess.start!(
                user: current_user,
                idempotency_key: params.require(:idempotency_key),
              )
    end

    # Sem palpite (skip=true): gasta a tentativa e mostra a próxima fase do desenho.
    def draw_guess
      respond Games::DrawingGuess.guess!(
                user: current_user,
                round_id: params.require(:round_id),
                guess: params[:guess],
                skip: params[:skip].to_s == "true",
              )
    end

    # Admin: dar/tirar pontos na carteira própria (modo ledger). Fica registrado no extrato.
    def grant
      raise Errors::InvalidRequest if SiteSetting.mini_games_wallet_backend != "ledger"
      user = User.find_by_username(params.require(:username))
      raise Discourse::NotFound if user.nil?
      amount = params.require(:amount).to_i
      raise Errors::InvalidRequest if amount == 0 || amount.abs > 1_000_000

      Wallets::LedgerWallet.new(user).grant!(amount, by: current_user)
      StaffActionLogger.new(current_user).log_custom(
        "mini_games_grant",
        target_user_id: user.id,
        amount: amount,
      )
      render json: { username: user.username, balance: Wallet.for(user).balance }
    end

    private

    def respond(payload)
      render json: payload.merge(balance: Wallet.for(current_user).balance)
    end

    def rate_limit!
      RateLimiter.new(
        current_user,
        "mini-games-actions",
        SiteSetting.mini_games_actions_per_minute,
        1.minute,
      ).performed!
    end

    # O Rocket consulta o status ~1,5x por segundo enquanto voa; limite próprio e mais alto.
    def rate_limit_polling!
      RateLimiter.new(current_user, "mini-games-rocket-status", 150, 1.minute).performed!
    end
  end
end
