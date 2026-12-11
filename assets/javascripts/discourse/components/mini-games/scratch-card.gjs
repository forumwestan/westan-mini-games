import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { modifier } from "ember-modifier";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";
import { newKey, post } from "../../lib/mini-games-api";
import {
  centerOf,
  Confetti,
  fmt,
  ref,
  Sound,
  wait,
} from "../../lib/mini-games-fx";

// Resolução interna da camada de raspar (o CSS ajusta o tamanho na tela).
const W = 640;
const H = 320;
const BRUSH = 64;
// Grade usada para medir quanto já foi raspado, sem ler os pixels do canvas.
const COLS = 20;
const ROWS = 10;
const REVEAL_AT = 0.5;

function paintCoating(canvas) {
  const cx = canvas.getContext("2d");
  cx.globalCompositeOperation = "source-over";
  const g = cx.createLinearGradient(0, 0, W, H);
  g.addColorStop(0, "#d9d3e6");
  g.addColorStop(0.45, "#f6f3fb");
  g.addColorStop(0.55, "#c9c0dc");
  g.addColorStop(1, "#e6e0f0");
  cx.fillStyle = g;
  cx.fillRect(0, 0, W, H);

  // Estrelinhas em diagonal, como no verso de um bilhete.
  cx.fillStyle = "rgba(112, 52, 216, .13)";
  cx.font = "700 30px system-ui, sans-serif";
  cx.textAlign = "center";
  cx.textBaseline = "middle";
  for (let y = 0; y <= 6; y++) {
    for (let x = 0; x <= 10; x++) {
      cx.fillText("★", x * 68 + (y % 2) * 34 - 10, y * 54 + 4);
    }
  }
  cx.fillStyle = "#5b3a94";
  cx.font = "900 46px system-ui, sans-serif";
  cx.fillText(i18n("mini_games.scratch.coating"), W / 2, H / 2 + 3);
}

export default class ScratchCard extends Component {
  // idle (sem bilhete) → ready (comprado, raspando) → done (prêmio à mostra)
  @tracked phase = "idle";
  @tracked busy = false;
  @tracked bought = this.args.state.plays_today?.scratch || 0;
  @tracked ticket = null;
  @tracked result = null;

  canvasEl = null;
  ticketEl = null;
  last = null;
  cells = new Set();
  lastSound = 0;

  surface = modifier((canvas) => {
    this.canvasEl = canvas;
    paintCoating(canvas);

    const down = (e) => {
      if (this.phase !== "ready" || !e.isPrimary || e.button > 0) {
        return;
      }
      e.preventDefault();
      canvas.setPointerCapture(e.pointerId);
      this.last = this.toCanvas(e);
      this.scratchTo(this.last);
    };
    const move = (e) => {
      if (!this.last || !e.isPrimary) {
        return;
      }
      const points = e.getCoalescedEvents?.();
      (points?.length ? points : [e]).forEach((p) =>
        this.scratchTo(this.toCanvas(p))
      );
    };
    const up = (e) => {
      if (e.isPrimary) {
        this.last = null;
      }
    };
    canvas.addEventListener("pointerdown", down);
    canvas.addEventListener("pointermove", move);
    canvas.addEventListener("pointerup", up);
    canvas.addEventListener("pointercancel", up);
    return () => {
      canvas.removeEventListener("pointerdown", down);
      canvas.removeEventListener("pointermove", move);
      canvas.removeEventListener("pointerup", up);
      canvas.removeEventListener("pointercancel", up);
    };
  });

  get config() {
    return this.args.state.scratch;
  }

  get left() {
    return Math.max(0, this.config.plays_per_day - this.bought);
  }

  get maxPrize() {
    return Math.max(...this.config.prizes.map((p) => p.amount));
  }

  get prizeText() {
    if (!this.ticket) {
      return "";
    }
    return this.ticket.payout
      ? fmt(this.ticket.payout)
      : i18n("mini_games.scratch.nothing");
  }

  get isReady() {
    return this.phase === "ready";
  }

  get cannotBuy() {
    return this.busy || this.isReady || this.left === 0;
  }

  get buyLabel() {
    if (this.left === 0 && !this.isReady) {
      return i18n("mini_games.scratch.sold_out");
    }
    return i18n(
      this.phase === "idle" && !this.bought
        ? "mini_games.scratch.buy"
        : "mini_games.scratch.buy_again"
    );
  }

  get note() {
    if (this.isReady) {
      return i18n("mini_games.scratch.hint");
    }
    return this.left === 0
      ? i18n("mini_games.scratch.done_today")
      : i18n("mini_games.scratch.left", { count: this.left });
  }

  get odds() {
    return [...this.config.prizes]
      .sort((a, b) => a.amount - b.amount)
      .map((p) => ({
        won:
          this.phase === "done" && p.amount === this.ticket?.payout
            ? "is-won"
            : "",
        label: p.amount
          ? i18n("mini_games.cost_short", { points: fmt(p.amount) })
          : i18n("mini_games.scratch.nothing"),
        chance: `${Number(p.chance).toLocaleString("pt-BR", { maximumFractionDigits: 2 })}%`,
      }));
  }

  toCanvas(e) {
    const r = this.canvasEl.getBoundingClientRect();
    return {
      x: ((e.clientX - r.left) / r.width) * W,
      y: ((e.clientY - r.top) / r.height) * H,
    };
  }

