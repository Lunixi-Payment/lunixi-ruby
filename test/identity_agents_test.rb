# frozen_string_literal: true

require_relative 'test_helper'

# Identity agents: client.identity.agents.verify and client.identity.agent_mandates.
#
# Contract source: api-gateway identity-agent.controller.ts / dtos/verify-agent.dto.ts
# (POST /api/v1/identity/agents/verify) and identity-agent-mandate.controller.ts /
# dtos/create-agent-mandate.dto.ts (/api/v1/identity/agent-mandates). Same scenarios as the Node SDK
# test/identity-agent.test.js. Every key, id, header and reference here is made up.
class IdentityAgentsTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- one scenario per catalog operation, mirrors the Node tests
  MANDATE_ID = '3b2e8f4a-1c5d-4e7f-9a0b-c1d2e3f4a5b6'
  VERIFY_PATH = '/api/v1/identity/agents/verify'
  MANDATES_PATH = '/api/v1/identity/agent-mandates'
  SIGNATURE = {
    'signature' => 'sig1=:ZmFrZS1zaWduYXR1cmUtZm9yLXRlc3Rz:',
    'signatureInput' => 'sig1=("@method" "@authority" "@path" "signature-agent");created=1765180800;expires=1765181100;' \
                        'nonce="n-test-1";keyid="kid-test";tag="web-bot-auth"',
    'signatureAgent' => '"https://agent.example"',
    'method' => 'post',
    'authority' => 'shop.example.com',
    'path' => '/mcp?session=abc'
  }.freeze
  NOT_FOUND = { 'success' => false, 'code' => 'identity.agent_mandate.not_found', 'message' => 'Agent mandate not found.',
                'meta' => { 'statusCode' => 404 } }.freeze
  BASE = { 'surface' => 'mcp', 'idempotencyKey' => 'agk_test-0002' }.freeze
  RESERVATION_ID = '7c9d1e2f-3a4b-4c5d-8e6f-a0b1c2d3e4f5'
  RESERVATIONS_PATH = '/api/v1/identity/agents/reservations'
  DIGEST = "sha256:#{'0' * 63}1".freeze
  RESERVATION_NOT_FOUND = { 'success' => false, 'code' => 'identity.agent_mandate.reservation_not_found',
                            'message' => 'Agent mandate reservation not found.' }.freeze

  def verification(extra = {})
    { 'verificationId' => 'agv_0123456789abcdef0123456789abcdef', 'snapshotId' => 'idsnp_agv_0123456789abcdef0123456789abcdef',
      'surface' => 'mcp',
      'agent' => { 'classification' => 'verified_agent', 'declaredBy' => 'signature',
                   'mandate' => { 'status' => 'valid', 'userConfirmed' => false }, 'reasonCodes' => [] },
      'mandateConsumption' => { 'requested' => true, 'performed' => true, 'outcome' => 'allowed', 'replayed' => false,
                                'status' => 'active', 'remainingTotal' => '187500' },
      'proof' => { 'verifiable' => true, 'token' => 'eyJhbGciOiJFUzI1NiJ9.e30.c2ln', 'alg' => 'ES256' },
      'computedAt' => '2026-12-08T10:00:00.000Z', 'expiresAt' => '2026-12-08T10:05:00.000Z', 'replayed' => false }.merge(extra)
  end

  def mandate(extra = {})
    { 'id' => MANDATE_ID, 'status' => 'active', 'subject' => { 'type' => 'account', 'hash' => 'h_0f0f0f' },
      'agent' => { 'issuerId' => 'agent.example', 'actorId' => 'assistant-01' },
      'limits' => { 'perTransactionMax' => '50000', 'totalMax' => '200000', 'currency' => 'TRY', 'maxCount' => 10 },
      'validFrom' => '2026-12-08T00:00:00.000Z', 'validUntil' => '2027-01-08T00:00:00.000Z', 'signingAlg' => 'HS256',
      'documentVerifiable' => false, 'revokedAt' => nil }.merge(extra)
  end

  def setup
    @answers = []
    @transport = RecordingTransport.new { @answers.empty? ? response(200, { 'success' => true, 'data' => {} }) : @answers.shift }
    @identity = client(transport: @transport).identity
  end

  def answer(status, body)
    @answers << response(status, body)
  end

  def sent
    api_calls(@transport)
  end

  def assert_refused(fragment, &)
    error = assert_raises(Lunixi::ConfigurationError, &)
    assert_includes error.message, fragment
  end

  def test_identity_exposes_agents_and_agent_mandates
    assert_instance_of Lunixi::IdentityAgents, @identity.agents
    assert_instance_of Lunixi::IdentityAgentMandates, @identity.agent_mandates
    assert_equal VERIFY_PATH, Lunixi::IDENTITY_ROUTES.fetch('verifyAgent')['path']
    assert_equal MANDATES_PATH, Lunixi::IDENTITY_ROUTES.fetch('createAgentMandate')['path']
    assert_equal %w[api mcp], Lunixi::IDENTITY_AGENT_SURFACES
  end

  def test_verify_sends_the_forwarded_signature_mandate_and_context
    answer(200, { 'success' => true, 'code' => 'identity.agent_verify.verified', 'data' => verification })
    result = @identity.agents.verify(
      agent_proof: { httpSignature: SIGNATURE }, surface: 'mcp', idempotency_key: 'agk_test-0001', mandate_id: MANDATE_ID,
      amount: '12500', currency: 'TRY', subject_ref: 'customer-test-42',
      context: { toolName: 'start_payment', productContext: 'direct_api', recipientRef: 'merchant-order-1' }, consume: true
    )
    assert_equal verification, result
    call = sent.fetch(0)
    assert_equal ['POST', VERIFY_PATH], [call[:method], call[:uri].path]
    refute call[:headers].key?('Idempotency-Key')
    refute call[:headers].key?('X-Signature')
    body = sent_json(call)
    assert_equal 'agk_test-0001', body['idempotencyKey']
    assert_equal '12500', body['amount']
    assert_equal 'POST', body.dig('agentProof', 'httpSignature', 'method')
    assert_equal '/mcp?session=abc', body.dig('agentProof', 'httpSignature', 'path')
    assert(body['consume'])
  end

  def test_verify_without_proof_sends_an_empty_object_and_failure_is_an_answer
    failed = verification('agent' => { 'classification' => 'verification_failed', 'mandate' => { 'status' => 'none' } },
                          'proof' => { 'verifiable' => false, 'alg' => 'HS256' })
    answer(200, { 'success' => true, 'data' => failed })
    result = @identity.agents.verify({ 'surface' => 'api', 'idempotencyKey' => 'order-7f3a-0001' })
    assert_equal 'verification_failed', result.dig('agent', 'classification')
    refute result.dig('proof', 'verifiable')
    refute result['proof'].key?('token')
    assert_equal({}, sent_json(sent.fetch(0))['agentProof'])
  end

  def test_verify_refuses_what_the_gateway_refuses_before_sending
    agents = @identity.agents
    assert_refused('proof_type_unsupported') { agents.verify(BASE.merge('agentProof' => { 'botTrust' => { 'token' => 'x' } })) }
    assert_refused('surface must be one of api, mcp') { agents.verify(BASE.merge('surface' => 'browser')) }
    assert_refused('idempotencyKey has an invalid format') { agents.verify(BASE.merge('idempotencyKey' => 'short')) }
    assert_refused('amount is required with mandateId') { agents.verify(BASE.merge('mandateId' => MANDATE_ID)) }
    assert_refused('amount and currency go together') { agents.verify(BASE.merge('amount' => '100')) }
    assert_refused('canonical string in minor units') { agents.verify(BASE.merge('amount' => 125, 'currency' => 'TRY')) }
    assert_refused('canonical string in minor units') { agents.verify(BASE.merge('amount' => '12.50', 'currency' => 'TRY')) }
    assert_refused('canonical string in minor units') { agents.verify(BASE.merge('amount' => 12.5, 'currency' => 'TRY')) }
    assert_refused('mandateId must be a UUID') { agents.verify(BASE.merge('mandateId' => 'not-a-uuid', 'amount' => '1', 'currency' => 'TRY')) }
    assert_refused('does not accept merchantId') { agents.verify(BASE.merge('merchantId' => 'm_1')) }
    assert_refused('context.toolName') { agents.verify(BASE.merge('context' => { 'toolName' => 'bad name' })) }
    assert_refused('must start with') { agents.verify(BASE.merge('agentProof' => { 'httpSignature' => SIGNATURE.merge('path' => 'mcp') })) }
    assert_refused('consume must be a boolean') { agents.verify(BASE.merge('consume' => 'yes')) }
    assert_empty sent
  end

  def test_verify_errors_name_the_field_never_the_value
    secret = 'sig1=:c2VjcmV0LXNpZ25hdHVyZQ==:'
    error = assert_raises(Lunixi::ConfigurationError) do
      @identity.agents.verify(BASE.merge('agentProof' => { 'httpSignature' => SIGNATURE.merge('signature' => secret * 400) }))
    end
    refute_includes error.message, secret
    assert_includes error.message, 'agentProof.httpSignature.signature'
    error = assert_raises(Lunixi::ConfigurationError) { @identity.agents.verify(BASE.merge('subjectRef' => ' customer-with-space ')) }
    refute_includes error.message, 'customer-with-space'
    assert_includes error.message, 'subjectRef'
    assert_empty sent
  end

  def test_verify_passes_gateway_errors_through
    answer(409, { 'code' => Lunixi::IdentityAgentErrorCode::VERIFY_IDEMPOTENCY_CONFLICT,
                  'message' => 'Idempotency key was already used with a different request.' })
    error = assert_raises(Lunixi::ApiError) { @identity.agents.verify(surface: 'mcp', idempotency_key: 'agk_test-0005') }
    assert_equal [409, 'identity.agent_verify.idempotency_conflict'], [error.status, error.code]

    @answers.clear
    3.times do
      answer(503, { 'code' => Lunixi::IdentityAgentErrorCode::VERIFY_VERIFICATION_UNAVAILABLE,
                    'message' => 'Agent verification is temporarily unavailable.' })
    end
    error = assert_raises(Lunixi::ApiError) { @identity.agents.verify(surface: 'mcp', idempotency_key: 'agk_test-0006') }
    assert_equal [503, 'identity.agent_verify.verification_unavailable'], [error.status, error.code]
  end

  def test_create_mandate_sends_string_limits
    answer(200, { 'success' => true, 'code' => 'identity.agent_mandate.created', 'data' => mandate })
    created = @identity.agent_mandates.create(
      subject: { type: 'account', id: 'customer-test-42' }, agent: { issuerId: 'agent.example' },
      limits: { perTransactionMax: '50000', totalMax: '200000', currency: 'TRY', maxCount: 10 },
      scope: { productContexts: ['direct_api'] }, valid_until: Time.utc(2027, 1, 8)
    )
    refute created['documentVerifiable']
    refute created.key?('documentJws')
    call = sent.fetch(0)
    assert_equal ['POST', MANDATES_PATH], [call[:method], call[:uri].path]
    body = sent_json(call)
    assert_equal({ 'perTransactionMax' => '50000', 'totalMax' => '200000', 'currency' => 'TRY', 'maxCount' => 10 }, body['limits'])
    assert_equal '2027-01-08T00:00:00.000Z', body['validUntil']
    assert_equal({ 'type' => 'account', 'id' => 'customer-test-42' }, body['subject'])
    assert_equal({ 'issuerId' => 'agent.example' }, body['agent'])
    refute call[:headers].key?('Idempotency-Key')
    assert_equal 'assistant-01', created.dig('agent', 'actorId'), 'a mandate created before the change still shows its actor'
  end

  def test_create_mandate_refuses_agent_actor_id
    request = scoped_mandate.merge(agent: { issuerId: 'agent.example', actorId: 'assistant-01' })
    [-> { @identity.agent_mandates.create(request) }, -> { @identity.agent_mandates.create_confirmation_challenge(request) },
     -> { @identity.agent_mandates.create(scoped_mandate.merge(agent: { issuer_id: 'agent.example', actor_id: 'assistant-01' })) }].each do |call|
      error = assert_raises(Lunixi::ConfigurationError, &call)
      assert_equal "agent.actorId is not supported: a mandate is granted to the publisher's agent (agent.issuerId).", error.message
      refute_includes error.message, 'assistant-01'
    end
    assert_empty sent
  end

  def test_create_mandate_refuses_bad_limits_and_fields_before_sending
    valid = { 'subject' => { 'type' => 'account', 'id' => 'customer-test-42' }, 'agent' => { 'issuerId' => 'agent.example' },
              'limits' => { 'perTransactionMax' => '50000', 'totalMax' => '200000', 'currency' => 'TRY' },
              'validUntil' => '2027-01-08T00:00:00Z' }
    limits = ->(change) { valid.merge('limits' => valid['limits'].merge(change)) }
    mandates = @identity.agent_mandates
    assert_refused('cannot exceed') { mandates.create(limits.call('perTransactionMax' => '300000')) }
    assert_refused('canonical string') { mandates.create(limits.call('totalMax' => 200_000)) }
    assert_refused('maxCount') { mandates.create(limits.call('maxCount' => 0)) }
    assert_refused('subject.type must be account') { mandates.create(valid.merge('subject' => { 'type' => 'email', 'id' => 'x' })) }
    assert_refused('scope.productContexts[0]') { mandates.create(valid.merge('scope' => { 'productContexts' => ['checkout'] })) }
    assert_refused('validUntil is required') { mandates.create(valid.merge('validUntil' => nil)) }
    assert_refused('does not accept merchantId') { mandates.create(valid.merge('merchantId' => 'm_1')) }
    assert_empty sent
  end

  def test_get_list_iterate_and_revoke
    mandates = @identity.agent_mandates
    answer(200, { 'success' => true, 'data' => mandate })
    assert_equal MANDATE_ID, mandates.get(MANDATE_ID)['id']
    assert_equal "#{MANDATES_PATH}/#{MANDATE_ID}", sent.last[:uri].path

    answer(200, { 'success' => true, 'data' => [mandate], 'pageInfo' => { 'hasMore' => true, 'nextCursor' => 'cur_test_2', 'totalCount' => nil } })
    first = mandates.list(limit: 1, status: 'active')
    assert_equal [MANDATES_PATH, 'limit=1&status=active'], [sent.last[:uri].path, sent.last[:uri].query]
    assert_equal 1, first.items.length
    assert_equal 'cur_test_2', first.next_cursor
    assert first.has_more?
    assert_nil first.total_count

    answer(200, { 'success' => true, 'data' => [mandate], 'pageInfo' => { 'hasMore' => true, 'nextCursor' => 'cur_test_2' } })
    answer(200, { 'success' => true, 'data' => [mandate('status' => 'revoked')], 'pageInfo' => { 'hasMore' => false, 'nextCursor' => nil } })
    assert_equal(%w[active revoked], mandates.iterate(limit: 1).map { |row| row['status'] })
    assert_includes sent.last[:uri].query, 'cursor=cur_test_2'

    answer(200, { 'success' => true, 'data' => mandate('status' => 'revoked', 'revokedAt' => '2026-12-08T11:00:00.000Z') })
    assert_equal 'revoked', mandates.revoke(MANDATE_ID, reason: 'user_request')['status']
    assert_equal ['POST', "#{MANDATES_PATH}/#{MANDATE_ID}/revoke"], [sent.last[:method], sent.last[:uri].path]
    assert_equal({ 'reason' => 'user_request' }, sent_json(sent.last))

    answer(200, { 'success' => true, 'data' => mandate('status' => 'revoked') })
    mandates.revoke(MANDATE_ID)
    assert_equal({}, sent_json(sent.last))

    count = sent.length
    assert_refused('mandateId must be a UUID') { mandates.get('42') }
    assert_refused('limit must be an integer') { mandates.list(limit: 101) }
    assert_refused('status must be one of') { mandates.list(status: 'deleted') }
    assert_refused('does not accept subjectId') { mandates.list(subject_id: 'x') }
    assert_equal count, sent.length
  end

  def test_a_mandate_that_is_not_found_raises_api_error
    mandates = @identity.agent_mandates
    [-> { mandates.get(MANDATE_ID) }, -> { mandates.revoke(MANDATE_ID) }, -> { mandates.list }].each do |operation|
      answer(200, NOT_FOUND)
      error = assert_raises(Lunixi::ApiError) { operation.call }
      assert_equal 404, error.status
      assert_equal Lunixi::IdentityAgentErrorCode::MANDATE_NOT_FOUND, error.code
    end
  end

  def reservation_step(outcome, applied, state)
    { 'mandateId' => MANDATE_ID, 'reservationId' => RESERVATION_ID, 'outcome' => outcome, 'applied' => applied, 'replayed' => false,
      'reservationStatus' => state, 'status' => 'active', 'consumedTotal' => '12500', 'consumedCount' => 1, 'availableTotal' => '187500' }
  end

  def scoped_mandate
    { subject: { type: 'account', id: 'customer-test-42' }, agent: { issuerId: 'agent.example' },
      limits: { perTransactionMax: '50000', totalMax: '200000', currency: 'TRY' }, valid_until: '2027-01-08T00:00:00Z',
      actions: [
        { code: 'transfer.fast', limits: { per_transaction_max: '25000', total_max: '100000', max_count: 20,
                                           allow_list: { recipient_refs: ['TR000000000000000000000001'] } },
          requires_confirmation: true },
        { code: 'account.transactions_read', limits: { data_scope: { account_refs: ['account-001'], lookback_days: 90 } } },
        { code: 'custom:loyalty-boost', attributes: { nature: 'setting_change', limit_forms: ['count'], risk: 'low', reversible: false } }
      ],
      tools: %w[create_transfer read_transactions], audience: 'mcp.example.com',
      velocity: [{ window_seconds: 86_400, max_amount: '100000', max_count: 10 }, { window_seconds: 3600, max_count: 3 }],
      confirmation_above: '0' }
  end

  def test_action_catalog_constants
    assert_equal 2, Lunixi::IDENTITY_AGENT_ACTION_CATALOG_VERSION
    assert_equal 14, Lunixi::IDENTITY_AGENT_ACTION_FAMILIES.length
    assert_equal 'auth', Lunixi::IDENTITY_AGENT_ACTION_FAMILIES.last
    assert_equal 76, Lunixi::IDENTITY_AGENT_ACTIONS.length
    assert_equal %w[account.balance_read support.document_request], [Lunixi::IDENTITY_AGENT_ACTIONS.first, Lunixi::IDENTITY_AGENT_ACTIONS[69]]
    assert_equal %w[auth.login auth.token_refresh auth.logout auth.signup auth.password_reset auth.session_list], Lunixi::IDENTITY_AGENT_ACTIONS.last(6)
    assert_equal %w[money_movement commitment setting_change data_read access], Lunixi::IDENTITY_AGENT_ACTION_NATURES
    assert_equal Lunixi::IDENTITY_AGENT_ACTIONS, Lunixi::IDENTITY_AGENT_ACTIONS.uniq
    Lunixi::IDENTITY_AGENT_ACTIONS.each do |code|
      assert_match Lunixi::IdentityAgentRequest::ACTION_CODE, code
      assert_includes Lunixi::IDENTITY_AGENT_ACTION_FAMILIES, code.split('.').first
    end
    assert_equal %w[low medium high], Lunixi::IDENTITY_AGENT_ACTION_RISKS
    assert Lunixi::IDENTITY_AGENT_ACTIONS.frozen?
  end

  def test_verify_sends_reserve_action_digest_and_scope_context
    reservation = { 'requested' => true, 'performed' => true, 'outcome' => 'allowed', 'reservationId' => RESERVATION_ID,
                    'expiresAt' => '2026-12-08T10:05:00.000Z', 'reservationStatus' => 'reserved', 'availableTotal' => '187500' }
    answer(200, { 'success' => true, 'data' => verification('mandateReservation' => reservation) })
    result = @identity.agents.verify(
      agent_proof: { httpSignature: SIGNATURE }, surface: 'mcp', idempotency_key: 'agk_test-0101', mandate_id: MANDATE_ID,
      amount: '12500', currency: 'TRY', subject_ref: 'customer-test-42', reserve: true, reserve_ttl_seconds: 120,
      action: 'transfer.fast', arguments_digest: DIGEST,
      context: { tool_name: 'create_transfer', recipient_ref: 'TR000000000000000000000001', account_ref: 'account-001',
                 instrument_ref: 'card-001', institution_ref: 'institution-001', lookback_days: 0 }
    )
    assert_equal RESERVATION_ID, result.dig('mandateReservation', 'reservationId')
    body = sent_json(sent.fetch(0))
    assert_equal [true, 120, 'transfer.fast', DIGEST], body.values_at('reserve', 'reserveTtlSeconds', 'action', 'argumentsDigest')
    refute body.key?('consume')
    assert_equal({ 'toolName' => 'create_transfer', 'recipientRef' => 'TR000000000000000000000001', 'accountRef' => 'account-001',
                   'instrumentRef' => 'card-001', 'institutionRef' => 'institution-001', 'lookbackDays' => 0 }, body['context'])
  end

  def test_verify_with_action_needs_no_amount
    @identity.agents.verify(BASE.merge('mandateId' => MANDATE_ID, 'action' => 'account.balance_read'))
    body = sent_json(sent.fetch(0))
    assert_equal 'account.balance_read', body['action']
    refute body.key?('amount')
    %w[treasury.sweep custom:loyalty-boost.v2].each { |code| @identity.agents.verify(BASE.merge('action' => code)) }
    assert_equal 3, sent.length
  end

  def test_verify_refuses_bad_reserve_action_and_scope_fields
    agents = @identity.agents
    assert_refused('reserve and consume cannot both be true') { agents.verify(BASE.merge('reserve' => true, 'consume' => true)) }
    assert_refused('reserveTtlSeconds is accepted only with reserve') { agents.verify(BASE.merge('reserveTtlSeconds' => 60)) }
    assert_refused('reserveTtlSeconds is accepted only with reserve') { agents.verify(BASE.merge('reserve' => false, 'reserveTtlSeconds' => 60)) }
    assert_refused('reserveTtlSeconds must be an integer from 10 to 900') { agents.verify(BASE.merge('reserve' => true, 'reserveTtlSeconds' => 9)) }
    assert_refused('reserveTtlSeconds must be an integer from 10 to 900') { agents.verify(BASE.merge('reserve' => true, 'reserveTtlSeconds' => 901)) }
    assert_refused('reserveTtlSeconds must be an integer') { agents.verify(BASE.merge('reserve' => true, 'reserveTtlSeconds' => 60.0)) }
    assert_refused('reserve must be a boolean') { agents.verify(BASE.merge('reserve' => 'yes')) }
    assert_refused('action has an invalid format') { agents.verify(BASE.merge('action' => 'Transfer.Fast')) }
    assert_refused('action has an invalid format') { agents.verify(BASE.merge('action' => 'transfer')) }
    assert_refused('argumentsDigest has an invalid format') { agents.verify(BASE.merge('argumentsDigest' => DIGEST.upcase)) }
    assert_refused('amount is required with mandateId') { agents.verify(BASE.merge('mandateId' => MANDATE_ID)) }
    assert_refused('amount and currency go together') { agents.verify(BASE.merge('action' => 'transfer.fast', 'amount' => '100')) }
    assert_refused('context.lookbackDays must be an integer from 0 to 3660') { agents.verify(BASE.merge('context' => { 'lookbackDays' => -1 })) }
    assert_refused('context.lookbackDays') { agents.verify(BASE.merge('context' => { 'lookbackDays' => 3661 })) }
    assert_refused('context.instrumentRef is longer than 256') { agents.verify(BASE.merge('context' => { 'instrumentRef' => 'i' * 257 })) }
    assert_refused('context.institutionRef') { agents.verify(BASE.merge('context' => { 'institutionRef' => 'institution-001 ' })) }
    error = assert_raises(Lunixi::ConfigurationError) { agents.verify(BASE.merge('context' => { 'accountRef' => ' TR000000000000000000000001' })) }
    assert_includes error.message, 'context.accountRef'
    refute_includes error.message, 'TR000000000000000000000001'
    assert_empty sent
  end

  def test_commit_and_release_reservation
    agents = @identity.agents
    answer(200, { 'success' => true, 'code' => 'identity.agent_mandate.reservation_committed', 'data' => reservation_step('committed', true, 'committed') })
    committed = agents.commit_reservation(RESERVATION_ID, amount: '12500', arguments_digest: DIGEST, idempotency_key: 'commit-test-0001')
    assert committed['applied']
    call = sent.last
    assert_equal ['POST', "#{RESERVATIONS_PATH}/#{RESERVATION_ID}/commit"], [call[:method], call[:uri].path]
    assert_equal({ 'amount' => '12500', 'argumentsDigest' => DIGEST, 'idempotencyKey' => 'commit-test-0001' }, sent_json(call))
    refute call[:headers].key?('Idempotency-Key')

    answer(200, { 'success' => true, 'code' => 'identity.agent_mandate.release_rejected',
                  'data' => reservation_step('reservation_committed', false, 'committed') })
    released = agents.release_reservation(" #{RESERVATION_ID} ", { 'idempotencyKey' => 'release-test-0001' })
    refute released['applied']
    assert_equal 'reservation_committed', released['outcome']
    assert_equal "#{RESERVATIONS_PATH}/#{RESERVATION_ID}/release", sent.last[:uri].path
    assert_equal({ 'idempotencyKey' => 'release-test-0001' }, sent_json(sent.last))

    agents.commit_reservation(RESERVATION_ID, idempotency_key: 'commit-test-0002')
    assert_equal({ 'idempotencyKey' => 'commit-test-0002' }, sent_json(sent.last))

    count = sent.length
    assert_refused('reservationId must be a UUID') { agents.commit_reservation('not-a-uuid', idempotency_key: 'commit-test-0003') }
    assert_refused('reservationId must be a UUID') { agents.release_reservation(nil, idempotency_key: 'release-test-0003') }
    assert_refused('idempotencyKey has an invalid format') { agents.commit_reservation(RESERVATION_ID, idempotency_key: 'short') }
    assert_refused('idempotencyKey is required') { agents.release_reservation(RESERVATION_ID, {}) }
    assert_refused('canonical string in minor units') { agents.commit_reservation(RESERVATION_ID, amount: 12_500, idempotency_key: 'commit-test-0004') }
    assert_refused('canonical string in minor units') { agents.commit_reservation(RESERVATION_ID, amount: '0', idempotency_key: 'commit-test-0005') }
    assert_refused('argumentsDigest has an invalid format') do
      agents.commit_reservation(RESERVATION_ID, arguments_digest: 'md5:00', idempotency_key: 'commit-test-0006')
    end
    assert_refused('does not accept reason') { agents.release_reservation(RESERVATION_ID, idempotency_key: 'release-test-0004', reason: 'x') }
    assert_equal count, sent.length
  end

  def test_a_reservation_that_is_not_found_raises_api_error
    agents = @identity.agents
    [[404, RESERVATION_NOT_FOUND], [200, RESERVATION_NOT_FOUND.merge('meta' => { 'statusCode' => 404 })]].each do |status, body|
      [-> { agents.commit_reservation(RESERVATION_ID, idempotency_key: 'commit-test-0007') },
       -> { agents.release_reservation(RESERVATION_ID, idempotency_key: 'release-test-0007') }].each do |operation|
        answer(status, body)
        error = assert_raises(Lunixi::ApiError) { operation.call }
        assert_equal [404, Lunixi::IdentityAgentErrorCode::RESERVATION_NOT_FOUND], [error.status, error.code]
      end
    end
  end

  def test_create_mandate_sends_action_scope
    view = mandate('actions' => [{ 'code' => 'transfer.fast', 'limits' => { 'allowList' => { 'recipientHashes' => ['h_r1'] } } }],
                   'confirmationAbove' => '0', 'actionCatalogVersion' => 1,
                   'actionUsage' => { 'transfer.fast' => { 'consumedTotal' => '12500', 'consumedCount' => 1 } })
    answer(200, { 'success' => true, 'data' => view })
    assert_equal 1, @identity.agent_mandates.create(scoped_mandate)['actionCatalogVersion']
    body = sent_json(sent.fetch(0))
    assert_equal({ 'code' => 'transfer.fast', 'requiresConfirmation' => true,
                   'limits' => { 'perTransactionMax' => '25000', 'totalMax' => '100000', 'maxCount' => 20,
                                 'allowList' => { 'recipientRefs' => ['TR000000000000000000000001'] } } }, body['actions'][0])
    assert_equal({ 'dataScope' => { 'accountRefs' => ['account-001'], 'lookbackDays' => 90 } }, body['actions'][1]['limits'])
    assert_equal({ 'nature' => 'setting_change', 'limitForms' => ['count'], 'risk' => 'low', 'reversible' => false }, body['actions'][2]['attributes'])
    assert_equal %w[create_transfer read_transactions], body['tools']
    assert_equal 'mcp.example.com', body['audience']
    assert_equal [{ 'windowSeconds' => 86_400, 'maxAmount' => '100000', 'maxCount' => 10 }, { 'windowSeconds' => 3600, 'maxCount' => 3 }],
                 body['velocity']
    assert_equal '0', body['confirmationAbove']
  end

  def test_create_mandate_refuses_bad_action_scope # rubocop:disable Metrics/MethodLength -- one end-to-end scenario
    mandates = @identity.agent_mandates
    base = scoped_mandate
    action = ->(index, change) { base.merge(actions: base[:actions].each_with_index.map { |entry, at| at == index ? entry.merge(change) : entry }) }
    limits = ->(index, change) { action.call(index, limits: base[:actions][index][:limits].merge(change)) }
    attributes = ->(change) { action.call(2, attributes: base[:actions][2][:attributes].merge(change)) }
    window = ->(index, change) { base.merge(velocity: base[:velocity].each_with_index.map { |entry, at| at == index ? entry.merge(change) : entry }) }
    {
      'actions must be a list of 1 to 50' => [base.merge(actions: []), base.merge(actions: [{ code: 'payment.bill' }] * 51)],
      'actions[0].code has an invalid format' => [action.call(0, code: 'Transfer')],
      'actions[1].code is required' => [action.call(1, code: nil)],
      'actions[1].code is given twice' => [action.call(1, code: 'transfer.fast')],
      'actions[0] does not accept' => [action.call(0, scope: 'x')],
      'actions[2].attributes.nature must be one of' => [attributes.call(nature: 'payment')],
      'actions[2].attributes.limitForms[0]' => [attributes.call(limit_forms: ['time'])],
      'actions[2].attributes.limitForms must be a list of 1 to 4' => [attributes.call(limit_forms: [])],
      'actions[2].attributes.risk' => [attributes.call(risk: 'critical')],
      'actions[2].attributes.reversible must be a boolean' => [attributes.call(reversible: 'no')],
      'actions[0].requiresConfirmation must be a boolean' => [action.call(0, requires_confirmation: 'yes')],
      'actions[0].limits.perTransactionMax must be a canonical string' => [limits.call(0, per_transaction_max: '250.00')],
      'actions[0].limits.perTransactionMax cannot exceed' => [limits.call(0, per_transaction_max: '200000')],
      'actions[0].limits.maxCount' => [limits.call(0, max_count: 1_000_001)],
      'actions[1].limits.dataScope needs accountRefs or lookbackDays' => [limits.call(1, data_scope: {})],
      'actions[1].limits.dataScope.lookbackDays must be an integer from 1 to 3660' => [limits.call(1, data_scope: { lookback_days: 0 })],
      'actions[1].limits.dataScope.accountRefs must be a list of 1 to 50' => [limits.call(1, data_scope: { account_refs: [] })],
      'actions[0].limits.allowList needs' => [limits.call(0, allow_list: {})],
      'actions[0].limits.allowList.institutionRefs[0]' => [limits.call(0, allow_list: { institution_refs: ['institution-001 '] })],
      'actions[0].limits.allowList.instrumentRefs must be a list of 1 to 50' => [limits.call(0, allow_list: { instrument_refs: ['card-001'] * 51 })],
      'tools must be a list of 1 to 50' => [base.merge(tools: []), base.merge(tools: 'create_transfer')],
      'tools[0] has an invalid format' => [base.merge(tools: ['bad tool'])],
      'audience is longer than 260' => [base.merge(audience: 'a' * 261)],
      'velocity must be a list of 1 to 5' => [base.merge(velocity: []), base.merge(velocity: [{ window_seconds: 60, max_count: 1 }] * 6)],
      'velocity[0].windowSeconds must be an integer from 60 to 2678400' => [window.call(0, window_seconds: 59), window.call(0, window_seconds: 2_678_401)],
      'velocity[1].windowSeconds is given twice' => [window.call(1, window_seconds: 86_400)],
      'velocity[1] needs maxAmount or maxCount' => [window.call(1, max_count: nil)],
      'velocity[0].maxAmount must be a canonical string' => [window.call(0, max_amount: '0')],
      'confirmationAbove must be a non-negative canonical string' => [base.merge(confirmation_above: '-1'), base.merge(confirmation_above: 0),
                                                                      base.merge(confirmation_above: '007')]
    }.each do |fragment, requests|
      requests.each { |request| assert_refused(fragment) { mandates.create(request) } }
    end
    assert_empty sent
  end

  KEY_ID = '5d6e7f80-91a2-4b3c-8d4e-5f60718293a4'
  CHALLENGE_ID = '9a8b7c6d-5e4f-4a3b-9c2d-1e0f2a3b4c5d'
  VERIFICATION_ID = 'agv_0123456789abcdef0123456789abcdef'
  KEYS_PATH = '/api/v1/identity/agent-confirmation-keys'
  CONFIRMATION = { 'type' => 'webauthn', 'challengeId' => CHALLENGE_ID, 'credentialId' => 'Y3JlZC10ZXN0LTAx',
                   'clientDataJSON' => 'eyJ0eXBlIjoid2ViYXV0aG4uZ2V0In0', 'authenticatorData' => 'AAAAAAAAAAAAAAAAAAAA',
                   'signature' => 'c2lnbmF0dXJlLXRlc3Q' }.freeze
  PUBLIC_KEY = { 'kty' => 'EC', 'crv' => 'P-256', 'x' => 'eC1jb29yZGluYXRlLXRlc3Q', 'y' => 'eS1jb29yZGluYXRlLXRlc3Q' }.freeze
  CHALLENGE = { 'challengeId' => CHALLENGE_ID, 'challenge' => 'Y2hhbGxlbmdlLXRlc3QtMDAwMDAwMDAwMDAwMDAwMDAwMDA',
                'purpose' => 'mandate_create', 'expiresAt' => '2026-12-08T10:05:00.000Z' }.freeze

  def key_view(extra = {})
    { 'id' => KEY_ID, 'status' => 'active', 'subject' => { 'type' => 'account', 'hash' => 'h_0f0f0f' }, 'credentialIdHash' => 'h_c1',
      'algorithm' => 'ES256', 'rpId' => 'shop.example.com', 'createdBy' => 'api_key', 'createdAt' => '2026-12-08T10:00:00.000Z',
      'lastUsedAt' => nil, 'revokedAt' => nil }.merge(extra)
  end

  def register_request(extra = {})
    { subject: { type: 'account', id: 'customer-test-42' }, credential_id: 'Y3JlZC10ZXN0LTAx', public_key: PUBLIC_KEY,
      algorithm: 'ES256', rp_id: 'shop.example.com' }.merge(extra)
  end

  def test_content_digest_vectors
    assert_equal 'sha-256=:47DEQpj8HBSa+/TImW+5JCeuQeRkm5NMpJWZG3hSuFU=:', Lunixi::IdentityAgents.content_digest('')
    assert_equal 'sha-256=:k6I5cakU5erL8KjSUVTNownDwccvu5kU1Hxg88toFYg=:', Lunixi::IdentityAgents.content_digest('{"hello":"world"}')
    assert_equal Lunixi::IdentityAgents.content_digest('{"hello":"world"}'), @identity.agents.content_digest('{"hello":"world"}'.b)
    assert_equal Lunixi::IdentityAgents.content_digest('{"name":"çay"}'), Lunixi::IdentityAgents.content_digest('{"name":"çay"}'.encode('UTF-16LE'))
    assert_match Lunixi::IdentityAgentRequest::BODY_DIGEST, Lunixi::IdentityAgents.content_digest('{}')
    [nil, 42, { 'hello' => 'world' }, %w[a]].each { |body| assert_refused('content_digest body must be a String') { Lunixi::IdentityAgents.content_digest(body) } }
  end

  def test_verify_sends_content_digest_and_body_digest
    bound = verification('bodyBound' => true, 'bodyDigestAlgorithm' => 'sha-256',
                         'recommendation' => { 'decision' => 'allow', 'reasonCodes' => [], 'policy' => 'balanced', 'policyVersion' => 2 })
    answer(200, { 'success' => true, 'data' => bound })
    digest = Lunixi::IdentityAgents.content_digest('{"amount":"12500"}')
    result = @identity.agents.verify(BASE.merge('agentProof' => { 'httpSignature' => SIGNATURE.merge('contentDigest' => digest, 'body_digest' => digest) }))
    assert result['bodyBound']
    assert_equal 'allow', result.dig('recommendation', 'decision')
    signature = sent_json(sent.fetch(0)).dig('agentProof', 'httpSignature')
    assert_equal [digest, digest], signature.values_at('contentDigest', 'bodyDigest')

    with = ->(change) { BASE.merge('agentProof' => { 'httpSignature' => SIGNATURE.merge(change) }) }
    assert_refused('agentProof.httpSignature.bodyDigest has an invalid format') { @identity.agents.verify(with.call('bodyDigest' => 'md5=:AAAA:')) }
    assert_refused('agentProof.httpSignature.bodyDigest has an invalid format') { @identity.agents.verify(with.call('bodyDigest' => 'sha-256=:a b:')) }
    assert_refused('agentProof.httpSignature.bodyDigest is longer than 160') { @identity.agents.verify(with.call('bodyDigest' => "sha-512=:#{'A' * 160}:")) }
    assert_refused('agentProof.httpSignature.contentDigest is longer than 8192') { @identity.agents.verify(with.call('contentDigest' => 'a' * 8193)) }
    assert_refused('agentProof.httpSignature.contentDigest must be a string') { @identity.agents.verify(with.call('contentDigest' => 42)) }
    assert_equal 1, sent.length
  end

  def test_commit_with_confirmation_and_a_confirmation_answer
    step = reservation_step('confirmation_invalid', false, 'reserved').merge('confirmationRequired' => true, 'confirmationReason' => 'challenge_expired')
    answer(200, { 'success' => true, 'data' => step })
    result = @identity.agents.commit_reservation(RESERVATION_ID, idempotency_key: 'commit-test-0101', confirmation: CONFIRMATION)
    assert_equal %w[confirmation_invalid challenge_expired], result.values_at('outcome', 'confirmationReason')
    assert_equal({ 'idempotencyKey' => 'commit-test-0101', 'confirmation' => CONFIRMATION }, sent_json(sent.last))

    commit = ->(change) { @identity.agents.commit_reservation(RESERVATION_ID, idempotency_key: 'commit-test-0102', confirmation: CONFIRMATION.merge(change)) }
    assert_refused('confirmation.type must be webauthn') { commit.call('type' => 'passkey') }
    assert_refused('confirmation.challengeId must be a UUID') { commit.call('challengeId' => 'challenge-1') }
    assert_refused('confirmation.credentialId has an invalid format') { commit.call('credentialId' => 'Y3JlZA==') }
    assert_refused('confirmation.clientDataJSON is longer than 4096') { commit.call('clientDataJSON' => 'a' * 4097) }
    assert_refused('confirmation.authenticatorData is longer than 2048') { commit.call('authenticatorData' => 'a' * 2049) }
    assert_refused('confirmation.signature is longer than 1024') { commit.call('signature' => 'a' * 1025) }
    assert_refused('confirmation.signature is required') { commit.call('signature' => nil) }
    assert_refused('confirmation does not accept userHandle') { commit.call('userHandle' => 'dXNlcg') }
    assert_refused('confirmation must be an object') do
      @identity.agents.commit_reservation(RESERVATION_ID, idempotency_key: 'commit-test-0103', confirmation: 'assertion')
    end
    assert_equal 1, sent.length
  end

  def test_reservation_confirmation_challenge
    answer(200, { 'success' => true, 'data' => CHALLENGE.merge('purpose' => 'reservation_commit') })
    challenge = @identity.agents.create_reservation_confirmation_challenge(RESERVATION_ID)
    assert_equal CHALLENGE_ID, challenge['challengeId']
    call = sent.last
    assert_equal ['POST', "#{RESERVATIONS_PATH}/#{RESERVATION_ID}/confirmation-challenge"], [call[:method], call[:uri].path]
    assert_refused('reservationId must be a UUID') { @identity.agents.create_reservation_confirmation_challenge('reservation-1') }

    answer(409, { 'code' => Lunixi::IdentityAgentErrorCode::RESERVATION_NOT_OPEN, 'message' => 'Reservation is not open.' })
    error = assert_raises(Lunixi::ApiError) { @identity.agents.create_reservation_confirmation_challenge(RESERVATION_ID) }
    assert_equal [409, 'identity.agent_mandate.reservation_not_open'], [error.status, error.code]
    [[404, RESERVATION_NOT_FOUND], [200, RESERVATION_NOT_FOUND.merge('meta' => { 'statusCode' => 404 })]].each do |status, body|
      answer(status, body)
      error = assert_raises(Lunixi::ApiError) { @identity.agents.create_reservation_confirmation_challenge(RESERVATION_ID) }
      assert_equal [404, Lunixi::IdentityAgentErrorCode::RESERVATION_NOT_FOUND], [error.status, error.code]
    end
  end

  def test_mandate_confirmation_challenge_and_create_with_confirmation
    mandates = @identity.agent_mandates
    answer(200, { 'success' => true, 'data' => CHALLENGE })
    assert_equal CHALLENGE_ID, mandates.create_confirmation_challenge(scoped_mandate)['challengeId']
    challenge_call = sent.last
    assert_equal ['POST', "#{MANDATES_PATH}/confirmation-challenges"], [challenge_call[:method], challenge_call[:uri].path]

    confirmed = mandate('userConfirmation' => { 'method' => 'passkey', 'confirmed' => true, 'confirmedAt' => '2026-12-08T10:01:00.000Z',
                                                'credentialIdHash' => 'h_c1' })
    answer(200, { 'success' => true, 'data' => confirmed })
    assert mandates.create(scoped_mandate.merge(confirmation: CONFIRMATION)).dig('userConfirmation', 'confirmed')
    created = sent_json(sent.last)
    assert_equal CONFIRMATION, created.delete('confirmation')
    assert_equal sent_json(challenge_call), created

    mandates.create_confirmation_challenge(scoped_mandate.merge(confirmation: CONFIRMATION))
    assert_equal sent_json(challenge_call), sent_json(sent.last), 'confirmation is not sent with the challenge'
    assert_refused('limits.perTransactionMax cannot exceed') do
      mandates.create_confirmation_challenge(scoped_mandate.merge(limits: { perTransactionMax: '300000', totalMax: '200000', currency: 'TRY' }))
    end
    assert_refused('confirmation.challengeId must be a UUID') { mandates.create(scoped_mandate.merge(confirmation: CONFIRMATION.merge('challengeId' => '1'))) }
    assert_equal 3, sent.length

    answer(400, { 'code' => Lunixi::IdentityAgentErrorCode::MANDATE_CONFIRMATION_INVALID, 'message' => 'Confirmation was not accepted.',
                  'details' => { 'reason' => 'signature_invalid' } })
    error = assert_raises(Lunixi::ApiError) { mandates.create(scoped_mandate.merge(confirmation: CONFIRMATION)) }
    assert_equal [400, 'identity.agent_mandate.confirmation_invalid'], [error.status, error.code]
  end

  def test_list_reservations_of_a_mandate
    mandates = @identity.agent_mandates
    row = { 'id' => RESERVATION_ID, 'status' => 'reserved', 'releaseReason' => nil, 'action' => 'transfer.fast', 'amount' => '12500',
            'currency' => 'TRY', 'confirmationRequired' => true, 'userConfirmed' => false }
    answer(200, { 'success' => true, 'data' => [row], 'pageInfo' => { 'hasMore' => true, 'nextCursor' => 'cur_test_3', 'totalCount' => nil } })
    page = mandates.list_reservations(MANDATE_ID, limit: 10, status: 'reserved')
    assert_equal [[row], 'cur_test_3', true], [page.items, page.next_cursor, page.has_more?]
    call = sent.last
    assert_equal ['GET', "#{MANDATES_PATH}/#{MANDATE_ID}/reservations", 'limit=10&status=reserved'], [call[:method], call[:uri].path, call[:uri].query]

    count = sent.length
    assert_refused('mandateId must be a UUID') { mandates.list_reservations('mandate-1') }
    assert_refused('status must be one of reserved, committed, released, expired') { mandates.list_reservations(MANDATE_ID, status: 'rejected') }
    assert_refused('limit must be an integer from 1 to 100') { mandates.list_reservations(MANDATE_ID, limit: 0) }
    assert_refused('cursor is longer than 512') { mandates.list_reservations(MANDATE_ID, cursor: 'c' * 513) }
    assert_refused('listReservations filters does not accept reservationId') { mandates.list_reservations(MANDATE_ID, reservation_id: RESERVATION_ID) }
    assert_equal count, sent.length

    [[404, NOT_FOUND.except('meta')], [200, NOT_FOUND]].each do |status, body|
      answer(status, body)
      error = assert_raises(Lunixi::ApiError) { mandates.list_reservations(MANDATE_ID) }
      assert_equal [404, Lunixi::IdentityAgentErrorCode::MANDATE_NOT_FOUND], [error.status, error.code]
    end
  end

  def test_verifications_and_policy
    agents = @identity.agents
    record = { 'verificationId' => VERIFICATION_ID, 'classification' => 'verified_agent', 'bodyBound' => true, 'recommendation' => nil }
    answer(200, { 'success' => true, 'data' => [record], 'pageInfo' => { 'hasMore' => false, 'nextCursor' => nil } })
    page = agents.list_verifications(limit: 5, classification: 'verified_agent', mandate_id: MANDATE_ID, action: 'transfer.fast',
                                     recommendation: 'deny', created_from: Time.utc(2026, 12, 1), created_to: '2026-12-08T23:59:59Z')
    assert_equal [record], page.items
    refute page.has_more?
    call = sent.last
    assert_equal ['GET', "#{VERIFY_PATH.sub('/verify', '')}/verifications"], [call[:method], call[:uri].path]
    assert_equal({ 'limit' => ['5'], 'classification' => ['verified_agent'], 'mandateId' => [MANDATE_ID], 'action' => ['transfer.fast'],
                   'recommendation' => ['deny'], 'createdFrom' => ['2026-12-01T00:00:00.000Z'], 'createdTo' => ['2026-12-08T23:59:59Z'] },
                 URI.decode_www_form(call[:uri].query).group_by(&:first).transform_values { |pairs| pairs.map(&:last) })

    answer(200, { 'success' => true, 'data' => record })
    assert_equal VERIFICATION_ID, agents.get_verification(VERIFICATION_ID)['verificationId']
    assert_equal ['GET', "/api/v1/identity/agents/verifications/#{VERIFICATION_ID}"], [sent.last[:method], sent.last[:uri].path]

    policy = { 'policy' => { 'preset' => 'observe', 'version' => 3, 'changedBy' => 'user_1', 'changedAt' => '2026-12-08T09:00:00.000Z' },
               'history' => [] }
    answer(200, { 'success' => true, 'data' => policy })
    assert_equal 'observe', agents.get_policy.dig('policy', 'preset')
    assert_equal ['GET', '/api/v1/identity/agents/policy'], [sent.last[:method], sent.last[:uri].path]

    count = sent.length
    assert_refused('verificationId has an invalid format') { agents.get_verification('agv_XYZ') }
    assert_refused('classification must be one of') { agents.list_verifications(classification: 'human') }
    assert_refused('recommendation must be one of allow, deny, require_confirmation') { agents.list_verifications(recommendation: 'review') }
    assert_refused('mandateId must be a UUID') { agents.list_verifications(mandate_id: 'mandate-1') }
    assert_refused('action has an invalid format') { agents.list_verifications(action: 'Transfer') }
    assert_refused('createdFrom must be an ISO 8601 timestamp') { agents.list_verifications(created_from: 'yesterday') }
    assert_refused('limit must be an integer from 1 to 100') { agents.list_verifications(limit: 101) }
    assert_refused('listVerifications filters does not accept subjectRef') { agents.list_verifications(subject_ref: 'customer-test-42') }
    assert_equal count, sent.length

    not_found = { 'success' => false, 'code' => 'identity.agent_verification.not_found', 'message' => 'Agent verification not found.' }
    [[404, not_found], [200, not_found.merge('meta' => { 'statusCode' => 404 })]].each do |status, body|
      answer(status, body)
      error = assert_raises(Lunixi::ApiError) { agents.get_verification(VERIFICATION_ID) }
      assert_equal [404, Lunixi::IdentityAgentErrorCode::VERIFICATION_NOT_FOUND], [error.status, error.code]
    end
  end

  def test_confirmation_keys_register_list_and_revoke # rubocop:disable Metrics/MethodLength -- one end-to-end scenario
    keys = @identity.agent_confirmation_keys
    assert_instance_of Lunixi::IdentityAgentConfirmationKeys, keys
    answer(200, { 'success' => true, 'data' => key_view })
    assert_equal KEY_ID, keys.register(register_request)['id']
    call = sent.last
    assert_equal ['POST', KEYS_PATH], [call[:method], call[:uri].path]
    assert_equal({ 'subject' => { 'type' => 'account', 'id' => 'customer-test-42' }, 'credentialId' => 'Y3JlZC10ZXN0LTAx', 'publicKey' => PUBLIC_KEY,
                   'algorithm' => 'ES256', 'rpId' => 'shop.example.com' }, sent_json(call))

    answer(200, { 'success' => true, 'data' => [key_view], 'pageInfo' => { 'hasMore' => true, 'nextCursor' => 'cur_key_2' } })
    page = keys.list(subject: { type: 'account', id: 'customer-test-42' }, status: 'active', limit: 1)
    assert_equal [KEY_ID, 'cur_key_2'], [page.items.first['id'], page.next_cursor]
    call = sent.last
    assert_equal ['POST', "#{KEYS_PATH}/query", nil], [call[:method], call[:uri].path, call[:uri].query]
    assert_equal({ 'subject' => { 'type' => 'account', 'id' => 'customer-test-42' }, 'status' => 'active', 'limit' => 1 }, sent_json(call))

    answer(200, { 'success' => true, 'data' => key_view('status' => 'revoked', 'revokedAt' => '2026-12-08T11:00:00.000Z') })
    assert_equal 'revoked', keys.revoke(KEY_ID)['status']
    assert_equal ['POST', "#{KEYS_PATH}/#{KEY_ID}/revoke"], [sent.last[:method], sent.last[:uri].path]

    count = sent.length
    {
      'subject.type must be account' => register_request(subject: { type: 'email', id: 'x' }),
      'subject.id is required' => register_request(subject: { type: 'account' }),
      'credentialId has an invalid format' => register_request(credential_id: 'Y3Jl+ZA=='),
      'credentialId is longer than 1364' => register_request(credential_id: 'a' * 1365),
      'publicKey does not accept d' => register_request(public_key: PUBLIC_KEY.merge('d' => 'cHJpdmF0ZQ')),
      'publicKey.kty must be one of EC, RSA, OKP' => register_request(public_key: PUBLIC_KEY.merge('kty' => 'oct')),
      'publicKey.crv must be one of P-256, Ed25519' => register_request(public_key: PUBLIC_KEY.merge('crv' => 'P-384')),
      'publicKey.x is longer than 700' => register_request(public_key: PUBLIC_KEY.merge('x' => 'a' * 701)),
      'publicKey.use must be one of sig' => register_request(public_key: PUBLIC_KEY.merge('use' => 'enc')),
      'algorithm must be one of ES256, RS256, EdDSA' => register_request(algorithm: 'PS256'),
      'rpId is longer than 253' => register_request(rp_id: 'a' * 254),
      'rpId is required' => register_request(rp_id: nil),
      'register request does not accept merchantId' => register_request(merchant_id: 'm_1')
    }.each { |fragment, request| assert_refused(fragment) { keys.register(request) } }
    assert_refused('subject must be an object') { keys.list(status: 'active') }
    assert_refused('status must be one of active, revoked') { keys.list(subject: { type: 'account', id: 'customer-test-42' }, status: 'expired') }
    assert_refused('limit must be an integer from 1 to 100') { keys.list(subject: { type: 'account', id: 'customer-test-42' }, limit: 0) }
    assert_refused('keyId must be a UUID') { keys.revoke('key-1') }
    error = assert_raises(Lunixi::ConfigurationError) { keys.register(register_request(subject: { type: 'account', id: ' customer-test-42' })) }
    refute_includes error.message, 'customer-test-42'
    assert_equal count, sent.length

    not_found = { 'success' => false, 'code' => 'identity.agent_confirmation_key.not_found', 'message' => 'Confirmation key not found.' }
    [[404, not_found], [200, not_found.merge('meta' => { 'statusCode' => 404 })]].each do |status, body|
      answer(status, body)
      error = assert_raises(Lunixi::ApiError) { keys.revoke(KEY_ID) }
      assert_equal [404, Lunixi::IdentityAgentErrorCode::CONFIRMATION_KEY_NOT_FOUND], [error.status, error.code]
    end
    answer(409, { 'code' => Lunixi::IdentityAgentErrorCode::CONFIRMATION_KEY_ALREADY_REGISTERED, 'message' => 'Already registered.' })
    error = assert_raises(Lunixi::ApiError) { keys.register(register_request) }
    assert_equal [409, 'identity.agent_confirmation_key.already_registered'], [error.status, error.code]
  end

  def test_confirmation_value_lists
    assert_equal %w[allow deny require_confirmation], Lunixi::IDENTITY_AGENT_RECOMMENDATION_DECISIONS
    assert_equal %w[strict balanced observe], Lunixi::IDENTITY_AGENT_POLICY_PRESETS
    assert_equal %w[ES256 RS256 EdDSA], Lunixi::IDENTITY_AGENT_CONFIRMATION_ALGORITHMS
    assert_equal %w[active revoked], Lunixi::IDENTITY_AGENT_CONFIRMATION_KEY_STATUSES
    assert_equal %w[sha-256 sha-512], Lunixi::IDENTITY_AGENT_CONTENT_DIGEST_ALGORITHMS
    assert_equal 17, Lunixi::IDENTITY_AGENT_CONFIRMATION_REASON_CODES.length
    assert_equal 7, Lunixi::IDENTITY_AGENT_CONTENT_DIGEST_REASON_CODES.length
    assert_equal 'confirmation_required', Lunixi::IDENTITY_AGENT_MANDATE_REASON_CODES[25]
    assert_equal %w[confirmation_required confirmation_invalid], Lunixi::IDENTITY_AGENT_RESERVATION_OUTCOMES[7, 2]
    assert_includes Lunixi::IDENTITY_AGENT_RESERVATION_COMMIT_FIELDS, 'confirmation'
    assert_includes Lunixi::IDENTITY_AGENT_MANDATE_CREATE_FIELDS, 'confirmation'
    assert_equal %w[contentDigest bodyDigest], Lunixi::IDENTITY_AGENT_HTTP_SIGNATURE_FIELDS.last(2)
    assert_equal %w[type challengeId credentialId clientDataJSON authenticatorData signature], Lunixi::IDENTITY_AGENT_CONFIRMATION_FIELDS
    assert_equal 49, Lunixi::IdentityAgentErrorCode.constants.length
  end

  def test_confirm_reservation # rubocop:disable Metrics/MethodLength -- one end-to-end scenario
    agents = @identity.agents
    confirmed = reservation_step('confirmed', true, 'reserved').merge('userConfirmed' => true, 'confirmationRequired' => true)
    answer(200, { 'success' => true, 'data' => confirmed })
    result = agents.confirm_reservation(RESERVATION_ID, idempotency_key: 'confirm-test-0001', confirmation: CONFIRMATION)
    assert_equal ['confirmed', true, 'reserved', true], result.values_at('outcome', 'applied', 'reservationStatus', 'userConfirmed')
    call = sent.last
    assert_equal ['POST', "#{RESERVATIONS_PATH}/#{RESERVATION_ID}/confirm"], [call[:method], call[:uri].path]
    assert_equal({ 'confirmation' => CONFIRMATION, 'idempotencyKey' => 'confirm-test-0001' }, sent_json(call))
    refute call[:headers].key?('Idempotency-Key')

    answer(200, { 'success' => true, 'data' => confirmed.merge('applied' => false, 'replayed' => false) })
    again = agents.confirm_reservation(RESERVATION_ID, { 'confirmation' => CONFIRMATION, 'idempotencyKey' => 'confirm-test-0002' })
    assert_equal ['confirmed', false, true], again.values_at('outcome', 'applied', 'userConfirmed')

    answer(200, { 'success' => true, 'data' => reservation_step('confirmation_invalid', false, 'reserved')
                                               .merge('userConfirmed' => false, 'confirmationReason' => 'signature_invalid') })
    refused = agents.confirm_reservation(RESERVATION_ID, idempotency_key: 'confirm-test-0003', confirmation: CONFIRMATION)
    assert_equal %w[confirmation_invalid signature_invalid], refused.values_at('outcome', 'confirmationReason')

    answer(200, { 'success' => true, 'data' => reservation_step('committed', true, 'committed').merge('userConfirmed' => true) })
    agents.commit_reservation(RESERVATION_ID, amount: '12500', idempotency_key: 'commit-test-0201')
    assert_equal({ 'amount' => '12500', 'idempotencyKey' => 'commit-test-0201' }, sent_json(sent.last))

    count = sent.length
    assert_refused('confirmation is required') { agents.confirm_reservation(RESERVATION_ID, idempotency_key: 'confirm-test-0004') }
    assert_refused('idempotencyKey is required') { agents.confirm_reservation(RESERVATION_ID, confirmation: CONFIRMATION) }
    assert_refused('idempotencyKey has an invalid format') do
      agents.confirm_reservation(RESERVATION_ID, idempotency_key: 'short', confirmation: CONFIRMATION)
    end
    assert_refused('confirmation.signature is required') do
      agents.confirm_reservation(RESERVATION_ID, idempotency_key: 'confirm-test-0005', confirmation: CONFIRMATION.merge('signature' => nil))
    end
    assert_refused('confirmation.type must be webauthn') do
      agents.confirm_reservation(RESERVATION_ID, idempotency_key: 'confirm-test-0006', confirmation: CONFIRMATION.merge('type' => 'passkey'))
    end
    assert_refused('confirm_reservation request does not accept amount') do
      agents.confirm_reservation(RESERVATION_ID, idempotency_key: 'confirm-test-0007', confirmation: CONFIRMATION, amount: '12500')
    end
    assert_refused('reservationId must be a UUID') do
      agents.confirm_reservation('reservation-1', idempotency_key: 'confirm-test-0008', confirmation: CONFIRMATION)
    end
    assert_equal count, sent.length

    [[404, RESERVATION_NOT_FOUND], [200, RESERVATION_NOT_FOUND.merge('meta' => { 'statusCode' => 404 })]].each do |status, body|
      answer(status, body)
      error = assert_raises(Lunixi::ApiError) do
        agents.confirm_reservation(RESERVATION_ID, idempotency_key: 'confirm-test-0009', confirmation: CONFIRMATION)
      end
      assert_equal [404, Lunixi::IdentityAgentErrorCode::RESERVATION_NOT_FOUND], [error.status, error.code]
    end
  end

  def test_confirm_route_and_values
    routes = Lunixi::IDENTITY_ROUTES
    assert_equal(%w[commitAgentReservation confirmAgentReservation releaseAgentReservation],
                 routes.keys.select { |name| name.end_with?('AgentReservation') })
    assert_equal ['POST', '/api/v1/identity/agents/reservations/:reservationId/confirm', %w[confirmation idempotencyKey], 'none'],
                 routes.fetch('confirmAgentReservation').values_at('method', 'path', 'required', 'idempotencyKey')
    assert_equal %w[confirmation idempotencyKey], Lunixi::IDENTITY_AGENT_RESERVATION_CONFIRM_FIELDS
    assert_equal 'confirmed', Lunixi::IDENTITY_AGENT_RESERVATION_OUTCOMES[9]
  end
end
