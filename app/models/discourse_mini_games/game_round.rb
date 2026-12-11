# frozen_string_literal: true

module DiscourseMiniGames
  class GameRound < ActiveRecord::Base
    self.table_name = "mini_games_rounds"

    GAMES = %w[rps rocket word wheel scratch draw].freeze
    STATES = %w[active won lost tie].freeze

    belongs_to :user

    validates :game, inclusion: { in: GAMES }
    validates :state, inclusion: { in: STATES }
    validates :cost, numericality: { greater_than: 0 }
    validates :payout, numericality: { greater_than_or_equal_to: 0 }

    scope :for_user, ->(user) { where(user_id: user.id) }
    scope :today, -> { where(played_on: Date.current) }

    def active?
      state == "active"
    end
  end
end
