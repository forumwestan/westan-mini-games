# frozen_string_literal: true

module DiscourseMiniGames
  module Wallets
    # Usa os pontos do plugin oficial discourse-gamification.
    #
    # Débitos/créditos viram "score events" (pontos negativos/positivos) — aparecem no leaderboard.
    #
    # O gamification recalcula a tabela de scores por job (com atraso). Para não deixar
    # ninguém gastar o mesmo ponto duas vezes durante esse atraso, o saldo é calculado de
    # forma conservadora:
    #   scores já consolidados ANTES da janela + score events DENTRO da janela.
    # Efeito colateral: pontos "orgânicos" (curtidas, posts) dos últimos LAG_DAYS dias só
    # ficam disponíveis para jogar depois desse prazo. Gastos e prêmios aparecem na hora.
    #
    # ⚠️ Valide contra a versão do gamification instalada no seu fórum antes de ativar.
    class GamificationWallet < LedgerWallet
      LAG_DAYS = 2

      def balance
        ensure_available!
        cutoff = Date.current - LAG_DAYS

        settled =
          ::DiscourseGamification::GamificationScore
            .where(user_id: user.id)
            .where("date < ?", cutoff)
            .sum(:score)

        recent_events =
          ::DiscourseGamification::GamificationScoreEvent
            .where(user_id: user.id)
            .where("date >= ?", cutoff)
            .sum(:points)

        settled + recent_events
      end

      protected

      def record!(amount, reason, round:, by: nil)
        ensure_available!
        entry = super
        ::DiscourseGamification::GamificationScoreEvent.create!(
          user_id: user.id,
          date: Date.current,
          points: amount,
          description: "mini-games:#{reason}:#{round&.game || "admin"}:#{entry.id}",
        )
        entry
      end

      private

      def ensure_available!
        return if defined?(::DiscourseGamification::GamificationScoreEvent)
        raise Errors::NotConfigured
      end
    end
  end
end
