import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { htmlSafe } from "@ember/template";
import { modifier } from "ember-modifier";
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

export default class WordGame extends Component {
  @tracked round = this.args.state.word.round;
  @tracked guesses = this.args.state.word.round?.guesses || [];
  @tracked cur = "";
  @tracked busy = false;
  @tracked playsToday = this.args.state.word.plays_today || 0;
  @tracked revealRow = -1;
  @tracked revealCount = 0;
  @tracked flipIndex = -1;
  @tracked dancing = false;
  @tracked msg = null;

  gridEl = null;
  inputEl = null;

  onKey = modifier(() => {
    const handler = (e) => {
      if (
        !this.args.active ||
        e.metaKey ||
        e.ctrlKey ||
        e.altKey ||
        e.target === this.inputEl ||
        e.target.closest?.("input, textarea, [contenteditable], .modal")
      ) {
        return;
      }
      if (this.active && (e.key === "Enter" || e.key === "Backspace")) {
        e.preventDefault();
      }
      this.press(e.key);
    };
    window.addEventListener("keydown", handler);
    return () => window.removeEventListener("keydown", handler);
  });

  constructor() {
    super(...arguments);
    if (this.finished) {
      this.msg = this.endMessage(this.round);
    } else if (this.active) {
      this.msg = { text: i18n("mini_games.word.type_hint") };
    }
  }

  get config() {
    return this.args.state.word;
  }

  get active() {
    return this.round?.state === "active";
  }

  get finished() {
    return !!this.round && !this.active;
  }

  get playsLeft() {
    return Math.max(0, this.config.plays_per_day - this.playsToday);
  }

  get canStart() {
    return !this.active && this.playsLeft > 0;
  }

  get allDone() {
    return this.finished && this.playsLeft === 0;
  }

  get slotText() {
    if (!this.round) {
      return "";
    }
    return i18n("mini_games.word.slot", {
      current: this.round.slot,
      total: this.config.plays_per_day,
    });
  }

  get startNote() {
    if (!this.round) {
      return i18n("mini_games.word.note", { plays: this.config.plays_per_day });
    }
    return i18n("mini_games.word.left", { count: this.playsLeft });
  }

  get ladder() {
    const n = this.guesses.length;
    return this.config.rewards.map((points, i) => ({
      text: i18n("mini_games.word.ladder", { n: i + 1, points }),
      className: this.active ? (i === n ? "now" : i < n ? "past" : "") : "",
    }));
  }

  // Grade 6×5: palpites corrigidos pelo servidor, a linha sendo digitada e linhas vazias.
  get rows() {
    const rows = [];
    const len = this.config.length;
    for (let r = 0; r < this.config.max_guesses; r++) {
      const g = this.guesses[r];
      const typing = !g && r === this.guesses.length && this.active;
      const winRow =
        this.dancing && g && g.feedback.every((f) => f === "correct");
      const tiles = [];
      for (let j = 0; j < len; j++) {
        let letter = "";
        let cls = "";
        let style = null;
        if (g) {
          letter = g.word[j];
          if (r !== this.revealRow) {
            cls = g.feedback[j];
          } else if (j < this.revealCount) {
            cls = `flip ${g.feedback[j]}`;
          } else {
            cls = j === this.flipIndex ? "filled flip" : "filled";
          }
          if (winRow) {
            cls += " dance";
            style = htmlSafe(`animation-delay: ${j * 90}ms`);
          }
        } else if (typing) {
          letter = this.cur[j] || "";
          cls = letter ? "filled" : "";
        }
        tiles.push({ letter: letter.toUpperCase(), cls, style });
      }
      rows.push({ tiles });
    }
    return rows;
  }

  endMessage(round) {
    if (round.payout > 0) {
      return {
        kind: "win",
        text: i18n("mini_games.word.won", {
          n: round.guesses.length,
          points: round.payout,
        }),
      };
    }
    return {
      kind: "lose",
      text: i18n("mini_games.word.lost", {
        answer: (round.answer || "").toUpperCase(),
      }),
    };
  }

  shakeRow() {
    replay(this.gridEl?.children[this.guesses.length], "shake");
    Sound.sfx.invalid();
  }

  focusInput() {
    if (this.active && this.args.active) {
      this.inputEl?.focus({ preventScroll: true });
    }
  }

  // Campo invisível sobre a grade: no celular, tocar na grade abre o teclado do aparelho.
  @action
  onInput(event) {
    const el = event.target;
    if (!this.active || this.busy) {
      el.value = this.cur;
      return;
    }
    const next = el.value
      .normalize("NFD")
      .replace(/[\u0300-\u036f]/g, "")
      .toLowerCase()
      .replace(/[^a-z]/g, "")
      .slice(0, this.config.length);
    if (next !== this.cur) {
      Sound.sfx.key();
    }
    this.cur = next;
    el.value = next;
  }

  @action
  onInputKey(event) {
    if (event.key === "Enter") {
      event.preventDefault();
      if (this.active && !this.busy) {
        this.submit();
      }
    }
  }

