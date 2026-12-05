# frozen_string_literal: true

module DiscourseMiniGames
  module Games
    # Palavra do Dia: 5 letras, 6 tentativas, até N partidas por dia (padrão 5), cada uma
    # com uma palavra diferente.
    #
    # Anti-trapaça:
    # - A resposta nunca é enviada ao cliente enquanto a partida está ativa; cada palpite é
    #   corrigido no servidor.
    # - Cada usuário recebe palavras sorteadas só para ele (SecureRandom), então não adianta
    #   pegar a resposta com outra pessoa.
    # - O sorteio pula as palavras que o usuário viu recentemente (metade da lista), então
    #   decorar as respostas antigas não ajuda e nunca sobra só um punhado de candidatas.
    # - A palavra é gravada na rodada ao começar; mudar a lista no meio do dia não altera
    #   partidas em andamento.
    # - No banco: no máximo uma partida em andamento por usuário, e cada partida do dia ocupa
    #   uma vaga numerada única, então o limite diário não fura com requisições paralelas.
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

      def self.plays_per_day
        SiteSetting.mini_games_word_plays_per_day
      end

      # Sorteia uma palavra que o usuário não jogou hoje nem recentemente.
      # Pré-condição: a linha do usuário está travada (chamado dentro do RoundRunner).
      def self.pick_answer(user)
        list = words
        raise Errors::NotConfigured if list.empty?

        rounds = GameRound.for_user(user).where(game: "word")
        today = rounds.today.pluck(Arel.sql("data->>'answer'")).compact
        memory = [list.size / 2, plays_per_day].max
        recent = rounds.order(id: :desc).limit(memory).pluck(Arel.sql("data->>'answer'")).compact

        candidates = list - recent - today
        candidates = list - today if candidates.empty?
        raise Errors::NotConfigured if candidates.empty?
        candidates[SecureRandom.random_number(candidates.size)]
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

      def self.today_rounds(user)
        GameRound.for_user(user).today.where(game: "word")
      end

      def self.active_round(user)
        GameRound.for_user(user).find_by(game: "word", state: "active")
      end

      # Partida de um dia anterior que ficou aberta vira derrota, liberando a vaga de
      # "partida em andamento".
      def self.close_stale_rounds!(user)
        GameRound
          .for_user(user)
          .where(game: "word", state: "active")
          .where("played_on < ?", Date.current)
          .pluck(:id)
          .each do |id|
            RoundRunner.with_locked_round(user: user, game: "word", round_id: id) do |r|
              RoundRunner.settle!(r, state: "lost", payout: 0) if r.active?
            end
          end
      end

      def self.start!(user:, idempotency_key:)
        close_stale_rounds!(user)

        # Termine a partida atual antes de pedir outra palavra (repetir a mesma requisição
        # continua devolvendo a mesma partida, sem cobrar de novo).
        active = active_round(user)
        raise Errors::RoundInProgress if active && active.idempotency_key != idempotency_key.to_s

        round, _replayed =
          RoundRunner.start!(
            user: user,
            game: "word",
            idempotency_key: idempotency_key,
            daily_limit: plays_per_day,
          ) do |r|
            slot = today_rounds(user).count # já inclui a rodada recém-criada
            r.data = { "slot" => slot, "answer" => pick_answer(user), "guesses" => [] }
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
        rounds = today_rounds(user)
        round = rounds.order(id: :desc).first
        {
          length: LENGTH,
          max_guesses: MAX_GUESSES,
          rewards: rewards,
          plays_per_day: plays_per_day,
          plays_today: rounds.count,
          round: round && serialize(round),
        }
      end

      def self.serialize(round)
        payload = {
          round_id: round.id,
          slot: round.data["slot"],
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
