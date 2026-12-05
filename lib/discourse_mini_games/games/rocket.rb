# frozen_string_literal: true

module DiscourseMiniGames
  module Games
    # Rocket (estilo "crash"): o foguete sobe e o multiplicador cresce; saque antes de explodir.
    #
    # Anti-trapaça:
    # - O ponto de explosão é sorteado no servidor no lançamento e NUNCA vai ao cliente
    #   enquanto o foguete está voando.
    # - O multiplicador do saque é calculado pelo RELÓGIO DO SERVIDOR (tempo desde o lançamento),
    #   não pelo número que o navegador mostra. Atraso de rede joga contra o jogador, nunca a favor.
    # - Saque trava a rodada (FOR UPDATE): dois saques simultâneos → só um paga.
    # - Só 1 foguete ativo por usuário (índice único no banco).
    class Rocket
      GROWTH = 0.12 # multiplicador(t) = e^(0.12·t)  →  2x em ~5,8s, 10x em ~19s

      def self.multiplier_at(elapsed_seconds)
        (Math.exp(GROWTH * [elapsed_seconds.to_f, 0].max) * 100).floor / 100.0
      end

      def self.max_multiplier
        SiteSetting.mini_games_rocket_max_multiplier.to_f
      end

      # P(explodir depois de m) = (1 - edge) / m  →  retorno esperado = (1 - edge) × aposta,
      # qualquer que seja a estratégia de saque.
      def self.generate_crash_point
        edge = SiteSetting.mini_games_rocket_house_edge_percent / 100.0
        u = SecureRandom.random_number # [0, 1)
        crash = (((1 - edge) / (1 - u)) * 100).floor / 100.0
        crash = 1.0 if crash < 1.0
        [crash, max_multiplier].min
      end

      def self.elapsed(round)
        Time.zone.now.to_f - round.data["started_at"].to_f
      end

      def self.current_multiplier(round)
        multiplier_at(elapsed(round))
      end

      def self.crashed?(round)
        current_multiplier(round) >= round.data["crash"].to_f
      end

      def self.launch!(user:, idempotency_key:)
        settle_crashed_rounds!(user)

        replay = GameRound.find_by(user_id: user.id, idempotency_key: idempotency_key.to_s)
        if replay.nil? && GameRound.for_user(user).where(game: "rocket", state: "active").exists?
          raise Errors::RoundInProgress
        end

        round, _replayed =
          RoundRunner.start!(user: user, game: "rocket", idempotency_key: idempotency_key) do |r|
            r.data = { "crash" => generate_crash_point, "started_at" => Time.zone.now.to_f }
            r.save!
          end

        serialize(round)
      end

      def self.cashout!(user:, round_id:)
        RoundRunner.with_locked_round(user: user, game: "rocket", round_id: round_id) do |round|
          raise Errors::RoundClosed unless round.active?

          multiplier = current_multiplier(round)
          if multiplier >= round.data["crash"].to_f
            RoundRunner.settle!(round, state: "lost", payout: 0)
          else
            round.data = round.data.merge("cashed_at" => multiplier)
            RoundRunner.settle!(round, state: "won", payout: (round.cost * multiplier).floor)
          end
          serialize(round)
        end
      end

      def self.status!(user:, round_id:)
        RoundRunner.with_locked_round(user: user, game: "rocket", round_id: round_id) do |round|
          RoundRunner.settle!(round, state: "lost", payout: 0) if round.active? && crashed?(round)
          serialize(round)
        end
      end

      # Rodadas abandonadas (aba fechada) viram derrota assim que o foguete teria explodido.
      def self.settle_crashed_rounds!(user)
        GameRound
          .for_user(user)
          .where(game: "rocket", state: "active")
          .pluck(:id)
          .each { |id| status!(user: user, round_id: id) }
      end

      def self.active_round(user)
        settle_crashed_rounds!(user)
        round = GameRound.for_user(user).find_by(game: "rocket", state: "active")
        round && serialize(round)
      end

      def self.serialize(round)
        payload = {
          round_id: round.id,
          state: round.state,
          cost: round.cost,
          payout: round.payout,
          started_at: round.data["started_at"],
          server_now: Time.zone.now.to_f,
          growth: GROWTH,
          max_multiplier: max_multiplier,
        }
        if round.active?
          payload[:multiplier] = current_multiplier(round)
        else
          # Só revela o ponto de explosão depois que a rodada terminou.
          payload[:crash] = round.data["crash"]
          payload[:cashed_at] = round.data["cashed_at"]
        end
        payload
      end
    end
  end
end
