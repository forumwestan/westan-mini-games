# frozen_string_literal: true

module DiscourseMiniGames
  module Games
    # Roleta premiada: o servidor sorteia o prêmio por peso (SecureRandom) ANTES da animação.
    # O cliente só recebe o índice da fatia para animar a roleta até ela.
    class PrizeWheel
      Prize = Struct.new(:amount, :weight)

      def self.prizes
        parse_prizes(SiteSetting.mini_games_wheel_prizes)
      end

      # Lista "pontos:peso" (também usada pela raspadinha).
      def self.parse_prizes(setting)
        parsed =
          setting
            .to_s
            .split("|")
            .map do |item|
              amount, weight = item.split(":").map { |v| Integer(v.strip, exception: false) }
              Prize.new(amount, weight) if amount && weight && amount >= 0 && weight > 0
            end
            .compact
        raise Errors::NotConfigured if parsed.empty?
        parsed
      end

      def self.public_prizes
        with_chances(prizes)
      end

      def self.with_chances(list)
        total = list.sum(&:weight).to_f
        list.map { |p| { amount: p.amount, chance: (p.weight / total * 100).round(2) } }
      end

      # Valor esperado por jogada — útil para o admin conferir que a roleta não "imprime" pontos.
      def self.expected_value
        average(prizes)
      end

      def self.average(list)
        total = list.sum(&:weight).to_f
        list.sum { |p| p.amount * p.weight / total }
      end

      def self.pick_index(list)
        roll = SecureRandom.random_number(list.sum(&:weight))
        list.each_with_index do |prize, index|
          return index if roll < prize.weight
          roll -= prize.weight
        end
        list.size - 1
      end

      def self.spin!(user:, idempotency_key:)
        round, _replayed =
          RoundRunner.start!(user: user, game: "wheel", idempotency_key: idempotency_key) do |r|
            list = prizes
            index = pick_index(list)
            r.data = { "index" => index, "amount" => list[index].amount }
            amount = list[index].amount
            # Fatia "Nada" (0 pontos) conta como derrota.
            RoundRunner.settle!(r, state: amount > 0 ? "won" : "lost", payout: amount)
          end

        {
          round_id: round.id,
          index: round.data["index"],
          payout: round.payout,
          cost: round.cost,
        }
      end
    end
  end
end
