import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { modifier } from "ember-modifier";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";
import { get, newKey, post } from "../../lib/mini-games-api";
import {
  centerOf,
  classIf,
  Confetti,
  ref,
  replay,
  Sound,
} from "../../lib/mini-games-fx";

const POLL_MS = 500;
const PAD = { l: 34, r: 30, t: 110, b: 28 };

// O desenho é só visual. Quem decide o multiplicador do saque e o ponto da explosão é o
// relógio do servidor; o cliente acompanha pelo `started_at`/`server_now` da rodada.
export default class RocketGame extends Component {
  @tracked round = null;
  @tracked multiplier = 1;
  @tracked busy = false;
  @tracked history = [];
  @tracked result = null;

  screenEl = null;
  cv = null;
  cx = null;
  W = 0;
  H = 0;
  frame = null;
  poller = null;
  clockOffset = 0;
  t0 = 0;
  tNow = 0;
  frozen = null;
  particles = [];
  stars = Array.from({ length: 90 }, () => ({
    x: Math.random(),
    y: Math.random(),
    s: Math.random() * 1.6 + 0.3,
    a: Math.random() * 0.6 + 0.3,
  }));

  rocketImg = null;

  setupCanvas = modifier((el) => {
    // Foguete 3D do plugin: emoji desenhado em canvas falha em alguns celulares.
    const img = new Image();
    img.onload = () => (this.rocketImg = img);
    img.src = `${this.args.state.images_path}/rocket.png`;
    this.cv = el;
    this.cx = el.getContext("2d");
    const ro = new ResizeObserver(() => this.resize());
    ro.observe(el);
    this.frame = requestAnimationFrame(this.draw);
    const active = this.args.state.rocket.active_round;
    if (active && !this.round) {
      this.fly(active, { resumed: true });
    }
    return () => {
      ro.disconnect();
      cancelAnimationFrame(this.frame);
      this.stopPolling();
      Sound.rocket.stop();
    };
  });

  onKey = modifier(() => {
    const handler = (e) => {
      if (
        !this.args.active ||
        e.code !== "Space" ||
        e.target.closest?.("input, textarea, [contenteditable], .modal")
      ) {
        return;
      }
      e.preventDefault();
      this.press();
    };
    window.addEventListener("keydown", handler);
    return () => window.removeEventListener("keydown", handler);
  });

  get growth() {
    return this.args.state.rocket.growth;
  }

  get phase() {
    const s = this.round?.state;
    if (!s) {
      return "idle";
    }
    if (s === "active") {
      return "flying";
    }
    return s === "won" ? "cashed" : "crashed";
  }

  get flying() {
    return this.phase === "flying";
  }

  get potential() {
    return Math.floor(this.args.state.cost * this.multiplier);
  }

  get multText() {
    return `${this.multiplier.toFixed(2)}x`;
  }

  get multClass() {
    return { cashed: "cashed", crashed: "crashed" }[this.phase] || "";
  }

  get status() {
    switch (this.phase) {
      case "flying":
        return i18n("mini_games.rocket.rising");
      case "cashed":
        return i18n("mini_games.rocket.would_crash", {
          crash: Number(this.round.crash).toFixed(2),
        });
      case "crashed":
        return i18n("mini_games.rocket.exploded");
      default:
        return i18n("mini_games.rocket.ready");
    }
  }

  // ---- Rodada ----

  fly(round, { resumed = false } = {}) {
    this.round = round;
    this.result = null;
    this.frozen = null;
    this.particles = [];
    this.clockOffset = round.server_now - round.started_at;
    this.t0 = performance.now();
    this.multiplier = 1;
    if (!resumed) {
      Sound.sfx.whoosh();
    }
    Sound.rocket.start();
    this.stopPolling();
    this.poller = setInterval(() => this.poll(), POLL_MS);
  }

  stopPolling() {
    if (this.poller) {
      clearInterval(this.poller);
    }
    this.poller = null;
  }

  // Ponto da curva em que a rodada terminou (pelo multiplicador final).
  timeFor(m) {
    return Math.log(Math.max(1, m)) / this.growth;
  }

