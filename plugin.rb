# frozen_string_literal: true

# name: discourse-mini-games
# about: Quatro mini-jogos (Pedra/Papel/Tesoura, Rocket, Palavra do Dia, Roleta Premiada) que gastam e dão pontos, com toda a lógica no servidor.
# version: 0.1.0
# authors: Westan
# url: https://github.com/forumwestan/westan-mini-games
# required_version: 3.4.0

enabled_site_setting :mini_games_enabled

register_asset "stylesheets/mini-games.scss"
register_svg_icon "gamepad"

module ::DiscourseMiniGames
  PLUGIN_NAME = "discourse-mini-games"
end

require_relative "lib/discourse_mini_games/engine"

after_initialize do
  Discourse::Application.routes.append do
    mount ::DiscourseMiniGames::Engine, at: "/jogos"
    # Endereço antigo continua funcionando para quem salvou o link.
    get "/mini-games" => redirect("/jogos", status: 301)
  end
end
