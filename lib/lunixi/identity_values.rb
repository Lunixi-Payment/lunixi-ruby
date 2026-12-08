# frozen_string_literal: true

module Lunixi # rubocop:disable Metrics/ModuleLength -- one constant group per catalog value set
  # Identity (device and account-linking signals, agent verification, agent mandates and user confirmation keys) routes
  # (/api/v1/identity). The browser fingerprint SDK uses the publishable key (/identity/sdk/init), which is
  # not here. The agent routes accept an API key only (a dashboard session gets 403).

  # Body of analyze / analyze_sync; the nested objects are forwarded as given.
  IDENTITY_ANALYZE_FIELDS = %w[subjectType subjectId productContext integrationMode customer device session source account metadata
                               paymentId].freeze

  # Body of agents.verify. The idempotency key travels in the body (idempotencyKey), not as an
  # Idempotency-Key header.
  IDENTITY_AGENT_VERIFY_FIELDS = %w[agentProof surface idempotencyKey mandateId amount currency subjectRef context consume reserve
                                    reserveTtlSeconds action argumentsDigest].freeze
  # context of agents.verify.
  IDENTITY_AGENT_VERIFY_CONTEXT_FIELDS = %w[toolName productContext recipientRef accountRef lookbackDays instrumentRef institutionRef].freeze
  # agentProof.httpSignature of agents.verify: the agent's signature headers and the request components they
  # cover, forwarded exactly as they reached your server. contentDigest is the request's Content-Digest header;
  # bodyDigest the digest you computed over the body you received (IdentityAgents.content_digest).
  IDENTITY_AGENT_HTTP_SIGNATURE_FIELDS = %w[signature signatureInput signatureAgent method authority path query contentDigest
                                            bodyDigest].freeze
  # Body of agents.commit_reservation (the reservation id is in the path). confirmation is the user's passkey
  # assertion when the reservation needs the user's confirmation.
  IDENTITY_AGENT_RESERVATION_COMMIT_FIELDS = %w[amount argumentsDigest idempotencyKey confirmation].freeze
  # Body of agents.release_reservation (the reservation id is in the path).
  IDENTITY_AGENT_RESERVATION_RELEASE_FIELDS = %w[idempotencyKey].freeze
  # Body of agents.confirm_reservation (the reservation id is in the path): the user's passkey assertion and the
  # idempotency key.
  IDENTITY_AGENT_RESERVATION_CONFIRM_FIELDS = %w[confirmation idempotencyKey].freeze
  # confirmation of agent_mandates.create and agents.commit_reservation: the passkey assertion your page obtained
  # from the user (navigator.credentials.get). Every member except type and challengeId is base64url.
  IDENTITY_AGENT_CONFIRMATION_FIELDS = %w[type challengeId credentialId clientDataJSON authenticatorData signature].freeze
  # Body of agent_confirmation_keys.register.
  IDENTITY_AGENT_CONFIRMATION_KEY_REGISTER_FIELDS = %w[subject credentialId publicKey algorithm rpId].freeze
  # publicKey (JWK) of agent_confirmation_keys.register: public members only.
  IDENTITY_AGENT_CONFIRMATION_KEY_PUBLIC_KEY_FIELDS = %w[kty crv x y n e alg use kid].freeze
  # Body of agent_mandates.create (agent_mandates.create_confirmation_challenge takes the same body without
  # confirmation).
  IDENTITY_AGENT_MANDATE_CREATE_FIELDS = %w[subject agent limits scope validFrom validUntil actions tools audience velocity
                                            confirmationAbove confirmation].freeze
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
  # agent.mandate.reason, mandateConsumption.outcome and mandateReservation.outcome (besides allowed).
  IDENTITY_AGENT_MANDATE_REASON_CODES = %w[subject_mismatch revoked expired not_yet_valid exhausted agent_mismatch context_not_allowed
                                           recipient_not_allowed currency_mismatch per_transaction_limit count_limit total_limit
                                           not_found action_not_allowed tool_not_allowed audience_mismatch amount_missing
                                           data_scope_not_allowed instrument_not_allowed institution_not_allowed
                                           action_per_transaction_limit action_count_limit action_total_limit velocity_amount_limit
                                           velocity_count_limit confirmation_required].freeze
  # mandateConsumption.skippedReason: why the mandate was not debited.
  IDENTITY_AGENT_CONSUMPTION_SKIP_REASONS = %w[consume_not_requested mandate_not_provided agent_not_verified subject_ref_missing
                                               replay_unprotected].freeze
  # outcome of agents.commit_reservation / confirm_reservation / release_reservation. confirmation_required and
  # confirmation_invalid leave the hold open (confirmationReason carries the reason of confirmation_invalid);
  # confirmed (confirm_reservation) records the user's confirmation and the hold stays reserved.
  IDENTITY_AGENT_RESERVATION_OUTCOMES = %w[committed released reservation_expired reservation_committed reservation_released
                                           amount_mismatch arguments_mismatch confirmation_required confirmation_invalid
                                           confirmed].freeze
  # reservationStatus (an open reservation past its expiry is expired).
  IDENTITY_AGENT_RESERVATION_STATUSES = %w[reserved committed released expired rejected].freeze
  # recommendation.decision of agents.verify (only when you chose an agent policy in the panel) and the
  # recommendation filter of agents.list_verifications. Advice about the agent's call: your own rule decides.
  IDENTITY_AGENT_RECOMMENDATION_DECISIONS = %w[allow deny require_confirmation].freeze
  # The agent policies you can choose in the panel (recommendation.policy, agents.get_policy).
  IDENTITY_AGENT_POLICY_PRESETS = %w[strict balanced observe].freeze
  # recommendation.reasonCodes (and wouldDecideReasonCodes). mandate_refused comes with the mandate's own reason
  # (IDENTITY_AGENT_MANDATE_REASON_CODES).
  IDENTITY_AGENT_RECOMMENDATION_REASON_CODES = %w[agent_proof_failed agent_proof_missing mandate_not_provided mandate_refused
                                                  confirmation_required].freeze
  # Why a passkey confirmation was not accepted: details.reason of the 400
  # identity.agent_mandate.confirmation_invalid (agent_mandates.create) and confirmationReason of a commit with
  # outcome confirmation_invalid.
  IDENTITY_AGENT_CONFIRMATION_REASON_CODES = %w[challenge_not_found challenge_used challenge_expired challenge_purpose_mismatch
                                                challenge_binding_mismatch key_not_found key_revoked client_data_malformed
                                                client_data_type_mismatch client_data_challenge_mismatch origin_not_allowed
                                                authenticator_data_malformed rp_id_hash_mismatch user_not_present user_not_verified
                                                signature_invalid sign_count_regressed].freeze
  # algorithm of agent_confirmation_keys.register (WebAuthn COSE -7, -257, -8).
  IDENTITY_AGENT_CONFIRMATION_ALGORITHMS = %w[ES256 RS256 EdDSA].freeze
  # status of a confirmation key (status filter of agent_confirmation_keys.list).
  IDENTITY_AGENT_CONFIRMATION_KEY_STATUSES = %w[active revoked].freeze
  # Content-Digest algorithms accepted for agentProof.httpSignature.bodyDigest (bodyDigestAlgorithm of the answer).
  IDENTITY_AGENT_CONTENT_DIGEST_ALGORITHMS = %w[sha-256 sha-512].freeze
  # agent.reasonCodes when the agent's signature covers content-digest and the body could not be bound to it
  # (bodyBound false).
  IDENTITY_AGENT_CONTENT_DIGEST_REASON_CODES = %w[signature_content_digest_missing signature_content_digest_malformed
                                                  signature_content_digest_algorithm_unsupported signature_body_digest_missing
                                                  signature_body_digest_malformed signature_content_digest_algorithm_mismatch
                                                  signature_content_digest_mismatch].freeze

  # Version of the agent action catalog these constants describe. A mandate created with actions stores the
  # catalog version it was created with (actionCatalogVersion).
  IDENTITY_AGENT_ACTION_CATALOG_VERSION = 1
  # Action families of catalog version 1.
  IDENTITY_AGENT_ACTION_FAMILIES = %w[account transfer payee card payment wallet loan investment insurance open_banking commercial
                                      profile support].freeze
  # Action codes of catalog version 1, each <family>.<type>. The list is not closed: an unknown <family>.<type> code and
  # custom:<name> are accepted too (the server treats them with the most cautious attributes unless the mandate gives its own).
  IDENTITY_AGENT_ACTIONS = %w[
    account.balance_read account.transactions_read account.statement_read account.details_read account.open account.close
    transfer.internal transfer.havale transfer.eft transfer.fast transfer.swift transfer.easy_address transfer.bulk
    payee.add payee.remove payee.standing_order_create payee.auto_payment_create payee.scheduled_transfer_create
    card.virtual_create card.status_change card.limit_change card.usage_settings_change card.installment card.cash_advance
    card.debt_payment
    payment.card payment.wallet payment.qr payment.bill payment.tax payment.institution payment.lottery payment.donation
    wallet.transfer wallet.withdraw_iban wallet.top_up wallet.points_spend
    loan.application loan.offer_read loan.drawdown loan.early_repayment loan.restructure loan.overdraft_limit_change
    investment.time_deposit_open investment.time_deposit_break investment.fund_trade investment.equity_trade investment.bond_trade
    investment.fx_trade investment.gold_trade investment.order_cancel
    insurance.quote_read insurance.policy_purchase insurance.policy_cancel insurance.pension_contribution_change
    open_banking.account_consent_grant open_banking.payment_consent_grant open_banking.consent_revoke
    commercial.cheque_book_request commercial.letter_of_guarantee commercial.collection commercial.supplier_payment
    commercial.payroll_payment
    profile.contact_change profile.credential_change profile.limit_setting_change profile.notification_change
    support.ticket_create support.dispute_create support.document_request
  ].freeze
  # attributes.nature of an action outside the catalog.
  IDENTITY_AGENT_ACTION_NATURES = %w[money_movement commitment setting_change data_read].freeze
  # attributes.limitForms of an action outside the catalog.
  IDENTITY_AGENT_ACTION_LIMIT_FORMS = %w[amount count data_scope allow_list].freeze
  # attributes.risk of an action outside the catalog.
  IDENTITY_AGENT_ACTION_RISKS = %w[low medium high].freeze

  # Error codes of the agent routes (ApiError#code). MANDATE_NOT_FOUND, RESERVATION_NOT_FOUND,
  # CONFIRMATION_KEY_NOT_FOUND and VERIFICATION_NOT_FOUND arrive as HTTP 404; the SDK raises them as an ApiError
  # with status 404 and this code.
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
    VERIFY_RESERVATION_UNCERTAIN = 'identity.agent_verify.reservation_uncertain'
    VERIFY_POLICY_UNAVAILABLE = 'identity.agent_verify.policy_unavailable'
    MANDATE_INVALID_INPUT = 'identity.agent_mandate.invalid_input'
    MANDATE_NOT_FOUND = 'identity.agent_mandate.not_found'
    MANDATE_IDEMPOTENCY_CONFLICT = 'identity.agent_mandate.idempotency_conflict'
    MANDATE_CONFIRMATION_INVALID = 'identity.agent_mandate.confirmation_invalid'
    MANDATE_INVALID_CURSOR = 'identity.agent_mandate.invalid_cursor'
    MANDATE_INVALID_STATUS_FILTER = 'identity.agent_mandate.invalid_status_filter'
    RESERVATION_NOT_FOUND = 'identity.agent_mandate.reservation_not_found'
    RESERVATION_NOT_OPEN = 'identity.agent_mandate.reservation_not_open'
    CONFIRMATION_KEY_INVALID_INPUT = 'identity.agent_confirmation_key.invalid_input'
    CONFIRMATION_KEY_ALREADY_REGISTERED = 'identity.agent_confirmation_key.already_registered'
    CONFIRMATION_KEY_RP_ID_NOT_REGISTERED = 'identity.agent_confirmation_key.rp_id_not_registered'
    CONFIRMATION_KEY_NOT_FOUND = 'identity.agent_confirmation_key.not_found'
    CONFIRMATION_KEY_INVALID_CURSOR = 'identity.agent_confirmation_key.invalid_cursor'
    CONFIRMATION_KEY_INVALID_STATUS_FILTER = 'identity.agent_confirmation_key.invalid_status_filter'
    VERIFICATION_INVALID_FILTER = 'identity.agent_verification.invalid_filter'
    VERIFICATION_INVALID_CURSOR = 'identity.agent_verification.invalid_cursor'
    VERIFICATION_NOT_FOUND = 'identity.agent_verification.not_found'
  end

  identity_live = '/api/v1/identity/live-sessions'
  identity_agents = '/api/v1/identity/agents'
  identity_mandates = '/api/v1/identity/agent-mandates'
  identity_confirmation_keys = '/api/v1/identity/agent-confirmation-keys'
  mandate_create_required = %w[subject agent limits validUntil]
  mandate_create_optional = %w[scope validFrom actions tools audience velocity confirmationAbove]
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
                                                                     optional: %w[mandateId amount currency subjectRef context consume reserve
                                                                                  reserveTtlSeconds action argumentsDigest]),
    'commitAgentReservation' => route.call('POST', "#{identity_agents}/reservations/:reservationId/commit",
                                           required: %w[idempotencyKey], optional: %w[amount argumentsDigest confirmation]),
    'confirmAgentReservation' => route.call('POST', "#{identity_agents}/reservations/:reservationId/confirm",
                                            required: IDENTITY_AGENT_RESERVATION_CONFIRM_FIELDS),
    'releaseAgentReservation' => route.call('POST', "#{identity_agents}/reservations/:reservationId/release",
                                            required: %w[idempotencyKey]),
    'createAgentReservationConfirmationChallenge' => route.call('POST', "#{identity_agents}/reservations/:reservationId/confirmation-challenge"),
    'listAgentVerifications' => route.call('GET', "#{identity_agents}/verifications",
                                           query: %w[limit cursor classification mandateId action recommendation createdFrom createdTo]),
    'getAgentVerification' => route.call('GET', "#{identity_agents}/verifications/:verificationId"),
    'getAgentPolicy' => route.call('GET', "#{identity_agents}/policy"),
    'createAgentMandate' => route.call('POST', identity_mandates, required: mandate_create_required,
                                                                  optional: mandate_create_optional + %w[confirmation]),
    'createAgentMandateConfirmationChallenge' => route.call('POST', "#{identity_mandates}/confirmation-challenges",
                                                            required: mandate_create_required, optional: mandate_create_optional),
    'getAgentMandate' => route.call('GET', "#{identity_mandates}/:mandateId"),
    'listAgentMandates' => route.call('GET', identity_mandates, query: %w[limit cursor status]),
    'listAgentMandateReservations' => route.call('GET', "#{identity_mandates}/:mandateId/reservations", query: %w[limit cursor status]),
    'revokeAgentMandate' => route.call('POST', "#{identity_mandates}/:mandateId/revoke", optional: %w[reason]),
    'registerAgentConfirmationKey' => route.call('POST', identity_confirmation_keys, required: IDENTITY_AGENT_CONFIRMATION_KEY_REGISTER_FIELDS),
    'listAgentConfirmationKeys' => route.call('POST', "#{identity_confirmation_keys}/query", required: %w[subject],
                                                                                             optional: %w[status limit cursor]),
    'revokeAgentConfirmationKey' => route.call('POST', "#{identity_confirmation_keys}/:keyId/revoke")
  }.freeze
end