  finish(res) {
    this.stopPolling();
    Sound.rocket.stop();
    this.round = res;
    this.addHistory(Number(res.crash));

    if (res.state === "won") {
      const m = Number(res.cashed_at);
      this.multiplier = m;
      this.frozen = { t: this.timeFor(m), m };
      Sound.sfx.coin();
      Sound.sfx.win();
      Confetti.burst(m >= 3 ? 1.3 : 0.7, centerOf(this.screenEl));
      this.result = {
        kind: "win",
        title: i18n("mini_games.rocket.cashed", {
          multiplier: m.toFixed(2),
          points: res.payout,
        }),
        sub: i18n("mini_games.rocket.cashed_sub"),
      };
      this.args.credit(res.balance);
    } else {
      const c = Number(res.crash);
      this.multiplier = c;
      this.frozen = { t: this.timeFor(c), m: c };
      Sound.sfx.explosion();
      replay(this.screenEl, "shake");
      this.explodeParticles();
      this.result = {
        kind: "lose",
        title: i18n("mini_games.rocket.crashed", { crash: c.toFixed(2) }),
        sub: i18n("mini_games.rocket.crashed_sub"),
      };
      this.args.sync(res.balance);
    }
  }

  addHistory(c) {
    if (!c) {
      return;
    }
    const kind = c < 1.5 ? "low" : c < 3 ? "mid" : "high";
    this.history = [{ text: `${c.toFixed(2)}x`, kind }, ...this.history].slice(0, 8);
  }

  async poll() {
    if (!this.flying) {
      return;
    }
    try {
      const res = await get("rocket/status", { round_id: this.round.round_id });
      if (this.flying && res.state !== "active") {
        this.finish(res);
      }
    } catch {
      // ignora falhas pontuais de rede; a próxima consulta tenta de novo
    }
  }

  @action
  press() {
    return this.flying ? this.cashout() : this.launch();
  }

  async launch() {
    if (this.busy || this.flying) {
      return;
    }
    this.busy = true;
    try {
      const res = await post("rocket/launch", { idempotency_key: newKey() });
      this.args.spent(res.balance);
      this.fly(res);
    } catch (e) {
      this.args.deny();
      popupAjaxError(e);
    } finally {
      this.busy = false;
    }
  }

  async cashout() {
    if (this.busy || !this.flying) {
      return;
    }
    this.busy = true;
    try {
      const res = await post("rocket/cashout", { round_id: this.round.round_id });
      if (this.flying) {
        this.finish(res);
      }
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.busy = false;
    }
  }

  // ---- Desenho ----

  resize() {
    if (!this.cv) {
      return;
    }
    const r = this.cv.getBoundingClientRect();
    const d = window.devicePixelRatio || 1;
    this.W = r.width;
    this.H = r.height;
    if (!this.W) {
      return;
    }
    this.cv.width = this.W * d;
    this.cv.height = this.H * d;
    this.cx.setTransform(d, 0, 0, d, 0, 0);
  }

  scales(t, mm) {
    return { tMax: Math.max(10, t * 1.2), mMax: Math.max(2, mm * 1.25) };
  }

  tipPos(t, mm) {
    const { tMax, mMax } = this.scales(t, mm);
    const { W, H } = this;
    return {
      x: PAD.l + (t / tMax) * (W - PAD.l - PAD.r),
      y: H - PAD.b - ((mm - 1) / (mMax - 1)) * (H - PAD.t - PAD.b),
    };
  }

  explodeParticles() {
    const tip = this.tipPos(this.frozen.t, this.frozen.m);
    const colors = ["#ffd34d", "#ff8a3d", "#f52481", "#ffffff"];
    for (let i = 0; i < 90; i++) {
      const a = Math.random() * Math.PI * 2;
      const s = Math.random() * 6 + 1;
      this.particles.push({
        x: tip.x,
        y: tip.y,
        vx: Math.cos(a) * s,
        vy: Math.sin(a) * s,
        life: 1,
        size: Math.random() * 4 + 2,
        c: colors[i % 4],
        decay: 0.012 + Math.random() * 0.02,
      });
    }
    this.particles.push({ ring: true, x: tip.x, y: tip.y, r: 4, life: 1 });
  }

