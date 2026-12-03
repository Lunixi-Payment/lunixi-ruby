# frozen_string_literal: true

module Lunixi
  # Body members of payments.refund_to_wallet (gateway RefundToWalletDto).
  REFUND_TO_WALLET_FIELDS = %w[amount reason programId customerId].freeze

  # Body members of payments.refund_to_wallet_eligibility (gateway RefundToWalletEligibilityDto).
  REFUND_TO_WALLET_ELIGIBILITY_FIELDS = %w[customerId programId].freeze

  # A payment paid with the wallet is refunded only in full: a partial payments.refund is answered with this code.
  WALLET_PARTIAL_REFUND_UNSUPPORTED = 'payment.refund.wallet_partial_unsupported'

  # matchStrength of a refund-to-wallet eligibility answer.
  module RefundToWalletMatchStrength
    # Found by your customerId inside the wallet program.
    STRONG = 'STRONG'
    # Found only by the phone recorded on the order.
    WEAK = 'WEAK'
    NONE = 'NONE'

    ALL = [STRONG, WEAK, NONE].freeze
  end

  # matchedBy of a refund-to-wallet eligibility answer.
  module RefundToWalletMatchedBy
    CUSTOMER_ID = 'CUSTOMER_ID'
    PHONE = 'PHONE'
    NONE = 'NONE'

    ALL = [CUSTOMER_ID, PHONE, NONE].freeze
  end

  # reason of a refund-to-wallet eligibility answer.
  module RefundToWalletEligibilityReason
    MATCHED = 'MATCHED'
    # No customerId and no phone on the order.
    NO_CANDIDATE = 'NO_CANDIDATE'
    NOT_FOUND = 'NOT_FOUND'
    # The wallet could not be asked; the refund would go to the card.
    LOOKUP_UNAVAILABLE = 'LOOKUP_UNAVAILABLE'
    # Marketplace / split payments are refunded to the card.
    MARKETPLACE_EXCLUDED = 'MARKETPLACE_EXCLUDED'
    # Only a LIVE payment can be refunded to a wallet.
    WALLET_REQUIRES_LIVE_PAYMENT = 'WALLET_REQUIRES_LIVE_PAYMENT'

    ALL = [MATCHED, NO_CANDIDATE, NOT_FOUND, LOOKUP_UNAVAILABLE, MARKETPLACE_EXCLUDED, WALLET_REQUIRES_LIVE_PAYMENT].freeze
  end

  # Request rules of POST /payments/{id}/refund-to-wallet and …/refund-to-wallet/eligibility. Source of truth:
  # nest-payment-gateway refund-to-wallet.controller.ts and dtos/refund-to-wallet.dto.ts.
  module RefundToWalletRules
    SNAKE_CASE = { 'program_id' => 'programId', 'customer_id' => 'customerId' }.freeze

    module_function

    # Only the allowed members (String or Symbol keys, camelCase or snake_case); amount a positive canonical
    # minor-unit string, the others non-empty strings; nil members are dropped.
    def body!(request, allowed, operation)
      raise ConfigurationError, "#{operation} request must be a Hash" unless request.nil? || request.is_a?(Hash)

      merged = merge!(request || {}, operation)
      unknown = merged.keys - allowed
      unless unknown.empty?
        raise ConfigurationError, "#{operation} does not accept #{unknown.join(', ')} (only #{allowed.join(', ')}; the gateway rejects unknown fields)"
      end

      allowed.each_with_object({}) do |field, body|
        value = merged[field]
        body[field] = value!(field, value, operation) unless value.nil?
      end
    end

    def merge!(request, operation)
      request.each_with_object({}) do |(key, value), merged|
        wire = SNAKE_CASE.fetch(key.to_s, key.to_s)
        raise ConfigurationError, "#{operation}: #{wire} is given twice" if merged.key?(wire)

        merged[wire] = value
      end
    end

    def value!(field, value, operation)
      if field == 'amount'
        unless value.is_a?(String) && value.match?(/\A[1-9][0-9]*\z/) && value.to_i <= Money::MAX
          raise ConfigurationError, "#{operation}.amount must be a positive canonical minor-unit string"
        end
      elsif !value.is_a?(String) || value.strip.empty?
        raise ConfigurationError, "#{operation}.#{field} must be a non-empty string"
      end

      value
    end
  end
end
