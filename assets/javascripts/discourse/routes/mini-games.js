import DiscourseRoute from "discourse/routes/discourse";
import { i18n } from "discourse-i18n";
import { getState } from "../lib/mini-games-api";

export default class MiniGamesRoute extends DiscourseRoute {
  model() {
    if (!this.currentUser) {
      return null;
    }
    return getState();
  }

  titleToken() {
    return i18n("mini_games.title");
  }
}