  draw = (now) => {
    this.frame = requestAnimationFrame(this.draw);
    const phase = this.phase;

    if (phase === "flying") {
      const elapsed = this.clockOffset + (performance.now() - this.t0) / 1000;
      this.tNow = elapsed;
      const max = this.args.state.rocket.max_multiplier;
      const m = Math.min(max, Math.floor(Math.exp(this.growth * elapsed) * 100) / 100);
      if (m !== this.multiplier) {
        this.multiplier = m;
        Sound.rocket.update(m);
      }
    }

    // Aba escondida: não desenha nada.
    if (!this.args.active || !this.cx) {
      return;
    }
    if (!this.W) {
      this.resize();
      if (!this.W) {
        return;
      }
    }

    const { cx, W, H } = this;
    const frozen = this.frozen;
    const t = frozen ? frozen.t : phase === "flying" ? this.tNow : 0;
    const mm = frozen ? frozen.m : phase === "flying" ? this.multiplier : 1;

    cx.globalAlpha = 1;
    cx.shadowBlur = 0;
    const g = cx.createLinearGradient(0, 0, 0, H);
    g.addColorStop(0, phase === "crashed" ? "#2a0712" : "#0f0820");
    g.addColorStop(1, phase === "crashed" ? "#4a1020" : "#2b1155");
    cx.fillStyle = g;
    cx.fillRect(0, 0, W, H);

    // Estrelas (correm mais rápido quanto maior o multiplicador)
    const speed = phase === "flying" ? 0.0006 + Math.min(mm, 15) * 0.00035 : 0.00008;
    this.stars.forEach((s) => {
      s.y += speed * s.s;
      if (s.y > 1) {
        s.y = 0;
        s.x = Math.random();
      }
      cx.globalAlpha = s.a;
      cx.fillStyle = "#fff";
      cx.fillRect(s.x * W, s.y * H, s.s, s.s * (phase === "flying" ? 1 + mm * 0.4 : 1));
    });
    cx.globalAlpha = 1;

    // Grade
    const { mMax } = this.scales(t, mm);
    cx.strokeStyle = "rgba(255,255,255,.07)";
    cx.fillStyle = "rgba(255,255,255,.35)";
    cx.font = "11px system-ui";
    cx.lineWidth = 1;
    const stepM = mMax <= 3 ? 0.5 : mMax <= 6 ? 1 : mMax <= 12 ? 2 : 5;
    for (let v = 1; v <= mMax; v += stepM) {
      const y = H - PAD.b - ((v - 1) / (mMax - 1)) * (H - PAD.t - PAD.b);
      if (y < PAD.t - 10) {
        continue;
      }
      cx.beginPath();
      cx.moveTo(PAD.l, y);
      cx.lineTo(W - 10, y);
      cx.stroke();
      cx.fillText(`${v.toFixed(v % 1 ? 1 : 0)}x`, 4, y + 4);
    }

    if (phase === "idle") {
      const bob = Math.sin(now / 400) * 3;
      this.drawRocket(PAD.l + 10, H - PAD.b - 12 + bob, -Math.PI / 4, false);
    } else {
      const N = 60;
      const sc = this.scales(t, mm);
      const P = Array.from({ length: N + 1 }, (_, i) => {
        const ti = (t * i) / N;
        const mi = Math.exp(this.growth * ti);
        return {
          x: PAD.l + (ti / sc.tMax) * (W - PAD.l - PAD.r),
          y: H - PAD.b - ((mi - 1) / (sc.mMax - 1)) * (H - PAD.t - PAD.b),
        };
      });
      const col =
        phase === "crashed" ? "255,93,93" : phase === "cashed" ? "141,255,138" : "245,36,129";
      const fill = cx.createLinearGradient(0, PAD.t, 0, H);
      fill.addColorStop(0, `rgba(${col},.35)`);
      fill.addColorStop(1, `rgba(${col},0)`);
      cx.beginPath();
      cx.moveTo(P[0].x, H - PAD.b);
      P.forEach((p) => cx.lineTo(p.x, p.y));
      cx.lineTo(P[P.length - 1].x, H - PAD.b);
      cx.closePath();
      cx.fillStyle = fill;
      cx.fill();

      const stroke = cx.createLinearGradient(PAD.l, 0, W, 0);
      if (phase === "crashed") {
        stroke.addColorStop(0, "#ff8a8a");
        stroke.addColorStop(1, "#ff3b3b");
      } else if (phase === "cashed") {
        stroke.addColorStop(0, "#b8ffb0");
        stroke.addColorStop(1, "#4fd94a");
      } else {
        stroke.addColorStop(0, "#a66bff");
        stroke.addColorStop(1, "#f52481");
      }
      cx.save();
      cx.shadowColor = `rgba(${col},.8)`;
      cx.shadowBlur = 14;
      cx.beginPath();
      P.forEach((p, i) => (i ? cx.lineTo(p.x, p.y) : cx.moveTo(p.x, p.y)));
      cx.strokeStyle = stroke;
      cx.lineWidth = 4;
      cx.lineJoin = "round";
      cx.stroke();
      cx.restore();

      const a = P[P.length - 1];
      const b = P[Math.max(0, P.length - 4)];
      const ang = Math.atan2(a.y - b.y, a.x - b.x || 1);
      if (phase === "flying") {
        const colors = ["#ffd34d", "#ff8a3d", "#f52481"];
        for (let i = 0; i < 3; i++) {
          this.particles.push({
            x: a.x - Math.cos(ang) * 14,
            y: a.y - Math.sin(ang) * 14,
            vx: -Math.cos(ang) * (1 + Math.random() * 2) + (Math.random() - 0.5),
            vy: -Math.sin(ang) * (1 + Math.random() * 2) + (Math.random() - 0.5),
            life: 1,
            size: Math.random() * 3 + 2,
            c: colors[i],
            decay: 0.04,
          });
        }
      }
      if (phase !== "crashed") {
        this.drawRocket(a.x, a.y, ang, phase === "flying");
      }
    }

    // Partículas
    this.particles.forEach((p) => {
      if (p.ring) {
        p.r += 5;
        p.life -= 0.035;
        cx.strokeStyle = `rgba(255,220,150,${Math.max(0, p.life)})`;
        cx.lineWidth = 3;
        cx.beginPath();
        cx.arc(p.x, p.y, p.r, 0, Math.PI * 2);
        cx.stroke();
        return;
      }
      p.x += p.vx;
      p.y += p.vy;
      p.vx *= 0.97;
      p.vy = p.vy * 0.97 + 0.03;
      p.life -= p.decay;
      if (p.life <= 0) {
        return;
      }
      cx.globalAlpha = p.life;
      cx.fillStyle = p.c;
      cx.beginPath();
      cx.arc(p.x, p.y, p.size * p.life, 0, Math.PI * 2);
      cx.fill();
    });
    cx.globalAlpha = 1;
    this.particles = this.particles.filter((p) => p.life > 0);
  };

