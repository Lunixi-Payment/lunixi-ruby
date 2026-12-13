# frozen_string_literal: true

module Lunixi # rubocop:disable Metrics/ModuleLength -- one constant group per catalog value set
  # Identity (device and account-linking signals, agent verification, agent mandates and user confirmation keys) routes
  # (/api/v1/identity). The browser fingerprint SDK uses the publishable key (/identity/sdk/init), which is
  # not here. The agent routes accept an API key only (a dashboard session gets 403).

  # Body of analyze / analyze_sync; the nested objects are forwarded as given.
  IDENTITY_ANALYZE_FIELDS = %w[subjectType subjectId productContext integrationMode customer device session source account metadata
                               paymentId requestNonce telemetry].freeze

  # Body of agents.verify. The idempotency key travels in the body (idempotencyKey), not as an
  # Idempotency-Key header.
  IDENTITY_AGENT_VERIFY_FIELDS = %w[agentProof surface idempotencyKey mandateId amount currency subjectRef context consume reserve
                                    reserveTtlSeconds action argumentsDigest sessionToken include].freeze
  # include of agents.verify: optional answer blocks. trust names the trust layers separately; agentHistory gives
  # facts about the agent publisher at your account. Without include the answer is unchanged.
  IDENTITY_AGENT_VERIFY_INCLUDE_VALUES = %w[trust agentHistory].freeze
  # trust of agents.verify (include: ['trust']). The layers are never combined into a score or a verdict:
  # "verified" means the publisher's signature checked out, not that the agent is trustworthy.
  IDENTITY_AGENT_TRUST_FIELDS = %w[publisher session bodyBound userConfirmed history].freeze
  # trust.publisher: the publisher signature verified, was not verified, or failed.
  IDENTITY_AGENT_TRUST_PUBLISHER_STATES = %w[verified unverified failed].freeze
  # trust.session.status: a session lookup status, not_presented (no sessionToken sent) or, when opening a
  # session, active / not_opened.
  IDENTITY_AGENT_TRUST_SESSION_STATUSES = %w[active ended expired not_found not_presented not_opened].freeze
  # agentHistory of agents.verify (include: ['agentHistory']): facts about the agent publisher at your account,
  # this call excluded. Numbers and timestamps only, no score; nil when the publisher is not known.
  IDENTITY_AGENT_HISTORY_FIELDS = %w[issuerId firstSeenAt lastSeenAt last24h last30d windowCapped].freeze
  # Answer of agents.get_issuer_history: the agentHistory members plus the signing key filter, mandate refusals
  # by reason, invalid confirmations and ended sessions by end reason (last 24 hours and 30 days).
  IDENTITY_AGENT_ISSUER_HISTORY_FIELDS = %w[issuerId firstSeenAt lastSeenAt last24h last30d windowCapped keyId mandateRefusals
                                            invalidConfirmations sessionsEnded computedAt].freeze
  # context of agents.verify.
  IDENTITY_AGENT_VERIFY_CONTEXT_FIELDS = %w[toolName productContext recipientRef accountRef lookbackDays instrumentRef institutionRef].freeze
  # agentProof.httpSignature of agents.verify: the agent's signature headers and the request components they
  # cover, forwarded exactly as they reached your server. contentDigest is the request's Content-Digest header;
  # bodyDigest the digest you computed over the body you received (IdentityAgents.content_digest).
  IDENTITY_AGENT_HTTP_SIGNATURE_FIELDS = %w[signature signatureInput signatureAgent method authority path query contentDigest
                                            bodyDigest].freeze
  # Body of agents.commit_reservation (the reservation id is in the path). confirmation is the user's passkey
  # assertion when the reservation needs the user's confirmation. currency, action, recipientRef and agentKeyId are
  # optional; each one sent must match the hold (the context the user confirmed), otherwise the hold stays open and
  # the outcome names the mismatch.
  IDENTITY_AGENT_RESERVATION_COMMIT_FIELDS = %w[amount argumentsDigest idempotencyKey confirmation currency action recipientRef
                                                agentKeyId].freeze
  # Body of agents.create_reservation_confirmation_challenge (optional): the recipient as you show it to the user,
  # masked by you (1-128 characters, at most 6 digits). It comes back in statement.recipient and is not stored.
  IDENTITY_AGENT_RESERVATION_CHALLENGE_FIELDS = %w[recipientDisplay].freeze
  # recipientDisplay: at most this many characters (after trimming).
  IDENTITY_AGENT_RECIPIENT_DISPLAY_MAX_LENGTH = 128
  # recipientDisplay: at most this many digits (an unmasked account, card or phone number is refused).
  IDENTITY_AGENT_RECIPIENT_DISPLAY_MAX_DIGITS = 6
  # context of a reservation confirmation challenge: what the challenge is derived from. recipientHash only when the
  # hold carries a recipient; every other member is always present (nil when the hold has no value). See
  # ConfirmationChallenge.verify.
  IDENTITY_AGENT_CONFIRMATION_CONTEXT_FIELDS = %w[typ v mandateId reservationId action amount currency recipientHash
                                                  argumentsDigest agentIssuerId agentKeyId expiresAt].freeze
  # context.typ of a reservation confirmation challenge.
  IDENTITY_AGENT_CONFIRMATION_CONTEXT_TYPE = 'agent_confirmation_context'
  # context.v the SDK verifies.
  IDENTITY_AGENT_CONFIRMATION_CONTEXT_VERSION = 1
  # statement of a reservation confirmation challenge: show it to the user exactly as returned BEFORE the passkey
  # prompt. recipient only when you sent recipientDisplay.
  IDENTITY_AGENT_CONFIRMATION_STATEMENT_FIELDS = %w[action amount currency recipient agentPublisher].freeze
  # Body of agents.release_reservation (the reservation id is in the path).
  IDENTITY_AGENT_RESERVATION_RELEASE_FIELDS = %w[idempotencyKey].freeze
  # Body of agents.confirm_reservation (the reservation id is in the path): the user's passkey assertion and the
  # idempotency key.
  IDENTITY_AGENT_RESERVATION_CONFIRM_FIELDS = %w[confirmation idempotencyKey].freeze
  # Body of agents.open_session. agentProof, surface, mandateId, subjectRef and idempotencyKey are required.
  IDENTITY_AGENT_SESSION_OPEN_FIELDS = %w[agentProof surface mandateId subjectRef idempotencyKey ttlSeconds idleTimeoutSeconds
                                          context].freeze
  # context of agents.open_session.
  IDENTITY_AGENT_SESSION_OPEN_CONTEXT_FIELDS = %w[toolName].freeze
  # Body of agents.introspect_session.
  IDENTITY_AGENT_SESSION_INTROSPECT_FIELDS = %w[sessionToken agentProof].freeze
  # Body of agents.refresh_session (the session id is in the path).
  IDENTITY_AGENT_SESSION_REFRESH_FIELDS = %w[idempotencyKey ttlSeconds].freeze
  # Body of agents.end_session (the session id is in the path).
  IDENTITY_AGENT_SESSION_END_FIELDS = %w[endReason].freeze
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
                                            confirmationAbove integrity delegation confirmation].freeze
  # limits of a mandate. perTransactionMax, totalMax and currency go together; all three (or limits itself) may
  # be left out only when actions lists catalog actions that carry no amount: a no-money mandate, which refuses
  # every use with an amount (amount_not_allowed) and reads back the three as nil.
  IDENTITY_AGENT_MANDATE_LIMITS_FIELDS = %w[perTransactionMax totalMax currency maxCount].freeze
  # delegation of a mandate. With allowed true the mandate's agent may let another publisher's agent act under a
  # narrower delegated mandate (agent_mandates.create_delegation); maxDepth (1-3, required then) is the deepest the
  # chain may go (the root is depth 0).
  IDENTITY_AGENT_MANDATE_DELEGATION_FIELDS = %w[allowed maxDepth].freeze
  # delegation.maxDepth: smallest and largest value.
  IDENTITY_AGENT_DELEGATION_MIN_DEPTH = 1
  IDENTITY_AGENT_DELEGATION_MAX_DEPTH = 3
  # Body of agent_mandates.create_delegation: the create fields without confirmation, plus the delegating agent's
  # agentProof and an idempotencyKey (both required).
  IDENTITY_AGENT_DELEGATION_CREATE_FIELDS = %w[subject agent limits scope validFrom validUntil actions tools audience velocity
                                               confirmationAbove integrity delegation agentProof idempotencyKey].freeze
  # details.reason of HTTP 400 identity.agent_mandate.delegation_refused (details.field names the body field).
  IDENTITY_AGENT_DELEGATION_REFUSAL_REASONS = %w[not_subset exceeds_parent looser_than_parent currency_mismatch before_parent
                                                 after_parent differs_from_parent not_allowed exceeds_max_depth same_issuer
                                                 subject_mismatch parent_not_active agent_operations_suspended issuer_inactive
                                                 issuer_not_registered issuer_mismatch not_supported].freeze
  # Members of one link of agent_mandates.get_chain (ancestors, children).
  IDENTITY_AGENT_MANDATE_CHAIN_LINK_FIELDS = %w[id depth status agentIssuerId delegatedByIssuerId validUntil].freeze
  # Body of agent_mandates.revoke_all: exactly one of subjectRef or issuerId, plus an optional reason.
  IDENTITY_AGENT_REVOKE_ALL_FIELDS = %w[subjectRef issuerId reason].freeze
  # Body of agent_mandates.search: subjectRef (required; your customer id, sent in the body and never in a URL),
  # status, issuerId, limit, cursor.
  IDENTITY_AGENT_MANDATE_SEARCH_FIELDS = %w[subjectRef status issuerId limit cursor].freeze
  # selector of the agent_mandates.revoke_all answer.
  IDENTITY_AGENT_REVOKE_ALL_SELECTORS = %w[subject issuer].freeze
  # Answer of agent_mandates.revoke_all.
  IDENTITY_AGENT_REVOKE_ALL_RESULT_FIELDS = %w[selector mandatesRevoked alreadyRevoked reservationsReleased sessionsEnded processed
                                               hasMore batchLimit].freeze
  # Most mandates one agent_mandates.revoke_all call handles; repeat while hasMore.
  IDENTITY_AGENT_REVOKE_ALL_BATCH_LIMIT = 500
  # Body of agents.set_emergency_stop: suspended, reason (required when turning the stop on).
  IDENTITY_AGENT_EMERGENCY_STOP_FIELDS = %w[suspended reason].freeze
  # Body of agents.add_endpoint_domain.
  IDENTITY_AGENT_ENDPOINT_DOMAIN_FIELDS = %w[domain].freeze
  # Most agent endpoint domains one account can register.
  IDENTITY_AGENT_ENDPOINT_DOMAIN_MAX = 50
  # details.reason of HTTP 400 identity.agent_endpoint_domain.invalid_input.
  IDENTITY_AGENT_ENDPOINT_DOMAIN_REJECTIONS = %w[required too_long scheme_not_allowed path_not_allowed wildcard_not_allowed
                                                 userinfo_not_allowed whitespace_not_allowed ip_literal_not_allowed invalid_port
                                                 invalid_hostname].freeze
  # status of a publisher directory entry.
  IDENTITY_AGENT_PUBLISHER_DIRECTORY_STATUSES = %w[listed suspended].freeze
  # Members of one publisher directory entry.
  IDENTITY_AGENT_PUBLISHER_DIRECTORY_ENTRY_FIELDS = %w[directoryId displayName issuerId signatureAgent keyDirectoryUrl status enabled
                                                       issuerStatus updatedAt].freeze
  # One entry of a mandate's actions. requireBodyBound overrides the mandate's integrity.requireBodyBound.
  IDENTITY_AGENT_MANDATE_ACTION_FIELDS = %w[code attributes limits requiresConfirmation requireBodyBound].freeze
  # integrity of a mandate. With requireBodyBound true the mandate is neither debited nor held for an agent call whose
  # signature does not cover the request body (reason body_not_bound). Without integrity the mandate asks for nothing.
  IDENTITY_AGENT_MANDATE_INTEGRITY_FIELDS = %w[requireBodyBound].freeze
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
                                           velocity_count_limit confirmation_required body_not_bound agent_operations_suspended
                                           issuer_inactive parent_not_active amount_not_allowed].freeze
  # mandateConsumption.skippedReason (and mandateReservation.skippedReason): why the mandate was not debited or
  # held. session_not_active and session_binding_mismatch answer a verify call with sessionToken; session_limit and
  # catalog_version_unsupported answer agents.open_session (also as session.reason).
  IDENTITY_AGENT_CONSUMPTION_SKIP_REASONS = %w[consume_not_requested mandate_not_provided agent_not_verified subject_ref_missing
                                               replay_unprotected session_not_active session_binding_mismatch session_limit
                                               catalog_version_unsupported agent_operations_suspended].freeze
  # outcome of agents.commit_reservation / confirm_reservation / release_reservation. confirmation_required and
  # confirmation_invalid leave the hold open (confirmationReason carries the reason of confirmation_invalid);
  # confirmed (confirm_reservation) records the user's confirmation and the hold stays reserved. currency_mismatch,
  # action_mismatch, recipient_mismatch and agent_key_mismatch answer a commit that sent that field with another value
  # than the hold's; the hold stays open.
  IDENTITY_AGENT_RESERVATION_OUTCOMES = %w[committed released reservation_expired reservation_committed reservation_released
                                           amount_mismatch arguments_mismatch confirmation_required confirmation_invalid
                                           confirmed currency_mismatch action_mismatch recipient_mismatch
                                           agent_key_mismatch agent_operations_suspended issuer_inactive parent_not_active].freeze
  # releaseReason of a hold. mandate_revoked: the mandate (or an ancestor) was revoked, which releases its open
  # holds at once.
  IDENTITY_AGENT_RESERVATION_RELEASE_REASONS = %w[requested expired subject_erased mandate_revoked].freeze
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
                                                  confirmation_required session_not_active session_binding_mismatch
                                                  body_not_bound agent_operations_suspended].freeze
  # Stored status of an agent session (status filter of agent_mandates.list_sessions). An active session past its
  # expiry or idle timeout reads expired.
  IDENTITY_AGENT_SESSION_STATUSES = %w[active ended expired].freeze
  # session.status of agents.introspect_session and of agents.verify with sessionToken: the stored status, or
  # not_found (an unknown token and another merchant's token get the same answer).
  IDENTITY_AGENT_SESSION_LOOKUP_STATUSES = %w[active ended expired not_found].freeze
  # endReason of an agent session.
  IDENTITY_AGENT_SESSION_END_REASONS = %w[logout mandate_revoked subject_erased expired idle_timeout ended_by_merchant].freeze
  # endReason you can send to agents.end_session (default logout).
  IDENTITY_AGENT_SESSION_REQUESTED_END_REASONS = %w[logout ended_by_merchant].freeze
  # session.binding: whether the agent that signed this call opened the session. matched only for a verified,
  # replay-protected signature of the same publisher and signing key.
  IDENTITY_AGENT_SESSION_BINDINGS = %w[matched issuer_mismatch key_mismatch proof_failed proof_missing].freeze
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
  IDENTITY_AGENT_ACTION_CATALOG_VERSION = 2
  # Action families of catalog version 2 (auth since version 2).
  IDENTITY_AGENT_ACTION_FAMILIES = %w[account transfer payee card payment wallet loan investment insurance open_banking commercial
                                      profile support auth].freeze
  # Action codes of catalog version 2, each <family>.<type>. Version 2 added the auth family (agent sessions); a
  # mandate created with version 1 treats those codes as outside the catalog and cannot open sessions. The list is
  # not closed: an unknown <family>.<type> code and custom:<name> are accepted too (the server treats them with the
  # most cautious attributes unless the mandate gives its own).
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
    auth.login auth.token_refresh auth.logout auth.signup auth.password_reset auth.session_list
  ].freeze
  # attributes.nature of an action outside the catalog. access (catalog version 2) is the nature of auth.login,
  # auth.token_refresh and auth.logout.
  IDENTITY_AGENT_ACTION_NATURES = %w[money_movement commitment setting_change data_read access].freeze
  # attributes.limitForms of an action outside the catalog.
  IDENTITY_AGENT_ACTION_LIMIT_FORMS = %w[amount count data_scope allow_list].freeze
  # attributes.risk of an action outside the catalog.
  IDENTITY_AGENT_ACTION_RISKS = %w[low medium high].freeze

  # Error codes of the agent routes (ApiError#code). MANDATE_NOT_FOUND, RESERVATION_NOT_FOUND,
  # CONFIRMATION_KEY_NOT_FOUND, VERIFICATION_NOT_FOUND and SESSION_NOT_FOUND arrive as HTTP 404; the SDK raises them as an ApiError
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
    RECEIPT_NOT_FOUND = 'identity.agent_mandate.receipt_not_found'
    CONFIRMATION_KEY_INVALID_INPUT = 'identity.agent_confirmation_key.invalid_input'
    CONFIRMATION_KEY_ALREADY_REGISTERED = 'identity.agent_confirmation_key.already_registered'
    CONFIRMATION_KEY_RP_ID_NOT_REGISTERED = 'identity.agent_confirmation_key.rp_id_not_registered'
    CONFIRMATION_KEY_NOT_FOUND = 'identity.agent_confirmation_key.not_found'
    CONFIRMATION_KEY_INVALID_CURSOR = 'identity.agent_confirmation_key.invalid_cursor'
    CONFIRMATION_KEY_INVALID_STATUS_FILTER = 'identity.agent_confirmation_key.invalid_status_filter'
    VERIFICATION_INVALID_FILTER = 'identity.agent_verification.invalid_filter'
    VERIFICATION_INVALID_CURSOR = 'identity.agent_verification.invalid_cursor'
    VERIFICATION_NOT_FOUND = 'identity.agent_verification.not_found'
    SESSION_INVALID_INPUT = 'identity.agent_session.invalid_input'
    SESSION_INVALID_PAYLOAD = 'identity.agent_session.invalid_payload'
    SESSION_INVALID_TOKEN = 'identity.agent_session.invalid_token'
    SESSION_NOT_FOUND = 'identity.agent_session.not_found'
    SESSION_UNAVAILABLE = 'identity.agent_session.unavailable'
    SESSION_INVALID_CURSOR = 'identity.agent_session.invalid_cursor'
    SESSION_INVALID_STATUS_FILTER = 'identity.agent_session.invalid_status_filter'
    MANDATE_DELEGATION_REFUSED = 'identity.agent_mandate.delegation_refused'
    POLICY_INVALID_INPUT = 'identity.agent_policy.invalid_input'
    HISTORY_INVALID_INPUT = 'identity.agent_history.invalid_input'
    HISTORY_ISSUER_NOT_FOUND = 'identity.agent_history.issuer_not_found'
    REGISTRY_INVALID_INPUT = 'identity.agent_registry.invalid_input'
    ENDPOINT_DOMAIN_INVALID_INPUT = 'identity.agent_endpoint_domain.invalid_input'
    ENDPOINT_DOMAIN_LIMIT_REACHED = 'identity.agent_endpoint_domain.limit_reached'
    ENDPOINT_DOMAIN_NOT_FOUND = 'identity.agent_endpoint_domain.not_found'
    PUBLISHER_DIRECTORY_INVALID_INPUT = 'identity.agent_publisher_directory.invalid_input'
    PUBLISHER_DIRECTORY_NOT_FOUND = 'identity.agent_publisher_directory.not_found'
    PUBLISHER_DIRECTORY_NOT_ENABLED = 'identity.agent_publisher_directory.not_enabled'
    PUBLISHER_DIRECTORY_ENTRY_SUSPENDED = 'identity.agent_publisher_directory.entry_suspended'
    PUBLISHER_DIRECTORY_ISSUER_CONFLICT = 'identity.agent_publisher_directory.issuer_conflict'
  end

  identity_live = '/api/v1/identity/live-sessions'
  identity_agents = '/api/v1/identity/agents'
  identity_mandates = '/api/v1/identity/agent-mandates'
  identity_confirmation_keys = '/api/v1/identity/agent-confirmation-keys'
  mandate_create_required = %w[subject agent validUntil]
  mandate_create_optional = %w[limits scope validFrom actions tools audience velocity confirmationAbove integrity delegation]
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
                                                                                  reserveTtlSeconds action argumentsDigest sessionToken include]),
    'commitAgentReservation' => route.call('POST', "#{identity_agents}/reservations/:reservationId/commit",
                                           required: %w[idempotencyKey],
                                           optional: %w[amount argumentsDigest confirmation currency action recipientRef agentKeyId]),
    'confirmAgentReservation' => route.call('POST', "#{identity_agents}/reservations/:reservationId/confirm",
                                            required: IDENTITY_AGENT_RESERVATION_CONFIRM_FIELDS),
    'releaseAgentReservation' => route.call('POST', "#{identity_agents}/reservations/:reservationId/release",
                                            required: %w[idempotencyKey]),
    'createAgentReservationConfirmationChallenge' => route.call('POST', "#{identity_agents}/reservations/:reservationId/confirmation-challenge",
                                                                optional: %w[recipientDisplay], optional_body: true),
    'getAgentReservationReceipt' => route.call('GET', "#{identity_agents}/reservations/:reservationId/receipt"),
    'listAgentVerifications' => route.call('GET', "#{identity_agents}/verifications",
                                           query: %w[limit cursor classification mandateId action recommendation sessionId createdFrom
                                                     createdTo]),
    'getAgentVerification' => route.call('GET', "#{identity_agents}/verifications/:verificationId"),
    'getAgentPolicy' => route.call('GET', "#{identity_agents}/policy"),
    'getAgentEmergencyStop' => route.call('GET', "#{identity_agents}/policy/emergency-stop"),
    'setAgentEmergencyStop' => route.call('PUT', "#{identity_agents}/policy/emergency-stop", required: %w[suspended], optional: %w[reason]),
    'getAgentIssuerHistory' => route.call('GET', "#{identity_agents}/issuers/:issuerId/history", query: %w[keyId]),
    'listAgentEndpointDomains' => route.call('GET', "#{identity_agents}/endpoint-domains"),
    'addAgentEndpointDomain' => route.call('POST', "#{identity_agents}/endpoint-domains", required: %w[domain]),
    'removeAgentEndpointDomain' => route.call('DELETE', "#{identity_agents}/endpoint-domains/:domainId"),
    'listAgentPublisherDirectory' => route.call('GET', "#{identity_agents}/publisher-directory"),
    'enableAgentPublisherDirectoryEntry' => route.call('POST', "#{identity_agents}/publisher-directory/:directoryId/enable"),
    'disableAgentPublisherDirectoryEntry' => route.call('DELETE', "#{identity_agents}/publisher-directory/:directoryId"),
    'openAgentSession' => route.call('POST', "#{identity_agents}/sessions",
                                     required: %w[agentProof surface mandateId subjectRef idempotencyKey],
                                     optional: %w[ttlSeconds idleTimeoutSeconds context]),
    'introspectAgentSession' => route.call('POST', "#{identity_agents}/sessions/introspect", required: %w[sessionToken],
                                                                                             optional: %w[agentProof]),
    'refreshAgentSession' => route.call('POST', "#{identity_agents}/sessions/:sessionId/refresh", required: %w[idempotencyKey],
                                                                                                  optional: %w[ttlSeconds]),
    'endAgentSession' => route.call('POST', "#{identity_agents}/sessions/:sessionId/end", optional: %w[endReason]),
    'createAgentMandate' => route.call('POST', identity_mandates, required: mandate_create_required,
                                                                  optional: mandate_create_optional + %w[confirmation]),
    'createAgentMandateConfirmationChallenge' => route.call('POST', "#{identity_mandates}/confirmation-challenges",
                                                            required: mandate_create_required, optional: mandate_create_optional),
    'revokeAllAgentMandates' => route.call('POST', "#{identity_mandates}/revoke-all", optional: %w[subjectRef issuerId reason]),
    'searchAgentMandates' => route.call('POST', "#{identity_mandates}/search",
                                        required: %w[subjectRef], optional: %w[status issuerId limit cursor]),
    'createAgentMandateDelegation' => route.call('POST', "#{identity_mandates}/:mandateId/delegations",
                                                 required: mandate_create_required + %w[agentProof idempotencyKey],
                                                 optional: mandate_create_optional),
    'getAgentMandateChain' => route.call('GET', "#{identity_mandates}/:mandateId/chain"),
    'getAgentMandate' => route.call('GET', "#{identity_mandates}/:mandateId"),
    'listAgentMandates' => route.call('GET', identity_mandates, query: %w[limit cursor status parentMandateId]),
    'listAgentMandateReservations' => route.call('GET', "#{identity_mandates}/:mandateId/reservations", query: %w[limit cursor status]),
    'listAgentMandateSessions' => route.call('GET', "#{identity_mandates}/:mandateId/sessions", query: %w[limit cursor status]),
    'revokeAgentMandate' => route.call('POST', "#{identity_mandates}/:mandateId/revoke", optional: %w[reason]),
    'registerAgentConfirmationKey' => route.call('POST', identity_confirmation_keys, required: IDENTITY_AGENT_CONFIRMATION_KEY_REGISTER_FIELDS),
    'listAgentConfirmationKeys' => route.call('POST', "#{identity_confirmation_keys}/query", required: %w[subject],
                                                                                             optional: %w[status limit cursor]),
    'revokeAgentConfirmationKey' => route.call('POST', "#{identity_confirmation_keys}/:keyId/revoke")
  }.freeze
end
