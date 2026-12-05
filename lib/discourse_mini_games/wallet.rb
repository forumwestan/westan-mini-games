# frozen_string_literal: true

module DiscourseMiniGames
  # Ponto único de acesso aos pontos do usuário. Para ligar outro plugin de pontos,
  # crie uma classe em wallets/ com #balance, #debit! e #credit! e registre aqui.
  module Wallet
    def self.for(user)
      case SiteSetting.mini_games_wallet_backend
      when "westan"
        Wallets::WestanWallet.new(user)
      when "gamification"
        Wallets::GamificationWallet.new(user)
      else
        Wallets::LedgerWallet.new(user)
      end
    end
  end
end