  drawRocket(x, y, ang, flying) {
    const cx = this.cx;
    cx.save();
    cx.translate(x, y);
    cx.rotate(ang + Math.PI / 4);
    if (flying) {
      cx.shadowColor = "rgba(255,180,80,.9)";
      cx.shadowBlur = 20;
    }
    if (this.rocketImg) {
      cx.drawImage(this.rocketImg, -21, -21, 42, 42);
    } else {
      cx.font = "30px system-ui, 'Apple Color Emoji', 'Segoe UI Emoji', 'Noto Color Emoji'";
      cx.textAlign = "center";
      cx.textBaseline = "middle";
      cx.fillText("🚀", 0, 0);
    }
    cx.restore();
  }

  <template>
    <div {{this.onKey}}>
      <p class="mg-rules">{{i18n "mini_games.rocket.rules" cost=@state.cost}}</p>
      <div class="rk-screen" {{ref this "screenEl"}}>
        <canvas {{this.setupCanvas}}></canvas>
        <div class="rk-mult {{this.multClass}}">{{this.multText}}</div>
        <div class="rk-status">{{this.status}}</div>
      </div>
      <div class="rk-controls">
        <button
          type="button"
          class="mg-btn mg-sb"
          data-wsb-motif="grid"
          disabled={{this.busy}}
          {{classIf "mg-btn--primary" (if this.flying false true)}}
          {{classIf "mg-btn--cash" this.flying}}
          {{on "click" this.press}}
        >
          <span class="mg-btn__label">
            {{#if this.flying}}
              💰
              {{i18n "mini_games.rocket.cashout" points=this.potential}}
            {{else if this.round}}
              🚀
              {{i18n "mini_games.rocket.launch_again"}}
              <small>· {{i18n "mini_games.cost_short" points=@state.cost}}</small>
            {{else}}
              🚀
              {{i18n "mini_games.rocket.launch"}}
              <small>· {{i18n "mini_games.cost_short" points=@state.cost}}</small>
            {{/if}}
          </span>
        </button>
      </div>
      <div class="rk-history">
        {{#each this.history as |h|}}
          <span class={{h.kind}}>{{h.text}}</span>
        {{/each}}
      </div>
      <div class="mg-result {{if this.result this.result.kind}} {{if this.result 'show'}}">
        {{#if this.result}}
          <div class="mg-result__title">{{this.result.title}}</div>
          <div class="mg-result__sub">{{this.result.sub}}</div>
        {{/if}}
      </div>
    </div>
  </template>
}
