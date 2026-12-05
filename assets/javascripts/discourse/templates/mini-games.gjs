import { i18n } from "discourse-i18n";
import MiniGamesHub from "../components/mini-games/hub";

export default <template>
  {{#if @model}}
    <MiniGamesHub @state={{@model}} />
  {{else}}
    <div class="mini-games mini-games--anon">
      <h1>{{i18n "mini_games.title"}}</h1>
      <p>{{i18n "mini_games.login_required"}}</p>
    </div>
  {{/if}}
</template>
