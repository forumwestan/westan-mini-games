import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { eq } from "truth-helpers";
import { i18n } from "discourse-i18n";
import { fmt, REDUCE, ref, replay, Sound } from "../../lib/mini-games-fx";
import DrawingGame from "./drawing-game";
import PrizeWheel from "./prize-wheel";
import RocketGame from "./rocket-game";
import RpsGame from "./rps-game";
import ScratchCard from "./scratch-card";
import WordGame from "./word-game";

const GAMES = ["rps", "rocket", "word", "wheel", "scratch", "draw"];

let deltaId = 0;

export default class MiniGamesHub extends Component {
  @tracked current = "rps";
  @tracked playsToday = { ...this.args.state.plays_today };
  @tracked shownBalance = this.args.state.balance;
  @tracked deltas = [];
  @tracked muted = Sound.muted;

  balance = this.args.state.balance;
  balanceEl = null;
  balanceFrame = null;

  willDestroy() {
    super.willDestroy(...arguments);
    cancelAnimationFrame(this.balanceFrame);
    Sound.rocket.stop();
  }

  get tabs() {
    const base = this.args.state.images_path;
    return GAMES.map((id) => ({
      id,
      icon: `${base}/${id}.png`,
      label: i18n(`mini_games.${id}.title`),
    }));
  }

  get balanceText() {
    return fmt(this.shownBalance);
  }

  get playsLeft() {
    // Alguns jogos têm limite próprio; os outros usam o limite geral.
    const limit =
      this.args.state[this.current]?.plays_per_day ?? this.args.state.daily_limit;
    return Math.max(0, limit - (this.playsToday[this.current] || 0));
  }

  get soundLabel() {
    return i18n(this.muted ? "mini_games.sound_off" : "mini_games.sound_on");
  }

  isHidden = (id) => this.current !== id;

  @action
  select(id) {
    if (id === this.current) {
      return;
    }
    Sound.sfx.click();
    this.current = id;
  }

  @action
  toggleSound() {
    this.muted = Sound.toggle();
  }

  // ---- Saldo: o valor SEMPRE vem do servidor; aqui só animamos a mudança. ----

  animateBalance(next, delta) {
    const from = this.shownBalance;
    const start = performance.now();
    const dur = REDUCE ? 1 : 650;
    this.balance = next;
    cancelAnimationFrame(this.balanceFrame);
    const step = (now) => {
      const k = Math.min(1, (now - start) / dur);
      const e = 1 - Math.pow(1 - k, 3);
      this.shownBalance = Math.round(from + (next - from) * e);
      if (k < 1) {
        this.balanceFrame = requestAnimationFrame(step);
      }
    };
    this.balanceFrame = requestAnimationFrame(step);

    if (delta) {
      const id = ++deltaId;
      const chip = {
        id,
        className: delta > 0 ? "plus" : "minus",
        text: `${delta > 0 ? "+" : "−"}${fmt(Math.abs(delta))}`,
      };
      this.deltas = [...this.deltas, chip];
      setTimeout(() => {
        this.deltas = this.deltas.filter((d) => d.id !== id);
      }, 1200);
      if (delta > 0) {
        replay(this.balanceEl, "bump");
      }
    }
  }

  // Jogada cobrada (resposta do servidor já chegou). `balance` = saldo logo após a cobrança.
  @action
  spent(game, balance) {
    this.playsToday = {
      ...this.playsToday,
      [game]: (this.playsToday[game] || 0) + 1,
    };
    Sound.sfx.spend();
    this.animateBalance(balance, balance - this.balance);
  }

  // Prêmio creditado (chamado depois da animação do jogo).
  @action
  credit(balance) {
    if (typeof balance !== "number") {
      return;
    }
    const delta = balance - this.balance;
    this.animateBalance(balance, delta);
  }

  // Corrige o saldo sem festa (ex.: rodada perdida).
  @action
  sync(balance) {
    if (typeof balance === "number" && balance !== this.balance) {
      this.animateBalance(balance, 0);
    }
  }

  @action
  deny() {
    replay(this.balanceEl, "deny");
    Sound.sfx.invalid();
  }

