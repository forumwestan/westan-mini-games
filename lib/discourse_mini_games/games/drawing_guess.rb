# frozen_string_literal: true

module DiscourseMiniGames
  module Games
    # Rabisco: um desenho aparece em 5 fases e o usuário tem 5 tentativas para adivinhar.
    # Cada erro mostra mais uma fase e baixa o prêmio.
    #
    # Anti-trapaça:
    # - O cliente só recebe os traços das fases já liberadas e, a partir da 3ª
    #   tentativa, o número de letras. A resposta,
    #   o nome interno e as fases seguintes ficam no servidor até a partida acabar.
    # - Cada usuário recebe desenhos sorteados só para ele, e um desenho só volta depois que
    #   quase todos os outros já saíram.
    # - Muitos desenhos começam pelo mesmo traço (um círculo, um retângulo), então decorar
    #   a primeira fase não entrega a resposta.
    class DrawingGuess
      GAME = "draw"
      MAX_GUESSES = 5
      MAX_LENGTH = 40
      # O número de letras só vira dica a partir desta tentativa.
      LETTERS_FROM_GUESS = 3

      def self.normalize(text)
        WordOfTheDay.normalize(text.to_s[0, MAX_LENGTH]).gsub(/[^a-z0-9]/, "")
      end

      def self.rewards
        list = SiteSetting.mini_games_draw_rewards.to_s.split("|").map { |v| v.to_i.clamp(0, 100_000) }
        Array.new(MAX_GUESSES) { |i| list[i] || 0 }
      end

      def self.plays_per_day
        SiteSetting.mini_games_draw_plays_per_day
      end

      # Pré-condição: a linha do usuário está travada (chamado dentro do RoundRunner).
      def self.pick_drawing(user)
        ids = Drawings.all.keys
        # Um desenho só volta depois de outros 90% da lista. Os 10% livres evitam que o fim do
        # ciclo fique previsível.
        memory = (ids.size * 0.9).floor
        recent =
          GameRound
            .for_user(user)
            .where(game: GAME)
            .order(id: :desc)
            .limit(memory + 1)
            .pluck(Arel.sql("data->>'drawing'"))
            .compact
        candidates = ids - recent.first(memory)
        candidates[SecureRandom.random_number(candidates.size)]
      end

      def self.correct?(guess, drawing)
        [drawing[:word], *drawing[:accept]].any? { |w| normalize(w) == guess }
      end

      # Uma letra de diferença (digitou errado): avisa "quase", mas a tentativa conta.
      def self.close?(guess, drawing)
        [drawing[:word], *drawing[:accept]].any? do |w|
          word = normalize(w)
          word.size >= 4 && one_edit_apart?(guess, word)
        end
      end

      def self.one_edit_apart?(a, b)
        a, b = b, a if a.size > b.size
        return false if b.size - a.size > 1
        i = 0
        i += 1 while i < a.size && a[i] == b[i]
        a.size == b.size ? a[(i + 1)..].to_s == b[(i + 1)..].to_s : a[i..] == b[(i + 1)..]
      end

      def self.close_stale_rounds!(user)
        GameRound
          .for_user(user)
          .where(game: GAME, state: "active")
          .where("played_on < ?", Date.current)
          .pluck(:id)
          .each do |id|
            RoundRunner.with_locked_round(user: user, game: GAME, round_id: id) do |r|
              RoundRunner.settle!(r, state: "lost", payout: 0) if r.active?
            end
          end
      end

      def self.start!(user:, idempotency_key:)
        close_stale_rounds!(user)

        active = GameRound.for_user(user).find_by(game: GAME, state: "active")
        raise Errors::RoundInProgress if active && active.idempotency_key != idempotency_key.to_s

        round, _replayed =
          RoundRunner.start!(
            user: user,
            game: GAME,
            idempotency_key: idempotency_key,
            daily_limit: plays_per_day,
          ) do |r|
            r.data = {
              "slot" => GameRound.for_user(user).today.where(game: GAME).count,
              "drawing" => pick_drawing(user),
              "guesses" => [],
            }
            r.save!
          end

        serialize(round)
      end

      def self.guess!(user:, round_id:, guess: nil, skip: false)
        RoundRunner.with_locked_round(user: user, game: GAME, round_id: round_id) do |round|
          raise Errors::RoundClosed unless round.active?
          next serialize(RoundRunner.settle!(round, state: "lost", payout: 0)) if round.played_on != Date.current

          drawing = Drawings.all[round.data["drawing"]]
          # Desenho removido numa atualização do plugin: encerra devolvendo o custo.
          next serialize(RoundRunner.settle!(round, state: "tie", payout: round.cost)) if drawing.nil?

          guesses = Array(round.data["guesses"])
          word = skip ? "" : normalize(guess)
          raise Errors::EmptyGuess if !skip && word.empty?
          raise Errors::RepeatedGuess if !skip && guesses.any? { |g| normalize(g["text"]) == word }

          right = !skip && correct?(word, drawing)
          entry = {
            "text" => skip ? "" : guess.to_s.strip[0, MAX_LENGTH],
            "result" => skip ? "skip" : right ? "correct" : close?(word, drawing) ? "close" : "wrong",
          }
          guesses += [entry]
          round.data = round.data.merge("guesses" => guesses)

          if right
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
        round = GameRound.for_user(user).today.where(game: GAME).order(id: :desc).first
        {
          max_guesses: MAX_GUESSES,
          rewards: rewards,
          letters_from_guess: LETTERS_FROM_GUESS,
          plays_per_day: plays_per_day,
          round: round && serialize(round),
        }
      end

      def self.serialize(round)
        drawing = Drawings.all[round.data["drawing"]]
        guesses = Array(round.data["guesses"])
        stages = drawing ? drawing[:stages] : []
        payload = {
          round_id: round.id,
          slot: round.data["slot"],
          state: round.state,
          cost: round.cost,
          payout: round.payout,
          guesses: guesses,
          stages: round.active? ? stages.first(guesses.size + 1) : stages,
        }
        if drawing && (!round.active? || guesses.size + 1 >= LETTERS_FROM_GUESS)
          payload[:letters] = drawing[:word].split(/[ -]/).map(&:size)
        end
        payload[:answer] = drawing[:word] if drawing && !round.active?
        payload
      end
    end
  end
end
