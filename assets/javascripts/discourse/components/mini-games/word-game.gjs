import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { on } from "@ember/modifier";
import { action } from "@ember/object";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { i18n } from "discourse-i18n";
import { newKey, post } from "../../lib/mini-games-api";

export default class WordGame extends Component {
  @tracked round = this.args.state.word.round;
  @tracked guess = "";
  @tracked busy = false;

  get config() {
    return this.args.state.word;
  }

  get rewardsText() {
    return this.config.rewards.map((r, i) => `${i + 1}ª: ${r}`).join(" · ");
  }

  // Grade 6×5: palpites já corrigidos pelo servidor + linhas vazias.
  get rows() {
    const guesses = this.round?.guesses || [];
    const rows = [];
    for (let i = 0; i < this.config.max_guesses; i++) {
      const g = guesses[i];
      const cells = [];
      for (let j = 0; j < this.config.length; j++) {
        cells.push({
          letter: g ? g.word[j].toUpperCase() : "",
          className: g ? `is-${g.feedback[j]}` : "",
        });
      }
      rows.push({ cells });
    }
    return rows;
  }

  get active() {
    return this.round?.state === "active";
  }

  get finished() {
    return this.round && !this.active;
  }

  @action
  updateGuess(event) {
    this.guess = event.target.value
      .normalize("NFD")
      .replace(/[̀-ͯ]/g, "")
      .replace(/[^a-zA-Z]/g, "")
      .slice(0, this.config.length)
      .toLowerCase();
    event.target.value = this.guess;
  }

  @action
  async start() {
    if (this.busy) {
      return;
    }
    this.busy = true;
    try {
      const res = await post("word/start", { idempotency_key: newKey() });
      this.round = res;
      this.args.onResult(res, { newPlay: true });
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.busy = false;
    }
  }

  @action
  async submit(event) {
    event.preventDefault();
    if (this.busy || this.guess.length !== this.config.length) {
      return;
    }
    this.busy = true;
    try {
      const res = await post("word/guess", {
        round_id: this.round.round_id,
        guess: this.guess,
      });
      this.round = res;
      this.guess = "";
      event.target.reset();
      this.args.onResult(res);
    } catch (e) {
      popupAjaxError(e);
    } finally {
      this.busy = false;
    }
  }

  <template>
    <div class="mini-games-word">
      <p class="mini-games__rules">{{i18n "mini_games.word.rules"}}</p>
      <p class="mini-games__rules">
        {{i18n "mini_games.word.rewards" rewards=this.rewardsText}}
      </p>

      {{#if this.round}}
        <div class="mini-games-word__grid">
          {{#each this.rows as |row|}}
            <div class="mini-games-word__row">
              {{#each row.cells as |cell|}}
                <span class="mini-games-word__cell {{cell.className}}">
                  {{cell.letter}}
                </span>
              {{/each}}
            </div>
          {{/each}}
        </div>

        {{#if this.active}}
          <form class="mini-games-word__form" {{on "submit" this.submit}}>
            <input
              type="text"
              autocomplete="off"
              autocapitalize="off"
              spellcheck="false"
              maxlength="10"
              placeholder={{i18n "mini_games.word.guess_placeholder"}}
              disabled={{this.busy}}
              {{on "input" this.updateGuess}}
            />
            <button type="submit" class="btn btn-primary" disabled={{this.busy}}>
              {{i18n "mini_games.word.submit"}}
            </button>
          </form>
        {{/if}}

        {{#if this.finished}}
          {{#if this.round.payout}}
            <div class="mini-games-result is-won">
              <strong>
                {{i18n "mini_games.word.won" points=this.round.payout}}
              </strong>
            </div>
          {{else}}
            <div class="mini-games-result is-lost">
              <strong>
                {{i18n "mini_games.word.lost" answer=this.round.answer}}
              </strong>
            </div>
          {{/if}}
        {{/if}}
      {{else}}
        <button
          type="button"
          class="btn btn-primary mini-games__cta"
          disabled={{this.busy}}
          {{on "click" this.start}}
        >
          {{i18n "mini_games.word.start" cost=@state.cost}}
        </button>
      {{/if}}
    </div>
  </template>
}
