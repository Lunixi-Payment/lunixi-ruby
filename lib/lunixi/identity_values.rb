# frozen_string_literal: true

module Lunixi
  # Identity (device and account-linking signals, agent verification and agent mandates) routes
  # (/api/v1/identity). The browser fingerprint SDK uses the publishable key (/identity/sdk/init), which is
  # not here. The agent routes accept an API key only (a dashboard session gets 403).

  # Body of analyze / analyze_sync; the nested objects are forwarded as given.
  IDENTITY_ANALYZE_FIELDS = %w[subjectType subjectId productContext integrationMode customer device session source account metadata
                               paymentId].freeze

  # Body of agents.verify. The idempotency key travels in the body (idempotencyKey), not as an
  # Idempotency-Key header.
  IDENTITY_AGENT_VERIFY_FIELDS = %w[agentProof surface idempotencyKey mandateId amount currency subjectRef context consume].freeze
  # Body of agent_mandates.create.
  IDENTITY_AGENT_MANDATE_CREATE_FIELDS = %w[subject agent limits scope validFrom validUntil].freeze
  # Where the agent's request reached you.
  IDENTITY_AGENT_SURFACES = %w[api mcp].freeze
  # context.productContext of agents.verify and scope.productContexts of a mandate.
  IDENTITY_AGENT_PRODUCT_CONTEXTS = %w[live_session payment_form hosted_payment_form kyc direct_api manual_review simulation].freeze
  # agent.classification. none means no agent proof (not "a human"); verification_failed is an answer, not
  # an error.
  IDENTITY_AGENT_CLASSIFICATIONS = %w[none suspected_agent declared_unverified verified_agent verification_failed].freeze
  # agent.mandate.status in the evidence.
  IDENTITY_AGENT_MANDATE_EVIDENCE_STATUSES = %w[none valid exceeded expired revoked mismatch not_yet_valid].freeze
  # Stored status of a mandate (status filter of agent_mandates.list).
  IDENTITY_AGENT_MANDATE_STATUSES = %w[active revoked exhausted expired].freeze
  # agent.mandate.reason and mandateConsumption.outcome (besides allowed).
  IDENTITY_AGENT_MANDATE_REASON_CODES = %w[subject_mismatch revoked expired not_yet_valid exhausted agent_mismatch context_not_allowed
                                           recipient_not_allowed currency_mismatch per_transaction_limit count_limit total_limit
                                           not_found].freeze
  # mandateConsumption.skippedReason: why the mandate was not debited.
  IDENTITY_AGENT_CONSUMPTION_SKIP_REASONS = %w[consume_not_requested mandate_not_provided agent_not_verified subject_ref_missing
                                               replay_unprotected].freeze

  # Error codes of the agent routes (ApiError#code). MANDATE_NOT_FOUND arrives as HTTP 200 with
  # success: false and meta.statusCode 404; the SDK raises it as an ApiError with status 404 and this code.
  module IdentityAgentErrorCode
    VERIFY_INVALID_INPUT = 'identity.agent_verify.invalid_input'
    VERIFY_PROOF_TYPE_UNSUPPORTED = 'identity.agent_verify.proof_type_unsupported'
    VERIFY_IDEMPOTENCY_CONFLICT = 'identity.agent_verify.idempotency_conflict'
    VERIFY_IN_PROGRESS = 'identity.agent_verify.in_progress'
    VERIFY_VERIFICATION_UNAVAILABLE = 'identity.agent_verify.verification_unavailable'
    VERIFY_SIGNING_UNAVAILABLE = 'identity.agent_verify.signing_unavailable'
    VERIFY_IDEMPOTENCY_UNAVAILABLE = 'identity.agent_verify.idempotency_unavailable'
    VERIFY_CONSUMPTION_UNCERTAIN = 'identity.agent_verify.consumption_uncertain'
    VERIFY_MERCHANT_DOMAINS_UNAVAILABLE = 'identity.agent_verify.merchant_domains_unavailable'
    MANDATE_INVALID_INPUT = 'identity.agent_mandate.invalid_input'
    MANDATE_NOT_FOUND = 'identity.agent_mandate.not_found'
  end

  identity_live = '/api/v1/identity/live-sessions'
  identity_agents = '/api/v1/identity/agents'
  identity_mandates = '/api/v1/identity/agent-mandates'
  route = lambda do |method, path, **extra|
    RouteRequest.route(method, path, step_up: false, idempotency_key: 'none', **extra)
  end

  # Every identity route the SDK calls (access token only). The same table as the Node SDK's
  # IDENTITY_ROUTES; the parity test compares it with the shared catalog.
  IDENTITY_ROUTES = {
    'analyzeSync' => route.call('POST', "#{identity_live}/analyze-sync", optional: IDENTITY_ANALYZE_FIELDS),
    'analyze' => route.call('POST', "#{identity_live}/analyze", optional: IDENTITY_ANALYZE_FIELDS),
    'accountLinks' => route.call('GET', "#{identity_live}/:traceId/account-links"),
    'getSession' => route.call('GET', "#{identity_live}/:traceId"),
    'relatedSessions' => route.call('GET', "#{identity_live}/:traceId/related-sessions", query: %w[limit]),
    'timeline' => route.call('GET', "#{identity_live}/:traceId/timeline"),
    'topSources' => route.call('GET', "#{identity_live}/top-sources", query: %w[days limit]),
    'listSessions' => route.call('GET', identity_live, query: %w[fingerprintId deviceId paymentId limit]),
    'verifyAgent' => route.call('POST', "#{identity_agents}/verify", required: %w[agentProof surface idempotencyKey],
                                                                     optional: %w[mandateId amount currency subjectRef context consume]),
    'createAgentMandate' => route.call('POST', identity_mandates, required: %w[subject agent limits validUntil], optional: %w[scope validFrom]),
    'getAgentMandate' => route.call('GET', "#{identity_mandates}/:mandateId"),
    'listAgentMandates' => route.call('GET', identity_mandates, query: %w[limit cursor status]),
    'revokeAgentMandate' => route.call('POST', "#{identity_mandates}/:mandateId/revoke", optional: %w[reason])
  }.freeze
end
