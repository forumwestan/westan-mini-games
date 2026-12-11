# frozen_string_literal: true

# Rabisco: no máximo um desenho em andamento por usuário, garantido pelo banco.
class OneActiveDrawing < ActiveRecord::Migration[7.0]
  def change
    add_index :mini_games_rounds,
              :user_id,
              unique: true,
              where: "game = 'draw' AND state = 'active'",
              name: "idx_mini_games_one_active_draw"
  end
end
