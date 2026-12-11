# frozen_string_literal: true

RSpec.describe DiscourseMiniGames::GamesController do
  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[1]) }

  let(:wallet) { DiscourseMiniGames::Wallets::LedgerWallet.new(user) }
  let(:rounds) { DiscourseMiniGames::GameRound }

  def key
    SecureRandom.hex(12)
  end

  def answer(round_id)
    id = rounds.find(round_id).data["drawing"]
    DiscourseMiniGames::Games::Drawings.all[id][:word]
  end

  before do
    SiteSetting.mini_games_enabled = true
    SiteSetting.mini_games_staff_only = false
    SiteSetting.mini_games_wallet_backend = "ledger"
    SiteSetting.mini_games_play_cost = 5
    RateLimiter.disable
    wallet.grant!(100, by: Discourse.system_user)
    sign_in(user)
  end

  describe "Raspou, ganhou" do
    it "cobra o bilhete e credita o prêmio sorteado" do
      SiteSetting.mini_games_scratch_prizes = "50:1"
      post "/jogos/scratch.json", params: { idempotency_key: key, payout: 9999 }
      expect(response.status).to eq(200)
      expect(response.parsed_body).to include("payout" => 50, "balance" => 145)
    end

    it "respeita o limite diário de bilhetes" do
      SiteSetting.mini_games_scratch_prizes = "0:1"
      5.times { post "/jogos/scratch.json", params: { idempotency_key: key } }
      post "/jogos/scratch.json", params: { idempotency_key: key }
      expect(response.status).to eq(422)
      expect(wallet.balance).to eq(75)
    end

    it "por padrão não cria pontos" do
      expect(DiscourseMiniGames::Games::ScratchCard.expected_value).to be < 5
    end
  end

  describe "Rabisco" do
    it "mostra uma fase por tentativa e só revela a resposta no fim" do
      post "/jogos/draw/start.json", params: { idempotency_key: key }
      body = response.parsed_body
      expect(body["stages"].size).to eq(1)
      expect(body).not_to have_key("answer")

      post "/jogos/draw/guess.json", params: { round_id: body["round_id"], guess: "errado" }
      expect(response.parsed_body["stages"].size).to eq(2)
      expect(response.parsed_body).not_to have_key("answer")

      word = answer(body["round_id"])
      post "/jogos/draw/guess.json", params: { round_id: body["round_id"], guess: word.upcase }
      expect(response.parsed_body).to include(
        "state" => "won",
        "payout" => 35,
        "answer" => word,
        "balance" => 130,
      )
    end

    it "perde depois de 5 tentativas" do
      post "/jogos/draw/start.json", params: { idempotency_key: key }
      id = response.parsed_body["round_id"]
      5.times { post "/jogos/draw/guess.json", params: { round_id: id, skip: true } }
      expect(response.parsed_body).to include("state" => "lost", "payout" => 0, "balance" => 95)
    end

    it "palpite vazio não gasta tentativa" do
      post "/jogos/draw/start.json", params: { idempotency_key: key }
      id = response.parsed_body["round_id"]
      post "/jogos/draw/guess.json", params: { round_id: id, guess: " " }
      expect(response.status).to eq(422)
      expect(rounds.find(id).data["guesses"]).to be_empty
    end
  end
end
