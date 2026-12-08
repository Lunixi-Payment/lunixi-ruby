# frozen_string_literal: true

require 'base64'
require 'digest'

module Lunixi
  # Answer reading of the agent routes. A mandate or reservation that is not found is answered with HTTP 404
  # (code identity.agent_mandate.not_found or identity.agent_mandate.reservation_not_found), which the
  # transport raises as an ApiError. An envelope with success: false under HTTP 200 is still tolerated: it is
  # raised as an ApiError with meta.statusCode and the code instead of returning an empty value (Node
  # rejectFailure). Not a public API.
  module IdentityAgentResponse
    module_function

    def reject_failure!(response)
      return response unless response.is_a?(Hash) && response['success'] == false

      meta = response['meta'].is_a?(Hash) ? response['meta'] : {}
      status = meta['statusCode'].is_a?(Integer) ? meta['statusCode'] : 0
      message = response['message'].is_a?(String) && !response['message'].empty? ? response['message'] : 'Identity request failed.'
      raise ApiError.new(status: status, code: response['code'], request_id: response['requestId'], message: message)
    end

    def data!(response)
      RouteResponse.unwrap(reject_failure!(response))
    end
  end

  # Agent verification without a browser (POST /api/v1/identity/agents/verify, client.identity.agents). Call
  # it from your server with your API key.
  #
  # The answer is evidence, not an allow / deny decision, and it never starts a payment: your own rule
  # decides. An agent that could not be verified is an answer (agent.classification verification_failed or
  # none), not an error.
  #
  # With reserve: true the amount (or count) is held instead of debited: confirm the hold with
  # commit_reservation once your tool succeeded, give it back with release_reservation when it failed or your
  # own rule refused. A hold that is neither committed nor released is given back when it expires.
  #
  # When you chose an agent policy in the panel, the answer also carries recommendation (allow, deny or
  # require_confirmation with reason codes). It is advice about the agent's call, not a payment or fraud
  # decision: Lunixi never acts on it and your own rule still decides.
  class IdentityAgents
    # The argumentsDigest of a tool call's arguments: "sha256:" + lowercase hex SHA-256 of the canonical JSON
    # of value (RFC 8785, integers only; Symbol keys count as their String). A Float that is not a whole
    # number, an integer beyond +-9007199254740991 or another type raises ConfigurationError: pass amounts and
    # decimals as strings.
    def self.arguments_digest(value)
      IdentityArgumentsDigest.digest(value)
    end

    # The digest of a request body you received, in Content-Digest syntax: "sha-256=:" + base64 of SHA-256
    # over the body bytes + ":". Send it as agentProof.httpSignature.bodyDigest next to the agent's own
    # Content-Digest header (contentDigest). A String is hashed as its UTF-8 bytes: a binary (ASCII-8BIT), UTF-8
    # or US-ASCII String as the bytes it holds, a String in another encoding after conversion to UTF-8. Call it
    # with the raw body exactly as it arrived, before any JSON parsing. Anything else raises ConfigurationError.
    def self.content_digest(body)
      raise ConfigurationError, 'content_digest body must be a String.' unless body.is_a?(String)

      bytes = [Encoding::BINARY, Encoding::UTF_8, Encoding::US_ASCII].include?(body.encoding) ? body.b : body.encode(Encoding::UTF_8).b
      "sha-256=:#{Base64.strict_encode64(Digest::SHA256.digest(bytes))}:"
    rescue EncodingError
      raise ConfigurationError, 'content_digest body cannot be converted to UTF-8.'
    end

    # true when a reservation confirmation challenge is derived from its context (Lunixi::ConfirmationChallenge.verify).
    def self.verify_confirmation_challenge(answer)
      ConfirmationChallenge.verify(answer)
    end

    def initialize(routes)
      @routes = routes
    end

    # Same as Lunixi::IdentityAgents.arguments_digest.
    def arguments_digest(value)
      self.class.arguments_digest(value)
    end

    # Same as Lunixi::IdentityAgents.content_digest.
    def content_digest(body)
      self.class.content_digest(body)
    end

    # Verifies the agent proof that reached your server and checks (optionally debits) an agent mandate.
    # request: { agentProof: { httpSignature: { signature, signatureInput, signatureAgent, method, authority,
    # path, query?, contentDigest?, bodyDigest? } } (or none), surface: 'api' | 'mcp', idempotencyKey, mandateId?,
    # amount?, currency?,
    # subjectRef?, context?: { toolName?, productContext?, recipientRef?, accountRef?, lookbackDays?,
    # instrumentRef?, institutionRef? }, consume?, reserve?, reserveTtlSeconds?, action?, argumentsDigest?,
    # sessionToken? } (snake_case keys work too). mandateId needs amount unless action is given (actions that move no money);
    # reserve and consume cannot both be true; reserveTtlSeconds (10-900, default 300) only with reserve.
    # Only an HTTP message signature is accepted as proof; agentProof.botTrust is refused before sending. The
    # idempotency key travels in the body: the same key for a retry of the same request returns the first
    # answer (replayed: true) and the mandate is not debited twice; the same key with another request is 409
    # identity.agent_verify.idempotency_conflict.
    #
    # contentDigest is the agent request's Content-Digest header as it arrived (at most 8192 characters);
    # bodyDigest is the digest you computed over the body you received (content_digest(body); sha-256 or
    # sha-512, at most 160 characters). The raw body is never sent.
    #
    # Returns { verificationId, snapshotId, surface, agent, mandateConsumption, mandateReservation?, action?,
    # proof, bodyBound, bodyDigestAlgorithm?, recommendation?, computedAt, expiresAt, replayed }.
    # mandateReservation (only with reserve) carries reservationId and expiresAt when the hold was made.
    # agent.mandate.userConfirmed is true when the mandate itself was confirmed with the user's passkey when
    # it was created (the debit or hold reports mandateUserConfirmed); it is not a confirmation of this use.
    # proof.token (the signed evidence) is present only when proof.verifiable is true. bodyBound is true when
    # the verified signature covers content-digest and that digest equals your bodyDigest (bodyDigestAlgorithm
    # then names the algorithm); when it is false agent.reasonCodes may carry one of
    # IDENTITY_AGENT_CONTENT_DIGEST_REASON_CODES. recommendation ({ decision, reasonCodes, policy, policyVersion,
    # wouldDecide?, wouldDecideReasonCodes? }) is present only when you chose an agent policy in the panel; a
    # hold made by this call stays held even when the decision is deny (release it yourself). A replay returns
    # the recommendation of the first answer.
    #
    # sessionToken is the agent session token (ags_...) the agent presented (see open_session). The answer then
    # carries session { status, binding? } (binding is absent when status is not_found) and the mandate is
    # neither debited nor held unless the session is active and was opened by the agent that signed this call
    # (skippedReason session_not_active / session_binding_mismatch).
    #
    # include (a list of trust and / or agentHistory) adds answer blocks; without it the answer is unchanged.
    # trust { publisher (verified, unverified, failed), session, bodyBound, userConfirmed, history } names each
    # trust layer separately: verified is not the same as trusted, and the layers are never combined into a score.
    # agentHistory { issuerId, firstSeenAt, lastSeenAt, last24h, last30d, windowCapped } (or nil) gives facts about
    # this publisher at your account (this call excluded), not a score. While your emergency stop is on nothing is
    # debited or held (skippedReason agent_operations_suspended) and a chosen policy recommends deny.
    def verify(request)
      body = IdentityAgentRequest.verify_body(request)
      IdentityAgentResponse.data!(@routes.call('verifyAgent', body: body))
    end

    # Confirms a hold made by verify with reserve: true (POST
    # /api/v1/identity/agents/reservations/:reservationId/commit). request: { amount?, argumentsDigest?,
    # idempotencyKey, confirmation?, currency?, action?, recipientRef?, agentKeyId? }; amount and argumentsDigest
    # must equal those of the hold. currency, action, recipientRef (hashed by the server, never stored) and
    # agentKeyId (the keyid of the agent call that runs the tool) are checked only when sent: each must match the
    # hold, the context the user confirmed (currency_mismatch, action_mismatch, recipient_mismatch,
    # agent_key_mismatch otherwise; the hold stays open). confirmation is
    # the user's passkey assertion for a challenge from create_reservation_confirmation_challenge: { type:
    # 'webauthn', challengeId, credentialId, clientDataJSON, authenticatorData, signature } (base64url as the
    # browser returned them). Returns { mandateId, reservationId, outcome, applied, replayed, reservationStatus,
    # status, consumedTotal, consumedCount, availableTotal, confirmationRequired?, userConfirmed,
    # confirmationReason? }: a hold that was not committed (expired, released, amount_mismatch,
    # arguments_mismatch, confirmation_required, confirmation_invalid) is an answer with applied false, not an
    # error. With confirmation_required (the mandate asks for the user's confirmation and none was sent) or
    # confirmation_invalid (confirmationReason, one of IDENTITY_AGENT_CONFIRMATION_REASON_CODES) the hold stays
    # open: ask for a new challenge and commit again. A hold already confirmed with confirm_reservation
    # needs no assertion. userConfirmed (always present) tells whether a verified user confirmation is recorded
    # on the hold. A reservation that is not found raises ApiError with status 404 and code
    # IdentityAgentErrorCode::RESERVATION_NOT_FOUND.
    def commit_reservation(reservation_id, request)
      params = { 'reservationId' => IdentityAgentRequest.reservation_id!(reservation_id) }
      body = IdentityAgentRequest.commit_body(request)
      IdentityAgentResponse.data!(@routes.call('commitAgentReservation', params: params, body: body))
    end

    # Verifies the user's passkey confirmation of a held amount before your tool runs (POST
    # /api/v1/identity/agents/reservations/:reservationId/confirm). request: { confirmation (required; the
    # assertion for a challenge from create_reservation_confirmation_challenge), idempotencyKey }. The
    # confirmation is recorded on the hold, which stays reserved: commit it later without an assertion once
    # your tool succeeded, or release it. Returns the step answer (as commit_reservation) with outcome
    # confirmed, or confirmation_invalid (confirmationReason), reservation_expired, reservation_committed or
    # reservation_released with applied false; a hold that is already confirmed answers confirmed with applied
    # false. userConfirmed is always present. A reservation that is not found raises ApiError with status 404
    # and code IdentityAgentErrorCode::RESERVATION_NOT_FOUND.
    def confirm_reservation(reservation_id, request)
      params = { 'reservationId' => IdentityAgentRequest.reservation_id!(reservation_id) }
      body = IdentityAgentRequest.confirm_body(request)
      IdentityAgentResponse.data!(@routes.call('confirmAgentReservation', params: params, body: body))
    end

    # Gives a hold back (POST /api/v1/identity/agents/reservations/:reservationId/release) when your tool failed
    # or your own rule refused. request: { idempotencyKey }. A committed hold is never reversed and an expired
    # one is already released: both are answers with applied false (outcome reservation_committed /
    # reservation_expired). A reservation that is not found raises ApiError with status 404.
    def release_reservation(reservation_id, request)
      params = { 'reservationId' => IdentityAgentRequest.reservation_id!(reservation_id) }
      body = IdentityAgentRequest.release_body(request)
      IdentityAgentResponse.data!(@routes.call('releaseAgentReservation', params: params, body: body))
    end

    # A single-use challenge for the user's passkey prompt (POST
    # /api/v1/identity/agents/reservations/:reservationId/confirmation-challenge), bound to this open hold; it
    # expires after 5 minutes (never after the hold). recipient_display (optional): the recipient as you show it,
    # masked by you (1-128 characters, at most 6 digits; refused before sending otherwise); it comes back in
    # statement.recipient and is not stored. Returns { challengeId, challenge, purpose, expiresAt, serverNonce,
    # contextDigest, context, statement }. The challenge is derived: challenge = base64url(SHA-256(serverNonce bytes
    # || contextDigest bytes)), contextDigest = SHA-256 of the canonical JSON of context; check it with
    # Lunixi::ConfirmationChallenge.verify. Show statement ({ action, amount, currency, recipient?, agentPublisher })
    # to the user exactly as returned BEFORE the passkey prompt, then pass challenge (base64url) to the prompt and
    # send the assertion to confirm_reservation (or as confirmation of commit_reservation). A hold that is no
    # longer open raises ApiError with status 409 and code IdentityAgentErrorCode::RESERVATION_NOT_OPEN; one
    # that is not found, status 404 and IdentityAgentErrorCode::RESERVATION_NOT_FOUND.
    def create_reservation_confirmation_challenge(reservation_id, recipient_display: nil)
      params = { 'reservationId' => IdentityAgentRequest.reservation_id!(reservation_id) }
      body = IdentityAgentRequest.challenge_body(recipient_display.nil? ? nil : { 'recipientDisplay' => recipient_display })
      options = body.nil? ? { params: params } : { params: params, body: body }
      IdentityAgentResponse.data!(@routes.call('createAgentReservationConfirmationChallenge', **options))
    end

    # The transaction receipt of a committed hold (GET /api/v1/identity/agents/reservations/:reservationId/receipt):
    # { reservationId, mandateId, receipt, receiptDigest, signingAlg, verifiable, receiptJws?, signingKid?, createdAt,
    # subjectErasedAt? }. receipt (nil after the customer's data was erased; the digest and the times stay) holds
    # agentVerification, reservation, confirmation (or nil) and committedAt, never a raw signature, recipient or
    # credential; receiptDigest is the SHA-256 (hex) of its canonical JSON; receiptJws and signingKid only when
    # verifiable is true. A hold that is not found raises ApiError 404 IdentityAgentErrorCode::RESERVATION_NOT_FOUND;
    # one without a receipt (not committed) 404 IdentityAgentErrorCode::RECEIPT_NOT_FOUND.
    def get_reservation_receipt(reservation_id)
      params = { 'reservationId' => IdentityAgentRequest.reservation_id!(reservation_id) }
      IdentityAgentResponse.data!(@routes.call('getAgentReservationReceipt', params: params))
    end

    # Opens an agent session (POST /api/v1/identity/agents/sessions): the agent logs in with the user's mandate
    # instead of the user's password. request: { agentProof (the signature of the agent's login request,
    # replay-protected, as for verify), surface: 'api' | 'mcp', mandateId, subjectRef, idempotencyKey,
    # ttlSeconds? (60-86400, default 900), idleTimeoutSeconds? (60-3600), context?: { toolName? } } (snake_case
    # keys work too). The mandate must allow auth.login (action catalog version 2); one login is debited.
    #
    # Returns the evidence of verify (verificationId, agent, recommendation?, replayed, ...) plus session:
    # { opened: true, id, mandateId, token, tokenReturned: true, expiresAt, idleExpiresAt } or { opened: false,
    # reason } (session_limit, catalog_version_unsupported, a skip or mandate reason). Let the agent in only
    # when session['opened'] is true, not on a successful HTTP status.
    #
    # session['token'] is a secret returned ONCE: keep it on your server side, never log it and never put it in
    # a URL. A retry with the same idempotencyKey returns the same session id with tokenReturned false and no
    # token.
    def open_session(request)
      body = IdentityAgentRequest.open_session_body(request)
      IdentityAgentResponse.data!(@routes.call('openAgentSession', body: body))
    end

    # Is the session still valid, and does it belong to this agent? (POST
    # /api/v1/identity/agents/sessions/introspect). request: { sessionToken, agentProof? (the signature of the
    # agent's current call) }. Returns { session: { status (active, ended, expired, not_found), id?, mandateId?,
    # expiresAt?, idleExpiresAt?, endReason?, binding? }, recommendation?, checkedAt }. binding (matched,
    # issuer_mismatch, key_mismatch, proof_failed, proof_missing) is present only with agentProof and a found
    # session. An unknown token and another merchant's token both answer not_found. A malformed token raises
    # ConfigurationError naming the field, never the token.
    def introspect_session(request)
      body = IdentityAgentRequest.introspect_session_body(request)
      IdentityAgentResponse.data!(@routes.call('introspectAgentSession', body: body))
    end

    # Extends an active session within the mandate's validity (POST
    # /api/v1/identity/agents/sessions/:sessionId/refresh); the token does not change. request: { idempotencyKey,
    # ttlSeconds? (60-86400; the opening lifetime when not given) }. The mandate must allow auth.token_refresh
    # (one use is debited). Returns { refreshed, replayed, reason?, session }: not refreshed is refreshed false
    # with reason, not an error. A session that is not found raises ApiError with status 404 and code
    # IdentityAgentErrorCode::SESSION_NOT_FOUND.
    def refresh_session(session_id, request)
      params = { 'sessionId' => IdentityAgentRequest.session_id!(session_id) }
      body = IdentityAgentRequest.refresh_session_body(request)
      IdentityAgentResponse.data!(@routes.call('refreshAgentSession', params: params, body: body))
    end

    # Ends a session at once (POST /api/v1/identity/agents/sessions/:sessionId/end). end_reason: logout (the
    # default) or ended_by_merchant. Idempotent: returns { ended, session }, ended false when the session was
    # already over. A session that is not found raises ApiError with status 404 and code
    # IdentityAgentErrorCode::SESSION_NOT_FOUND.
    def end_session(session_id, end_reason: nil)
      params = { 'sessionId' => IdentityAgentRequest.session_id!(session_id) }
      IdentityAgentResponse.data!(@routes.call('endAgentSession', params: params, body: IdentityAgentRequest.end_session_body(end_reason)))
    end

    # The durable record of your agent verifications, newest first (a Lunixi::ListPage). Filters: limit (1-100),
    # cursor (send next_cursor back unchanged), classification (IDENTITY_AGENT_CLASSIFICATIONS), mandateId,
    # action, recommendation (IDENTITY_AGENT_RECOMMENDATION_DECISIONS), sessionId, createdFrom / createdTo (a Time or an
    # ISO 8601 String, both inclusive). A record carries no raw signature, customer reference or body digest.
    def list_verifications(**filters)
      query = IdentityAgentRequest.verification_list_query(filters)
      response = IdentityAgentResponse.reject_failure!(@routes.call('listAgentVerifications', query: query))
      RouteResponse.cursor_page(response)
    end

    # One verification record by the verificationId of the verify answer. Not found (or another merchant's)
    # raises ApiError with status 404 and code IdentityAgentErrorCode::VERIFICATION_NOT_FOUND.
    def get_verification(verification_id)
      params = { 'verificationId' => IdentityAgentRequest.verification_id!(verification_id) }
      IdentityAgentResponse.data!(@routes.call('getAgentVerification', params: params))
    end

    # The agent policy you chose in the panel: { policy: { preset, version, changedBy, changedAt } or nil,
    # history: [...] (newest first) }. policy is nil when none was chosen; verify then answers no
    # recommendation. Read only: the policy is changed in the panel.
    def get_policy # rubocop:disable Naming/AccessorMethodName -- catalog name getPolicy, same in every SDK
      IdentityAgentResponse.data!(@routes.call('getAgentPolicy'))
    end

    # The agent emergency stop of your account: { suspended, version, changedBy, changedAt, reason, history }
    # (history: recent changes, newest first). Never changed: suspended false, the other members nil, history
    # empty.
    def get_emergency_stop # rubocop:disable Naming/AccessorMethodName -- catalog name getEmergencyStop, same in every SDK
      IdentityAgentResponse.data!(@routes.call('getAgentEmergencyStop'))
    end

    # Turns the agent emergency stop on or off (PUT /api/v1/identity/agents/policy/emergency-stop). request:
    # { suspended, reason? } (reason, at most 256 characters, is required when turning it on). While on, no agent
    # debit, hold, confirmation, commit, session open or session refresh happens (agent_operations_suspended);
    # verify still returns evidence. Ending sessions, revoking mandates and releasing holds keep working. Returns
    # the stop view plus changed (false when it already was in that state).
    def set_emergency_stop(request) # rubocop:disable Naming/AccessorMethodName -- catalog name setEmergencyStop, same in every SDK
      body = IdentityAgentRequest.emergency_stop_body(request)
      IdentityAgentResponse.data!(@routes.call('setAgentEmergencyStop', body: body))
    end

    # Facts about one agent publisher registered for your account, not a score: { issuerId, keyId, firstSeenAt,
    # lastSeenAt, last24h, last30d, windowCapped, mandateRefusals, invalidConfirmations, sessionsEnded, computedAt }
    # (mandateRefusals and sessionsEnded count by reason). key_id: facts for that signing key only. A publisher
    # that is not registered raises ApiError with status 404 and code IdentityAgentErrorCode::HISTORY_ISSUER_NOT_FOUND.
    def get_issuer_history(issuer_id, key_id: nil)
      params = { 'issuerId' => IdentityAgentRequest.issuer_id!(issuer_id) }
      query = IdentityAgentRequest.issuer_history_query(key_id)
      IdentityAgentResponse.data!(@routes.call('getAgentIssuerHistory', params: params, query: query))
    end

    # The host names of your agent endpoints (MCP / API servers): { items: [{ id, domain, createdBy, createdAt }],
    # maxItems }. A verify signature whose @authority is one of them (or one of your identity SDK origins) is
    # accepted. Passkey origins are not affected.
    def list_endpoint_domains
      IdentityAgentResponse.data!(@routes.call('listAgentEndpointDomains'))
    end

    # Adds an agent endpoint domain. request: { domain } (a host name with an optional port; no scheme, path,
    # wildcard or IP address: refused before sending). Returns { added, domain }; a registered domain answers
    # added false. At most 50 per account: one more raises ApiError with status 409 and code
    # IdentityAgentErrorCode::ENDPOINT_DOMAIN_LIMIT_REACHED.
    def add_endpoint_domain(request)
      body = IdentityAgentRequest.endpoint_domain_body(request)
      IdentityAgentResponse.data!(@routes.call('addAgentEndpointDomain', body: body))
    end

    # Removes an agent endpoint domain (by its id). Returns { removed, domain }. Not found raises ApiError with
    # status 404 and code IdentityAgentErrorCode::ENDPOINT_DOMAIN_NOT_FOUND.
    def remove_endpoint_domain(domain_id)
      params = { 'domainId' => IdentityAgentRequest.endpoint_domain_id!(domain_id) }
      IdentityAgentResponse.data!(@routes.call('removeAgentEndpointDomain', params: params))
    end

    # The shared agent publisher directory kept by Lunixi: { items: [{ directoryId, displayName, issuerId,
    # signatureAgent, keyDirectoryUrl, status (listed, suspended), enabled, issuerStatus, updatedAt }] }.
    def list_publisher_directory
      IdentityAgentResponse.data!(@routes.call('listAgentPublisherDirectory'))
    end

    # Enables a directory publisher for your account. Returns { changed, entry }. Raises ApiError 404
    # PUBLISHER_DIRECTORY_NOT_FOUND, 409 PUBLISHER_DIRECTORY_ENTRY_SUSPENDED or 409 PUBLISHER_DIRECTORY_ISSUER_CONFLICT
    # (the same publisher registered manually).
    def enable_publisher_directory_entry(directory_id)
      params = { 'directoryId' => IdentityAgentRequest.directory_id!(directory_id) }
      IdentityAgentResponse.data!(@routes.call('enableAgentPublisherDirectoryEntry', params: params))
    end

    # Disables a directory publisher for your account (it becomes inactive). Returns { changed, directoryId }. An
    # entry your account did not enable raises ApiError 404 PUBLISHER_DIRECTORY_NOT_ENABLED.
    def disable_publisher_directory_entry(directory_id)
      params = { 'directoryId' => IdentityAgentRequest.directory_id!(directory_id) }
      IdentityAgentResponse.data!(@routes.call('disableAgentPublisherDirectoryEntry', params: params))
    end

    def inspect
      '#<Lunixi::IdentityAgents>'
    end
  end

  # Agent mandates (/api/v1/identity/agent-mandates, client.identity.agent_mandates).
  #
  # A mandate records what a user allowed an agent to do: for which customer (subject.id, stored only as a
  # keyed hash), which agent, the amount limits (minor-unit strings) and the validity window. It is evidence;
  # it does not start or stop a payment. Debiting happens through agents.verify with consume: true (or
  # reserve: true and agents.commit_reservation). Another
  # merchant's mandate answers as not found (ApiError, status 404, code identity.agent_mandate.not_found).
  #
  # A mandate view carries userConfirmation { method ('none' or 'passkey'), confirmed, confirmedAt?,
  # credentialIdHash? } (the last two only when confirmed). After the customer's data was erased, subject.hash
  # is nil and subjectErasedAt is set.
  class IdentityAgentMandates
    def initialize(routes)
      @routes = routes
    end

    # { subject: { type: 'account', id }, agent: { issuerId }, limits: { perTransactionMax,
    # totalMax, currency, maxCount? }, scope?: { productContexts?, recipientRefs? }, validFrom?, validUntil }
    # (a Time or an ISO 8601 String). Optional action scope: actions (1-50: { code, attributes?: { nature,
    # limitForms, risk, reversible }, limits?: { perTransactionMax, totalMax, maxCount, dataScope: { accountRefs,
    # lookbackDays }, allowList: { recipientRefs, instrumentRefs, institutionRefs } }, requiresConfirmation? }),
    # tools (1-50 names), audience, velocity (1-5: { windowSeconds, maxAmount?, maxCount? }) and
    # confirmationAbove (a minor-unit string, "0" valid); codes are IDENTITY_AGENT_ACTIONS, another
    # <family>.<type> or custom:<name>. Returns the mandate; documentJws is present only when
    # documentVerifiable is true, and actions, tools, audience, velocity, confirmationAbove,
    # actionCatalogVersion and actionUsage only on a mandate created with them.
    #
    # agent takes issuerId only: a mandate is granted to the publisher's agent, and agent.actorId raises
    # ConfigurationError (the server refuses it). The view's agent.actorId may be present on mandates created
    # before this change.
    #
    # confirmation (optional) is the user's passkey assertion for a challenge from create_confirmation_challenge
    # made with the same request. An assertion that is not accepted creates no mandate: ApiError with status
    # 400, code IdentityAgentErrorCode::MANDATE_CONFIRMATION_INVALID and details.reason (one of
    # IDENTITY_AGENT_CONFIRMATION_REASON_CODES).
    def create(request)
      body = IdentityAgentRequest.create_mandate_body(request)
      IdentityAgentResponse.data!(@routes.call('createAgentMandate', body: body))
    end

    # A single-use challenge (5 minutes) for the user's passkey prompt before create (POST
    # /api/v1/identity/agent-mandates/confirmation-challenges). request is the create request you are about to
    # send: the challenge is bound to that body (a confirmation member is not sent), so send exactly the same
    # request to create afterwards, with confirmation added. Returns { challengeId, challenge, purpose,
    # expiresAt }.
    def create_confirmation_challenge(request)
      body = IdentityAgentRequest.create_mandate_body(request, challenge: true)
      IdentityAgentResponse.data!(@routes.call('createAgentMandateConfirmationChallenge', body: body))
    end

    # The holds of a mandate, newest first (a Lunixi::ListPage of { id, status, releaseReason, action, toolName,
    # amount, currency, confirmationRequired, userConfirmed, createdAt, expiresAt, committedAt, releasedAt }).
    # Filters: limit (1-100), cursor, status (reserved, committed, released, expired; an open hold past its
    # expiry reads expired). A mandate that is not found raises ApiError with status 404 and code
    # IdentityAgentErrorCode::MANDATE_NOT_FOUND.
    def list_reservations(mandate_id, **filters)
      params = { 'mandateId' => IdentityAgentRequest.mandate_id!(mandate_id) }
      query = IdentityAgentRequest.reservation_list_query(filters)
      response = IdentityAgentResponse.reject_failure!(@routes.call('listAgentMandateReservations', params: params, query: query))
      RouteResponse.cursor_page(response)
    end

    # The agent sessions of a mandate, newest first (a Lunixi::ListPage of { id, mandateId, status, endReason,
    # agent: { issuerId, keyId }, createdAt, expiresAt, idleExpiresAt, lastSeenAt, endedAt, endedBy,
    # verificationId, subjectErased }; never the token). Filters: limit (1-100), cursor, status (active, ended,
    # expired). A mandate that is not found raises ApiError with status 404 and code
    # IdentityAgentErrorCode::MANDATE_NOT_FOUND.
    def list_sessions(mandate_id, **filters)
      params = { 'mandateId' => IdentityAgentRequest.mandate_id!(mandate_id) }
      query = IdentityAgentRequest.session_list_query(filters)
      response = IdentityAgentResponse.reject_failure!(@routes.call('listAgentMandateSessions', params: params, query: query))
      RouteResponse.cursor_page(response)
    end

    # One mandate. Not found (or another merchant's) raises ApiError with status 404 and code
    # identity.agent_mandate.not_found.
    def get(mandate_id)
      params = { 'mandateId' => IdentityAgentRequest.mandate_id!(mandate_id) }
      IdentityAgentResponse.data!(@routes.call('getAgentMandate', params: params))
    end

    # One page, newest first (a Lunixi::ListPage). Filters: limit (1-100), cursor (send next_cursor back
    # unchanged), status (active, revoked, exhausted, expired), parentMandateId (the direct delegated mandates of
    # one mandate).
    def list(**filters)
      query = IdentityAgentRequest.mandate_list_query(filters)
      response = IdentityAgentResponse.reject_failure!(@routes.call('listAgentMandates', query: query))
      RouteResponse.cursor_page(response)
    end

    # Every mandate one customer granted (delegated mandates of the same customer included), newest first (a
    # Lunixi::ListPage like list). request: subjectRef (required, your customer id; sent in the body, never in a
    # URL, and not stored by Lunixi), status (active, revoked, exhausted, expired), issuerId (one agent publisher),
    # limit (1-100), cursor (send next_cursor back with the same request). Mandates of an erased customer are not
    # matched.
    def search(request)
      body = IdentityAgentRequest.mandate_search_body(request)
      response = IdentityAgentResponse.reject_failure!(@routes.call('searchAgentMandates', body: body))
      RouteResponse.cursor_page(response)
    end

    # Every mandate matching the filters, page by page. Without a block it returns an Enumerator.
    def iterate(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list(**query) }
    end

    # Revokes a mandate; revoking a revoked mandate returns it unchanged. The open agent sessions of the mandate
    # end, its open holds are released (releaseReason mandate_revoked) and its delegated mandates are revoked too,
    # at once. reason: at most 256 characters.
    def revoke(mandate_id, reason: nil)
      params = { 'mandateId' => IdentityAgentRequest.mandate_id!(mandate_id) }
      IdentityAgentResponse.data!(@routes.call('revokeAgentMandate', params: params, body: IdentityAgentRequest.revoke_body(reason)))
    end

    # Revokes every mandate of one customer or of one agent publisher, each exactly like revoke. request: exactly
    # one of subjectRef (your customer id; hashed by the server, never stored) or issuerId, plus reason?. At most
    # 500 mandates per call: while the answer says hasMore true, call again with the same request. Returns
    # { selector, mandatesRevoked, alreadyRevoked, reservationsReleased, sessionsEnded, processed, hasMore,
    # batchLimit }.
    def revoke_all(request)
      body = IdentityAgentRequest.revoke_all_body(request)
      IdentityAgentResponse.data!(@routes.call('revokeAllAgentMandates', body: body))
    end

    # Lets another publisher's agent act under a narrower (delegated) mandate of mandate_id, whose
    # delegation.allowed is true. Call it on behalf of the delegating agent: request is the create body of the
    # delegated mandate (no confirmation) plus agentProof (the delegating agent's HTTP message signature, as for
    # agents.verify) and idempotencyKey. The delegated mandate must fit inside the parent; what you leave out is
    # inherited. Returns the mandate plus replayed. A broken rule raises ApiError with status 400 and code
    # IdentityAgentErrorCode::MANDATE_DELEGATION_REFUSED (details.field, details.reason).
    def create_delegation(mandate_id, request)
      params = { 'mandateId' => IdentityAgentRequest.mandate_id!(mandate_id) }
      body = IdentityAgentRequest.delegation_body(request)
      IdentityAgentResponse.data!(@routes.call('createAgentMandateDelegation', params: params, body: body))
    end

    # The delegation chain of a mandate: { mandateId, depth, ancestors (root first), children (direct delegated
    # mandates), childrenHasMore }; each link { id, depth, status, agentIssuerId, delegatedByIssuerId, validUntil }.
    # Not found raises ApiError with status 404 and code IdentityAgentErrorCode::MANDATE_NOT_FOUND.
    def get_chain(mandate_id)
      params = { 'mandateId' => IdentityAgentRequest.mandate_id!(mandate_id) }
      IdentityAgentResponse.data!(@routes.call('getAgentMandateChain', params: params))
    end

    def inspect
      '#<Lunixi::IdentityAgentMandates>'
    end
  end

  # User confirmation keys (/api/v1/identity/agent-confirmation-keys, client.identity.agent_confirmation_keys).
  #
  # The user creates a passkey on your domain (your own registration ceremony); you register its public key
  # here so that the user's confirmation of an agent mandate or of a held amount can be verified. Lunixi does
  # not check attestation. The customer id is stored only as a keyed hash; a key view never carries the public
  # key or the raw credential id. Another merchant's key answers as not found.
  class IdentityAgentConfirmationKeys
    def initialize(routes)
      @routes = routes
    end

    # { subject: { type: 'account', id }, credentialId (base64url rawId), publicKey (public JWK: kty EC with crv
    # P-256, RSA, or OKP with crv Ed25519), algorithm (IDENTITY_AGENT_CONFIRMATION_ALGORITHMS), rpId (one of
    # your registered domains) }. Returns { id, status, subject, credentialIdHash, algorithm, rpId, createdBy,
    # createdAt, lastUsedAt, revokedAt }. A credential that is already an active key raises ApiError with status
    # 409 and code IdentityAgentErrorCode::CONFIRMATION_KEY_ALREADY_REGISTERED.
    def register(request)
      body = IdentityAgentRequest.register_key_body(request)
      IdentityAgentResponse.data!(@routes.call('registerAgentConfirmationKey', body: body))
    end

    # The keys of one customer, newest first (a Lunixi::ListPage). request: { subject: { type: 'account', id },
    # status? (active, revoked), limit? (1-100), cursor? }. The customer id travels in the body (POST), never in
    # the URL.
    def list(request)
      body = IdentityAgentRequest.key_list_body(request)
      response = IdentityAgentResponse.reject_failure!(@routes.call('listAgentConfirmationKeys', body: body))
      RouteResponse.cursor_page(response)
    end

    # Revokes a key; revoking a revoked key returns it unchanged. A revoked key verifies nothing. Not found
    # raises ApiError with status 404 and code IdentityAgentErrorCode::CONFIRMATION_KEY_NOT_FOUND.
    def revoke(key_id)
      params = { 'keyId' => IdentityAgentRequest.key_id!(key_id) }
      IdentityAgentResponse.data!(@routes.call('revokeAgentConfirmationKey', params: params))
    end

    def inspect
      '#<Lunixi::IdentityAgentConfirmationKeys>'
    end
  end
end
