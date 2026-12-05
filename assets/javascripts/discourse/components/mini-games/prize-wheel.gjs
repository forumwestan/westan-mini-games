import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { htmlSafe } from "@ember/template";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";
import { newKey, post } from "../../lib/mini-games-api";

const COLORS = ["#f6c343", "#4dabf7", "#69db7c", "#ff8787", "#b197fc", "#ffa94d"];
const SPIN_MS = 4200;

export default class PrizeWheel extends Component {
  @tracked busy = false;
  @tracked rotation = 0;
  @tracked lastPayout = null;
  @tracked lastWasNothing = false;

  get prizes() {
    return this.args.state.wheel.prizes;
  }

  get sliceDeg() {
    return 360 / this.prizes.length;
  }

  // As fatias têm o mesmo tamanho visual; as chances reais ficam visíveis na tabela abaixo.
  get wheelStyle() {
    const stops = this.prizes
      .map((_, i) => {
        const color = COLORS[i % COLORS.length];
        return `${color} ${i * this.sliceDeg}deg ${(i + 1) * this.sliceDeg}deg`;
      })
      .join(", ");
    return htmlSafe(
      `background: conic-gradient(${stops}); transform: rotate(${this.rotation}deg); transition-duration: ${SPIN_MS}ms;`
    );
  }

  get labels() {
    return this.prizes.map((p, i) => ({
      amount: p.amount || i18n("mini_games.wheel.nothing"),
      style: htmlSafe(
        `transform: translate(-50%, -50%) rotate(${i * this.sliceDeg + this.sliceDeg / 2}deg) translateY(-88px);`
      ),
    }));
  }

  @action
  async spin() {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.lastPayout = null;
    this.lastWasNothing = false;
    try {
      // O servidor sorteia o prêmio; a roleta só anima até a fatia sorteada.
      const res = await post("wheel", { idempotency_key: newKey() });
      const center = res.index * this.sliceDeg + this.sliceDeg / 2;
      const current = this.rotation % 360;
      const target = 360 - center;
      this.rotation += 5 * 360 + ((target - current + 360) % 360);

      await new Promise((resolve) => setTimeout(resolve, SPIN_MS));
      this.lastPayout = res.payout;
      this.lastWasNothing = res.payout === 0;
      this.args.onResult(res, { newPlay: true });
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.busy = false;
    }
  }

  <template>
    <div class="mini-games-wheel">
      <p class="mini-games__rules">{{i18n "mini_games.wheel.rules"}}</p>

      <div class="mini-games-wheel__frame">
        <div class="mini-games-wheel__pointer">▼</div>
        <div class="mini-games-wheel__disc" style={{this.wheelStyle}}>
          {{#each this.labels as |l|}}
            <span class="mini-games-wheel__label" style={{l.style}}>
              {{l.amount}}
            </span>
          {{/each}}
        </div>
      </div>

      <button
        type="button"
        class="btn btn-primary mini-games__cta"
        disabled={{this.busy}}
        {{on "click" this.spin}}
      >
        {{i18n "mini_games.wheel.spin" cost=@state.cost}}
      </button>

      {{#if this.lastPayout}}
        <div class="mini-games-result is-won">
          <strong>{{i18n "mini_games.you_won" points=this.lastPayout}}</strong>
        </div>
      {{else if this.lastWasNothing}}
        <div class="mini-games-result is-lost">
          <strong>{{i18n "mini_games.wheel.no_prize"}}</strong>
        </div>
      {{/if}}

      <table class="mini-games-wheel__odds">
        <caption>{{i18n "mini_games.wheel.chances"}}</caption>
        <tbody>
          {{#each this.prizes as |p|}}
            <tr>
              <td>
                {{#if p.amount}}
                  {{p.amount}}
                  pts
                {{else}}
                  {{i18n "mini_games.wheel.nothing"}}
                {{/if}}
              </td>
              <td>{{p.chance}}%</td>
            </tr>
          {{/each}}
        </tbody>
      </table>
    </div>
  </template>
}