  @action
  press(key) {
    if (!this.active || this.busy) {
      return;
    }
    if (key === "Enter") {
      return this.submit();
    }
    if (key === "Backspace") {
      if (this.cur.length) {
        this.cur = this.cur.slice(0, -1);
        Sound.sfx.key();
      }
      return;
    }
    const ch = String(key)
      .normalize("NFD")
      .replace(/[̀-ͯ]/g, "")
      .toLowerCase();
    if (/^[a-z]$/.test(ch) && this.cur.length < this.config.length) {
      this.cur += ch;
      Sound.sfx.key();
    }
  }

  @action
  async start() {
    if (this.busy || this.active) {
      return;
    }
    this.busy = true;
    try {
      const res = await post("word/start", { idempotency_key: newKey() });
      this.args.spent(res.balance);
      this.round = res;
      this.guesses = res.guesses || [];
      this.cur = "";
      this.dancing = false;
      this.revealRow = -1;
      this.playsToday = Math.max(this.playsToday + 1, res.slot || 0);
      this.msg = { text: i18n("mini_games.word.type_hint") };
      setTimeout(() => this.focusInput(), 0);
    } catch (e) {
      this.args.deny();
      popupAjaxError(e);
    } finally {
      this.busy = false;
    }
  }

  async submit() {
    if (this.cur.length < this.config.length) {
      this.shakeRow();
      this.msg = { text: i18n("mini_games.word.missing_letters") };
      return;
    }
    this.busy = true;
    this.msg = null;
    let res;
    try {
      res = await post("word/guess", {
        round_id: this.round.round_id,
        guess: this.cur,
      });
    } catch (e) {
      this.busy = false;
      const text = e.jqXHR?.responseJSON?.errors?.[0];
      if (e.jqXHR?.status === 422 && text) {
        this.shakeRow();
        this.msg = { text };
      } else {
        popupAjaxError(e);
      }
      return;
    }

    // Revela a nova linha letra a letra.
    const row = res.guesses.length - 1;
    this.revealRow = row;
    this.revealCount = 0;
    this.guesses = res.guesses;
    this.cur = "";
    for (let i = 0; i < this.config.length; i++) {
      this.flipIndex = i;
      Sound.sfx.flip(i);
      await wait(250);
      this.revealCount = i + 1;
      await wait(80);
    }
    this.flipIndex = -1;
    this.revealRow = -1;
    this.round = res;

    if (res.state === "won") {
      this.dancing = true;
      Sound.sfx.bigWin();
      Confetti.burst(1.3, centerOf(this.gridEl));
      this.args.credit(res.balance);
      this.msg = this.endMessage(res);
    } else if (res.state !== "active") {
      Sound.sfx.lose();
      this.args.sync(res.balance);
      this.msg = this.endMessage(res);
    }
    this.busy = false;
    this.focusInput();
  }

  <template>
    <div {{this.onKey}}>
      <p class="mg-rules">
        {{i18n "mini_games.word.rules" plays=this.config.plays_per_day}}
      </p>
      <div class="wd-slot">{{this.slotText}}</div>
      <div class="wd-ladder">
        {{#each this.ladder as |step|}}
          <span class={{step.className}}>{{step.text}}</span>
        {{/each}}
      </div>

      {{#if this.canStart}}
        <div class="wd-start">
          <button
            type="button"
            class="mg-btn mg-btn--primary mg-sb"
            data-wsb-motif="grid"
            disabled={{this.busy}}
            {{on "click" this.start}}
          >
            <span class="mg-btn__label">
              🔤
              {{#if this.round}}
                {{i18n "mini_games.word.next"}}
              {{else}}
                {{i18n "mini_games.word.start"}}
              {{/if}}
              <small>· {{i18n "mini_games.cost_short" points=@state.cost}}</small>
            </span>
          </button>
          <span class="wd-note">{{this.startNote}}</span>
        </div>
      {{/if}}

      <div class="wd-board">
        {{#if this.active}}
          <input
            class="wd-input"
            type="text"
            inputmode="text"
            autocomplete="off"
            autocorrect="off"
            autocapitalize="off"
            spellcheck="false"
            enterkeyhint="send"
            aria-label={{i18n "mini_games.word.type_hint"}}
            value={{this.cur}}
            {{ref this "inputEl"}}
            {{on "input" this.onInput}}
            {{on "keydown" this.onInputKey}}
          />
        {{/if}}
      <div class="wd-grid" {{ref this "gridEl"}}>
        {{#each this.rows as |row|}}
          <div class="wd-row">
            {{#each row.tiles as |tile|}}
              <div class="wd-tile {{tile.cls}}" style={{tile.style}}>
                {{tile.letter}}
              </div>
            {{/each}}
          </div>
        {{/each}}
      </div>
      </div>

      <div class="wd-msg {{if this.msg this.msg.kind}}">
        {{#if this.msg}}{{this.msg.text}}{{/if}}
        {{#if this.allDone}}
          <br /><small>{{i18n "mini_games.word.done_today"}}</small>
        {{/if}}
      </div>

    </div>
  </template>
}
