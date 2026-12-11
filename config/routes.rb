# frozen_string_literal: true

DiscourseMiniGames::Engine.routes.draw do
  get "/" => "games#index"
  get "/state" => "games#state"

  post "/rps" => "games#rps"
  post "/wheel" => "games#wheel"

  post "/rocket/launch" => "games#rocket_launch"
  post "/rocket/cashout" => "games#rocket_cashout"
  get "/rocket/status" => "games#rocket_status"

  post "/word/start" => "games#word_start"
  post "/word/guess" => "games#word_guess"

  post "/scratch" => "games#scratch"

  post "/draw/start" => "games#draw_start"
  post "/draw/guess" => "games#draw_guess"

  post "/admin/grant" => "games#grant"
end
