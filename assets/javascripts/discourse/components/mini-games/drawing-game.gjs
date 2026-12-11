import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { htmlSafe } from "@ember/template";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";
import { newKey, post } from "../../lib/mini-games-api";
import {
  centerOf,
  classIf,
  Confetti,
  ref,
  replay,
  Sound,
  wait,
} from "../../lib/mini-games-fx";

export default class DrawingGame extends Component {
  @tracked round = this.args.state.draw.round;
  @tracked playsToday = this.args.state.plays_today?.draw || 0;
  @tracked text = "";
  @tracked busy = false;
  @tracked msg = null;
  // Primeira fase a ser desenhada com animação; as anteriores já estão no papel.
  @tracked animateFrom = Infinity;

  paperEl = null;
  inputEl = null;

  constructor() {
    super(...arguments);
    if (this.finished) {
      this.msg = this.endMessage(this.round);
    }
  }

  get config() {
    return this.args.state.draw;
  }

  get active() {
    return this.round?.state === "active";
  }

  get finished() {
    return !!this.round && !this.active;
  }

  get guesses() {
    return this.round?.guesses || [];
  }

  get playsLeft() {
    return Math.max(0, this.config.plays_per_day - this.playsToday);
  }

  get cannotStart() {
    return this.busy || this.active || this.playsLeft === 0;
  }

  get hideStart() {
    return this.active || this.playsLeft === 0;
  }

  get triesLeft() {
    return this.config.max_guesses - this.guesses.length;
  }

  get statusText() {
    if (!this.round) {
      return "";
    }
    const slot = i18n("mini_games.draw.slot", {
      current: this.round.slot,
      total: this.config.plays_per_day,
    });
    return this.active
      ? `${slot} · ${i18n("mini_games.draw.tries", {
          current: this.guesses.length + 1,
          total: this.config.max_guesses,
        })}`
      : slot;
  }

  get ladder() {
    const n = this.guesses.length;
    return this.config.rewards.map((points, i) => ({
      text: i18n("mini_games.draw.ladder", { n: i + 1, points }),
      className: this.active ? (i === n ? "now" : i < n ? "past" : "") : "",
    }));
  }

  get strokes() {
    if (!this.round) {
      return [];
    }
    let order = 0;
    return this.round.stages.flatMap((paths, stage) =>
      paths.map((d, i) => {
        const fresh = stage >= this.animateFrom;
        return {
          id: `${this.round.round_id}-${stage}-${i}`,
          d,
          cls: fresh ? "is-new" : "",
          style: fresh
            ? htmlSafe(`animation-delay: ${Math.min(order++ * 90, 1400)}ms`)
            : null,
        };
      })
    );
  }

  // Um tracinho por letra; a palavra só aparece quando a partida termina.
  get blanks() {
    if (!this.round?.letters) {
      return [];
    }
    const words = this.round.answer?.split(/[ -]/);
    return this.round.letters.map((size, w) =>
      Array.from({ length: size }, (_, i) => words?.[w]?.[i] || "")
    );
  }

  get lettersHidden() {
    return this.active && !this.round.letters;
  }

  get blanksLabel() {
    return i18n("mini_games.draw.letters", {
      count: (this.round?.letters || []).reduce((a, b) => a + b, 0),
    });
  }

  get wrongGuesses() {
    return this.guesses
      .filter((g) => g.result !== "correct")
      .map((g) => ({
        cls: g.result,
        text: g.result === "skip" ? i18n("mini_games.draw.skipped") : g.text,
      }));
  }

  get skipLabel() {
    return i18n(
      this.triesLeft > 1 ? "mini_games.draw.skip" : "mini_games.draw.give_up"
    );
  }

  get startLabel() {
    return i18n(this.round ? "mini_games.draw.next" : "mini_games.draw.start");
  }

  endMessage(round) {
    if (round.state === "won") {
      return {
        kind: "win",
        text: i18n("mini_games.draw.won", {
          n: round.guesses.length,
          points: round.payout,
        }),
      };
    }
    return {
      kind: "lose",
      text: i18n("mini_games.draw.lost", { answer: round.answer || "" }),
    };
  }

  @action
  onInput(event) {
    this.text = event.target.value;
  }

  @action
  async start() {
    if (this.cannotStart) {
      return;
    }
    this.busy = true;
    try {
      const res = await post("draw/start", { idempotency_key: newKey() });
      this.args.spent(res.balance);
      this.animateFrom = 0;
      this.round = res;
      this.text = "";
      this.msg = null;
      this.playsToday = Math.max(this.playsToday + 1, res.slot || 0);
      Sound.sfx.pencil();
      setTimeout(() => {
        // No celular, o teclado só abre quando a pessoa toca no campo (senão cobre o desenho).
        const desktop = window.matchMedia("(hover: hover) and (pointer: fine)");
        if (this.args.active && desktop.matches) {
          this.inputEl?.focus({ preventScroll: true });
        }
      }, 0);
    } catch (e) {
      this.args.deny();
      popupAjaxError(e);
    } finally {
      this.busy = false;
    }
  }

