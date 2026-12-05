# frozen_string_literal: true

module DiscourseMiniGames
  module Games
    # Uma requisição: o usuário envia a escolha, o servidor sorteia a jogada da casa
    # (SecureRandom), decide e paga. O cliente nunca informa resultado nem prêmio.
    class RockPaperScissors
      CHOICES = %w[rock paper scissors].freeze
      BEATS = { "rock" => "scissors", "paper" => "rock", "scissors" => "paper" }.freeze

      def self.play!(user:, choice:, idempotency_key:)
        choice = choice.to_s
        raise Errors::InvalidRequest unless CHOICES.include?(choice)

        round, _replayed =
          RoundRunner.start!(user: user, game: "rps", idempotency_key: idempotency_key) do |r|
            house = CHOICES[SecureRandom.random_number(CHOICES.size)]
            outcome = outcome_for(choice, house)
            r.data = { "choice" => choice, "house" => house }
            RoundRunner.settle!(r, state: outcome, payout: payout_for(outcome))
          end

        serialize(round)
      end

      def self.outcome_for(choice, house)
        return "tie" if choice == house
        BEATS[choice] == house ? "won" : "lost"
      end

      def self.payout_for(outcome)
        case outcome
        when "won"
          SiteSetting.mini_games_rps_win_payout
        when "tie"
          SiteSetting.mini_games_rps_tie_payout
        else
          0
        end
      end

      def self.serialize(round)
        {
          round_id: round.id,
          choice: round.data["choice"],
          house: round.data["house"],
          result: round.state,
          cost: round.cost,
          payout: round.payout,
        }
      end
    end
  end
end
