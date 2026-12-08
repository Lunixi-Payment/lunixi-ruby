# frozen_string_literal: true

require_relative 'test_helper'

# Identity agents: client.identity.agents.verify and client.identity.agent_mandates.
#
# Contract source: api-gateway identity-agent.controller.ts / dtos/verify-agent.dto.ts
# (POST /api/v1/identity/agents/verify) and identity-agent-mandate.controller.ts /
# dtos/create-agent-mandate.dto.ts (/api/v1/identity/agent-mandates). Same scenarios as the Node SDK
# test/identity-agent.test.js. Every key, id, header and reference here is made up.
class IdentityAgentsTest < Minitest::Test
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

  def assert_refused(fragment, &block)
    error = assert_raises(Lunixi::ConfigurationError, &block)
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
      subject: { type: 'account', id: 'customer-test-42' }, agent: { issuerId: 'agent.example', actorId: 'assistant-01' },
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
    refute call[:headers].key?('Idempotency-Key')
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
end
