import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { eq } from "truth-helpers";
import { i18n } from "discourse-i18n";
import PrizeWheel from "./prize-wheel";
import RocketGame from "./rocket-game";
import RpsGame from "./rps-game";
import WordGame from "./word-game";

const GAMES = [
  { id: "rps", icon: "✊" },
  { id: "rocket", icon: "🚀" },
  { id: "word", icon: "🔤" },
  { id: "wheel", icon: "🎡" },
];

export default class MiniGamesHub extends Component {
  @tracked balance = this.args.state.balance;
  @tracked current = "rps";
  @tracked playsToday = { ...this.args.state.plays_today };

  get tabs() {
    return GAMES.map((g) => ({
      ...g,
      label: i18n(`mini_games.${g.id}.title`),
    }));
  }

  get playsLeft() {
    if (this.current === "word") {
      return Math.max(
        0,
        this.args.state.word.plays_per_day - (this.playsToday.word || 0)
      );
    }
    return Math.max(
      0,
      this.args.state.daily_limit - (this.playsToday[this.current] || 0)
    );
  }

  isHidden = (id) => this.current !== id;

  @action
  select(id) {
    this.current = id;
  }

  // Chamado pelos jogos com a resposta do servidor (o saldo SEMPRE vem do servidor).
  @action
  onResult(game, response, { newPlay = false } = {}) {
    if (typeof response?.balance === "number") {
      this.balance = response.balance;
    }
    if (newPlay) {
      this.playsToday = {
        ...this.playsToday,
        [game]: (this.playsToday[game] || 0) + 1,
      };
    }
  }

  <template>
    <div class="mini-games">
      <header class="mini-games__header">
        <h1>{{i18n "mini_games.title"}}</h1>
        <div class="mini-games__balance">
          <span class="mini-games__balance-label">
            {{i18n "mini_games.balance_label"}}
          </span>
          <strong>{{i18n "mini_games.balance" points=this.balance}}</strong>
        </div>
      </header>

      <nav class="mini-games__tabs">
        {{#each this.tabs as |tab|}}
          <button
            type="button"
            class="mini-games__tab {{if (eq this.current tab.id) 'is-active'}}"
            {{on "click" (fn this.select tab.id)}}
          >
            <span class="mini-games__tab-icon">{{tab.icon}}</span>
            {{tab.label}}
          </button>
        {{/each}}
      </nav>

      <p class="mini-games__meta">
        {{i18n "mini_games.cost" points=@state.cost}}
        ·
        {{i18n "mini_games.plays_left" count=this.playsLeft}}
      </p>

      {{! Os 4 jogos ficam montados (só o atual aparece) para não perder o estado ao trocar de aba. }}
      <section class="mini-games__stage">
        <div class="mini-games__game" hidden={{this.isHidden "rps"}}>
          <RpsGame @state={{@state}} @onResult={{fn this.onResult "rps"}} />
        </div>
        <div class="mini-games__game" hidden={{this.isHidden "rocket"}}>
          <RocketGame
            @state={{@state}}
            @onResult={{fn this.onResult "rocket"}}
          />
        </div>
        <div class="mini-games__game" hidden={{this.isHidden "word"}}>
          <WordGame @state={{@state}} @onResult={{fn this.onResult "word"}} />
        </div>
        <div class="mini-games__game" hidden={{this.isHidden "wheel"}}>
          <PrizeWheel
            @state={{@state}}
            @onResult={{fn this.onResult "wheel"}}
          />
        </div>
      </section>
    </div>
  </template>
}