  scratchTo(p) {
    if (this.phase !== "ready") {
      return;
    }
    const from = this.last || p;
    const cx = this.canvasEl.getContext("2d");
    cx.globalCompositeOperation = "destination-out";
    cx.lineWidth = BRUSH;
    cx.lineCap = "round";
    cx.lineJoin = "round";
    cx.beginPath();
    cx.moveTo(from.x, from.y);
    cx.lineTo(p.x + 0.01, p.y);
    cx.stroke();

    const steps = Math.ceil(Math.hypot(p.x - from.x, p.y - from.y) / 16) || 1;
    for (let s = 0; s <= steps; s++) {
      this.mark(
        from.x + ((p.x - from.x) * s) / steps,
        from.y + ((p.y - from.y) * s) / steps
      );
    }
    this.last = p;

    const now = performance.now();
    if (now - this.lastSound > 70) {
      this.lastSound = now;
      Sound.sfx.scratch();
    }
    if (this.cells.size >= COLS * ROWS * REVEAL_AT) {
      this.reveal();
    }
  }

  mark(x, y) {
    const cw = W / COLS;
    const ch = H / ROWS;
    for (let c = 0; c < COLS; c++) {
      for (let r = 0; r < ROWS; r++) {
        const dx = (c + 0.5) * cw - x;
        const dy = (r + 0.5) * ch - y;
        if (dx * dx + dy * dy <= (BRUSH / 2) ** 2) {
          this.cells.add(r * COLS + c);
        }
      }
    }
  }

  @action
  async buy() {
    if (this.cannotBuy) {
      return;
    }
    this.busy = true;
    let res;
    try {
      // O servidor sorteia e credita agora; raspar só mostra o resultado.
      res = await post("scratch", { idempotency_key: newKey() });
    } catch (e) {
      this.args.deny();
      popupAjaxError(e);
      this.busy = false;
      return;
    }
    this.args.spent(res.balance - res.payout);

    // Cobre o bilhete antes de trocar o prêmio que está embaixo.
    const wasOpen = this.phase === "done";
    this.cells.clear();
    this.last = null;
    this.result = null;
    paintCoating(this.canvasEl);
    this.phase = "idle";
    if (wasOpen) {
      await wait(260);
    }
    if (this.isDestroying) {
      return;
    }
    this.ticket = res;
    this.bought += 1;
    this.phase = "ready";
    this.busy = false;
  }

  @action
  reveal() {
    if (this.phase !== "ready") {
      return;
    }
    this.phase = "done";
    this.last = null;
    const { payout, balance } = this.ticket;
    if (payout === 0) {
      Sound.sfx.lose();
      this.result = {
        kind: "lose",
        title: i18n("mini_games.scratch.lost"),
        sub: i18n("mini_games.scratch.lost_sub"),
      };
      return;
    }
    const big = payout >= 100;
    if (big) {
      Sound.sfx.bigWin();
    } else {
      Sound.sfx.win();
    }
    Confetti.burst(payout >= 500 ? 2.2 : big ? 1.4 : 0.7, centerOf(this.ticketEl));
    this.result = {
      kind: "win",
      title: i18n("mini_games.scratch.won", { points: fmt(payout) }),
      sub: i18n(big ? "mini_games.scratch.won_big" : "mini_games.scratch.won_sub"),
    };
    this.args.credit(balance);
  }

  <template>
    <p class="mg-rules">
      {{i18n "mini_games.scratch.rules" max=(fmt this.maxPrize)}}
    </p>
    <div class="sc-ticket is-{{this.phase}}" {{ref this "ticketEl"}}>
      <div class="sc-ticket__top">
        <span class="sc-ticket__name">{{i18n "mini_games.scratch.title"}}</span>
        <span class="sc-ticket__max">{{i18n
            "mini_games.scratch.up_to"
            max=(fmt this.maxPrize)
          }}</span>
      </div>
      <div class="sc-window">
        <div class="sc-prize {{unless this.ticket.payout 'is-nothing'}}" aria-hidden={{if this.isReady "true"}}>
          <b>{{this.prizeText}}</b>
          {{#if this.ticket.payout}}<small>PTS</small>{{/if}}
        </div>
        <canvas
          class="sc-coating"
          width={{W}}
          height={{H}}
          aria-hidden="true"
          {{this.surface}}
        ></canvas>
      </div>
    </div>

    <div class="sc-controls">
      <button
        type="button"
        class="mg-btn mg-btn--primary mg-sb"
        data-wsb-motif="grid"
        disabled={{this.cannotBuy}}
        {{on "click" this.buy}}
      >
        <span class="mg-btn__label">
          {{this.buyLabel}}
          <small>· {{i18n "mini_games.cost_short" points=@state.cost}}</small>
        </span>
      </button>
      <span class="wd-note">{{this.note}}</span>
      <button
        type="button"
        class="mg-link {{unless this.isReady 'is-off'}}"
        disabled={{unless this.isReady true}}
        {{on "click" this.reveal}}
      >{{i18n "mini_games.scratch.reveal"}}</button>
    </div>

    <div
      class="mg-result {{this.result.kind}} {{if this.result 'show'}}"
      role="status"
    >
      {{#if this.result}}
        <div class="mg-result__title">{{this.result.title}}</div>
        <div class="mg-result__sub">{{this.result.sub}}</div>
      {{/if}}
    </div>
    <div class="wh-odds sc-odds">
      {{#each this.odds as |o|}}
        <span class={{o.won}}><b>{{o.label}}</b> · {{o.chance}}</span>
      {{/each}}
    </div>
  </template>
}
