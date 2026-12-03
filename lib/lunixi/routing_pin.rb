# frozen_string_literal: true

module Lunixi
  # routing.mode: what happens when the pinned provider or connection cannot take the payment.
  # PREFER (the gateway's default) sends the first attempt to the target and routes the payment as
  # usual when it cannot take it (routing.outcome FALLBACK with a reason). STRICT uses only the target:
  # the gateway answers 422 payment.routing.pin_not_eligible before any bank call, and with a
  # credentialId there is no failover to another connection. On a method other than card the provider
  # pin is always strict (the method block's providerCode); mode then applies to the connection choice.
  module RoutingPinMode
    PREFER = 'PREFER'
    STRICT = 'STRICT'

    ALL = [PREFER, STRICT].freeze
  end

  # routing.outcome of a pinned payment's response, detail and webhooks, and of an installment
  # quote's data.routing. In a quote with a STRICT pin whose target does not offer the installment the
  # outcome is nil: the installment is answered as not offered (offered: false) and reason says why.
  module RoutingPinOutcome
    # The payment went to the pinned target.
    APPLIED = 'APPLIED'
    # PREFER only: the target could not take the payment; the platform routed it (see reason).
    FALLBACK = 'FALLBACK'

    ALL = [APPLIED, FALLBACK].freeze
  end

  # routing.reason of a FALLBACK and details.reason of 422 payment.routing.pin_not_eligible. The list
  # may grow; treat an unknown value as "not eligible".
  module RoutingPinReason
    INACTIVE = 'INACTIVE'
    MAINTENANCE = 'MAINTENANCE'
    CAPACITY = 'CAPACITY'
    ENVIRONMENT_MISMATCH = 'ENVIRONMENT_MISMATCH'
    CURRENCY_NOT_SUPPORTED = 'CURRENCY_NOT_SUPPORTED'
    AMOUNT_OUT_OF_RANGE = 'AMOUNT_OUT_OF_RANGE'
    INSTALLMENT_NOT_AUTHORIZED = 'INSTALLMENT_NOT_AUTHORIZED'
    THREE_DS_NOT_SUPPORTED = 'THREE_DS_NOT_SUPPORTED'
    TWO_D_NOT_SUPPORTED = 'TWO_D_NOT_SUPPORTED'
    BANK_NOT_ENABLED = 'BANK_NOT_ENABLED'
    # A card reward selection is bound to another connection (PREFER: the pin is dropped).
    REWARD_BINDING = 'REWARD_BINDING'

    ALL = [INACTIVE, MAINTENANCE, CAPACITY, ENVIRONMENT_MISMATCH, CURRENCY_NOT_SUPPORTED, AMOUNT_OUT_OF_RANGE,
           INSTALLMENT_NOT_AUTHORIZED, THREE_DS_NOT_SUPPORTED, TWO_D_NOT_SUPPORTED, BANK_NOT_ENABLED, REWARD_BINDING].freeze
  end

  # Error codes of the routing pin (ApiError#code).
  module RoutingPinErrorCode
    # 400: credentialId is not one of your connections.
    CREDENTIAL_UNKNOWN = 'payment.routing.credential_unknown'
    # 400: providerCode is not connected to your account (the same answer in STRICT and PREFER).
    PROVIDER_NOT_CONNECTED = 'payment.routing.provider_not_connected'
    # 400: the pin does not fit the request; details.mismatch is a RoutingPinMismatch value.
    PIN_MISMATCH = 'payment.routing.pin_mismatch'
    # 422 (STRICT): the target cannot take this payment; details.reason. Nothing was charged.
    PIN_NOT_ELIGIBLE = 'payment.routing.pin_not_eligible'
    # 422 (STRICT): the pin conflicts with a card reward selection bound to another connection.
    PIN_CONFLICT = 'payment.routing.pin_conflict'
    # 500: the payment could not be completed; nothing was charged. Retry later.
    PIN_VIOLATION = 'payment.routing.pin_violation'
    # 422: the installment quote was made with another pin (or without one).
    INSTALLMENT_QUOTE_PIN_MISMATCH = 'installment.quote.pin_mismatch'
  end

  # details.mismatch of 400 payment.routing.pin_mismatch: what does not fit.
  module RoutingPinMismatch
    # The connection (credentialId) does not belong to routing.providerCode.
    PROVIDER_CREDENTIAL = 'PROVIDER_CREDENTIAL'
    # The method block's providerCode differs from routing.providerCode.
    BLOCK_PROVIDER = 'BLOCK_PROVIDER'
    # The target does not support this payment method (or none of the checkout's methods).
    PAYMENT_METHOD = 'PAYMENT_METHOD'
    # Payment link: the target has no connection in the link's environment (details.environment).
    ENVIRONMENT = 'ENVIRONMENT'

    ALL = [PROVIDER_CREDENTIAL, BLOCK_PROVIDER, PAYMENT_METHOD, ENVIRONMENT].freeze
  end

  # Fields of the routing request object; at least one of providerCode and credentialId is required.
  ROUTING_PIN_FIELDS = %w[providerCode credentialId mode].freeze

  # Fields of the routing result of a pinned payment.
  ROUTING_PIN_RESULT_FIELDS = %w[requested outcome reason].freeze

  # status of a connection in payments.connections.list (ACTIVE, MAINTENANCE, INACTIVE) and in the
  # payment.connection.status_changed event (status, previousStatus; also DELETED).
  module PaymentConnectionStatus
    ACTIVE = 'ACTIVE'
    # Listed so you can see why a STRICT pin to it answers 422.
    MAINTENANCE = 'MAINTENANCE'
    INACTIVE = 'INACTIVE'
    # Only in the event: the connection was deleted. A deleted connection is not listed.
    DELETED = 'DELETED'

    ALL = [ACTIVE, MAINTENANCE, INACTIVE, DELETED].freeze
  end

  # environment of a connection.
  module PaymentConnectionEnvironment
    LIVE = 'LIVE'
    TEST = 'TEST'

    ALL = [LIVE, TEST].freeze
  end

  # Fields of one row of GET /payments/connections. Secrets and provider-side account numbers are
  # never returned.
  PAYMENT_CONNECTION_FIELDS = %w[credentialId providerCode providerName displayName paymentMethods environment status
                                 supports2D supports3DS installment currencies].freeze

  # Options of payments.connections.list.
  LIST_PAYMENT_CONNECTIONS_OPTIONS = %w[paymentMethod].freeze

  # Webhook event of a connection (one of the payment.* events): the status of a connection changed
  # (put into or taken out of maintenance, deactivated, reactivated or deleted), so a STRICT
  # integration learns about it before a payment is refused.
  module PaymentConnectionEvents
    STATUS_CHANGED = 'payment.connection.status_changed'

    ALL = [STATUS_CHANGED].freeze
  end

  # Fields of the payment.connection.status_changed event data.
  PAYMENT_CONNECTION_STATUS_CHANGED_FIELDS = %w[credentialId merchantId providerCode displayName environment status
                                                previousStatus].freeze

  # Checks of the routing pin, applied before any request is sent.
  module RoutingPin
    CREDENTIAL_ID_PATTERN = /\A[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\z/

    module_function

    # A routing Hash ({ providerCode:, credentialId:, mode: }, string or symbol keys) as a string-keyed
    # copy with the given fields only. At least one of providerCode and credentialId is required;
    # credentialId is a connection id (uuid) from payments.connections.list or the panel; mode is one of
    # RoutingPinMode::ALL (left out = PREFER on the gateway). Whether the connection is yours and belongs
    # to the provider is checked by the gateway.
    def pin!(value, path = 'routing')
      raise ConfigurationError, "#{path} must be a Hash such as { credentialId:, mode: 'STRICT' }" unless value.is_a?(Hash)

      data = value.transform_keys(&:to_s)
      unknown = data.keys - ROUTING_PIN_FIELDS
      raise ConfigurationError, "Unknown #{path} field(s): #{unknown.join(', ')}; #{path} takes #{ROUTING_PIN_FIELDS.join(', ')}" unless unknown.empty?

      pin = {}
      pin['providerCode'] = MethodFields.provider_code!(data['providerCode']) unless data['providerCode'].nil?
      unless data['credentialId'].nil?
        credential = data['credentialId']
        unless credential.is_a?(String) && credential.match?(CREDENTIAL_ID_PATTERN)
          raise ConfigurationError, "#{path}.credentialId must be a connection id (uuid) from payments.connections.list"
        end

        pin['credentialId'] = credential
      end
      raise ConfigurationError, "#{path} needs providerCode, credentialId or both" if pin.empty?

      unless data['mode'].nil?
        raise ConfigurationError, "#{path}.mode must be PREFER or STRICT" unless RoutingPinMode::ALL.include?(data['mode'])

        pin['mode'] = data['mode']
      end
      pin
    end

    # Checks body['routing'] of a string-keyed body when present and returns the body with the checked
    # copy. With a method block that names a providerCode both codes must be equal; BANK_TRANSFER takes
    # no routing.
    def field!(body, path = 'routing', payment_method: nil, block_provider_code: nil)
      return body unless body.is_a?(Hash) && body.key?('routing')
      raise ConfigurationError, "#{path} must be a Hash; leave it out for no pin" if body['routing'].nil?

      pin = pin!(body['routing'], path)
      method = payment_method.nil? || payment_method == '' ? nil : MethodFields.normalize_payment_method(payment_method)
      raise ConfigurationError, "paymentMethod BANK_TRANSFER takes no #{path}: the platform picks its single provider" if method == PaymentMethod::BANK_TRANSFER

      if !block_provider_code.nil? && pin.key?('providerCode') && pin['providerCode'] != block_provider_code
        raise ConfigurationError, "#{path}.providerCode (#{pin['providerCode']}) must equal the method block's providerCode (#{block_provider_code})"
      end

      body['routing'] = pin
      body
    end

    # The routing result of a payment response, detail or installment quote ({ 'requested', 'outcome',
    # 'reason' }), or nil when the request carried no pin. An unknown reason is passed through as it is.
    def result(response)
      data = response.is_a?(Hash) && response.key?('data') ? response['data'] : response
      routing = data.is_a?(Hash) ? data['routing'] : nil
      routing.is_a?(Hash) ? routing : nil
    end
  end

  # Your payment provider connections (payments.connections): the accounts a payment can be pinned to
  # with routing.credentialId. Call it when you set up your integration, not before each payment: a
  # connection's credentialId does not change for its lifetime, so keep it in your configuration. A pin
  # with providerCode only needs no listing.
  class PaymentConnections
    PATH = '/api/v1/payments/connections'

    def initialize(client)
      @client = client
    end

    # GET /payments/connections (signed, server only). data.connections[]: PAYMENT_CONNECTION_FIELDS,
    # ordered by providerCode, then displayName; connections in maintenance and inactive ones are
    # listed too, deleted ones are not. payment_method lists the connections of that method only (QR is
    # sent as QR_CODE); an unknown code is a 400 payment.method.unknown.
    def list(payment_method: nil)
      query = payment_method.nil? ? {} : { paymentMethod: MethodFields.normalize_payment_method(payment_method) }
      @client.request('GET', PATH, query: query)
    end
  end

  # The connection of a verified payment.connection.status_changed webhook
  # (PAYMENT_CONNECTION_STATUS_CHANGED_FIELDS); raw keeps the whole data. status is the new
  # PaymentConnectionStatus (DELETED when the connection was deleted), previous_status the one before.
  class PaymentConnectionStatusChanged
    attr_reader :credential_id, :merchant_id, :provider_code, :display_name, :environment, :status,
                :previous_status, :raw

    # event_type and data of the verified event; another type raises ConfigurationError.
    def self.from_event(event_type, data)
      unless event_type == PaymentConnectionEvents::STATUS_CHANGED
        raise ConfigurationError, "Expected a '#{PaymentConnectionEvents::STATUS_CHANGED}' event, got '#{event_type}'"
      end

      new(data.is_a?(Hash) ? data.transform_keys(&:to_s) : {})
    end

    def initialize(data)
      @raw = data.freeze
      @credential_id = data['credentialId'].to_s
      @merchant_id = data['merchantId'].to_s
      @provider_code = data['providerCode'].to_s
      @display_name = data['displayName'].to_s
      @environment = data['environment'].to_s
      @status = data['status'].to_s
      @previous_status = data['previousStatus'].to_s
    end

    def deleted?
      status == PaymentConnectionStatus::DELETED
    end
  end
end
