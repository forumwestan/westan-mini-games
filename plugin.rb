# frozen_string_literal: true

# name: discourse-mini-games
# about: Seis mini-jogos (Pedra/Papel/Tesoura, Rocket, Palavra do Dia, Roleta Premiada, Raspou ganhou, Rabisco) que gastam e dão pontos, com toda a lógica no servidor.
# version: 0.3.1
# authors: Westan
# url: https://github.com/forumwestan/westan-mini-games
# required_version: 3.4.0

enabled_site_setting :mini_games_enabled

register_asset "stylesheets/mini-games.scss"
register_svg_icon "gamepad"

module ::DiscourseMiniGames
  PLUGIN_NAME = "discourse-mini-games"

  # Pasta pública do plugin (ícones 3D dos jogos). O Discourse publica `public/` em
  # /plugins/<nome do plugin>, ou seja, o "# name:" acima, não o nome da pasta clonada.
  def self.images_path
    "#{Discourse.base_path}/plugins/#{PLUGIN_NAME}/images"
  end
end

require_relative "lib/discourse_mini_games/engine"

after_initialize do
  Discourse::Application.routes.append do
    mount ::DiscourseMiniGames::Engine, at: "/jogos"
    # Endereço antigo continua funcionando para quem salvou o link.
    get "/mini-games" => redirect("/jogos", status: 301)
  end
end