  @action
  submit(event) {
    event.preventDefault();
    if (this.busy || !this.active) {
      return;
    }
    if (!this.text.trim()) {
      replay(this.inputEl, "shake");
      Sound.sfx.invalid();
      return;
    }
    return this.send({ guess: this.text });
  }

  @action
  skip() {
    if (!this.busy && this.active) {
      return this.send({ skip: true });
    }
  }

  async send(data) {
    this.busy = true;
    this.msg = null;
    let res;
    try {
      res = await post("draw/guess", { round_id: this.round.round_id, ...data });
    } catch (e) {
      const text = e.jqXHR?.responseJSON?.errors?.[0];
      if (e.jqXHR?.status === 422 && text) {
        replay(this.inputEl, "shake");
        Sound.sfx.invalid();
        this.msg = { text };
      } else {
        popupAjaxError(e);
      }
      this.busy = false;
      return;
    }

    this.animateFrom = this.round.stages.length;
    this.round = res;
    this.text = "";

    if (res.state === "won") {
      Sound.sfx.bigWin();
      Confetti.burst(res.guesses.length === 1 ? 1.6 : 1, centerOf(this.paperEl));
      this.args.credit(res.balance);
      this.msg = this.endMessage(res);
    } else if (res.state !== "active") {
      Sound.sfx.lose();
      this.args.sync(res.balance);
      this.msg = this.endMessage(res);
    } else {
      const last = res.guesses[res.guesses.length - 1];
      if (last.result !== "skip") {
        replay(this.inputEl, "shake");
      }
      Sound.sfx.pencil();
      if (last.result !== "skip") {
        this.msg = {
          text: i18n(
            last.result === "close"
              ? "mini_games.draw.close"
              : "mini_games.draw.wrong"
          ),
        };
      }
      await wait(200);
    }
    this.busy = false;
  }

  <template>
    <p class="mg-rules">
      {{i18n "mini_games.draw.rules" tries=this.config.max_guesses}}
    </p>
    <div class="wd-slot">{{this.statusText}}</div>
    <div class="wd-ladder">
      {{#each this.ladder as |step|}}
        <span class={{step.className}}>{{step.text}}</span>
      {{/each}}
    </div>

    <div class="dr-paper" {{ref this "paperEl"}}>
      <svg viewBox="0 0 200 200" role="img" aria-label={{i18n "mini_games.draw.paper"}}>
        {{#each this.strokes key="id" as |s|}}
          <path class={{s.cls}} style={{s.style}} d={{s.d}} pathLength="1" />
        {{/each}}
      </svg>
      {{#unless this.round}}
        <span class="dr-paper__empty">{{i18n "mini_games.draw.empty"}}</span>
      {{/unless}}
    </div>

    {{#if this.lettersHidden}}
      <div class="dr-blanks dr-blanks--hint">{{i18n
          "mini_games.draw.letters_later"
          n=this.config.letters_from_guess
        }}</div>
    {{else}}
    <div class="dr-blanks" role="img" aria-label={{this.blanksLabel}}>
      {{#each this.blanks as |word|}}
        <span class="dr-blanks__word">
          {{#each word as |letter|}}<i>{{letter}}</i>{{/each}}
        </span>
      {{/each}}
    </div>
    {{/if}}

    <div class="wd-msg {{this.msg.kind}}" role="status">{{this.msg.text}}</div>

    {{#if this.active}}
      <form class="dr-form" {{on "submit" this.submit}}>
        <input
          type="text"
          autocomplete="off"
          autocorrect="off"
          autocapitalize="off"
          spellcheck="false"
          enterkeyhint="send"
          maxlength="40"
          aria-label={{i18n "mini_games.draw.placeholder"}}
          placeholder={{i18n "mini_games.draw.placeholder"}}
          value={{this.text}}
          {{ref this "inputEl"}}
          {{on "input" this.onInput}}
        />
        <button type="submit" class="mg-btn mg-btn--primary" disabled={{this.busy}}>
          {{i18n "mini_games.draw.send"}}
        </button>
      </form>
      <div class="mg-center">
        <button type="button" class="mg-link" disabled={{this.busy}} {{on "click" this.skip}}>
          {{this.skipLabel}}
        </button>
      </div>
    {{/if}}

    {{#if this.wrongGuesses.length}}
      <div class="dr-guesses">
        {{#each this.wrongGuesses as |g|}}<span class={{g.cls}}>{{g.text}}</span>{{/each}}
      </div>
    {{/if}}

    {{! Fica sempre montado: o fundo animado do tema é caro de recriar a cada partida. }}
    <div class="wd-start" {{classIf "is-hidden" this.hideStart}}>
      <button
        type="button"
        class="mg-btn mg-btn--primary mg-sb"
        data-wsb-motif="grid"
        disabled={{this.cannotStart}}
        {{on "click" this.start}}
      >
        <span class="mg-btn__label">
          {{this.startLabel}}
          <small>· {{i18n "mini_games.cost_short" points=@state.cost}}</small>
        </span>
      </button>
    </div>
    {{#if this.hideStart}}
      {{#unless this.active}}
        <p class="mg-rules">{{i18n "mini_games.draw.done_today"}}</p>
      {{/unless}}
    {{/if}}
  </template>
}
