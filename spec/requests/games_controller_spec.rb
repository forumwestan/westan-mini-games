# frozen_string_literal: true

RSpec.describe DiscourseMiniGames::GamesController do
  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[1]) }

  let(:ledger) { DiscourseMiniGames::LedgerEntry }
  let(:rounds) { DiscourseMiniGames::GameRound }

  def give_points(amount, to: user)
    DiscourseMiniGames::Wallets::LedgerWallet.new(to).grant!(amount, by: Discourse.system_user)
  end

  def balance
    DiscourseMiniGames::Wallet.for(user).balance
  end

  def key
    SecureRandom.hex(12)
  end

  before do
    SiteSetting.mini_games_enabled = true
    SiteSetting.mini_games_staff_only = false
    SiteSetting.mini_games_wallet_backend = "ledger"
    SiteSetting.mini_games_play_cost = 5
    RateLimiter.disable
  end

  describe "regras gerais" do
    it "exige login" do
      post "/jogos/rps.json", params: { choice: "rock", idempotency_key: key }
      expect(response.status).to eq(403)
    end

    it "bloqueia nível de confiança abaixo do mínimo" do
      user.update!(trust_level: TrustLevel[0])
      give_points(50)
      sign_in(user)
      post "/jogos/rps.json", params: { choice: "rock", idempotency_key: key }
      expect(response.status).to eq(403)
      expect(balance).to eq(50)
    end

    it "modo só equipe bloqueia membros e libera moderadores" do
      SiteSetting.mini_games_staff_only = true
      give_points(50)
      sign_in(user)
      post "/jogos/wheel.json", params: { idempotency_key: key }
      expect(response.status).to eq(403)
      expect(balance).to eq(50)

      moderator = Fabricate(:moderator)
      give_points(50, to: moderator)
      sign_in(moderator)
      post "/jogos/wheel.json", params: { idempotency_key: key }
      expect(response.status).to eq(200)
    end

    it "bloqueia usuário silenciado" do
      user.update!(silenced_till: 1.day.from_now)
      give_points(50)
      sign_in(user)
      post "/jogos/wheel.json", params: { idempotency_key: key }
      expect(response.status).to eq(403)
    end

    it "recusa jogar sem saldo e não cria rodada" do
      give_points(4)
      sign_in(user)
      post "/jogos/rps.json", params: { choice: "rock", idempotency_key: key }
      expect(response.status).to eq(422)
      expect(rounds.count).to eq(0)
      expect(balance).to eq(4)
    end

    it "mesma chave de idempotência cobra só uma vez" do
      give_points(50)
      sign_in(user)
      k = key
      post "/jogos/rps.json", params: { choice: "rock", idempotency_key: k }
      first = response.parsed_body
      post "/jogos/rps.json", params: { choice: "paper", idempotency_key: k }
      second = response.parsed_body

      expect(rounds.count).to eq(1)
      expect(second["round_id"]).to eq(first["round_id"])
      expect(second["house"]).to eq(first["house"])
      expect(ledger.where(reason: "play").count).to eq(1)
    end

    it "respeita o limite diário por jogo" do
      SiteSetting.mini_games_daily_plays_per_game = 2
      give_points(100)
      sign_in(user)
      2.times { post "/jogos/wheel.json", params: { idempotency_key: key } }
      post "/jogos/wheel.json", params: { idempotency_key: key }
      expect(response.status).to eq(422)
      expect(rounds.where(game: "wheel").count).to eq(2)
    end

    it "ignora qualquer prêmio/resultado enviado pelo cliente" do
      give_points(5)
      sign_in(user)
      SecureRandom.stubs(:random_number).returns(0) # casa = pedra
      post "/jogos/rps.json",
           params: { choice: "scissors", idempotency_key: key, payout: 9999, result: "won" }
      expect(response.parsed_body["result"]).to eq("lost")
      expect(balance).to eq(0)
    end
  end

  describe "pedra, papel, tesoura" do
    before do
      give_points(5)
      sign_in(user)
    end

    it "vitória paga o prêmio configurado" do
      SecureRandom.stubs(:random_number).returns(2) # casa = tesoura
      post "/jogos/rps.json", params: { choice: "rock", idempotency_key: key }
      expect(response.parsed_body["result"]).to eq("won")
      expect(balance).to eq(SiteSetting.mini_games_rps_win_payout)
    end

    it "empate devolve" do
      SecureRandom.stubs(:random_number).returns(0)
      post "/jogos/rps.json", params: { choice: "rock", idempotency_key: key }
      expect(response.parsed_body["result"]).to eq("tie")
      expect(balance).to eq(SiteSetting.mini_games_rps_tie_payout)
    end

    it "rejeita escolha inválida sem cobrar" do
      post "/jogos/rps.json", params: { choice: "lizard", idempotency_key: key }
      expect(response.status).to eq(400)
      expect(balance).to eq(5)
    end
  end

  describe "roleta" do
    before do
      give_points(5)
      sign_in(user)
    end

    it "paga a fatia sorteada pelo servidor" do
      SecureRandom.stubs(:random_number).returns(9_999) # última fatia (500)
      post "/jogos/wheel.json", params: { idempotency_key: key }
      body = response.parsed_body
      expect(body["index"]).to eq(5)
      expect(body["payout"]).to eq(500)
      expect(balance).to eq(500)
    end

    it "fatia Nada não paga e conta como derrota" do
      SecureRandom.stubs(:random_number).returns(0) # primeira fatia (Nada)
      post "/jogos/wheel.json", params: { idempotency_key: key }
      expect(response.parsed_body["payout"]).to eq(0)
      expect(rounds.last.state).to eq("lost")
      expect(balance).to eq(0)
    end

    it "valor esperado padrão é menor que o custo" do
      expect(DiscourseMiniGames::Games::PrizeWheel.expected_value).to be < 5
    end
  end

  describe "rocket" do
    before do
      give_points(20)
      sign_in(user)
    end

    def launch!(crash:)
      DiscourseMiniGames::Games::Rocket.stubs(:generate_crash_point).returns(crash)
      post "/jogos/rocket/launch.json", params: { idempotency_key: key }
      response.parsed_body
    end

    it "não revela o ponto de explosão enquanto voa" do
      body = launch!(crash: 3.0)
      expect(body["state"]).to eq("active")
      expect(body).not_to have_key("crash")
    end

    it "saque antes da explosão paga pelo relógio do servidor" do
      freeze_time
      body = launch!(crash: 3.0)
      freeze_time(5.seconds.from_now) # e^(0.12*5) = 1.82x
      post "/jogos/rocket/cashout.json", params: { round_id: body["round_id"] }
      result = response.parsed_body
      expect(result["state"]).to eq("won")
      expect(result["payout"]).to eq((5 * 1.82).floor)
    end

    it "saque depois da explosão perde" do
      freeze_time
      body = launch!(crash: 1.5)
      freeze_time(10.seconds.from_now) # 3.32x > 1.5x
      post "/jogos/rocket/cashout.json", params: { round_id: body["round_id"] }
      expect(response.parsed_body["state"]).to eq("lost")
      expect(response.parsed_body["payout"]).to eq(0)
    end

    it "não paga duas vezes o mesmo saque" do
      freeze_time
      body = launch!(crash: 5.0)
      freeze_time(3.seconds.from_now)
      post "/jogos/rocket/cashout.json", params: { round_id: body["round_id"] }
      post "/jogos/rocket/cashout.json", params: { round_id: body["round_id"] }
      expect(response.status).to eq(409)
      expect(ledger.where(reason: "payout").count).to eq(1)
    end

    it "não deixa sacar o foguete de outro usuário" do
      body = launch!(crash: 5.0)
      other = Fabricate(:user, trust_level: TrustLevel[1])
      sign_in(other)
      post "/jogos/rocket/cashout.json", params: { round_id: body["round_id"] }
      expect(response.status).to eq(404)
    end

    it "só permite um foguete ativo" do
      launch!(crash: 5.0)
      launch!(crash: 5.0)
      expect(response.status).to eq(409)
      expect(rounds.where(game: "rocket").count).to eq(1)
      expect(balance).to eq(15)
    end
  end

  describe "palavra do dia" do
    before do
      SiteSetting.mini_games_word_list = "pedra"
      give_points(20)
      sign_in(user)
    end

    def start!
      post "/jogos/word/start.json", params: { idempotency_key: key }
      response.parsed_body
    end

    it "nunca envia a resposta enquanto a partida está ativa" do
      body = start!
      expect(body).not_to have_key("answer")
      post "/jogos/word/guess.json", params: { round_id: body["round_id"], guess: "campo" }
      expect(response.parsed_body).not_to have_key("answer")
      get "/jogos/state.json"
      expect(response.body).not_to include("pedra")
    end

    it "acerto paga conforme a tentativa" do
      body = start!
      post "/jogos/word/guess.json", params: { round_id: body["round_id"], guess: "PÉDRA" }
      expect(response.parsed_body["state"]).to eq("won")
      expect(response.parsed_body["payout"]).to eq(50)
    end

    def finish!(body)
      post "/jogos/word/guess.json", params: { round_id: body["round_id"], guess: body_answer(body) }
    end

    def body_answer(body)
      rounds.find(body["round_id"]).data["answer"]
    end

    it "até 5 partidas por dia, cada uma com uma palavra diferente" do
      SiteSetting.mini_games_word_list = "pedra|campo|livro|praia|porta|texto|verde"
      give_points(100)
      answers = []
      5.times do |i|
        post "/jogos/word/start.json", params: { idempotency_key: "word-key-#{i}" }
        body = response.parsed_body
        expect(response.status).to eq(200)
        expect(body["slot"]).to eq(i + 1)
        answers << body_answer(body)
        finish!(body)
      end
      expect(answers.uniq.size).to eq(5)

      post "/jogos/word/start.json", params: { idempotency_key: "word-key-extra" }
      expect(response.status).to eq(422)
      expect(rounds.where(game: "word").count).to eq(5)
    end

    it "não começa outra palavra com uma partida em andamento" do
      start!
      post "/jogos/word/start.json", params: { idempotency_key: "outra-chave-123" }
      expect(response.status).to eq(409)
      expect(rounds.where(game: "word").count).to eq(1)
    end

    it "repetir a mesma requisição não cobra de novo" do
      2.times { post "/jogos/word/start.json", params: { idempotency_key: "mesma-chave-789" } }
      expect(response.status).to eq(200)
      expect(rounds.where(game: "word").count).to eq(1)
    end

    it "encerra a partida esquecida de ontem e libera uma nova" do
      body = start!
      rounds.find(body["round_id"]).update_columns(played_on: Date.current - 1)
      post "/jogos/word/start.json", params: { idempotency_key: "nova-chave-456" }
      expect(response.status).to eq(200)
      expect(rounds.find(body["round_id"]).state).to eq("lost")
    end

    it "não aceita palpites depois de 6 erros" do
      body = start!
      6.times do
        post "/jogos/word/guess.json", params: { round_id: body["round_id"], guess: "campo" }
      end
      expect(response.parsed_body["state"]).to eq("lost")
      expect(response.parsed_body["answer"]).to eq("pedra")
      post "/jogos/word/guess.json", params: { round_id: body["round_id"], guess: "pedra" }
      expect(response.status).to eq(409)
    end

    it "palpite inválido não gasta tentativa" do
      body = start!
      post "/jogos/word/guess.json", params: { round_id: body["round_id"], guess: "abc" }
      expect(response.status).to eq(422)
      expect(rounds.find(body["round_id"]).data["guesses"]).to eq([])
    end
  end
end
