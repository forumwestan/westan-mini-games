# frozen_string_literal: true

module DiscourseMiniGames
  module Wallets
    # Usa a carteira do plugin discourse-westan-pontos (WestanPoints::Wallet / Transaction).
    #
    # Segue as mesmas regras do plugin de pontos:
    # - Antes de jogar, expira os pontos vencidos (igual ao resgate de benefícios), para
    #   ninguém gastar ponto que já deveria ter expirado.
    # - A linha da carteira é travada (SELECT ... FOR UPDATE) antes de conferir saldo e
    #   debitar — a mesma trava usada por transferências e resgates, então jogo, transferência
    #   e resgate simultâneos nunca gastam o mesmo ponto.
    # - Cada lançamento tem event_key único ("mini_games:play:<id>" / "mini_games:payout:<id>").
    #   O índice único do westan_points_transactions impede cobrança ou prêmio em dobro.
    # - Prêmios expiram como pontos ganhos (Ledger.expiration_date_for), sem gerar ponto eterno.
    #
    # Tipos de lançamento: usa "game_play"/"game_prize" se o plugin de pontos tiver esses
    # kinds; senão cai para "redemption"/"adjustment", que já existem. O extrato do usuário
    # mostra a descrição ("Jogo: Roleta Premiada"), então funciona nos dois casos.
    class WestanWallet < LedgerWallet
      GAME_NAMES = {
        "rps" => "Pedra, Papel, Tesoura",
        "rocket" => "Rocket",
        "word" => "Palavra do Dia",
        "wheel" => "Roleta Premiada",
        "scratch" => "Raspou, ganhou",
        "draw" => "Rabisco",
      }.freeze

      def prepare!
        ensure_available!
        ::WestanPoints::Ledger.expire_due_points!(user: user)
      end

      def balance
        ensure_available!
        ::WestanPoints::Wallet.find_by(user_id: user.id)&.balance.to_i
      end

      def debit!(amount, round:)
        value = amount.to_i
        entry = super
        wallet = locked_wallet
        raise Errors::InsufficientPoints if wallet.balance < value

        wallet.update!(balance: wallet.balance - value, lifetime_spent: wallet.lifetime_spent + value)
        create_transaction!(
          wallet,
          amount: -value,
          kind: kind_for("game_play", "redemption"),
          event_key: "mini_games:play:#{round.id}",
          description: "Jogo: #{game_name(round)}",
          round: round,
          entry: entry,
        )
      end

      def credit!(amount, round:)
        value = amount.to_i
        entry = super
        wallet = locked_wallet
        now = Time.zone.now

        wallet.update!(balance: wallet.balance + value, lifetime_earned: wallet.lifetime_earned + value)
        create_transaction!(
          wallet,
          amount: value,
          kind: kind_for("game_prize", "adjustment"),
          event_key: "mini_games:payout:#{round.id}",
          description: "Prêmio: #{game_name(round)}",
          round: round,
          entry: entry,
          expires_at: ::WestanPoints::Ledger.expiration_date_for(now),
        )
      end

      def grant!(_amount, by:)
        # Ajustes manuais são feitos pela tela de admin do próprio plugin de pontos.
        raise Errors::InvalidRequest
      end

      private

      def locked_wallet
        ::WestanPoints::Wallet.for_user!(user)
        ::WestanPoints::Wallet.lock.find_by!(user_id: user.id)
      end

      def create_transaction!(wallet, amount:, kind:, event_key:, description:, round:, entry:, expires_at: nil)
        ::WestanPoints::Transaction.create!(
          wallet: wallet,
          user_id: user.id,
          amount: amount,
          balance_after: wallet.balance,
          kind: kind,
          event_key: event_key,
          source_type: "MiniGameRound",
          source_id: round.id,
          description: description,
          metadata: { game: round.game, round_id: round.id, mini_games_entry_id: entry.id },
          expires_at: expires_at,
        )
      end

      def kind_for(preferred, fallback)
        ::WestanPoints::Transaction::KINDS.include?(preferred) ? preferred : fallback
      end

      def game_name(round)
        GAME_NAMES.fetch(round.game, round.game)
      end

      def ensure_available!
        raise Errors::NotConfigured unless defined?(::WestanPoints::Ledger) && SiteSetting.westan_points_enabled
      end
    end
  end
end
