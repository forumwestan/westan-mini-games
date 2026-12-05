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
  fmt,
  REDUCE,
  ref,
  replay,
  Sound,
} from "../../lib/mini-games-fx";

const C = 160;
const R = 140;
const FONT = "Area, system-ui, sans-serif";

// Cor de cada fatia pelo valor do prêmio (mesma paleta roxa da demo aprovada).
function paint(amount) {
  if (amount <= 0) {
    return { color: "#3a3b42", text: "#fff" };
  }
  if (amount >= 500) {
    return { color: "url(#mgGoldG)", text: "#7a4800", dot: "#f2b200" };
  }
  if (amount >= 100) {
    return { color: "#7034d8", text: "#fff" };
  }
  if (amount >= 10) {
    return { color: "#3f1f8c", text: "#fff" };
  }
  if (amount >= 5) {
    return { color: "#8b5cf6", text: "#fff" };
  }
  return { color: "#d6bcff", text: "#3b1670" };
}

const pt = (deg, r) => {
  const a = ((deg - 90) * Math.PI) / 180;
  return [C + r * Math.cos(a), C + r * Math.sin(a)];
};

export default class PrizeWheel extends Component {
  @tracked busy = false;
  @tracked rotation = 0;
  @tracked winSlice = -1;
  @tracked result = null;

  svgEl = null;
  pointerEl = null;

  get prizes() {
    return this.args.state.wheel.prizes;
  }

  // Ordem visual: alterna prêmios baixos e altos para a roda não ficar "em degraus".
  // `server` é o índice na lista do servidor (o que vem em `res.index`).
  get slices() {
    const sorted = this.prizes
      .map((p, server) => ({ ...p, server }))
      .sort((a, b) => a.amount - b.amount);
    const order = [];
    let lo = 0;
    let hi = sorted.length - 1;
    while (lo <= hi) {
      order.push(sorted[hi--]);
      if (lo <= hi) {
        order.push(sorted[lo++]);
      }
    }
    return order;
  }

  get seg() {
    return 360 / this.prizes.length;
  }

  get maxPrize() {
    return Math.max(...this.prizes.map((p) => p.amount));
  }

  get bulbs() {
    let html = "";
    for (let i = 0; i < 20; i++) {
      const [x, y] = pt(i * 18 + 9, R + 7);
      html += `<circle class="wh-bulb" cx="${x}" cy="${y}" r="3.2"/>`;
    }
    return htmlSafe(html);
  }

  get rotTransform() {
    return `rotate(${this.rotation} ${C} ${C})`;
  }

  // Só muda quando a fatia vencedora muda (não a cada quadro do giro).
  get slicesSvg() {
    const seg = this.seg;
    let html = "";
    this.slices.forEach((p, i) => {
      const { color, text } = paint(p.amount);
      const [x1, y1] = pt(i * seg, R);
      const [x2, y2] = pt((i + 1) * seg, R);
      const win = i === this.winSlice ? " win" : "";
      html += `<path class="wh-seg${win}" d="M${C},${C} L${x1},${y1} A${R},${R} 0 0 1 ${x2},${y2} Z" fill="${color}" stroke="rgba(255,255,255,.55)" stroke-width="2"/>`;
      const mid = i * seg + seg / 2;
      if (p.amount === 0) {
        const label = i18n("mini_games.wheel.nothing").toUpperCase();
        html += `<g transform="rotate(${mid} ${C} ${C})"><text x="${C}" y="${C - R * 0.62}" text-anchor="middle" dominant-baseline="middle" fill="${text}" font-weight="900" font-size="19" letter-spacing="1" font-family="${FONT}">${label}</text></g>`;
      } else {
        const size = p.amount >= 1000 ? 20 : p.amount >= 100 ? 26 : 30;
        html += `<g transform="rotate(${mid} ${C} ${C})"><text x="${C}" y="${C - R * 0.66}" text-anchor="middle" dominant-baseline="middle" fill="${text}" font-weight="900" font-size="${size}" font-family="${FONT}">${p.amount}</text><text x="${C}" y="${C - R * 0.66 + 20}" text-anchor="middle" fill="${text}" font-size="11" font-weight="700" opacity=".85" font-family="${FONT}">PTS</text></g>`;
      }
    });
    return htmlSafe(html);
  }

  get odds() {
    return [...this.prizes]
      .sort((a, b) => a.amount - b.amount)
      .map((p) => ({
        dot: htmlSafe(`background:${paint(p.amount).dot || paint(p.amount).color}`),
        label: p.amount ? `${fmt(p.amount)} pts` : i18n("mini_games.wheel.nothing"),
        chance: `${Number(p.chance).toLocaleString("pt-BR", { maximumFractionDigits: 2 })}%`,
      }));
  }

