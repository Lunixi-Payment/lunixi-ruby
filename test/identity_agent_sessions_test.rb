# frozen_string_literal: true

require_relative 'test_helper'

# Identity agent sessions: client.identity.agents.open_session / introspect_session / refresh_session / end_session
# and client.identity.agent_mandates.list_sessions.
#
# Contract source: api-gateway identity-agent.controller.ts (POST /api/v1/identity/agents/sessions,
# .../sessions/introspect, .../sessions/:sessionId/refresh, .../sessions/:sessionId/end),
# identity-agent-mandate.controller.ts (GET /api/v1/identity/agent-mandates/:id/sessions), dtos/agent-session.dto.ts,
# dtos/verify-agent.dto.ts (sessionToken), dtos/query-agent-verification.dto.ts (sessionId); identity-service
# interfaces/agent-session.interface.ts, services/agent-session.policy.ts. Same scenarios as the Node SDK
# test/identity-agent-session.test.js. Every key, id, token, header and reference here is made up.
class IdentityAgentSessionsTest < Minitest::Test
  MANDATE_ID = '3b2e8f4a-1c5d-4e7f-9a0b-c1d2e3f4a5b6'
  SESSION_ID = '6d1f2a3b-4c5d-4e6f-8a7b-9c0d1e2f3a4b'
  SESSIONS_PATH = '/api/v1/identity/agents/sessions'
  TOKEN = "ags_#{'Z' * 20}#{'q' * 23}".freeze
  SIGNATURE = {
    'signature' => 'sig1=:ZmFrZS1zaWduYXR1cmUtZm9yLXRlc3Rz:',
    'signatureInput' => 'sig1=("@method" "@authority" "@path" "signature-agent");created=1765180800;' \
                        'nonce="n-test-1";keyid="kid-test";tag="web-bot-auth"',
    'signatureAgent' => '"https://agent.example"',
    'method' => 'POST',
    'authority' => 'shop.example.com',
    'path' => '/login'
  }.freeze
  OPEN_REQUEST = {
    'agentProof' => { 'httpSignature' => SIGNATURE }, 'surface' => 'api', 'mandateId' => MANDATE_ID, 'subjectRef' => 'customer-001',
    'idempotencyKey' => 'login-test-0001', 'ttlSeconds' => 900, 'idleTimeoutSeconds' => 300, 'context' => { 'toolName' => 'login' }
  }.freeze
  SESSION_VIEW = { 'id' => SESSION_ID, 'mandateId' => MANDATE_ID, 'status' => 'active', 'endReason' => nil,
                   'agent' => { 'issuerId' => 'https://agent.example', 'keyId' => 'kid-test' } }.freeze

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
    error
  end

  def test_open_session_posts_the_login_body_and_returns_the_token_once
    session = { 'opened' => true, 'id' => SESSION_ID, 'mandateId' => MANDATE_ID, 'token' => TOKEN, 'tokenReturned' => true,
                'expiresAt' => '2026-12-08T10:15:00.000Z', 'idleExpiresAt' => '2026-12-08T10:05:00.000Z' }
    answer(200, { 'success' => true, 'data' => { 'replayed' => false, 'session' => session } })
    opened = @identity.agents.open_session(OPEN_REQUEST)
    call = sent.last
    assert_equal ['POST', SESSIONS_PATH], [call[:method], call[:uri].path]
    refute call[:headers].key?('Idempotency-Key')
    assert_equal OPEN_REQUEST, sent_json(call)
    assert_equal [true, TOKEN], [opened.dig('session', 'opened'), opened.dig('session', 'token')]
    refute_includes call[:uri].to_s, 'ags_'
  end

  def test_open_session_replay_has_no_token_and_not_opened_is_an_answer
    replay = { 'opened' => true, 'id' => SESSION_ID, 'mandateId' => MANDATE_ID, 'tokenReturned' => false,
               'expiresAt' => '2026-12-08T10:15:00.000Z', 'idleExpiresAt' => nil }
    answer(200, { 'success' => true, 'data' => { 'replayed' => true, 'session' => replay } })
    again = @identity.agents.open_session(OPEN_REQUEST)
    assert again['replayed']
    refute again.dig('session', 'tokenReturned')
    refute again['session'].key?('token')

    answer(200, { 'success' => true, 'data' => { 'session' => { 'opened' => false, 'reason' => 'session_limit' } } })
    refused = @identity.agents.open_session(agent_proof: { httpSignature: SIGNATURE }, surface: 'mcp', mandate_id: MANDATE_ID,
                                            subject_ref: 'customer-001', idempotency_key: 'login-test-0002', idle_timeout_seconds: 60)
    assert_equal({ 'opened' => false, 'reason' => 'session_limit' }, refused['session'])
    assert_equal 60, sent_json(sent.last)['idleTimeoutSeconds']
  end

  def test_open_session_refuses_what_the_gateway_refuses_before_sending
    agents = @identity.agents
    count = sent.length
    assert_refused('agentProof is required') { agents.open_session(OPEN_REQUEST.except('agentProof')) }
    assert_refused('subjectRef is required') { agents.open_session(OPEN_REQUEST.except('subjectRef')) }
    assert_refused('idempotencyKey is required') { agents.open_session(OPEN_REQUEST.except('idempotencyKey')) }
    assert_refused('mandateId must be a UUID') { agents.open_session(OPEN_REQUEST.except('mandateId')) }
    assert_refused('surface must be one of') { agents.open_session(OPEN_REQUEST.merge('surface' => 'web')) }
    assert_refused('ttlSeconds must be an integer from 60 to 86400') { agents.open_session(OPEN_REQUEST.merge('ttlSeconds' => 59)) }
    assert_refused('idleTimeoutSeconds must be an integer from 60 to 3600') { agents.open_session(OPEN_REQUEST.merge('idleTimeoutSeconds' => 3601)) }
    assert_refused('context does not accept productContext') { agents.open_session(OPEN_REQUEST.merge('context' => { 'productContext' => 'kyc' })) }
    assert_refused('does not accept consume') { agents.open_session(OPEN_REQUEST.merge('consume' => true)) }
    assert_equal count, sent.length
  end

  def test_introspect_session_sends_the_token_in_the_body
    found = { 'session' => { 'status' => 'active', 'id' => SESSION_ID, 'binding' => 'matched' }, 'checkedAt' => '2026-12-08T10:05:00.000Z' }
    answer(200, { 'success' => true, 'data' => found })
    result = @identity.agents.introspect_session(session_token: TOKEN, agent_proof: { httpSignature: SIGNATURE })
    assert_equal "#{SESSIONS_PATH}/introspect", sent.last[:uri].path
    assert_equal({ 'sessionToken' => TOKEN, 'agentProof' => { 'httpSignature' => SIGNATURE } }, sent_json(sent.last))
    assert_equal 'matched', result.dig('session', 'binding')

    answer(200, { 'success' => true, 'data' => { 'session' => { 'status' => 'not_found' }, 'checkedAt' => '2026-12-08T10:05:00Z' } })
    @identity.agents.introspect_session('sessionToken' => TOKEN)
    assert_equal({ 'sessionToken' => TOKEN }, sent_json(sent.last))
  end

  def test_a_malformed_token_is_refused_naming_the_field_never_the_token
    agents = @identity.agents
    secret = 'ags_not-a-real-token-but-secret'
    [-> { agents.introspect_session(session_token: secret) },
     -> { agents.verify(surface: 'mcp', idempotency_key: 'verify-test-0001', session_token: secret) }].each do |run|
      error = assert_refused('sessionToken has an invalid format') { run.call }
      refute_includes error.message, secret
    end
    assert_refused('sessionToken is required') { agents.introspect_session({}) }
    assert_empty sent
  end

  def test_verify_sends_session_token_and_the_answer_carries_session_evidence
    data = { 'mandateReservation' => { 'requested' => true, 'performed' => false, 'skippedReason' => 'session_not_active' },
             'session' => { 'status' => 'expired', 'binding' => 'matched' } }
    answer(200, { 'success' => true, 'data' => data })
    result = @identity.agents.verify(agent_proof: { httpSignature: SIGNATURE }, surface: 'mcp', idempotency_key: 'verify-test-0001',
                                     mandate_id: MANDATE_ID, action: 'account.balance_read', subject_ref: 'customer-001', reserve: true,
                                     session_token: TOKEN)
    assert_equal TOKEN, sent_json(sent.last)['sessionToken']
    assert_equal 'expired', result.dig('session', 'status')
    assert_includes Lunixi::IDENTITY_AGENT_VERIFY_FIELDS, 'sessionToken'
  end

  def test_refresh_and_end_post_to_the_session_routes
    agents = @identity.agents
    answer(200, { 'success' => true, 'data' => { 'refreshed' => true, 'replayed' => false, 'session' => SESSION_VIEW } })
    refreshed = agents.refresh_session(SESSION_ID, idempotency_key: 'refresh-test-0001', ttl_seconds: 1800)
    assert_equal ['POST', "#{SESSIONS_PATH}/#{SESSION_ID}/refresh"], [sent.last[:method], sent.last[:uri].path]
    assert_equal({ 'idempotencyKey' => 'refresh-test-0001', 'ttlSeconds' => 1800 }, sent_json(sent.last))
    assert refreshed['refreshed']

    answer(200, { 'success' => true, 'data' => { 'ended' => true, 'session' => SESSION_VIEW.merge('status' => 'ended', 'endReason' => 'logout') } })
    assert agents.end_session(SESSION_ID)['ended']
    assert_equal "#{SESSIONS_PATH}/#{SESSION_ID}/end", sent.last[:uri].path
    assert_equal({}, sent_json(sent.last))
    answer(200, { 'success' => true, 'data' => { 'ended' => false, 'session' => SESSION_VIEW } })
    agents.end_session(SESSION_ID, end_reason: 'ended_by_merchant')
    assert_equal({ 'endReason' => 'ended_by_merchant' }, sent_json(sent.last))

    count = sent.length
    assert_refused('sessionId must be a UUID') { agents.refresh_session('42', idempotency_key: 'refresh-test-0001') }
    assert_refused('idempotencyKey is required') { agents.refresh_session(SESSION_ID, {}) }
    assert_refused('ttlSeconds must be an integer from 60 to 86400') do
      agents.refresh_session(SESSION_ID, idempotency_key: 'refresh-test-0001', ttl_seconds: 10)
    end
    assert_refused('endReason must be one of logout, ended_by_merchant') { agents.end_session(SESSION_ID, end_reason: 'expired') }
    assert_equal count, sent.length
  end

  def test_a_session_that_is_not_found_raises_api_error
    not_found = { 'success' => false, 'code' => 'identity.agent_session.not_found', 'message' => 'Agent session not found.' }
    [[404, not_found], [200, not_found.merge('meta' => { 'statusCode' => 404 })]].each do |status, body|
      answer(status, body)
      error = assert_raises(Lunixi::ApiError) { @identity.agents.end_session(SESSION_ID) }
      assert_equal [404, Lunixi::IdentityAgentErrorCode::SESSION_NOT_FOUND], [error.status, error.code]
    end
  end

  def test_list_sessions_and_verifications_by_session_id
    answer(200, { 'success' => true, 'data' => [SESSION_VIEW], 'pageInfo' => { 'hasMore' => true, 'nextCursor' => 'cur_test_2', 'totalCount' => nil } })
    page = @identity.agent_mandates.list_sessions(MANDATE_ID, limit: 10, status: 'active')
    call = sent.last
    assert_equal ['GET', "/api/v1/identity/agent-mandates/#{MANDATE_ID}/sessions", 'limit=10&status=active'],
                 [call[:method], call[:uri].path, call[:uri].query]
    assert_equal [[SESSION_VIEW], 'cur_test_2', true], [page.items, page.next_cursor, page.has_more?]

    answer(200, { 'success' => true, 'data' => [], 'pageInfo' => { 'hasMore' => false, 'nextCursor' => nil } })
    @identity.agents.list_verifications(session_id: SESSION_ID)
    assert_equal "sessionId=#{SESSION_ID}", sent.last[:uri].query

    count = sent.length
    assert_refused('status must be one of active, ended, expired') { @identity.agent_mandates.list_sessions(MANDATE_ID, status: 'not_found') }
    assert_refused('limit must be an integer from 1 to 100') { @identity.agent_mandates.list_sessions(MANDATE_ID, limit: 0) }
    assert_refused('sessionId must be a UUID') { @identity.agents.list_verifications(session_id: 'x') }
    assert_equal count, sent.length
  end

  def test_session_value_lists
    assert_equal %w[active ended expired], Lunixi::IDENTITY_AGENT_SESSION_STATUSES
    assert_equal %w[active ended expired not_found], Lunixi::IDENTITY_AGENT_SESSION_LOOKUP_STATUSES
    assert_equal %w[logout mandate_revoked subject_erased expired idle_timeout ended_by_merchant], Lunixi::IDENTITY_AGENT_SESSION_END_REASONS
    assert_equal %w[logout ended_by_merchant], Lunixi::IDENTITY_AGENT_SESSION_REQUESTED_END_REASONS
    assert_equal %w[matched issuer_mismatch key_mismatch proof_failed proof_missing], Lunixi::IDENTITY_AGENT_SESSION_BINDINGS
    assert_equal %w[session_not_active session_binding_mismatch session_limit catalog_version_unsupported],
                 Lunixi::IDENTITY_AGENT_CONSUMPTION_SKIP_REASONS[5, 4]
    assert_equal %w[session_not_active session_binding_mismatch], Lunixi::IDENTITY_AGENT_RECOMMENDATION_REASON_CODES[5, 2]
    assert_equal %w[agentProof surface mandateId subjectRef idempotencyKey ttlSeconds idleTimeoutSeconds context],
                 Lunixi::IDENTITY_AGENT_SESSION_OPEN_FIELDS
    assert_equal SESSIONS_PATH, Lunixi::IDENTITY_ROUTES.fetch('openAgentSession')['path']
    assert Lunixi::IDENTITY_AGENT_SESSION_BINDINGS.frozen?
  end
end
