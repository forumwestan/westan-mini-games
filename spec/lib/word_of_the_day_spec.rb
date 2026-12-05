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

  describe ".answer_for" do
    it "é estável no mesmo dia" do
      SiteSetting.mini_games_word_list = "pedra|campo|livro|praia"
      date = Date.new(2026, 12, 5)
      expect(described_class.answer_for(date)).to eq(described_class.answer_for(date))
    end
  end
end