  @action
  async spin() {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.result = null;
    this.winSlice = -1;
    Sound.sfx.whoosh();

    let res;
    try {
      // O servidor sorteia o prêmio; a roleta só anima até a fatia sorteada.
      res = await post("wheel", { idempotency_key: newKey() });
    } catch (e) {
      this.busy = false;
      this.args.deny();
      popupAjaxError(e);
      return;
    }
    this.args.spent(res.balance - res.payout);

    const seg = this.seg;
    const slice = Math.max(
      0,
      this.slices.findIndex((p) => p.server === res.index)
    );
    const mid = slice * seg + seg / 2;
    const jitter = (Math.random() - 0.5) * seg * 0.6;
    const from = this.rotation;
    const current = ((from % 360) + 360) % 360;
    const target = from + 360 * 6 + ((360 - mid - jitter - current + 720) % 360);
    const dur = REDUCE ? 400 : 5200;
    const start = performance.now();
    let lastSeg = Math.floor(from / seg);

    await new Promise((resolve) => {
      const step = (now) => {
        const k = Math.min(1, (now - start) / dur);
        const e = 1 - Math.pow(1 - k, 4);
        this.rotation = from + (target - from) * e;
        const s = Math.floor(this.rotation / seg);
        if (s !== lastSeg) {
          lastSeg = s;
          Sound.sfx.tick();
          replay(this.pointerEl, "kick");
        }
        if (k < 1) {
          requestAnimationFrame(step);
        } else {
          resolve();
        }
      };
      requestAnimationFrame(step);
    });

    this.winSlice = slice;
    const amount = res.payout;
    const cost = res.cost ?? this.args.state.cost;
    if (amount === 0) {
      Sound.sfx.lose();
      this.result = {
        kind: "lose",
        title: i18n("mini_games.wheel.no_prize"),
        sub: i18n("mini_games.wheel.try_again", { max: fmt(this.maxPrize) }),
      };
    } else if (amount >= 100) {
      Sound.sfx.bigWin();
      Confetti.burst(amount >= 500 ? 2.2 : 1.4, centerOf(this.svgEl));
      this.result = {
        kind: "win",
        title: i18n(
          amount >= 500 ? "mini_games.wheel.jackpot" : "mini_games.wheel.big_win",
          { points: fmt(amount) }
        ),
        sub: i18n("mini_games.wheel.lucky"),
      };
    } else {
      Sound.sfx.coin();
      this.result = {
        kind: amount > cost ? "win" : "tie",
        title: i18n("mini_games.wheel.won", { count: amount }),
        sub:
          amount > cost
            ? i18n("mini_games.wheel.profit")
            : i18n("mini_games.wheel.try_again", { max: fmt(this.maxPrize) }),
      };
    }
    if (amount > 0) {
      this.args.credit(res.balance);
    }
    this.busy = false;
  }

  <template>
    <p class="mg-rules">
      {{i18n "mini_games.wheel.rules" max=(fmt this.maxPrize)}}
    </p>
    <div class="wh-wrap">
      <svg
        class="wh-pointer"
        viewBox="0 0 34 44"
        aria-hidden="true"
        {{ref this "pointerEl"}}
      >
        <path
          d="M17 42 L3 12 A15 15 0 1 1 31 12 Z"
          fill="#fff"
          stroke="#681db0"
          stroke-width="3"
        />
        <circle cx="17" cy="14" r="5" fill="#f52481" />
      </svg>
      <svg
        class="wh-svg {{if this.result 'wh-dim'}}"
        viewBox="0 0 320 320"
        aria-hidden="true"
        {{ref this "svgEl"}}
      >
        <defs>
          <linearGradient id="mgGoldG" x1="0" y1="0" x2="1" y2="1">
            <stop offset="0" stop-color="#ffe680" />
            <stop offset=".5" stop-color="#ffc21a" />
            <stop offset="1" stop-color="#f29b00" />
          </linearGradient>
        </defs>
        <circle cx="160" cy="160" r="154" fill="#2b1155" />
        <g class="wh-bulbs {{if this.busy 'fast'}}">{{this.bulbs}}</g>
        <g transform={{this.rotTransform}}>{{this.slicesSvg}}</g>
        <circle
          cx="160"
          cy="160"
          r="140"
          fill="none"
          stroke="rgba(255,255,255,.35)"
          stroke-width="2"
        />
      </svg>
      <button
        type="button"
        class="wh-hub mg-sb"
        data-wsb-motif="grid"
        disabled={{this.busy}}
        {{classIf "idle" (if this.busy false true)}}
        {{on "click" this.spin}}
      >
        {{i18n "mini_games.wheel.spin"}}
        <small>{{i18n "mini_games.cost_short" points=@state.cost}}</small>
      </button>
    </div>
    <div class="wh-odds">
      {{#each this.odds as |o|}}
        <span><i style={{o.dot}}></i><b>{{o.label}}</b> · {{o.chance}}</span>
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
