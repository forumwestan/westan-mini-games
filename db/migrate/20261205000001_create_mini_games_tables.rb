# frozen_string_literal: true

class CreateMiniGamesTables < ActiveRecord::Migration[7.0]
  def change
    create_table :mini_games_rounds do |t|
      t.integer :user_id, null: false
      t.string :game, null: false
      t.string :state, null: false, default: "active"
      t.integer :cost, null: false
      t.integer :payout, null: false, default: 0
      # Contém segredos (ponto de explosão do Rocket, resposta da Palavra do Dia).
      # NUNCA é serializado inteiro para o cliente.
      t.jsonb :data, null: false, default: {}
      t.string :idempotency_key, null: false
      t.date :played_on, null: false
      t.datetime :settled_at
      t.timestamps
    end

    # Repetir a mesma requisição (duplo clique, retry de rede) nunca cobra duas vezes.
    add_index :mini_games_rounds,
              %i[user_id idempotency_key],
              unique: true,
              name: "idx_mini_games_rounds_idempotency"
    add_index :mini_games_rounds, %i[user_id game played_on], name: "idx_mini_games_rounds_daily"
    # Palavra do Dia: no máximo 1 partida por usuário por dia, garantido pelo banco.
    add_index :mini_games_rounds,
              %i[user_id played_on],
              unique: true,
              where: "game = 'word'",
              name: "idx_mini_games_one_word_per_day"
    # Rocket: no máximo 1 foguete voando por usuário.
    add_index :mini_games_rounds,
              :user_id,
              unique: true,
              where: "game = 'rocket' AND state = 'active'",
              name: "idx_mini_games_one_active_rocket"

    create_table :mini_games_ledger_entries do |t|
      t.integer :user_id, null: false
      t.integer :amount, null: false
      t.string :reason, null: false
      t.bigint :round_id
      t.integer :created_by_id
      t.datetime :created_at, null: false
    end

    add_index :mini_games_ledger_entries, :user_id
    # Cada rodada só pode ser cobrada uma vez e paga uma vez — garantido pelo banco.
    add_index :mini_games_ledger_entries,
              %i[round_id reason],
              unique: true,
              where: "round_id IS NOT NULL",
              name: "idx_mini_games_ledger_once_per_round"
  end
end
