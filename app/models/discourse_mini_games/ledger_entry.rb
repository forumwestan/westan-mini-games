# frozen_string_literal: true

module DiscourseMiniGames
  # Extrato imutável (append-only) de tudo que entrou e saiu por causa dos jogos.
  class LedgerEntry < ActiveRecord::Base
    self.table_name = "mini_games_ledger_entries"
    self.record_timestamps = false

    REASONS = %w[play payout grant].freeze

    belongs_to :user
    belongs_to :round, class_name: "DiscourseMiniGames::GameRound", optional: true

    validates :reason, inclusion: { in: REASONS }
    validates :amount, numericality: { other_than: 0 }

    before_create { self.created_at ||= Time.zone.now }

    def readonly?
      persisted?
    end
  end
end
