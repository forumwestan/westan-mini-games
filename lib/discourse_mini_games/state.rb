# frozen_string_literal: true

module DiscourseMiniGames
  # Estado inicial da página de jogos (sem nenhum segredo).
  module State
    def self.for(user)
      counts = GameRound.for_user(user).today.group(:game).count

      {
        balance: Wallet.for(user).balance,
        images_path: DiscourseMiniGames.images_path,
        cost: SiteSetting.mini_games_play_cost,
        daily_limit: SiteSetting.mini_games_daily_plays_per_game,
        plays_today: GameRound::GAMES.index_with { |g| counts[g] || 0 },
        rps: {
          win_payout: SiteSetting.mini_games_rps_win_payout,
          tie_payout: SiteSetting.mini_games_rps_tie_payout,
        },
        wheel: {
          prizes: Games::PrizeWheel.public_prizes,
        },
        rocket: {
          growth: Games::Rocket::GROWTH,
          max_multiplier: Games::Rocket.max_multiplier,
          active_round: Games::Rocket.active_round(user),
        },
        word: Games::WordOfTheDay.state_for(user),
        scratch: Games::ScratchCard.state_for(user),
        draw: Games::DrawingGuess.state_for(user),
      }
    end
  end
end
