# frozen_string_literal: true

module DiscourseMiniGames
  # Quem pode jogar. Bloqueia contas descartáveis/punidas para evitar "fazendas" de pontos.
  module Eligibility
    def self.check!(user)
      raise Errors::NotAllowed if user.nil?
      raise Errors::NotAllowed if user.bot? || user.staged? || user.suspended? || user.silenced?

      return if user.staff?
      raise Errors::NotAllowed if SiteSetting.mini_games_staff_only

      min_level = TrustLevel[SiteSetting.mini_games_min_trust_level]
      raise Errors::NotAllowed unless user.has_trust_level?(min_level)
    end
  end
end
