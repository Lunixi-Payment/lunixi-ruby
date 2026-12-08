# frozen_string_literal: true

require 'ipaddr'
require 'time'

module Lunixi
  # Request checks of the agent routes (agents.* including the agent sessions, agent_mandates.*,
  # agent_confirmation_keys.*). The rules mirror
  # the gateway and identity validation of /api/v1/identity/agents, /api/v1/identity/agent-mandates and
  # /api/v1/identity/agent-confirmation-keys so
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
    MAX_LOOKBACK_DAYS = 3660
    MAX_ACTIONS = 50
    MAX_TOOLS = 50
    MAX_LIST_REFS = 50
    MAX_VELOCITY_RULES = 5
    MAX_AUDIENCE = 260
    RESERVE_TTL = (10..900)
    VELOCITY_WINDOW = (60..2_678_400)
    # An action code: <family>.<type> or custom:<name>.
    ACTION_CODE = /\A(?:[a-z][a-z0-9_]{0,31}\.[a-z][a-z0-9_]{0,63}|custom:[a-z0-9][a-z0-9._-]{0,63})\z/
    ARGUMENTS_DIGEST = /\Asha256:[0-9a-f]{64}\z/
    # One Content-Digest member you computed over the body you received (sha-256 or sha-512).
    BODY_DIGEST = %r{\A(?:sha-256|sha-512)=:[A-Za-z0-9+/]+={0,2}:\z}
    MAX_BODY_DIGEST = 160
    BASE64URL = /\A[A-Za-z0-9_-]+\z/
    VERIFICATION_ID = /\Aagv_[0-9a-f]{32}\z/
    # The signing key id (keyid) of an agent call: 1-128 visible ASCII characters.
    AGENT_KEY_ID = /\A[\x21-\x7e]{1,128}\z/
    # Characters a masked recipient display cannot hold (C0 / C1 controls, line and paragraph separators).
    DISPLAY_CONTROL = /[\u0000-\u001f\u007f-\u009f\u2028\u2029]/
    # The characters JavaScript's String.prototype.trim removes (the server trims with it).
    TRIM_CHARS = '[\t\n\v\f\r \u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff]'
    DISPLAY_TRIM = /\A#{TRIM_CHARS}+|#{TRIM_CHARS}+\z/
    # An agent session token: ags_ + base64url of 32 bytes. A secret: never echoed in an error.
    SESSION_TOKEN = /\Aags_[A-Za-z0-9_-]{43}\z/
    SESSION_TTL = (60..86_400)
    SESSION_IDLE = (60..3600)
    # The passkey assertion (confirmation of agent_mandates.create and agents.commit_reservation): field and
    # the most base64url characters it may have.
    CONFIRMATION_LIMITS = { 'credentialId' => 1364, 'clientDataJSON' => 4096, 'authenticatorData' => 2048, 'signature' => 1024 }.freeze
    # The public JWK of agent_confirmation_keys.register: a private member (d, p, q ...) is refused.
    JWK_KEY_TYPES = %w[EC RSA OKP].freeze
    JWK_CURVES = %w[P-256 Ed25519].freeze
    MAX_JWK_MEMBER = 700
    MAX_CREDENTIAL_ID = 1364
    MAX_RP_ID = 253
    RESERVATION_LIST_STATUSES = %w[reserved committed released expired].freeze
    CONTEXT_REFERENCES = %w[recipientRef accountRef instrumentRef institutionRef].freeze
    # A publisher directory entry id (lower case, digits, . _ -; at most 64).
    DIRECTORY_ID = /\A[a-z0-9][a-z0-9._-]{0,63}\z/
    # One label of an agent endpoint domain (the server's rule).
    DOMAIN_LABEL = /\A[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\z/
    MAX_DOMAIN_INPUT = 260
    MAX_DOMAIN_HOST = 253
    NO_MONEY_LIMITS = 'limits.perTransactionMax, limits.totalMax and limits.currency are required unless actions lists only ' \
                      'catalog actions that carry no amount (a no-money mandate).'

    module_function

    # Body of POST /api/v1/identity/agents/verify. surface and idempotencyKey (8-128 of A-Z a-z 0-9 . _ : -)
    # are required. mandateId needs amount unless action is given; amount and currency go together; reserve
    # and consume cannot both be true; reserveTtlSeconds (10-900) only with reserve.
    def verify_body(request) # rubocop:disable Metrics/AbcSize -- one closed check per documented verify field
      body = closed!(request, 'agents.verify request', IDENTITY_AGENT_VERIFY_FIELDS)
      out = {
        'agentProof' => agent_proof(body['agentProof']),
        'surface' => one_of!(body['surface'], 'surface', IDENTITY_AGENT_SURFACES),
        'idempotencyKey' => text!(body['idempotencyKey'], 'idempotencyKey', pattern: IDEMPOTENCY_KEY, required: true)
      }
      out['mandateId'] = mandate_id!(body['mandateId']) if given?(body['mandateId'])
      action = text!(body['action'], 'action', pattern: ACTION_CODE)
      amount = given?(body['amount'])
      raise ConfigurationError, 'amount is required with mandateId unless action is given.' if out.key?('mandateId') && !amount && action.nil?
      raise ConfigurationError, 'amount and currency go together.' unless amount == given?(body['currency'])

      if amount
        out['amount'] = minor!(body['amount'], 'amount')
        out['currency'] = currency!(body['currency'], 'currency')
      end
      subject_ref = reference!(body['subjectRef'], 'subjectRef')
      out['subjectRef'] = subject_ref unless subject_ref.nil?
      context = verify_context(body['context'])
      out['context'] = context unless context.nil?
      out['consume'] = boolean!(body['consume'], 'consume') if body.key?('consume')
      reserve_fields(body, out)
      out['action'] = action unless action.nil?
      digest = text!(body['argumentsDigest'], 'argumentsDigest', pattern: ARGUMENTS_DIGEST)
      out['argumentsDigest'] = digest unless digest.nil?
      out['sessionToken'] = session_token!(body['sessionToken']) if given?(body['sessionToken'])
      include = verify_include(body['include'])
      out['include'] = include unless include.nil?
      out
    end

    # include of agents.verify: a list of distinct trust / agentHistory. An empty list is not sent.
    def verify_include(value)
      seen = []
      listed = list!(value, 'include', IDENTITY_AGENT_VERIFY_INCLUDE_VALUES.length) do |entry, field|
        include = one_of!(entry, field, IDENTITY_AGENT_VERIFY_INCLUDE_VALUES)
        raise ConfigurationError, "#{field} is listed twice." if seen.include?(include)

        seen << include
        include
      end
      listed.nil? || listed.empty? ? nil : listed
    end

    # An agent session token (ags_ + 43 base64url characters), as the agent presented it. The error names the
    # field only: the token is a secret.
    def session_token!(value, field = 'sessionToken')
      raise ConfigurationError, "#{field} has an invalid format." unless value.is_a?(String) && matches?(value, SESSION_TOKEN)

      value
    end

    # An agent session id: session.id of an agents.open_session answer.
    def session_id!(value)
      uuid!(value, 'sessionId')
    end

    # Body of POST /api/v1/identity/agents/sessions: { agentProof, surface, mandateId, subjectRef, idempotencyKey,
    # ttlSeconds? (60-86400, server default 900), idleTimeoutSeconds? (60-3600), context?: { toolName? } }.
    def open_session_body(request)
      body = closed!(request, 'agents.openSession request', IDENTITY_AGENT_SESSION_OPEN_FIELDS)
      raise ConfigurationError, 'agentProof is required.' unless body.key?('agentProof')

      out = {
        'agentProof' => agent_proof(body['agentProof']),
        'surface' => one_of!(body['surface'], 'surface', IDENTITY_AGENT_SURFACES),
        'mandateId' => mandate_id!(body['mandateId']),
        'subjectRef' => reference!(body['subjectRef'], 'subjectRef', required: true),
        'idempotencyKey' => text!(body['idempotencyKey'], 'idempotencyKey', pattern: IDEMPOTENCY_KEY, required: true)
      }
      out['ttlSeconds'] = integer!(body['ttlSeconds'], 'ttlSeconds', SESSION_TTL) if body.key?('ttlSeconds')
      out['idleTimeoutSeconds'] = integer!(body['idleTimeoutSeconds'], 'idleTimeoutSeconds', SESSION_IDLE) if body.key?('idleTimeoutSeconds')
      if body.key?('context')
        context = closed!(body['context'], 'context', IDENTITY_AGENT_SESSION_OPEN_CONTEXT_FIELDS)
        tool_name = text!(context['toolName'], 'context.toolName', pattern: TOOL_NAME)
        out['context'] = { 'toolName' => tool_name } unless tool_name.nil?
      end
      out
    end

    # Body of POST /api/v1/identity/agents/sessions/introspect: { sessionToken, agentProof? }.
    def introspect_session_body(request)
      body = closed!(request, 'agents.introspectSession request', IDENTITY_AGENT_SESSION_INTROSPECT_FIELDS)
      raise ConfigurationError, 'sessionToken is required.' unless given?(body['sessionToken'])

      out = { 'sessionToken' => session_token!(body['sessionToken']) }
      out['agentProof'] = agent_proof(body['agentProof']) if body.key?('agentProof')
      out
    end

    # Body of POST /api/v1/identity/agents/sessions/:sessionId/refresh: { idempotencyKey, ttlSeconds? } (60-86400).
    def refresh_session_body(request)
      body = closed!(request, 'agents.refreshSession request', IDENTITY_AGENT_SESSION_REFRESH_FIELDS)
      out = { 'idempotencyKey' => text!(body['idempotencyKey'], 'idempotencyKey', pattern: IDEMPOTENCY_KEY, required: true) }
      out['ttlSeconds'] = integer!(body['ttlSeconds'], 'ttlSeconds', SESSION_TTL) if body.key?('ttlSeconds')
      out
    end

    # Body of POST /api/v1/identity/agents/sessions/:sessionId/end: { endReason? } (logout by default, or
    # ended_by_merchant).
    def end_session_body(end_reason)
      return {} unless given?(end_reason)

      { 'endReason' => one_of!(end_reason, 'endReason', IDENTITY_AGENT_SESSION_REQUESTED_END_REASONS) }
    end

    # Filters of agent_mandates.list_sessions: limit (1-100), cursor, status (active, ended, expired).
    def session_list_query(filters)
      query = closed!(filters || {}, 'agentMandates.listSessions filters', %w[limit cursor status])
      out = page_query(query)
      out['status'] = one_of!(query['status'], 'status', IDENTITY_AGENT_SESSION_STATUSES) if given?(query['status'])
      out
    end

    # Body of POST /api/v1/identity/agents/reservations/:reservationId/commit: { amount?, argumentsDigest?,
    # idempotencyKey, confirmation?, currency?, action?, recipientRef?, agentKeyId? }. amount and argumentsDigest
    # must equal those of the reservation; currency, action, recipientRef (hashed by the server, not stored) and
    # agentKeyId are checked only when sent: each must match the hold.
    def commit_body(request)
      body = closed!(request, 'agents.commit_reservation request', IDENTITY_AGENT_RESERVATION_COMMIT_FIELDS)
      out = {}
      out['amount'] = minor!(body['amount'], 'amount') if given?(body['amount'])
      digest = text!(body['argumentsDigest'], 'argumentsDigest', pattern: ARGUMENTS_DIGEST)
      out['argumentsDigest'] = digest unless digest.nil?
      out['idempotencyKey'] = text!(body['idempotencyKey'], 'idempotencyKey', pattern: IDEMPOTENCY_KEY, required: true)
      out['confirmation'] = confirmation(body['confirmation']) if body.key?('confirmation')
      binding = {
        'currency' => text!(body['currency'], 'currency', pattern: CURRENCY),
        'action' => text!(body['action'], 'action', pattern: ACTION_CODE),
        'recipientRef' => reference!(body['recipientRef'], 'recipientRef'),
        'agentKeyId' => text!(body['agentKeyId'], 'agentKeyId', pattern: AGENT_KEY_ID)
      }
      binding.each { |key, value| out[key] = value unless value.nil? }
      out
    end

    # Body of POST /api/v1/identity/agents/reservations/:reservationId/confirmation-challenge: { recipientDisplay? }.
    # nil (or no recipientDisplay) sends no body.
    def challenge_body(options)
      return nil if options.nil?

      body = closed!(options, 'agents.create_reservation_confirmation_challenge options', IDENTITY_AGENT_RESERVATION_CHALLENGE_FIELDS)
      return nil unless body.key?('recipientDisplay')

      { 'recipientDisplay' => recipient_display!(body['recipientDisplay']) }
    end

    # recipientDisplay: the recipient as you show it to the user, masked by you (TR** **** **26, A*** Y****). A
    # String of 1-128 characters (UTF-16 units, after trimming), no control characters and at most 6 digits: an
    # unmasked account, card or phone number is refused. The error never contains the value. Sent as given.
    def recipient_display!(value)
      raise ConfigurationError, 'recipientDisplay must be a string.' unless value.is_a?(String)

      text = value.encode(Encoding::UTF_8)
      display = text.gsub(DISPLAY_TRIM, '')
      if display.empty? || text.encode(Encoding::UTF_16LE).bytesize / 2 > IDENTITY_AGENT_RECIPIENT_DISPLAY_MAX_LENGTH
        raise ConfigurationError, "recipientDisplay must be 1 to #{IDENTITY_AGENT_RECIPIENT_DISPLAY_MAX_LENGTH} characters."
      end
      raise ConfigurationError, 'recipientDisplay has an invalid format.' if display.match?(DISPLAY_CONTROL)
      if display.scan(/\p{Nd}/).length > IDENTITY_AGENT_RECIPIENT_DISPLAY_MAX_DIGITS
        raise ConfigurationError, "recipientDisplay must be masked: at most #{IDENTITY_AGENT_RECIPIENT_DISPLAY_MAX_DIGITS} digits."
      end

      value
    rescue EncodingError, ArgumentError
      raise ConfigurationError, 'recipientDisplay has an invalid format.'
    end

    # Body of POST /api/v1/identity/agents/reservations/:reservationId/confirm: { confirmation, idempotencyKey };
    # confirmation is required here.
    def confirm_body(request)
      body = closed!(request, 'agents.confirm_reservation request', IDENTITY_AGENT_RESERVATION_CONFIRM_FIELDS)
      raise ConfigurationError, 'confirmation is required.' unless body.key?('confirmation')

      { 'confirmation' => confirmation(body['confirmation']),
        'idempotencyKey' => text!(body['idempotencyKey'], 'idempotencyKey', pattern: IDEMPOTENCY_KEY, required: true) }
    end

    # Body of POST /api/v1/identity/agents/reservations/:reservationId/release: { idempotencyKey }.
    def release_body(request)
      body = closed!(request, 'agents.release_reservation request', IDENTITY_AGENT_RESERVATION_RELEASE_FIELDS)
      { 'idempotencyKey' => text!(body['idempotencyKey'], 'idempotencyKey', pattern: IDEMPOTENCY_KEY, required: true) }
    end

    # Body of POST /api/v1/identity/agent-mandates: { subject: { type: 'account', id }, agent: { issuerId },
    # limits: { perTransactionMax, totalMax, currency, maxCount? }, scope?: { productContexts?,
    # recipientRefs? }, validFrom?, validUntil, actions?, tools?, audience?, velocity?, confirmationAbove?,
    # integrity? ({ requireBodyBound }), confirmation? }. perTransactionMax cannot exceed totalMax (compared exactly). With challenge: true it is
    # the body of POST /api/v1/identity/agent-mandates/confirmation-challenges: the same body, and a
    # confirmation member is not sent (the challenge is bound to the body without it, so the same request can
    # be passed to both calls).
    def create_mandate_body(request, challenge: false)
      label = challenge ? 'agentMandates.createConfirmationChallenge request' : 'agentMandates.create request'
      body = closed!(request, label, IDENTITY_AGENT_MANDATE_CREATE_FIELDS)
      body.delete('confirmation') if challenge

      out = { 'subject' => subject(body['subject']), 'agent' => mandate_agent(body['agent']) }
      limits = mandate_limits(body)
      out['limits'] = limits unless limits.nil?
      out['scope'] = mandate_scope(body['scope']) if body.key?('scope')
      valid_from = instant!(body['validFrom'], 'validFrom', required: false)
      out['validFrom'] = valid_from unless valid_from.nil?
      out['validUntil'] = instant!(body['validUntil'], 'validUntil', required: true)
      mandate_scope_fields(body, out)
      out['delegation'] = delegation_settings(body['delegation']) if body.key?('delegation')
      check_no_money_rules(out) unless out.fetch('limits', {}).key?('perTransactionMax')
      out['confirmation'] = confirmation(body['confirmation']) if body.key?('confirmation')
      out
    end

    # Body of POST /api/v1/identity/agent-mandates/:mandateId/delegations: the create body of the delegated
    # mandate, checked as create_mandate_body does (confirmation is not accepted), plus agentProof (the delegating
    # agent's HTTP message signature, required) and idempotencyKey (required).
    def delegation_body(request)
      body = closed!(request, 'agentMandates.createDelegation request', IDENTITY_AGENT_DELEGATION_CREATE_FIELDS)
      raise ConfigurationError, 'agentProof is required.' unless body.key?('agentProof')

      proof = agent_proof(body['agentProof'])
      raise ConfigurationError, 'agentProof.httpSignature is required: the delegating agent signs the request.' unless proof.key?('httpSignature')

      key = text!(body['idempotencyKey'], 'idempotencyKey', pattern: IDEMPOTENCY_KEY, required: true)
      create_mandate_body(body.except('agentProof', 'idempotencyKey')).merge('agentProof' => proof, 'idempotencyKey' => key)
    end

    # Body of POST /api/v1/identity/agent-mandates/revoke-all: exactly one of subjectRef (your customer id; hashed
    # by the server, never stored) or issuerId, plus reason? (at most 256 characters). The error never contains the
    # customer id.
    def revoke_all_body(request)
      body = closed!(request, 'agentMandates.revokeAll request', IDENTITY_AGENT_REVOKE_ALL_FIELDS)
      subject_ref = reference!(body['subjectRef'], 'subjectRef')
      issuer_id = text!(body['issuerId'], 'issuerId', pattern: AGENT_ID)
      raise ConfigurationError, 'Exactly one of subjectRef or issuerId is required.' if subject_ref.nil? == issuer_id.nil?

      out = subject_ref.nil? ? { 'issuerId' => issuer_id } : { 'subjectRef' => subject_ref }
      reason = text!(body['reason'], 'reason', max: MAX_REASON)
      out['reason'] = reason unless reason.nil?
      out
    end

    # Body of POST /api/v1/identity/agent-mandates/search: subjectRef (required, your customer id), status?,
    # issuerId?, limit? (1-100), cursor?. The customer id travels in the body, never in the URL; the error never
    # contains it.
    def mandate_search_body(request)
      body = closed!(request, 'agentMandates.search request', IDENTITY_AGENT_MANDATE_SEARCH_FIELDS)
      out = { 'subjectRef' => reference!(body['subjectRef'], 'subjectRef', required: true) }
      out['status'] = one_of!(body['status'], 'status', IDENTITY_AGENT_MANDATE_STATUSES) if given?(body['status'])
      issuer_id = text!(body['issuerId'], 'issuerId', pattern: AGENT_ID)
      out['issuerId'] = issuer_id unless issuer_id.nil?
      out.merge(page_query(body))
    end

    # Body of PUT /api/v1/identity/agents/policy/emergency-stop: { suspended, reason? }; reason (at most 256
    # characters) is required when turning the stop on.
    def emergency_stop_body(request)
      body = closed!(request, 'agents.setEmergencyStop request', IDENTITY_AGENT_EMERGENCY_STOP_FIELDS)
      out = { 'suspended' => boolean!(body['suspended'], 'suspended') }
      reason = text!(body['reason'], 'reason', max: MAX_REASON, required: out['suspended'])
      if !reason.nil? && !reason.strip.empty?
        out['reason'] = reason
      elsif out['suspended']
        raise ConfigurationError, 'reason is required.'
      end
      out
    end

    # An agent publisher id: 1-128 of A-Z a-z 0-9 . _ : / @ -.
    def issuer_id!(value)
      text!(value.is_a?(String) ? value.strip : value, 'issuerId', pattern: AGENT_ID, required: true)
    end

    # Query of agents.get_issuer_history: { keyId? } (same format as issuerId).
    def issuer_history_query(key_id)
      value = text!(key_id, 'keyId', pattern: AGENT_ID)
      value.nil? ? {} : { 'keyId' => value }
    end

    # An agent endpoint domain, checked as the server does (parseAgentEndpointDomain): a host name with an optional
    # port; no scheme, path, query, user info, whitespace, wildcard or IP address; at least two labels of 1-63
    # a-z 0-9 - (not starting or ending with -), at most 253 characters, the last label not all digits; port
    # 1-65535 without a leading zero. Returns the value as given.
    def endpoint_domain!(raw) # rubocop:disable Metrics/AbcSize,Metrics/CyclomaticComplexity,Metrics/PerceivedComplexity -- the server's rules, in its order
      raise ConfigurationError, 'domain is required.' unless raw.is_a?(String) && !raw.strip.empty?
      raise ConfigurationError, "domain is longer than #{MAX_DOMAIN_INPUT} characters." if raw.length > MAX_DOMAIN_INPUT

      value = raw.strip.downcase
      raise ConfigurationError, 'domain must not have a scheme (https://).' if value.include?('://')
      raise ConfigurationError, 'domain must not contain whitespace.' if value.match?(/\s/)
      raise ConfigurationError, 'domain must not be a wildcard.' if value.include?('*')
      raise ConfigurationError, 'domain must not contain user info.' if value.include?('@')
      raise ConfigurationError, 'domain must not have a path, query or fragment.' if value.match?(%r{[/?#]})
      raise ConfigurationError, 'domain must be a host name, not an IP address.' if value.start_with?('[')

      colon = value.rindex(':')
      unless colon.nil?
        port = value[(colon + 1)..]
        value = value[0...colon]
        raise ConfigurationError, 'domain has an invalid port.' unless port.match?(/\A[0-9]{1,5}\z/) && port.to_i.between?(1, 65_535) && !port.start_with?('0')
        raise ConfigurationError, 'domain must be a host name, not an IP address.' if value.include?(':')
      end
      value = value[0...-1] if value.end_with?('.')
      raise ConfigurationError, 'domain must be a host name, not an IP address.' if ip_literal?(value)

      labels = value.split('.', -1)
      invalid = value.empty? || value.length > MAX_DOMAIN_HOST || labels.length < 2 ||
                labels.any? { |label| !label.match?(DOMAIN_LABEL) } || labels.last.match?(/\A[0-9]+\z/)
      raise ConfigurationError, 'domain has an invalid host name.' if invalid

      raw
    end

    # Body of POST /api/v1/identity/agents/endpoint-domains: { domain }.
    def endpoint_domain_body(request)
      body = closed!(request, 'agents.addEndpointDomain request', IDENTITY_AGENT_ENDPOINT_DOMAIN_FIELDS)
      { 'domain' => endpoint_domain!(body['domain']) }
    end

    # An endpoint domain id: the id of a listed or added domain.
    def endpoint_domain_id!(value)
      uuid!(value, 'domainId')
    end

    # A publisher directory entry id: 1-64 of a-z 0-9 . _ -.
    def directory_id!(value)
      text!(value.is_a?(String) ? value.strip : value, 'directoryId', pattern: DIRECTORY_ID, required: true)
    end

    def ip_literal?(value)
      IPAddr.new(value)
      true
    rescue ArgumentError # IPAddr::InvalidAddressError is an ArgumentError
      false
    end

    # Filters of agent_mandates.list_reservations: limit (1-100), cursor, status (reserved, committed, released,
    # expired).
    def reservation_list_query(filters)
      query = closed!(filters || {}, 'agentMandates.listReservations filters', %w[limit cursor status])
      out = page_query(query)
      out['status'] = one_of!(query['status'], 'status', RESERVATION_LIST_STATUSES) if given?(query['status'])
      out
    end

    # Filters of agents.list_verifications: limit (1-100), cursor, classification, mandateId, action,
    # recommendation, sessionId, createdFrom, createdTo (a Time or an ISO 8601 String).
    def verification_list_query(filters)
      query = closed!(filters || {}, 'agents.listVerifications filters',
                      %w[limit cursor classification mandateId action recommendation sessionId createdFrom createdTo])
      out = page_query(query)
      out['classification'] = one_of!(query['classification'], 'classification', IDENTITY_AGENT_CLASSIFICATIONS) if given?(query['classification'])
      out['mandateId'] = mandate_id!(query['mandateId']) if given?(query['mandateId'])
      action = text!(query['action'], 'action', pattern: ACTION_CODE)
      out['action'] = action unless action.nil?
      out['recommendation'] = one_of!(query['recommendation'], 'recommendation', IDENTITY_AGENT_RECOMMENDATION_DECISIONS) if given?(query['recommendation'])
      out['sessionId'] = session_id!(query['sessionId']) if given?(query['sessionId'])
      %w[createdFrom createdTo].each do |name|
        instant = instant!(query[name], name, required: false)
        out[name] = instant unless instant.nil?
      end
      out
    end

    # Body of POST /api/v1/identity/agent-confirmation-keys: { subject: { type: 'account', id }, credentialId,
    # publicKey (JWK), algorithm, rpId }.
    def register_key_body(request)
      body = closed!(request, 'agentConfirmationKeys.register request', IDENTITY_AGENT_CONFIRMATION_KEY_REGISTER_FIELDS)
      {
        'subject' => subject(body['subject']),
        'credentialId' => base64url!(body['credentialId'], 'credentialId', MAX_CREDENTIAL_ID),
        'publicKey' => public_key(body['publicKey']),
        'algorithm' => one_of!(body['algorithm'], 'algorithm', IDENTITY_AGENT_CONFIRMATION_ALGORITHMS),
        'rpId' => text!(body['rpId'], 'rpId', max: MAX_RP_ID, required: true)
      }
    end

    # Body of POST /api/v1/identity/agent-confirmation-keys/query: { subject, status?, limit?, cursor? }. The
    # customer id travels in the body, never in the URL.
    def key_list_body(request)
      body = closed!(request, 'agentConfirmationKeys.list request', %w[subject status limit cursor])
      out = { 'subject' => subject(body['subject']) }
      out['status'] = one_of!(body['status'], 'status', IDENTITY_AGENT_CONFIRMATION_KEY_STATUSES) if given?(body['status'])
      out.merge(page_query(body))
    end

    # A confirmation key id: the UUID register returned.
    def key_id!(value)
      uuid!(value, 'keyId')
    end

    # A verification id: verificationId of an agents.verify answer (agv_ + 32 lowercase hex).
    def verification_id!(value)
      raise ConfigurationError, 'verificationId has an invalid format.' unless value.is_a?(String) && value.strip.match?(VERIFICATION_ID)

      value.strip
    end

    # The passkey assertion: { type: 'webauthn', challengeId, credentialId, clientDataJSON, authenticatorData,
    # signature }, the last four base64url as the browser returned them. Shape and sizes only; Lunixi verifies it.
    def confirmation(value)
      assertion = closed!(value, 'confirmation', IDENTITY_AGENT_CONFIRMATION_FIELDS)
      raise ConfigurationError, 'confirmation.type must be webauthn.' unless assertion['type'] == 'webauthn'

      out = { 'type' => 'webauthn', 'challengeId' => uuid!(assertion['challengeId'], 'confirmation.challengeId') }
      CONFIRMATION_LIMITS.each { |name, max| out[name] = base64url!(assertion[name], "confirmation.#{name}", max) }
      out
    end

    # Filters of agent_mandates.list: limit (1-100), cursor, status, parentMandateId (the direct delegated mandates
    # of one mandate).
    def mandate_list_query(filters)
      query = closed!(filters || {}, 'agentMandates.list filters', %w[limit cursor status parentMandateId])
      out = page_query(query)
      out['status'] = one_of!(query['status'], 'status', IDENTITY_AGENT_MANDATE_STATUSES) if given?(query['status'])
      out['parentMandateId'] = uuid!(query['parentMandateId'], 'parentMandateId') if given?(query['parentMandateId'])
      out
    end

    # Body of agent_mandates.revoke: { reason? } (at most 256 characters).
    def revoke_body(reason)
      value = text!(reason, 'reason', max: MAX_REASON)
      value.nil? ? {} : { 'reason' => value }
    end

    # A mandate id: the UUID the create call returned.
    def mandate_id!(value)
      uuid!(value, 'mandateId')
    end

    # A reservation id: the UUID of mandateReservation.reservationId.
    def reservation_id!(value)
      uuid!(value, 'reservationId')
    end

    def subject(value)
      subject = closed!(value, 'subject', %w[type id])
      raise ConfigurationError, 'subject.type must be account.' unless subject['type'] == 'account'

      { 'type' => 'account', 'id' => reference!(subject['id'], 'subject.id', required: true) }
    end

    def public_key(value)
      jwk = closed!(value, 'publicKey', IDENTITY_AGENT_CONFIRMATION_KEY_PUBLIC_KEY_FIELDS)
      out = { 'kty' => one_of!(jwk['kty'], 'publicKey.kty', JWK_KEY_TYPES) }
      out['crv'] = one_of!(jwk['crv'], 'publicKey.crv', JWK_CURVES) if given?(jwk['crv'])
      %w[x y n e].each { |name| out[name] = base64url!(jwk[name], "publicKey.#{name}", MAX_JWK_MEMBER) if given?(jwk[name]) }
      alg = text!(jwk['alg'], 'publicKey.alg', max: 16)
      out['alg'] = alg unless alg.nil?
      out['use'] = one_of!(jwk['use'], 'publicKey.use', %w[sig]) if given?(jwk['use'])
      kid = text!(jwk['kid'], 'publicKey.kid', max: 128)
      out['kid'] = kid unless kid.nil?
      out
    end

    def base64url!(value, field, max)
      text!(value, field, pattern: BASE64URL, max: max, required: true)
    end

    # limit (1-100) and cursor of a keyset-paginated list.
    def page_query(query)
      out = {}
      if query.key?('limit')
        limit = query['limit']
        raise ConfigurationError, "limit must be an integer from 1 to #{MAX_PAGE}." unless limit.is_a?(Integer) && limit.between?(1, MAX_PAGE)

        out['limit'] = limit
      end
      cursor = text!(query['cursor'], 'cursor', max: MAX_CURSOR)
      out['cursor'] = cursor unless cursor.nil?
      out
    end

    def uuid!(value, field)
      raise ConfigurationError, "#{field} must be a UUID." unless value.is_a?(String) && value.strip.match?(UUID)

      value.strip
    end

    def reserve_fields(body, out)
      reserve = body.key?('reserve') ? boolean!(body['reserve'], 'reserve') : nil
      raise ConfigurationError, 'reserve and consume cannot both be true.' if reserve == true && out['consume'] == true

      out['reserve'] = reserve unless reserve.nil?
      return unless body.key?('reserveTtlSeconds')
      raise ConfigurationError, 'reserveTtlSeconds is accepted only with reserve.' unless reserve == true

      out['reserveTtlSeconds'] = integer!(body['reserveTtlSeconds'], 'reserveTtlSeconds', RESERVE_TTL)
    end

    # actions, tools, audience, velocity, confirmationAbove and integrity of agent_mandates.create (all optional).
    def mandate_scope_fields(body, out)
      out['actions'] = mandate_actions(body['actions']) if body.key?('actions')
      if body.key?('tools')
        out['tools'] = bounded_list!(body['tools'], 'tools', MAX_TOOLS) { |entry, field| text!(entry, field, pattern: TOOL_NAME, required: true) }
      end
      audience = text!(body['audience'], 'audience', max: MAX_AUDIENCE)
      out['audience'] = audience unless audience.nil?
      out['velocity'] = mandate_velocity(body['velocity']) if body.key?('velocity')
      out['confirmationAbove'] = nonnegative_minor!(body['confirmationAbove'], 'confirmationAbove') if body.key?('confirmationAbove')
      out['integrity'] = mandate_integrity(body['integrity']) if body.key?('integrity')
    end

    # integrity of agent_mandates.create: { requireBodyBound } (a boolean, required inside integrity).
    def mandate_integrity(value)
      integrity = closed!(value, 'integrity', IDENTITY_AGENT_MANDATE_INTEGRITY_FIELDS)
      { 'requireBodyBound' => boolean!(integrity['requireBodyBound'], 'integrity.requireBodyBound') }
    end

    def mandate_actions(value)
      seen = {}
      bounded_list!(value, 'actions', MAX_ACTIONS) do |entry, field|
        action = closed!(entry, field, IDENTITY_AGENT_MANDATE_ACTION_FIELDS)
        code = text!(action['code'], "#{field}.code", pattern: ACTION_CODE, required: true)
        raise ConfigurationError, "#{field}.code is given twice." if seen.key?(code)

        seen[code] = true
        out = { 'code' => code }
        out['attributes'] = action_attributes(action['attributes'], "#{field}.attributes") if action.key?('attributes')
        out['limits'] = action_limits(action['limits'], "#{field}.limits") if action.key?('limits')
        out['requiresConfirmation'] = boolean!(action['requiresConfirmation'], "#{field}.requiresConfirmation") if action.key?('requiresConfirmation')
        out['requireBodyBound'] = boolean!(action['requireBodyBound'], "#{field}.requireBodyBound") if action.key?('requireBodyBound')
        out
      end
    end

    def action_attributes(value, field)
      attributes = closed!(value, field, %w[nature limitForms risk reversible])
      out = {}
      out['nature'] = one_of!(attributes['nature'], "#{field}.nature", IDENTITY_AGENT_ACTION_NATURES) if attributes.key?('nature')
      if attributes.key?('limitForms')
        forms = IDENTITY_AGENT_ACTION_LIMIT_FORMS
        out['limitForms'] = bounded_list!(attributes['limitForms'], "#{field}.limitForms", forms.length) { |entry, path| one_of!(entry, path, forms) }
      end
      out['risk'] = one_of!(attributes['risk'], "#{field}.risk", IDENTITY_AGENT_ACTION_RISKS) if attributes.key?('risk')
      out['reversible'] = boolean!(attributes['reversible'], "#{field}.reversible") if attributes.key?('reversible')
      out
    end

    def action_limits(value, field)
      limits = closed!(value, field, %w[perTransactionMax totalMax maxCount dataScope allowList])
      out = {}
      out['perTransactionMax'] = minor!(limits['perTransactionMax'], "#{field}.perTransactionMax") if limits.key?('perTransactionMax')
      out['totalMax'] = minor!(limits['totalMax'], "#{field}.totalMax") if limits.key?('totalMax')
      if out.key?('perTransactionMax') && out.key?('totalMax') && Integer(out['perTransactionMax'], 10) > Integer(out['totalMax'], 10)
        raise ConfigurationError, "#{field}.perTransactionMax cannot exceed #{field}.totalMax."
      end

      out['maxCount'] = integer!(limits['maxCount'], "#{field}.maxCount", 1..MAX_COUNT) if limits.key?('maxCount')
      out['dataScope'] = data_scope(limits['dataScope'], "#{field}.dataScope") if limits.key?('dataScope')
      out['allowList'] = allow_list(limits['allowList'], "#{field}.allowList") if limits.key?('allowList')
      out
    end

    def data_scope(value, field)
      scope = closed!(value, field, %w[accountRefs lookbackDays])
      out = {}
      out['accountRefs'] = reference_list!(scope['accountRefs'], "#{field}.accountRefs") if scope.key?('accountRefs')
      out['lookbackDays'] = integer!(scope['lookbackDays'], "#{field}.lookbackDays", 1..MAX_LOOKBACK_DAYS) if scope.key?('lookbackDays')
      raise ConfigurationError, "#{field} needs accountRefs or lookbackDays." if out.empty?

      out
    end

    def allow_list(value, field)
      names = %w[recipientRefs instrumentRefs institutionRefs]
      list = closed!(value, field, names)
      out = names.select { |name| list.key?(name) }.to_h { |name| [name, reference_list!(list[name], "#{field}.#{name}")] }
      raise ConfigurationError, "#{field} needs recipientRefs, instrumentRefs or institutionRefs." if out.empty?

      out
    end

    def mandate_velocity(value)
      windows = {}
      bounded_list!(value, 'velocity', MAX_VELOCITY_RULES) do |entry, field|
        rule = closed!(entry, field, %w[windowSeconds maxAmount maxCount])
        window = integer!(rule['windowSeconds'], "#{field}.windowSeconds", VELOCITY_WINDOW)
        raise ConfigurationError, "#{field}.windowSeconds is given twice." if windows.key?(window)

        windows[window] = true
        out = { 'windowSeconds' => window }
        out['maxAmount'] = minor!(rule['maxAmount'], "#{field}.maxAmount") if rule.key?('maxAmount')
        out['maxCount'] = integer!(rule['maxCount'], "#{field}.maxCount", 1..MAX_COUNT) if rule.key?('maxCount')
        raise ConfigurationError, "#{field} needs maxAmount or maxCount." unless out.key?('maxAmount') || out.key?('maxCount')

        out
      end
    end

    # A list of 1-max entries, each checked by the block.
    def bounded_list!(value, field, max)
      raise ConfigurationError, "#{field} must be a list of 1 to #{max} entries." unless value.is_a?(Array) && value.length.between?(1, max)

      value.each_with_index.map { |entry, index| yield(entry, "#{field}[#{index}]") }
    end

    def reference_list!(value, field)
      bounded_list!(value, field, MAX_LIST_REFS) { |entry, path| reference!(entry, path, required: true) }
    end

    def integer!(value, field, range)
      raise ConfigurationError, "#{field} must be an integer from #{range.min} to #{range.max}." unless value.is_a?(Integer) && range.cover?(value)

      value
    end

    def boolean!(value, field)
      raise ConfigurationError, "#{field} must be a boolean." unless [true, false].include?(value)

      value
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
      proof = closed!(value, 'agentProof.httpSignature', IDENTITY_AGENT_HTTP_SIGNATURE_FIELDS)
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
      content_digest = text!(proof['contentDigest'], 'agentProof.httpSignature.contentDigest', max: MAX_SIGNATURE_HEADER)
      out['contentDigest'] = content_digest unless content_digest.nil?
      body_digest = text!(proof['bodyDigest'], 'agentProof.httpSignature.bodyDigest', pattern: BODY_DIGEST, max: MAX_BODY_DIGEST)
      out['bodyDigest'] = body_digest unless body_digest.nil?
      out
    end

    def verify_context(value)
      return nil if value.nil?

      context = closed!(value, 'context', IDENTITY_AGENT_VERIFY_CONTEXT_FIELDS)
      out = {}
      tool_name = text!(context['toolName'], 'context.toolName', pattern: TOOL_NAME)
      out['toolName'] = tool_name unless tool_name.nil?
      out['productContext'] = one_of!(context['productContext'], 'context.productContext', IDENTITY_AGENT_PRODUCT_CONTEXTS) if given?(context['productContext'])
      CONTEXT_REFERENCES.each do |name|
        ref = reference!(context[name], "context.#{name}")
        out[name] = ref unless ref.nil?
      end
      out['lookbackDays'] = integer!(context['lookbackDays'], 'context.lookbackDays', 0..MAX_LOOKBACK_DAYS) if context.key?('lookbackDays')
      out.empty? ? nil : out
    end

    # agent of a mandate: issuerId only. A mandate is granted to the publisher's agent; the server refuses
    # actorId (400 identity.agent_mandate.invalid_input), so it is refused here instead of being dropped.
    def mandate_agent(value)
      agent = closed!(value, 'agent', %w[issuerId actorId])
      raise ConfigurationError, "agent.actorId is not supported: a mandate is granted to the publisher's agent (agent.issuerId)." if agent.key?('actorId')

      { 'issuerId' => text!(agent['issuerId'], 'agent.issuerId', pattern: AGENT_ID, required: true) }
    end

    # limits of a mandate. perTransactionMax, totalMax and currency go together; all three (or limits itself) may be
    # left out only when actions lists catalog actions alone (a no-money mandate; the server checks that none carries
    # an amount). nil when nothing is to be sent.
    def mandate_limits(body)
      limits = body.key?('limits') ? closed!(body['limits'], 'limits', IDENTITY_AGENT_MANDATE_LIMITS_FIELDS) : {}
      out = {}
      if %w[perTransactionMax totalMax currency].any? { |field| limits.key?(field) }
        per_transaction_max = minor!(limits['perTransactionMax'], 'limits.perTransactionMax')
        total_max = minor!(limits['totalMax'], 'limits.totalMax')
        raise ConfigurationError, 'limits.perTransactionMax cannot exceed limits.totalMax.' if Integer(per_transaction_max, 10) > Integer(total_max, 10)

        out.merge!('perTransactionMax' => per_transaction_max, 'totalMax' => total_max, 'currency' => currency!(limits['currency'], 'limits.currency'))
      elsif !only_catalog_actions?(body['actions'])
        raise ConfigurationError, NO_MONEY_LIMITS
      end
      if limits.key?('maxCount')
        count = limits['maxCount']
        raise ConfigurationError, "limits.maxCount must be an integer from 1 to #{MAX_COUNT}." unless count.is_a?(Integer) && count.between?(1, MAX_COUNT)

        out['maxCount'] = count
      end
      out.empty? ? nil : out
    end

    # True for a non-empty actions list whose every code is in the action catalog (no custom: code).
    def only_catalog_actions?(actions)
      actions.is_a?(Array) && !actions.empty? && actions.all? do |action|
        action.is_a?(Hash) && IDENTITY_AGENT_ACTIONS.include?(action['code'] || action[:code])
      end
    end

    # A no-money mandate cannot carry confirmationAbove or velocity[].maxAmount (the server refuses them).
    def check_no_money_rules(out)
      raise ConfigurationError, 'confirmationAbove needs the money limits (limits.perTransactionMax, totalMax, currency).' if out.key?('confirmationAbove')

      index = (out['velocity'] || []).index { |rule| rule.key?('maxAmount') }
      return if index.nil?

      raise ConfigurationError, "velocity[#{index}].maxAmount needs the money limits (limits.perTransactionMax, totalMax, currency)."
    end

    # delegation: { allowed, maxDepth? }. allowed true needs maxDepth (1-3); allowed false takes none.
    def delegation_settings(value)
      delegation = closed!(value, 'delegation', IDENTITY_AGENT_MANDATE_DELEGATION_FIELDS)
      allowed = boolean!(delegation['allowed'], 'delegation.allowed')
      unless allowed
        raise ConfigurationError, 'delegation.maxDepth is only accepted with allowed: true.' if delegation.key?('maxDepth')

        return { 'allowed' => false }
      end
      raise ConfigurationError, 'delegation.maxDepth is required with allowed: true.' unless delegation.key?('maxDepth')

      depth = (IDENTITY_AGENT_DELEGATION_MIN_DEPTH..IDENTITY_AGENT_DELEGATION_MAX_DEPTH)
      { 'allowed' => true, 'maxDepth' => integer!(delegation['maxDepth'], 'delegation.maxDepth', depth) }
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

    # A non-negative canonical minor-unit string ("0" is valid); numbers are refused.
    def nonnegative_minor!(value, field)
      Money.minor(value, positive: false)
    rescue ConfigurationError
      raise ConfigurationError, "#{field} must be a non-negative canonical string in minor units."
    end

    def given?(value)
      !(value.nil? || value == '')
    end
  end
end
