# frozen_string_literal: true

module DiscourseMiniGames
  module Games
    # Palavra do Dia: 5 letras, 6 tentativas, 1 partida por dia.
    #
    # Anti-trapaça:
    # - A resposta nunca é enviada ao cliente enquanto a partida está ativa; cada palpite é
    #   corrigido no servidor.
    # - A palavra do dia é escolhida por HMAC(secret_key_base, data) — não dá para prever
    #   olhando a lista. Ela é gravada na rodada ao começar, então mudar a lista no meio do
    #   dia não altera partidas em andamento.
    # - Índice único (usuário, dia) no banco: impossível jogar duas vezes no mesmo dia.
    # - Palpites inválidos (tamanho/letras) não contam tentativa, mas também não revelam nada.
    class WordOfTheDay
      LENGTH = 5
      MAX_GUESSES = 6

      def self.normalize(word)
        word.to_s.unicode_normalize(:nfd).gsub(/\p{Mn}/, "").downcase.strip
      end

      def self.valid_word?(word)
        word.match?(/\A[a-z]{#{LENGTH}}\z/)
      end

      def self.words
        SiteSetting
          .mini_games_word_list
          .to_s
          .split("|")
          .map { |w| normalize(w) }
          .select { |w| valid_word?(w) }
          .uniq
      end

      def self.rewards
        list = SiteSetting.mini_games_word_rewards.to_s.split("|").map { |v| v.to_i.clamp(0, 100_000) }
        Array.new(MAX_GUESSES) { |i| list[i] || 0 }
      end

      def self.answer_for(date)
        list = words
        raise Errors::NotConfigured if list.empty?
        digest =
          OpenSSL::HMAC.hexdigest("SHA256", Rails.application.secret_key_base, "mini-games-word:#{date.iso8601}")
        list[digest.to_i(16) % list.size]
      end

      # Feedback estilo "termo": correct (lugar certo), present (existe em outro lugar), absent.
      # Trata letras repetidas corretamente.
      def self.evaluate(guess, answer)
        result = Array.new(LENGTH, "absent")
        remaining = Hash.new(0)

        LENGTH.times do |i|
          if guess[i] == answer[i]
            result[i] = "correct"
          else
            remaining[answer[i]] += 1
          end
        end

        LENGTH.times do |i|
          next if result[i] == "correct"
          if remaining[guess[i]] > 0
            result[i] = "present"
            remaining[guess[i]] -= 1
          end
        end

        result
      end

      def self.today_round(user)
        GameRound.for_user(user).find_by(game: "word", played_on: Date.current)
      end

      def self.start!(user:, idempotency_key:)
        existing = today_round(user)
        if existing && existing.idempotency_key != idempotency_key.to_s
          raise Errors::AlreadyPlayedToday
        end

        round, _replayed =
          RoundRunner.start!(
            user: user,
            game: "word",
            idempotency_key: idempotency_key,
            daily_limit: 1,
          ) do |r|
            r.data = { "answer" => answer_for(r.played_on), "guesses" => [] }
            r.save!
          end

        serialize(round)
      end

      def self.guess!(user:, round_id:, guess:)
        RoundRunner.with_locked_round(user: user, game: "word", round_id: round_id) do |round|
          raise Errors::RoundClosed unless round.active?

          # Partida de um dia anterior que ficou aberta: encerra como derrota (sem raise,
          # para a transação gravar o encerramento).
          next serialize(RoundRunner.settle!(round, state: "lost", payout: 0)) if round.played_on != Date.current

          word = normalize(guess)
          raise Errors::InvalidGuess unless valid_word?(word)

          answer = round.data["answer"]
          guesses = Array(round.data["guesses"]) + [{ "word" => word, "feedback" => evaluate(word, answer) }]
          round.data = round.data.merge("guesses" => guesses)

          if word == answer
            RoundRunner.settle!(round, state: "won", payout: rewards[guesses.size - 1])
          elsif guesses.size >= MAX_GUESSES
            RoundRunner.settle!(round, state: "lost", payout: 0)
          else
            round.save!
          end

          serialize(round)
        end
      end

      def self.state_for(user)
        round = today_round(user)
        if round&.active? && round.played_on != Date.current
          round = nil
        end
        {
          length: LENGTH,
          max_guesses: MAX_GUESSES,
          rewards: rewards,
          round: round && serialize(round),
        }
      end

      def self.serialize(round)
        payload = {
          round_id: round.id,
          state: round.state,
          cost: round.cost,
          payout: round.payout,
          guesses: Array(round.data["guesses"]),
          max_guesses: MAX_GUESSES,
        }
        # A resposta só é revelada quando a partida acabou.
        payload[:answer] = round.data["answer"] unless round.active?
        payload
      end
    end
  end
end
