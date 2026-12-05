import { withPluginApi } from "discourse/lib/plugin-api";
import { i18n } from "discourse-i18n";

export default {
  name: "mini-games",

  initialize(container) {
    const siteSettings = container.lookup("service:site-settings");
    if (!siteSettings.mini_games_enabled) {
      return;
    }

    // Em modo "só equipe", o link "Jogos" aparece apenas para moderadores e admins.
    const currentUser = container.lookup("service:current-user");
    if (siteSettings.mini_games_staff_only && !currentUser?.staff) {
      return;
    }

    withPluginApi((api) => {
      api.addCommunitySectionLink({
        name: "mini-games",
        route: "mini-games",
        title: i18n("mini_games.title"),
        text: i18n("mini_games.title"),
        icon: "gamepad",
      });
    });
  },
};
