# frozen_string_literal: true

module Lunixi
  # Errors deliberately omit response bodies, request bodies and credentials.
  class Error < StandardError; end
  class ConfigurationError < Error; end
  class SignatureError < Error; end
  class WebhookError < Error; end
  class ReplayConflict < WebhookError; end
  class TransportError < Error; end
  class RedirectError < Error; end

  class ApiError < Error
    # The only error `details` keys kept from a gateway answer; each value is a short identifier or a number.
    DETAIL_FIELDS = %w[field allowedOperation retryAfterSeconds
                       requiredMinor availableMinor shortfallMinor amountMinor feeTotalMinor taxTotalMinor currency].freeze
    # reason: a fixed SDK value derived from the answer, never its text.
    # Kept only on 409 WALLET_ENDUSER_EXISTS (end user create / reopen): the end user that was found.
    END_USER_EXISTS_DETAIL_FIELDS = %w[endUserId status matchedBy].freeze
    REASON_FEE_REQUOTE_REQUIRED = 'fee_requote_required'
    SAFE_DETAIL = /\A[a-zA-Z0-9_.:\[\]?-]{1,200}\z/

    # details: the safe subset of the answer's details (DETAIL_FIELDS; END_USER_EXISTS_DETAIL_FIELDS too on 409
    # WALLET_ENDUSER_EXISTS). idempotency_key: the key a
    # physical POS write sent, so a retry can reuse it.
    attr_reader :status, :code, :request_id, :retry_after, :details, :idempotency_key, :reason

    def initialize(status:, code: nil, request_id: nil, retry_after: nil, details: nil, idempotency_key: nil, message: nil, reason: nil)
      @status = status
      @code = safe_identifier(code)
      @request_id = safe_identifier(request_id)
      @retry_after = retry_after
      @details = self.class.safe_details(details, @code)
      @idempotency_key = idempotency_key
      @reason = reason
      super(message || "Lunixi request failed (HTTP #{status})")
    end

    def self.safe_details(details, code = nil)
      return {}.freeze unless details.is_a?(Hash)

      allowed = code == 'WALLET_ENDUSER_EXISTS' ? DETAIL_FIELDS + END_USER_EXISTS_DETAIL_FIELDS : DETAIL_FIELDS
      details.each_with_object({}) do |(name, value), safe|
        key = name.to_s
        next unless allowed.include?(key)

        safe[key] = value if value.is_a?(Integer) || value.is_a?(Float) || (value.is_a?(String) && value.match?(SAFE_DETAIL))
      end.freeze
    end

    private

    def safe_identifier(value)
      value if value.is_a?(String) && value.match?(/\A[a-zA-Z0-9_.:-]{1,200}\z/)
    end
  end

  class AuthenticationError < ApiError; end
  class ValidationError < ApiError; end
  class RateLimitError < ApiError; end

  # Physical POS: a request carries card data (a PAN, track, expiry or security-code field, or a card
  # number in merchantReference, an item name / tax group or a free-text filter). Raised locally before
  # anything is sent (status 0), or for the gateway's 400 physical_pos.payment.card_data_rejected.
  # field is the path of the offending field (items[1].cvv); the value never reaches the error.
  class PhysicalPosCardDataRejectedError < ValidationError
    CODE = 'physical_pos.payment.card_data_rejected'
    attr_reader :field

    def initialize(field: nil, **)
      @field = field
      super(code: CODE, **)
    end
  end

  # Physical POS: 429 RATE_LIMITED (payment writes are limited per API key). retry_after is the
  # Retry-After header in seconds, or details.retryAfterSeconds when the header is missing.
  class PhysicalPosRateLimitError < RateLimitError; end

  # Physical POS: the outcome of a payment write (start, reversal, cancel) is unknown; the payment may
  # or may not exist. Raised when an attempt got no HTTP answer, a 2xx without a readable payment, or a
  # 5xx that does not say "not started", and then for the whole call, whatever a later attempt answered
  # (a 429 or 409 included). Call again with the same idempotency_key (an existing payment comes back
  # with replayed: true), or look it up with list_payments(merchantReference:). A new key can start a
  # second payment. status / code are the last HTTP answer's (0 / nil when there was none); attempts is
  # the number of attempts made.
  class PhysicalPosOutcomeUnknownError < ApiError
    attr_reader :attempts

    def initialize(attempts: nil, **)
      @attempts = attempts
      super(**)
    end
  end

  # Physical POS: 409 physical_pos.payment.void_after_settlement. The payment is already in a device
  # end-of-day and can no longer be voided; return the amount with a REFUND reversal on the same payment
  # (with a new idempotency key). allowed_operation is details.allowedOperation (REFUND).
  class PhysicalPosVoidAfterSettlementError < ApiError
    CODE = 'physical_pos.payment.void_after_settlement'
    attr_reader :allowed_operation

    def initialize(allowed_operation: nil, **)
      @allowed_operation = allowed_operation
      super(code: CODE, **)
    end
  end

  # Wallet customer session (merchant-vouched, /api/v1/wallet/customer-sessions, and the portal calls made
  # with its tokens). session_ended is true when the session can no longer be used and the customer has to
  # start a new one (wallet.customer_sessions.start); through wallet.portal the stored tokens of
  # customer_key are already deleted then.
  class WalletCustomerSessionError < ApiError
    attr_reader :session_ended, :customer_key

    def initialize(session_ended: false, customer_key: nil, **)
      @session_ended = session_ended == true
      @customer_key = customer_key
      super(**)
    end

    def session_ended?
      @session_ended
    end

    # The same error naming customer_key (used when a session route error reaches a portal call).
    def with_customer_key(customer_key)
      self.class.new(status: status, code: code, request_id: request_id, retry_after: retry_after, details: details,
                     message: message, session_ended: session_ended, customer_key: customer_key)
    end
  end

  # 401 AUTH_SESSION_BINDING_MISMATCH (the request was signed by another key or tenant than the one that
  # opened the session) or AUTH_SESSION_BINDING_REQUIRED. The session is not burned; the request was made
  # with the wrong key.
  class WalletCustomerSessionBindingError < WalletCustomerSessionError; end

  # 401 AUTH_REFRESH_REUSED: a refresh token that was already rotated was sent again. The gateway has
  # revoked the whole session; start a new one.
  class WalletCustomerRefreshReusedError < WalletCustomerSessionError; end

  # The session can no longer be used: expired, revoked, refresh token invalid, re-authentication
  # required, or no session is stored for the customer (status 0). Start a new session.
  class WalletCustomerSessionExpiredError < WalletCustomerSessionError; end

  # 503 WALLET_CUSTOMER_SESSION_NOT_ISSUED: the code was accepted and consumed but no session was opened.
  # Do not retry the completion; start a new session.
  class WalletCustomerSessionNotIssuedError < ApiError
    CODE = 'WALLET_CUSTOMER_SESSION_NOT_ISSUED'
  end

  # 503 WALLET_CUSTOMER_REVOKE_INCOMPLETE: the revocation was recorded but closing the access did not
  # finish. Send the same revoke again (it is idempotent: an already revoked installation answers 200).
  class WalletCustomerRevokeIncompleteError < ApiError
    CODE = 'WALLET_CUSTOMER_REVOKE_INCOMPLETE'
  end
end
