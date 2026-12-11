# frozen_string_literal: true

module DiscourseMiniGames
  module Errors
    class Base < StandardError
      STATUS = 422

      def self.i18n_key
        name.demodulize.underscore
      end

      def initialize(message = nil)
        super(message || I18n.t("mini_games.errors.#{self.class.i18n_key}"))
      end

      def status
        self.class::STATUS
      end
    end

    class NotAllowed < Base
      STATUS = 403
    end

    class InvalidRequest < Base
      STATUS = 400
    end

    class RoundNotFound < Base
      STATUS = 404
    end

    class RoundClosed < Base
      STATUS = 409
    end

    class RoundInProgress < Base
      STATUS = 409
    end

    class NotConfigured < Base
      STATUS = 503
    end

    class InsufficientPoints < Base
    end

    class DailyLimitReached < Base
    end

    class InvalidGuess < Base
    end

    class EmptyGuess < Base
    end

    class RepeatedGuess < Base
    end
  end
end
