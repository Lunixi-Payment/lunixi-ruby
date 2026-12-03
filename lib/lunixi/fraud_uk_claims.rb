# frozen_string_literal: true

require 'json'
require 'time'

module Lunixi
  # UK APP reimbursement claims (POST /api/v1/fraud/uk-claims). Opening a claim is the only claim action
  # available with an API key; the assessment, approval, milestones and clock stops are done in the panel.
  class FraudUkClaims
    PATH = '/api/v1/fraud/uk-claims'
    # X-Actor-Id: the analyst recording the claim.
    ACTOR_ID = /\A[A-Za-z0-9._@+-]{1,64}\z/
    POSITIVE_MINOR = /\A[1-9][0-9]*\z/
    NONNEGATIVE_MINOR = /\A(0|[1-9][0-9]*)\z/
    PAYMENTS_LIMIT = 200
    LINKED_CLAIMS_LIMIT = 20

    def initialize(client)
      @client = client
    end

    # Records a UK APP reimbursement claim and returns the claim view (id, caseId, regime, claimState,
    # amounts, deadlines, deadlineAlerts, channel: "api"). Keys are the wire names (UK_CLAIM_FIELDS,
    # UK_CLAIM_PAYMENT_FIELDS); amounts are minor-unit strings and the currency is GBP only.
    #
    # actor_id is sent as X-Actor-Id: the analyst recording the claim. It is required with an API key and
    # is stored as your declaration. Sending the same externalClaimRef again returns the existing claim.
    def open(claim, actor_id:)
      actor = actor!(actor_id)
      body = claim!(claim)
      RouteResponse.unwrap(@client.request('POST', PATH, body: body, signed: false, actor_id: actor))
    end

    private

    def actor!(actor_id)
      actor = actor_id.is_a?(String) ? actor_id.strip : ''
      return actor if actor.match?(ACTOR_ID)

      raise ConfigurationError, 'actor_id (X-Actor-Id) is required: the analyst recording the claim, 1-64 characters of ' \
                                'letters, digits and . _ @ + -'
    end

    def claim!(claim)
      raise ConfigurationError, 'UK claim must be an object' unless claim.is_a?(Hash)

      data = JSON.parse(JsonBody.dump(claim))
      unknown!(data, UK_CLAIM_FIELDS, 'UK claim')
      raise ConfigurationError, 'role is required (sending | receiving).' if data['role'].nil?

      one_of!(data, 'role', UK_CLAIM_ROLES)
      iso!(data['reportedAt'], 'reportedAt')
      one_of!(data, 'payerType', UK_CLAIM_PAYER_TYPES)
      one_of!(data, 'reportedBy', UK_CLAIM_REPORTED_BY)
      one_of!(data, 'scamType', UK_CLAIM_SCAM_TYPES)
      raise ConfigurationError, 'UK reimbursement claims are GBP only.' if data.key?('currency') && data['currency'] != 'GBP'

      payer!(data)
      payments!(data['payments'])
      data
    end

    def payer!(data)
      staff = data['payerStaffCount']
      raise ConfigurationError, 'payerStaffCount must be a non-negative integer.' if data.key?('payerStaffCount') && !(staff.is_a?(Integer) && staff >= 0)

      %w[payerTurnoverOrBalanceEurMinor payerAnnualIncomeGbpMinor].each do |field|
        minor!(data[field], NONNEGATIVE_MINOR, field) if data.key?(field)
      end
      linked = data['linkedClaimIds']
      return unless data.key?('linkedClaimIds') && !(linked.is_a?(Array) && linked.size <= LINKED_CLAIMS_LIMIT)

      raise ConfigurationError, "linkedClaimIds must be an array of at most #{LINKED_CLAIMS_LIMIT} ids."
    end

    def payments!(payments)
      unless payments.is_a?(Array) && payments.size.between?(1, PAYMENTS_LIMIT)
        raise ConfigurationError, "payments must be an array of 1 to #{PAYMENTS_LIMIT} payments."
      end

      payments.each_with_index do |payment, index|
        where = "payments[#{index}]"
        raise ConfigurationError, "#{where} must be an object." unless payment.is_a?(Hash)

        unknown!(payment, UK_CLAIM_PAYMENT_FIELDS, where)
        iso!(payment['executedAt'], "#{where}.executedAt")
        raise ConfigurationError, "#{where}.amountMinor is required." unless payment.key?('amountMinor')

        minor!(payment['amountMinor'], POSITIVE_MINOR, "#{where}.amountMinor")
        one_of!(payment, 'scheme', UK_CLAIM_SCHEMES, where)
      end
    end

    def unknown!(object, allowed, where)
      key = object.keys.find { |name| !allowed.include?(name) }
      raise ConfigurationError, "Unknown #{where} field \"#{key}\"; the gateway rejects it with 400." if key
    end

    def one_of!(object, field, values, where = nil)
      return unless object.key?(field) && !values.include?(object[field])

      raise ConfigurationError, "#{[where, field].compact.join('.')} must be one of: #{values.join(', ')}."
    end

    def iso!(value, field)
      raise ConfigurationError, "#{field} must be an ISO 8601 date-time string." unless value.is_a?(String) && iso?(value.strip)
    end

    def iso?(value)
      Time.iso8601(value)
      true
    rescue ArgumentError
      begin
        Date.iso8601(value)
        true
      rescue ArgumentError
        false
      end
    end

    def minor!(value, pattern, field)
      return if value.is_a?(String) && value.match?(pattern)

      raise ConfigurationError, "#{field} must be a minor-unit integer string (e.g. \"250000\"), not a number."
    end
  end
end
