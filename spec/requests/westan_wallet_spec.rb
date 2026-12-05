# frozen_string_literal: true

# Roda só quando o discourse-westan-pontos também está instalado.
RSpec.describe "DiscourseMiniGames com discourse-westan-pontos" do
  before do
    skip "discourse-westan-pontos não instalado" unless defined?(::WestanPoints::Wallet)
    SiteSetting.westan_points_enabled = true
    SiteSetting.mini_games_enabled = true
    SiteSetting.mini_games_staff_only = false
    SiteSetting.mini_games_wallet_backend = "westan"
    SiteSetting.mini_games_play_cost = 5
    RateLimiter.disable
  end

  fab!(:user) { Fabricate(:user, trust_level: TrustLevel[1]) }

  def give_westan(amount)
    ::WestanPoints::Ledger.adjust!(user: user, amount: amount, description: "teste", actor: Discourse.system_user)
  end

  def westan_balance
    ::WestanPoints::Wallet.find_by(user_id: user.id)&.balance.to_i
  end

  it "debita e paga na carteira Westan, com event_key único" do
    give_westan(20)
    sign_in(user)
    SecureRandom.stubs(:random_number).returns(2) # casa = tesoura
    post "/mini-games/rps.json", params: { choice: "rock", idempotency_key: SecureRandom.hex(10) }

    expect(response.status).to eq(200)
    expect(westan_balance).to eq(20 - 5 + SiteSetting.mini_games_rps_win_payout)
    round_id = response.parsed_body["round_id"]
    keys = ::WestanPoints::Transaction.where(user_id: user.id).pluck(:event_key)
    expect(keys).to include("mini_games:play:#{round_id}", "mini_games:payout:#{round_id}")
  end

  it "prêmio tem data de expiração como pontos ganhos" do
    give_westan(20)
    sign_in(user)
    SecureRandom.stubs(:random_number).returns(0)
    post "/mini-games/wheel.json", params: { idempotency_key: SecureRandom.hex(10) }
    prize = ::WestanPoints::Transaction.where(user_id: user.id).where("event_key LIKE 'mini_games:payout:%'").first
    expect(prize.expires_at).to be_present
  end

  it "não deixa jogar com pontos vencidos" do
    wallet = ::WestanPoints::Wallet.for_user!(user)
    wallet.update!(balance: 5, lifetime_earned: 5)
    ::WestanPoints::Transaction.create!(
      wallet: wallet,
      user: user,
      amount: 5,
      balance_after: 5,
      kind: "post",
      event_key: "post:spec-expirado",
      description: "Post publicado",
      expires_at: 1.day.ago,
    )
    sign_in(user)
    post "/mini-games/wheel.json", params: { idempotency_key: SecureRandom.hex(10) }
    expect(response.status).to eq(422)
    expect(westan_balance).to eq(0)
  end

  it "recusa sem saldo e não cria lançamento" do
    give_westan(4)
    sign_in(user)
    post "/mini-games/rps.json", params: { choice: "rock", idempotency_key: SecureRandom.hex(10) }
    expect(response.status).to eq(422)
    expect(westan_balance).to eq(4)
    expect(::WestanPoints::Transaction.where("event_key LIKE 'mini_games:%'").count).to eq(0)
  end
end
