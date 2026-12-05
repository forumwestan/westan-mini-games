import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";
import { newKey, post } from "../../lib/mini-games-api";
import {
  centerOf,
  Confetti,
  ref,
  replay,
  Sound,
  wait,
} from "../../lib/mini-games-fx";

const EMOJI = { rock: "✊", paper: "✋", scissors: "✌️" };
const BEATS = { rock: "scissors", paper: "rock", scissors: "paper" };
const name = (id) => i18n(`mini_games.rps.${id}`);

export default class RpsGame extends Component {
  @tracked busy = false;
  @tracked you = EMOJI.rock;
  @tracked house = EMOJI.rock;
  @tracked vsText = "VS";
  @tracked youClass = "";
  @tracked houseClass = "";
  @tracked shaking = false;
  @tracked popping = false;
  @tracked result = null;

  vsEl = null;
  youSide = null;

  get choices() {
    return Object.keys(EMOJI).map((id) => ({
      id,
      emoji: EMOJI[id],
      label: name(id),
      hint: i18n("mini_games.rps.beats", { other: name(BEATS[id]).toLowerCase() }),
    }));
  }

  get handClass() {
    if (this.shaking) {
      return "shake";
    }
    return this.popping ? "pop" : "";
  }

  @action
  async play(choice) {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.result = null;
    this.youClass = "";
    this.houseClass = "";
    this.popping = false;
    this.you = EMOJI.rock;
    this.house = EMOJI.rock;

    // A jogada vai ao servidor enquanto as mãos balançam.
    const request = post("rps", { choice, idempotency_key: newKey() });
    request.catch(() => {});

    this.shaking = true;
    const words = ["rock", "paper", "scissors"].map(name);
    words[2] += "!";
    for (let i = 0; i < 3; i++) {
      this.vsText = words[i];
      replay(this.vsEl, "tick");
      Sound.sfx.bump(i);
      await wait(300);
    }

    let res;
    try {
      res = await request;
    } catch (e) {
      this.shaking = false;
      this.vsText = "VS";
      this.busy = false;
      this.args.deny();
      popupAjaxError(e);
      return;
    }

    this.args.spent(res.balance - res.payout);
    this.shaking = false;
    this.you = EMOJI[res.choice];
    this.house = EMOJI[res.house];
    this.popping = true;
    this.vsText = "VS";
    await wait(250);

    const mine = name(res.choice);
    const theirs = name(res.house);
    if (res.result === "won") {
      this.youClass = "glow";
      this.houseClass = "dim";
      Sound.sfx.win();
      setTimeout(Sound.sfx.coin, 350);
      Confetti.burst(0.8, centerOf(this.youSide));
      this.result = {
        kind: "win",
        title: i18n("mini_games.rps.won", { points: res.payout }),
        sub: i18n("mini_games.rps.beats_full", { a: mine, b: theirs.toLowerCase() }),
      };
    } else if (res.result === "tie") {
      Sound.sfx.tie();
      this.result = {
        kind: "tie",
        title: i18n("mini_games.rps.tie", { points: res.payout }),
        sub: i18n("mini_games.rps.both", { a: mine.toLowerCase() }),
      };
    } else {
      this.houseClass = "glow";
      this.youClass = "dim";
      Sound.sfx.lose();
      this.result = {
        kind: "lose",
        title: i18n("mini_games.rps.lost"),
        sub: i18n("mini_games.rps.beats_full", { a: theirs, b: mine.toLowerCase() }),
      };
    }
    if (res.payout > 0) {
      this.args.credit(res.balance);
    }
    this.busy = false;
  }

  <template>
    <p class="mg-rules">
      {{i18n
        "mini_games.rps.rules"
        win=@state.rps.win_payout
        tie=@state.rps.tie_payout
      }}
    </p>
    <div class="rps-arena">
      <div class="rps-side {{this.youClass}}" {{ref this "youSide"}}>
        <span class="rps-label">{{i18n "mini_games.rps.you"}}</span>
        <div class="rps-hand-wrap">
          <span class="rps-hand {{this.handClass}}">{{this.you}}</span>
        </div>
      </div>
      <div class="rps-vs mg-sb" data-wsb-motif="grid" {{ref this "vsEl"}}>
        {{this.vsText}}
      </div>
      <div class="rps-side {{this.houseClass}}">
        <span class="rps-label">{{i18n "mini_games.rps.house"}}</span>
        <div class="rps-hand-wrap mirror">
          <span class="rps-hand {{this.handClass}}">{{this.house}}</span>
        </div>
      </div>
    </div>
    <div class="rps-choices">
      {{#each this.choices as |c|}}
        <button
          type="button"
          class="rps-choice"
          disabled={{this.busy}}
          {{on "click" (fn this.play c.id)}}
        >
          <span class="rps-choice__emoji">{{c.emoji}}</span>
          <span class="rps-choice__name">{{c.label}}</span>
          <span class="rps-choice__hint">{{c.hint}}</span>
        </button>
      {{/each}}
    </div>
    <div class="mg-result {{if this.result this.result.kind}} {{if this.result 'show'}}">
      {{#if this.result}}
        <div class="mg-result__title">{{this.result.title}}</div>
        <div class="mg-result__sub">{{this.result.sub}}</div>
      {{/if}}
    </div>
  </template>
}