  <template>
    <div class="mini-games mg">
      <header
        class="mg-card mg-hero mg-sb"
        data-wsb-motif="grid"
      >
        <div>
          <h1>{{i18n "mini_games.title"}}</h1>
          <p>{{i18n "mini_games.subtitle"}}</p>
        </div>
        <div class="mg-hero__right">
          <div class="mg-balance" {{ref this "balanceEl"}}>
            <svg class="mg-coin" viewBox="0 0 40 40" aria-hidden="true">
              <defs>
                <linearGradient id="mgCoinG" x1="0" y1="0" x2="1" y2="1">
                  <stop offset="0" stop-color="#ffe27a" />
                  <stop offset="1" stop-color="#f2a900" />
                </linearGradient>
              </defs>
              <circle
                cx="20"
                cy="20"
                r="18"
                fill="url(#mgCoinG)"
                stroke="#c98400"
                stroke-width="2"
              />
              <circle
                cx="20"
                cy="20"
                r="13"
                fill="none"
                stroke="#fff3c4"
                stroke-width="1.5"
                opacity=".8"
              />
              <text
                x="20"
                y="26"
                text-anchor="middle"
                font-size="16"
                font-weight="900"
                fill="#9a5b00"
              >W</text>
            </svg>
            <div>
              <div class="mg-balance__value">{{this.balanceText}}</div>
              <div class="mg-balance__label">{{i18n
                  "mini_games.points"
                }}</div>
            </div>
            {{#each this.deltas as |d|}}
              <span class="mg-delta {{d.className}}">{{d.text}}</span>
            {{/each}}
          </div>
          <button
            type="button"
            class="mg-icon-btn"
            aria-label={{this.soundLabel}}
            title={{this.soundLabel}}
            {{on "click" this.toggleSound}}
          >
            {{#if this.muted}}
              <svg
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                stroke-width="2"
                stroke-linecap="round"
              ><path d="M11 5 6 9H3v6h3l5 4V5z" /><path
                  d="m16 9 6 6M22 9l-6 6"
                /></svg>
            {{else}}
              <svg
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                stroke-width="2"
                stroke-linecap="round"
              ><path d="M11 5 6 9H3v6h3l5 4V5z" /><path
                  d="M15.5 8.5a5 5 0 0 1 0 7M18.5 5.5a9 9 0 0 1 0 13"
                /></svg>
            {{/if}}
          </button>
        </div>
      </header>

      <nav class="mg-tabs">
        {{#each this.tabs as |tab|}}
          <button
            type="button"
            class="mg-tab {{if (eq this.current tab.id) 'is-active'}}"
            {{on "click" (fn this.select tab.id)}}
          >
            <img class="mg-tab__icon" src={{tab.icon}} alt="" />
            <span class="mg-tab__cost">{{i18n
                "mini_games.cost_short"
                points=@state.cost
              }}</span>
            <span class="mg-tab__name">{{tab.label}}</span>
          </button>
        {{/each}}
      </nav>

      <div class="mg-meta">
        <span class="mg-chip">🎟️
          {{i18n "mini_games.cost" points=@state.cost}}</span>
        <span class="mg-chip">⏳
          {{i18n "mini_games.plays_left" count=this.playsLeft}}</span>
      </div>

      {{! Todos os jogos ficam montados (só o atual aparece) para não perder o estado ao trocar de aba. }}
      <section class="mg-card mg-stage">
        <div class="mg-panel {{if (eq this.current 'rps') 'is-active'}}">
          <RpsGame
            @state={{@state}}
            @spent={{fn this.spent "rps"}}
            @credit={{this.credit}}
            @deny={{this.deny}}
          />
        </div>
        <div class="mg-panel {{if (eq this.current 'rocket') 'is-active'}}">
          <RocketGame
            @state={{@state}}
            @active={{eq this.current "rocket"}}
            @spent={{fn this.spent "rocket"}}
            @credit={{this.credit}}
            @sync={{this.sync}}
            @deny={{this.deny}}
          />
        </div>
        <div class="mg-panel {{if (eq this.current 'word') 'is-active'}}">
          <WordGame
            @state={{@state}}
            @active={{eq this.current "word"}}
            @spent={{fn this.spent "word"}}
            @credit={{this.credit}}
            @sync={{this.sync}}
            @deny={{this.deny}}
          />
        </div>
        <div class="mg-panel {{if (eq this.current 'wheel') 'is-active'}}">
          <PrizeWheel
            @state={{@state}}
            @spent={{fn this.spent "wheel"}}
            @credit={{this.credit}}
            @deny={{this.deny}}
          />
        </div>
        <div class="mg-panel {{if (eq this.current 'scratch') 'is-active'}}">
          <ScratchCard
            @state={{@state}}
            @spent={{fn this.spent "scratch"}}
            @credit={{this.credit}}
            @deny={{this.deny}}
          />
        </div>
        <div class="mg-panel {{if (eq this.current 'draw') 'is-active'}}">
          <DrawingGame
            @state={{@state}}
            @active={{eq this.current "draw"}}
            @spent={{fn this.spent "draw"}}
            @credit={{this.credit}}
            @sync={{this.sync}}
            @deny={{this.deny}}
          />
        </div>
      </section>
    </div>
  </template>
}
