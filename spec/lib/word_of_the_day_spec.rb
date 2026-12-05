# frozen_string_literal: true

RSpec.describe DiscourseMiniGames::Games::WordOfTheDay do
  describe ".evaluate" do
    it "marca letras certas, presentes e ausentes" do
      expect(described_class.evaluate("pedal", "pedra")).to eq(
        %w[correct correct correct present absent],
      )
    end

    it "não conta a mesma letra duas vezes" do
      expect(described_class.evaluate("aaaaa", "pedra")).to eq(
        %w[absent absent absent absent correct],
      )
    end
  end

  describe ".normalize" do
    it "remove acentos e maiúsculas" do
      expect(described_class.normalize(" CORAÇÃO ")).to eq("coracao")
    end
  end

  describe ".pick_answer" do
    fab!(:user)

    it "não repete palavras que o usuário viu recentemente" do
      SiteSetting.mini_games_word_list = "pedra|campo|livro|praia"
      %w[pedra campo].each_with_index do |w, i|
        DiscourseMiniGames::GameRound.create!(
          user_id: user.id,
          game: "word",
          cost: 5,
          idempotency_key: "seen-word-#{i}",
          played_on: Date.current - 3,
          state: "lost",
          data: { "answer" => w },
        )
      end
      20.times { expect(%w[livro praia]).to include(described_class.pick_answer(user)) }
    end
  end
end
