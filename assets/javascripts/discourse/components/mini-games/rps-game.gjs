import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { fn } from "@ember/helper";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";
import { newKey, post } from "../../lib/mini-games-api";

const EMOJI = { rock: "✊", paper: "✋", scissors: "✌️" };

export default class RpsGame extends Component {
  @tracked busy = false;
  @tracked result = null;

  get choices() {
    return Object.keys(EMOJI).map((id) => ({
      id,
      emoji: EMOJI[id],
      label: i18n(`mini_games.rps.${id}`),
    }));
  }

  get view() {
    const r = this.result;
    if (!r) {
      return null;
    }
    return {
      you: EMOJI[r.choice],
      house: EMOJI[r.house],
      title: i18n(`mini_games.rps.${r.result}`),
      payout: r.payout,
      className: `is-${r.result}`,
    };
  }

  @action
  async play(choice) {
    if (this.busy) {
      return;
    }
    this.busy = true;
    this.result = null;
    try {
      const res = await post("rps", { choice, idempotency_key: newKey() });
      this.result = res;
      this.args.onResult(res, { newPlay: true });
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.busy = false;
    }
  }

  <template>
    <div class="mini-games-rps">
      <p class="mini-games__rules">
        {{i18n
          "mini_games.rps.rules"
          win=@state.rps.win_payout
          tie=@state.rps.tie_payout
        }}
      </p>

      <div class="mini-games-rps__choices">
        {{#each this.choices as |c|}}
          <button
            type="button"
            class="mini-games-rps__choice"
            disabled={{this.busy}}
            {{on "click" (fn this.play c.id)}}
          >
            <span class="mini-games-rps__emoji">{{c.emoji}}</span>
            <span>{{c.label}}</span>
          </button>
        {{/each}}
      </div>

      {{#if this.view}}
        <div class="mini-games-result {{this.view.className}}">
          <div class="mini-games-rps__duel">
            <div>
              <small>{{i18n "mini_games.rps.you"}}</small>
              <span class="mini-games-rps__emoji">{{this.view.you}}</span>
            </div>
            <span class="mini-games-rps__vs">×</span>
            <div>
              <small>{{i18n "mini_games.rps.house"}}</small>
              <span class="mini-games-rps__emoji">{{this.view.house}}</span>
            </div>
          </div>
          <strong>{{this.view.title}}</strong>
          {{#if this.view.payout}}
            <p>{{i18n "mini_games.you_won" points=this.view.payout}}</p>
          {{/if}}
        </div>
      {{/if}}
    </div>
  </template>
}
