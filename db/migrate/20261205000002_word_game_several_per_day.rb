# frozen_string_literal: true

# Palavra do Dia passa de 1 para várias partidas por dia, cada uma com uma palavra diferente.
class WordGameSeveralPerDay < ActiveRecord::Migration[7.0]
  def up
    remove_index :mini_games_rounds, name: "idx_mini_games_one_word_per_day", if_exists: true

    # No máximo uma partida da palavra em andamento por usuário.
    add_index :mini_games_rounds,
              :user_id,
              unique: true,
              where: "game = 'word' AND state = 'active'",
              name: "idx_mini_games_one_active_word"

    # Cada partida do dia ocupa uma "vaga" numerada (1, 2, 3...). O banco impede duas
    # partidas na mesma vaga, então o limite diário não pode ser furado por requisições
    # paralelas.
    execute <<~SQL
      CREATE UNIQUE INDEX idx_mini_games_word_slot
      ON mini_games_rounds (user_id, played_on, (data->>'slot'))
      WHERE game = 'word'
    SQL
  end

  def down
    remove_index :mini_games_rounds, name: "idx_mini_games_word_slot", if_exists: true
    remove_index :mini_games_rounds, name: "idx_mini_games_one_active_word", if_exists: true
    add_index :mini_games_rounds,
              %i[user_id played_on],
              unique: true,
              where: "game = 'word'",
              name: "idx_mini_games_one_word_per_day"
  end
end
