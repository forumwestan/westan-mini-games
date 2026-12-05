# frozen_string_literal: true

module DiscourseMiniGames
  # Coração anti-trapaça. Toda jogada passa por aqui:
  #
  # 1. Elegibilidade (logado, nível de confiança, não suspenso/silenciado/staged/bot).
  # 2. Chave de idempotência: a mesma requisição repetida devolve a MESMA rodada, sem cobrar de novo.
  # 3. Lock da linha do usuário (SELECT ... FOR UPDATE): requisições paralelas do mesmo
  #    usuário são enfileiradas, então ninguém gasta o mesmo ponto duas vezes.
  # 4. Limite diário por jogo.
  # 5. Saldo verificado e débito feito na MESMA transação em que a rodada nasce.
  # 6. Pagamento só acontece se a rodada estiver "active" (com lock da rodada) e o banco
  #    tem índice único (round_id, reason) — impossível receber o prêmio duas vezes.
  class RoundRunner
    IDEMPOTENCY_FORMAT = /\A[A-Za-z0-9_-]{8,64}\z/

    def self.cost
      SiteSetting.mini_games_play_cost
    end

    # Retorna [round, replayed?]. O bloco roda dentro da transação, com a rodada recém-criada.
    def self.start!(user:, game:, idempotency_key:, daily_limit: SiteSetting.mini_games_daily_plays_per_game)
      Eligibility.check!(user)
      key = idempotency_key.to_s
      raise Errors::InvalidRequest unless key.match?(IDEMPOTENCY_FORMAT)

      # Fora da transação da jogada (como o resgate do westan-pontos faz), para que a
      # expiração de pontos vencidos fique gravada mesmo se a jogada for recusada.
      Wallet.for(user).prepare!

      GameRound.transaction do
        lock_user!(user)

        existing = GameRound.find_by(user_id: user.id, idempotency_key: key)
        if existing
          raise Errors::InvalidRequest if existing.game != game
          [existing, true]
        else
          plays_today = GameRound.for_user(user).today.where(game: game).count
          raise Errors::DailyLimitReached if plays_today >= daily_limit

          wallet = Wallet.for(user)
          raise Errors::InsufficientPoints if wallet.balance < cost

          round =
            GameRound.create!(
              user_id: user.id,
              game: game,
              cost: cost,
              idempotency_key: key,
              played_on: Date.current,
              state: "active",
              data: {},
            )
          wallet.debit!(cost, round: round)
          yield round if block_given?
          [round, false]
        end
      end
    end

    # Trava a rodada (FOR UPDATE) e garante que ela é do usuário e do jogo certo.
    def self.with_locked_round(user:, game:, round_id:)
      GameRound.transaction do
        round = GameRound.lock.find_by(id: round_id.to_i, user_id: user.id, game: game)
        raise Errors::RoundNotFound if round.nil?
        yield round
      end
    end

    # Pré-condição: a rodada está travada dentro de uma transação.
    def self.settle!(round, state:, payout:)
      raise Errors::RoundClosed unless round.active?
      round.update!(state: state, payout: payout.to_i, settled_at: Time.zone.now)
      Wallet.for(round.user).credit!(payout, round: round) if payout.to_i > 0
      round
    end

    def self.lock_user!(user)
      User.where(id: user.id).lock.pluck(:id)
    end
  end
end
