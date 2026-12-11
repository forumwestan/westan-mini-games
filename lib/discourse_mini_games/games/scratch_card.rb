# frozen_string_literal: true

module DiscourseMiniGames
  module Games
    # Raspadinha: o servidor sorteia o prêmio por peso (SecureRandom) e já credita na compra
    # do bilhete. Raspar é só a revelação: fechar a página no meio não perde nem muda o prêmio.
    class ScratchCard
      GAME = "scratch"

      def self.prizes
        PrizeWheel.parse_prizes(SiteSetting.mini_games_scratch_prizes)
      end

      def self.public_prizes
        PrizeWheel.with_chances(prizes)
      end

      # Valor médio por bilhete. Acima do custo da jogada, o jogo passa a criar pontos.
      def self.expected_value
        PrizeWheel.average(prizes)
      end

      def self.plays_per_day
        SiteSetting.mini_games_scratch_plays_per_day
      end

      def self.buy!(user:, idempotency_key:)
        round, _replayed =
          RoundRunner.start!(
            user: user,
            game: GAME,
            idempotency_key: idempotency_key,
            daily_limit: plays_per_day,
          ) do |r|
            list = prizes
            amount = list[PrizeWheel.pick_index(list)].amount
            r.data = { "amount" => amount }
            RoundRunner.settle!(r, state: amount > 0 ? "won" : "lost", payout: amount)
          end

        { round_id: round.id, payout: round.payout, cost: round.cost }
      end

      def self.state_for(_user)
        { prizes: public_prizes, plays_per_day: plays_per_day }
      end
    end
  end
end
