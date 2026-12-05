import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { htmlSafe } from "@ember/template";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";
import { get, newKey, post } from "../../lib/mini-games-api";

const POLL_MS = 700;

// O número na tela é só visual. Quem decide o multiplicador do saque é o relógio do servidor.
export default class RocketGame extends Component {
  @tracked round = null;
  @tracked multiplier = 1;
  @tracked busy = false;

  frame = null;
  poller = null;
  clockOffset = 0;
  t0 = 0;

  constructor() {
    super(...arguments);
    const active = this.args.state.rocket.active_round;
    if (active) {
      this.fly(active);
    }
  }

  willDestroy() {
    super.willDestroy(...arguments);
    this.stop();
  }

  get flying() {
    return this.round?.state === "active";
  }

  get isLost() {
    return this.round?.state === "lost";
  }

  get potential() {
    return Math.floor(this.args.state.cost * this.multiplier);
  }

  get rocketStyle() {
    const max = this.args.state.rocket.max_multiplier;
    const pct = Math.min(1, Math.log(this.multiplier) / Math.log(max));
    return htmlSafe(`transform: translateY(${-pct * 180}px)`);
  }

  get outcome() {
    const r = this.round;
    if (!r || r.state === "active") {
      return null;
    }
    if (r.state === "won") {
      return {
        className: "is-won",
        text: i18n("mini_games.rocket.cashed", {
          multiplier: r.cashed_at,
          points: r.payout,
        }),
      };
    }
    return {
      className: "is-lost",
      text: i18n("mini_games.rocket.crashed", { crash: r.crash }),
    };
  }

  fly(round) {
    this.stop();
    this.round = round;
    this.clockOffset = round.server_now - round.started_at;
    this.t0 = performance.now();

    const tick = () => {
      const elapsed = this.clockOffset + (performance.now() - this.t0) / 1000;
      this.multiplier = Math.floor(Math.exp(round.growth * elapsed) * 100) / 100;
      this.frame = requestAnimationFrame(tick);
    };
    this.frame = requestAnimationFrame(tick);
    this.poller = setInterval(() => this.poll(), POLL_MS);
  }

  stop() {
    if (this.frame) {
      cancelAnimationFrame(this.frame);
    }
    if (this.poller) {
      clearInterval(this.poller);
    }
    this.frame = null;
    this.poller = null;
  }

  finish(res) {
    this.stop();
    this.round = res;
    this.multiplier = res.state === "won" ? res.cashed_at : res.crash;
    this.args.onResult(res);
  }

  async poll() {
    if (!this.flying) {
      return;
    }
    try {
      const res = await get("rocket/status", { round_id: this.round.round_id });
      if (res.state !== "active") {
        this.finish(res);
      }
    } catch {
      // ignora falhas pontuais de rede; a próxima consulta tenta de novo
    }
  }

  @action
  async launch() {
    if (this.busy || this.flying) {
      return;
    }
    this.busy = true;
    try {
      const res = await post("rocket/launch", { idempotency_key: newKey() });
      this.args.onResult(res, { newPlay: true });
      this.fly(res);
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.busy = false;
    }
  }

  @action
  async cashout() {
    if (this.busy || !this.flying) {
      return;
    }
    this.busy = true;
    try {
      const res = await post("rocket/cashout", { round_id: this.round.round_id });
      this.finish(res);
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.busy = false;
    }
  }

  <template>
    <div class="mini-games-rocket">
      <p class="mini-games__rules">
        {{i18n "mini_games.rocket.rules" cost=@state.cost}}
      </p>

      <div class="mini-games-rocket__sky {{if this.outcome this.outcome.className}}">
        <span class="mini-games-rocket__ship" style={{this.rocketStyle}}>
          {{if this.isLost "💥" "🚀"}}
        </span>
        <span class="mini-games-rocket__multiplier">{{this.multiplier}}x</span>
      </div>

      {{#if this.flying}}
        <button
          type="button"
          class="btn btn-danger mini-games__cta"
          disabled={{this.busy}}
          {{on "click" this.cashout}}
        >
          {{i18n "mini_games.rocket.cashout" points=this.potential}}
        </button>
      {{else}}
        <button
          type="button"
          class="btn btn-primary mini-games__cta"
          disabled={{this.busy}}
          {{on "click" this.launch}}
        >
          {{i18n "mini_games.rocket.launch" cost=@state.cost}}
        </button>
      {{/if}}

      {{#if this.outcome}}
        <div class="mini-games-result {{this.outcome.className}}">
          <strong>{{this.outcome.text}}</strong>
        </div>
      {{/if}}
    </div>
  </template>
}
