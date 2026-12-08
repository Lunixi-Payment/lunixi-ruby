# frozen_string_literal: true

require 'time'

module Lunixi
  # Request checks of the agent routes (agents.verify, agent_mandates.*). The rules mirror the gateway
  # and identity validation of POST /api/v1/identity/agents/verify and /api/v1/identity/agent-mandates so
  # that a request the gateway would refuse fails before it leaves the process. Errors name the field,
  # never its value: signature headers, customer and recipient references stay out of messages.
  #
  # Amounts are canonical minor-unit strings ("12500"); they are never turned into numbers. Keys may be
  # Strings or Symbols, the wire name (idempotencyKey) or its snake_case form (idempotency_key). Same rules
  # as the Node SDK identity/agent-request.js. Not a public API.
  module IdentityAgentRequest # rubocop:disable Metrics/ModuleLength -- one check per wire field of the agent routes
    IDEMPOTENCY_KEY = /\A[A-Za-z0-9._:-]{8,128}\z/
    TOOL_NAME = %r{\A[A-Za-z0-9._:/-]{1,128}\z}
    AGENT_ID = %r{\A[A-Za-z0-9._:/@-]{1,128}\z}
    METHOD = /\A[A-Za-z]{1,16}\z/
    CURRENCY = /\A[A-Z]{3}\z/
    # No leading or trailing whitespace, 1-256 characters (identity REF pattern).
    REFERENCE = /\A[^[:space:]](?:[^\n\r  ]{0,254}[^[:space:]])?\z/
    UUID = /\A[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/i
    MAX_SIGNATURE_HEADER = 8192
    MAX_AUTHORITY = 255
    MAX_PATH = 2048
    MAX_CURSOR = 512
    MAX_REASON = 256
    MAX_REFERENCE = 256
    MAX_RECIPIENTS = 50
    MAX_COUNT = 1_000_000
    MAX_PAGE = 100
    SIGNATURE_FIELDS = %w[signature signatureInput signatureAgent method authority path query].freeze
    CONTEXT_FIELDS = %w[toolName productContext recipientRef].freeze

    module_function

    # Body of POST /api/v1/identity/agents/verify. surface and idempotencyKey (8-128 of A-Z a-z 0-9 . _ : -)
    # are required. mandateId needs amount; amount and currency go together.
    def verify_body(request)
      body = closed!(request, 'agents.verify request', IDENTITY_AGENT_VERIFY_FIELDS)
      out = {
        'agentProof' => agent_proof(body['agentProof']),
        'surface' => one_of!(body['surface'], 'surface', IDENTITY_AGENT_SURFACES),
        'idempotencyKey' => text!(body['idempotencyKey'], 'idempotencyKey', pattern: IDEMPOTENCY_KEY, required: true)
      }
      out['mandateId'] = mandate_id!(body['mandateId']) if given?(body['mandateId'])
      amount = given?(body['amount'])
      raise ConfigurationError, 'amount is required with mandateId.' if out.key?('mandateId') && !amount
      raise ConfigurationError, 'amount and currency go together.' unless amount == given?(body['currency'])

      if amount
        out['amount'] = minor!(body['amount'], 'amount')
        out['currency'] = currency!(body['currency'], 'currency')
      end
      subject_ref = reference!(body['subjectRef'], 'subjectRef')
      out['subjectRef'] = subject_ref unless subject_ref.nil?
      context = verify_context(body['context'])
      out['context'] = context unless context.nil?
      if body.key?('consume')
        raise ConfigurationError, 'consume must be a boolean.' unless [true, false].include?(body['consume'])

        out['consume'] = body['consume']
      end
      out
    end

    # Body of POST /api/v1/identity/agent-mandates: { subject: { type: 'account', id }, agent: { issuerId,
    # actorId? }, limits: { perTransactionMax, totalMax, currency, maxCount? }, scope?: { productContexts?,
    # recipientRefs? }, validFrom?, validUntil }. perTransactionMax cannot exceed totalMax (compared exactly).
    def create_mandate_body(request)
      body = closed!(request, 'agentMandates.create request', IDENTITY_AGENT_MANDATE_CREATE_FIELDS)

      subject = closed!(body['subject'], 'subject', %w[type id])
      raise ConfigurationError, 'subject.type must be account.' unless subject['type'] == 'account'

      out = {
        'subject' => { 'type' => 'account', 'id' => reference!(subject['id'], 'subject.id', required: true) },
        'agent' => mandate_agent(body['agent']),
        'limits' => mandate_limits(body['limits'])
      }
      out['scope'] = mandate_scope(body['scope']) if body.key?('scope')
      valid_from = instant!(body['validFrom'], 'validFrom', required: false)
      out['validFrom'] = valid_from unless valid_from.nil?
      out['validUntil'] = instant!(body['validUntil'], 'validUntil', required: true)
      out
    end

    # Filters of agent_mandates.list: limit (1-100), cursor, status.
    def mandate_list_query(filters)
      query = closed!(filters || {}, 'agentMandates.list filters', %w[limit cursor status])
      out = {}
      if query.key?('limit')
        limit = query['limit']
        raise ConfigurationError, "limit must be an integer from 1 to #{MAX_PAGE}." unless limit.is_a?(Integer) && limit.between?(1, MAX_PAGE)

        out['limit'] = limit
      end
      cursor = text!(query['cursor'], 'cursor', max: MAX_CURSOR)
      out['cursor'] = cursor unless cursor.nil?
      out['status'] = one_of!(query['status'], 'status', IDENTITY_AGENT_MANDATE_STATUSES) if given?(query['status'])
      out
    end

    # Body of agent_mandates.revoke: { reason? } (at most 256 characters).
    def revoke_body(reason)
      value = text!(reason, 'reason', max: MAX_REASON)
      value.nil? ? {} : { 'reason' => value }
    end

    # A mandate id: the UUID the create call returned.
    def mandate_id!(value)
      raise ConfigurationError, 'mandateId must be a UUID.' unless value.is_a?(String) && value.strip.match?(UUID)

      value.strip
    end

    # agentProof: only an HTTP message signature forwarded exactly as it reached your server. None (or an
    # empty Hash) means "no proof" and is sent as {}: the answer then carries classification none.
    def agent_proof(value)
      return {} if value.nil?
      raise ConfigurationError, 'agentProof must be an object.' unless value.is_a?(Hash)

      bot_trust = value.find { |key, _| %w[botTrust bot_trust].include?(key.to_s) }
      unless bot_trust.nil? || bot_trust[1].nil?
        raise ConfigurationError, 'agentProof.botTrust is not accepted by agents.verify: only an HTTP message signature ' \
                                  '(agentProof.httpSignature) is (the gateway answers 400 identity.agent_verify.proof_type_unsupported).'
      end
      proof = closed!(value, 'agentProof', %w[httpSignature botTrust])
      proof.key?('httpSignature') ? { 'httpSignature' => http_signature(proof['httpSignature']) } : {}
    end

    def http_signature(value)
      proof = closed!(value, 'agentProof.httpSignature', SIGNATURE_FIELDS)
      out = {}
      %w[signature signatureInput signatureAgent].each do |header|
        entry = text!(proof[header], "agentProof.httpSignature.#{header}", max: MAX_SIGNATURE_HEADER)
        out[header] = entry unless entry.nil?
      end
      out['method'] = text!(proof['method'], 'agentProof.httpSignature.method', pattern: METHOD, required: true).upcase
      out['authority'] = text!(proof['authority'], 'agentProof.httpSignature.authority', max: MAX_AUTHORITY, required: true)
      path = text!(proof['path'], 'agentProof.httpSignature.path', max: MAX_PATH, required: true)
      raise ConfigurationError, 'agentProof.httpSignature.path must start with "/".' unless path.start_with?('/')

      out['path'] = path
      query = text!(proof['query'], 'agentProof.httpSignature.query', max: MAX_PATH)
      out['query'] = query.start_with?('?') ? query[1..] : query unless query.nil?
      out
    end

    def verify_context(value)
      return nil if value.nil?

      context = closed!(value, 'context', CONTEXT_FIELDS)
      out = {}
      tool_name = text!(context['toolName'], 'context.toolName', pattern: TOOL_NAME)
      out['toolName'] = tool_name unless tool_name.nil?
      if given?(context['productContext'])
        out['productContext'] = one_of!(context['productContext'], 'context.productContext', IDENTITY_AGENT_PRODUCT_CONTEXTS)
      end
      recipient_ref = reference!(context['recipientRef'], 'context.recipientRef')
      out['recipientRef'] = recipient_ref unless recipient_ref.nil?
      out.empty? ? nil : out
    end

    def mandate_agent(value)
      agent = closed!(value, 'agent', %w[issuerId actorId])
      out = { 'issuerId' => text!(agent['issuerId'], 'agent.issuerId', pattern: AGENT_ID, required: true) }
      actor_id = text!(agent['actorId'], 'agent.actorId', pattern: AGENT_ID)
      out['actorId'] = actor_id unless actor_id.nil?
      out
    end

    def mandate_limits(value)
      limits = closed!(value, 'limits', %w[perTransactionMax totalMax currency maxCount])
      per_transaction_max = minor!(limits['perTransactionMax'], 'limits.perTransactionMax')
      total_max = minor!(limits['totalMax'], 'limits.totalMax')
      raise ConfigurationError, 'limits.perTransactionMax cannot exceed limits.totalMax.' if Integer(per_transaction_max, 10) > Integer(total_max, 10)

      out = { 'perTransactionMax' => per_transaction_max, 'totalMax' => total_max, 'currency' => currency!(limits['currency'], 'limits.currency') }
      if limits.key?('maxCount')
        count = limits['maxCount']
        raise ConfigurationError, "limits.maxCount must be an integer from 1 to #{MAX_COUNT}." unless count.is_a?(Integer) && count.between?(1, MAX_COUNT)

        out['maxCount'] = count
      end
      out
    end

    def mandate_scope(value)
      scope = closed!(value, 'scope', %w[productContexts recipientRefs])
      out = {}
      contexts = list!(scope['productContexts'], 'scope.productContexts', IDENTITY_AGENT_PRODUCT_CONTEXTS.length) do |entry, field|
        one_of!(entry, field, IDENTITY_AGENT_PRODUCT_CONTEXTS)
      end
      out['productContexts'] = contexts unless contexts.nil?
      recipients = list!(scope['recipientRefs'], 'scope.recipientRefs', MAX_RECIPIENTS) do |entry, field|
        reference!(entry, field, required: true)
      end
      out['recipientRefs'] = recipients unless recipients.nil?
      out
    end

    # An ISO 8601 timestamp: a Time / DateTime (sent in UTC with milliseconds) or a String as given.
    def instant!(value, field, required:)
      value = value.to_time if value.is_a?(DateTime)
      return value.getutc.iso8601(3) if value.is_a?(Time)

      instant = text!(value, field, max: 40, required: required)
      return nil if instant.nil?

      begin
        Time.iso8601(instant)
      rescue ArgumentError
        begin
          Time.parse(instant)
        rescue ArgumentError
          raise ConfigurationError, "#{field} must be an ISO 8601 timestamp."
        end
      end
      instant
    end

    def list!(value, field, max)
      return nil if value.nil?
      raise ConfigurationError, "#{field} must be a list of at most #{max} entries." unless value.is_a?(Array) && value.length <= max

      value.each_with_index.map { |entry, index| yield(entry, "#{field}[#{index}]") }
    end

    # A Hash with only the listed keys (wire names; a snake_case key is read camelCase); nil members are
    # dropped.
    def closed!(value, field, allowed)
      raise ConfigurationError, "#{field} must be an object." unless value.is_a?(Hash)

      value.each_with_object({}) do |(key, entry), out|
        raise ConfigurationError, "#{field} keys must be strings or symbols." unless key.is_a?(String) || key.is_a?(Symbol)

        wire = RouteRequest.camel(key.to_s)
        raise ConfigurationError, "#{field} does not accept #{wire}." unless allowed.include?(wire)
        raise ConfigurationError, "#{field} field #{wire} is given twice." if out.key?(wire)

        out[wire] = entry unless entry.nil?
      end
    end

    def text!(value, field, pattern: nil, max: nil, required: false)
      unless given?(value)
        raise ConfigurationError, "#{field} is required." if required

        return nil
      end
      raise ConfigurationError, "#{field} must be a string." unless value.is_a?(String)
      raise ConfigurationError, "#{field} is longer than #{max} characters." if !max.nil? && value.length > max
      raise ConfigurationError, "#{field} has an invalid format." if !pattern.nil? && !matches?(value, pattern)

      value
    end

    def matches?(value, pattern)
      value.match?(pattern)
    rescue ArgumentError, Encoding::CompatibilityError
      false
    end

    def reference!(value, field, required: false)
      text!(value, field, pattern: REFERENCE, max: MAX_REFERENCE, required: required)
    end

    def currency!(value, field)
      text!(value, field, pattern: CURRENCY, required: true)
    end

    def one_of!(value, field, allowed)
      raise ConfigurationError, "#{field} must be one of #{allowed.join(', ')}." unless value.is_a?(String) && allowed.include?(value)

      value
    end

    # A positive canonical minor-unit string; numbers are refused.
    def minor!(value, field)
      Money.minor(value, positive: true)
    rescue ConfigurationError
      raise ConfigurationError, "#{field} must be a canonical string in minor units."
    end

    def given?(value)
      !(value.nil? || value == '')
    end
  end
end
