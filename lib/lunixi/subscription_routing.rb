# frozen_string_literal: true

module Lunixi
  # routing of a subscription with a pin (SUBSCRIPTION_ROUTING_FIELDS): the pin of its charges
  # (requested, given fields only) and, while the charges are stopped by the pin, the block (block_code
  # payment.routing.*, block_reason a RoutingPinReason value or nil, blocked_at ISO 8601).
  class SubscriptionRouting
    attr_reader :requested, :block_code, :block_reason, :blocked_at, :raw

    # routing of a subscription (or of a response's data), or nil without a pin.
    def self.from_subscription(subscription)
      data = subscription.is_a?(Hash) && subscription.key?('data') ? subscription['data'] : subscription
      routing = data.is_a?(Hash) ? data['routing'] : nil
      routing.is_a?(Hash) ? new(routing.transform_keys(&:to_s)) : nil
    end

    # The given fields of a pin Hash (providerCode, credentialId, mode).
    def self.pin_of(value)
      return {} unless value.is_a?(Hash)

      value.transform_keys(&:to_s).slice(*ROUTING_PIN_FIELDS).select { |_, entry| entry.is_a?(String) && !entry.empty? }
    end

    def initialize(data)
      @raw = data.freeze
      @requested = self.class.pin_of(data['requested']).freeze
      block = data['blocked'].is_a?(Hash) ? data['blocked'].transform_keys(&:to_s) : nil
      @blocked = !block.nil?
      @block_code = block && text(block['code'])
      @block_reason = block && text(block['reason'])
      @blocked_at = block && text(block['at'])
    end

    # True while the charges are stopped by the pin.
    def blocked?
      @blocked
    end

    private

    def text(value)
      value.is_a?(String) && !value.empty? ? value : nil
    end
  end

  # The data of a verified subscription.routing_pin_blocked webhook (SUBSCRIPTION_ROUTING_PIN_BLOCKED_FIELDS);
  # raw keeps the whole data.
  class SubscriptionRoutingPinBlocked
    attr_reader :subscription_id, :invoice_id, :routing, :code, :reason, :blocked_at, :raw

    # event_type and data of the verified event; another type raises ConfigurationError.
    def self.from_event(event_type, data)
      unless event_type == SubscriptionEvents::ROUTING_PIN_BLOCKED
        raise ConfigurationError, "Expected a '#{SubscriptionEvents::ROUTING_PIN_BLOCKED}' event, got '#{event_type}'"
      end

      new(data.is_a?(Hash) ? data.transform_keys(&:to_s) : {})
    end

    def initialize(data)
      @raw = data.freeze
      @subscription_id = data['subscriptionId'].to_s
      @invoice_id = data['invoiceId'].to_s
      @routing = SubscriptionRouting.pin_of(data['routing']).freeze
      @code = data['code'].to_s
      @reason = data['reason'].is_a?(String) && !data['reason'].empty? ? data['reason'] : nil
      @blocked_at = data['blockedAt'].is_a?(String) && !data['blockedAt'].empty? ? data['blockedAt'] : nil
    end
  end
end
