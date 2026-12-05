# frozen_string_literal: true

module DiscourseMiniGames
  module Wallets
    # Carteira própria: saldo = soma do extrato imutável.
    # Sempre grava no extrato, mesmo quando outra carteira é a fonte do saldo (auditoria).
    class LedgerWallet
      attr_reader :user

      def initialize(user)
        @user = user
      end

      # Chamado antes da jogada (fora da transação), ex.: para expirar pontos vencidos.
      def prepare!
      end

      def balance
        LedgerEntry.where(user_id: user.id).sum(:amount)
      end

      def debit!(amount, round:)
        record!(-amount.to_i, "play", round: round)
      end

      def credit!(amount, round:)
        record!(amount.to_i, "payout", round: round)
      end

      def grant!(amount, by:)
        record!(amount.to_i, "grant", round: nil, by: by)
      end

      protected

      def record!(amount, reason, round:, by: nil)
        LedgerEntry.create!(
          user_id: user.id,
          amount: amount,
          reason: reason,
          round_id: round&.id,
          created_by_id: by&.id,
        )
      end
    end
  end
end
