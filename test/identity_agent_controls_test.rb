# frozen_string_literal: true

require_relative 'test_helper'

# Identity agents: bulk revoke and emergency stop (P18), delegation chain (P20), agent history and trust layers
# (P19), endpoint domains (K11), the shared publisher directory (P21) and no-money mandates.
#
# Contract source: api-gateway identity-agent-mandate.controller.ts, identity-agent.controller.ts,
# dtos/create-agent-mandate.dto.ts, dtos/agent-policy.dto.ts, dtos/verify-agent.dto.ts, dtos/agent-registry.dto.ts;
# identity-service agent-endpoint-domain.policy.ts. Same scenarios as the Node SDK
# test/identity-agent-controls.test.js. Every id, key, domain and reference here is made up.
class IdentityAgentControlsTest < Minitest::Test
  MANDATE_ID = '3b2e8f4a-1c5d-4e7f-9a0b-c1d2e3f4a5b6'
  DOMAIN_ID = '5d6e7f80-9a1b-4c2d-8e3f-4a5b6c7d8e9f'
  SUBJECT = 'customer-test-001'
  AGENTS_PATH = '/api/v1/identity/agents'
  MANDATES_PATH = '/api/v1/identity/agent-mandates'
  PROOF = {
    'httpSignature' => {
      'signature' => 'sig1=:dGVzdA==:',
      'signatureInput' => 'sig1=("@method" "@authority" "@path");created=1765180800;nonce="n1";keyid="k1";tag="web-bot-auth"',
      'signatureAgent' => '"https://agent.example"', 'method' => 'POST', 'authority' => 'mcp.shop.example', 'path' => '/mcp'
    }
  }.freeze
  MANDATE = {
    'subject' => { 'type' => 'account', 'id' => SUBJECT }, 'agent' => { 'issuerId' => 'agent.example.com' },
    'limits' => { 'perTransactionMax' => '50000', 'totalMax' => '200000', 'currency' => 'TRY' },
    'validUntil' => '2027-01-08T00:00:00Z'
  }.freeze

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

  def test_value_lists_append_the_new_members_in_server_order
    assert_equal %w[agent_operations_suspended issuer_inactive parent_not_active amount_not_allowed], Lunixi::IDENTITY_AGENT_MANDATE_REASON_CODES.last(4)
    assert_equal %w[agent_operations_suspended issuer_inactive parent_not_active], Lunixi::IDENTITY_AGENT_RESERVATION_OUTCOMES.last(3)
    assert_equal 'agent_operations_suspended', Lunixi::IDENTITY_AGENT_CONSUMPTION_SKIP_REASONS.last
    assert_equal 'agent_operations_suspended', Lunixi::IDENTITY_AGENT_RECOMMENDATION_REASON_CODES.last
    assert_equal %w[requested expired subject_erased mandate_revoked], Lunixi::IDENTITY_AGENT_RESERVATION_RELEASE_REASONS
    assert_equal %w[trust agentHistory], Lunixi::IDENTITY_AGENT_VERIFY_INCLUDE_VALUES
    assert_equal %w[integrity delegation confirmation], Lunixi::IDENTITY_AGENT_MANDATE_CREATE_FIELDS.last(3)
    assert_equal 17, Lunixi::IDENTITY_AGENT_DELEGATION_REFUSAL_REASONS.length
    assert_equal 3, Lunixi::IDENTITY_AGENT_DELEGATION_MAX_DEPTH
    assert_equal 500, Lunixi::IDENTITY_AGENT_REVOKE_ALL_BATCH_LIMIT
    assert_equal 'identity.agent_mandate.delegation_refused', Lunixi::IdentityAgentErrorCode::MANDATE_DELEGATION_REFUSED
    assert_equal 'PUT', Lunixi::IDENTITY_ROUTES.fetch('setAgentEmergencyStop').fetch('method')
    assert_equal 'DELETE', Lunixi::IDENTITY_ROUTES.fetch('removeAgentEndpointDomain').fetch('method')
  end

  def test_revoke_all_sends_exactly_one_selector
    result = { 'selector' => 'issuer', 'mandatesRevoked' => 2, 'hasMore' => false, 'batchLimit' => 500 }
    answer(200, { 'success' => true, 'data' => result })
    assert_equal result, @identity.agent_mandates.revoke_all('issuerId' => 'agent.example.com', 'reason' => 'publisher_incident')
    assert_equal ['POST', "#{MANDATES_PATH}/revoke-all"], [sent.last[:method], sent.last[:uri].path]
    assert_equal({ 'issuerId' => 'agent.example.com', 'reason' => 'publisher_incident' }, sent_json(sent.last))
    assert_refused('Exactly one of subjectRef or issuerId') { @identity.agent_mandates.revoke_all({}) }
    error = assert_refused('Exactly one') { @identity.agent_mandates.revoke_all(subject_ref: SUBJECT, issuer_id: 'agent.example.com') }
    refute_includes error.message, SUBJECT
    assert_refused('issuerId has an invalid format') { @identity.agent_mandates.revoke_all(issuer_id: 'bad issuer') }
    assert_equal 1, sent.length
  end

  def test_search_posts_the_customer_id_in_the_body_and_returns_a_page
    answer(200, { 'success' => true, 'data' => [{ 'id' => MANDATE_ID, 'status' => 'active' }],
                  'pageInfo' => { 'hasMore' => true, 'nextCursor' => 'cur_test_2' } })
    answer(200, { 'success' => true, 'data' => [], 'pageInfo' => { 'hasMore' => false } })
    page = @identity.agent_mandates.search('subjectRef' => SUBJECT, 'status' => 'active', 'issuerId' => 'agent.example.com',
                                           'limit' => 20, 'cursor' => 'cur_test_1')
    assert_equal ['POST', "#{MANDATES_PATH}/search"], [sent.last[:method], sent.last[:uri].path]
    refute_includes sent.last[:uri].to_s, SUBJECT
    assert_equal({ 'subjectRef' => SUBJECT, 'status' => 'active', 'issuerId' => 'agent.example.com', 'limit' => 20, 'cursor' => 'cur_test_1' },
                 sent_json(sent.last))
    assert_equal [[{ 'id' => MANDATE_ID, 'status' => 'active' }], 'cur_test_2', true], [page.items, page.next_cursor, page.has_more?]
    @identity.agent_mandates.search(subject_ref: SUBJECT)
    assert_equal({ 'subjectRef' => SUBJECT }, sent_json(sent.last))
    assert_equal %w[subjectRef status issuerId limit cursor], Lunixi::IDENTITY_AGENT_MANDATE_SEARCH_FIELDS
    assert_equal 'POST', Lunixi::IDENTITY_ROUTES.fetch('searchAgentMandates').fetch('method')

    assert_refused('subjectRef is required') { @identity.agent_mandates.search({}) }
    error = assert_refused('subjectRef') { @identity.agent_mandates.search(subject_ref: " #{SUBJECT}") }
    refute_includes error.message, SUBJECT
    assert_refused('status must be one of') { @identity.agent_mandates.search(subject_ref: SUBJECT, status: 'paused') }
    assert_refused('issuerId has an invalid format') { @identity.agent_mandates.search(subject_ref: SUBJECT, issuer_id: 'bad issuer') }
    assert_refused('limit must be an integer from 1 to 100') { @identity.agent_mandates.search(subject_ref: SUBJECT, limit: 101) }
    assert_refused('does not accept parentMandateId') { @identity.agent_mandates.search(subject_ref: SUBJECT, parent_mandate_id: MANDATE_ID) }
    assert_equal 2, sent.length
  end

  def test_emergency_stop
    @identity.agents.get_emergency_stop
    assert_equal ['GET', "#{AGENTS_PATH}/policy/emergency-stop"], [sent.last[:method], sent.last[:uri].path]
    @identity.agents.set_emergency_stop(suspended: true, reason: 'incident')
    assert_equal 'PUT', sent.last[:method]
    assert_equal({ 'suspended' => true, 'reason' => 'incident' }, sent_json(sent.last))
    assert_refused('reason is required') { @identity.agents.set_emergency_stop(suspended: true) }
    assert_refused('reason is required') { @identity.agents.set_emergency_stop(suspended: true, reason: '  ') }
    assert_refused('suspended must be a boolean') { @identity.agents.set_emergency_stop(suspended: 'yes') }
    assert_equal 2, sent.length
  end

  def test_delegation_settings_and_create_delegation
    @identity.agent_mandates.create(MANDATE.merge('delegation' => { 'allowed' => true, 'max_depth' => 2 }))
    assert_equal({ 'allowed' => true, 'maxDepth' => 2 }, sent_json(sent.last)['delegation'])
    @identity.agent_mandates.create_delegation(MANDATE_ID, MANDATE.merge('agent' => { 'issuerId' => 'helper.agent.example' },
                                                                         'agentProof' => PROOF, 'idempotencyKey' => 'delegate-0001'))
    assert_equal "#{MANDATES_PATH}/#{MANDATE_ID}/delegations", sent.last[:uri].path
    body = sent_json(sent.last)
    assert_equal 'delegate-0001', body['idempotencyKey']
    assert_equal 'mcp.shop.example', body.dig('agentProof', 'httpSignature', 'authority')
    refute body.key?('confirmation')

    assert_refused('delegation.maxDepth is required') { @identity.agent_mandates.create(MANDATE.merge('delegation' => { 'allowed' => true })) }
    assert_refused('from 1 to 3') { @identity.agent_mandates.create(MANDATE.merge('delegation' => { 'allowed' => true, 'maxDepth' => 4 })) }
    assert_refused('only accepted with allowed: true') do
      @identity.agent_mandates.create(MANDATE.merge('delegation' => { 'allowed' => false, 'maxDepth' => 1 }))
    end
    base = MANDATE.merge('agentProof' => PROOF, 'idempotencyKey' => 'delegate-0002')
    assert_refused('does not accept confirmation') { @identity.agent_mandates.create_delegation(MANDATE_ID, base.merge('confirmation' => {})) }
    assert_refused('agentProof.httpSignature is required') { @identity.agent_mandates.create_delegation(MANDATE_ID, base.merge('agentProof' => {})) }
    assert_refused('idempotencyKey is required') { @identity.agent_mandates.create_delegation(MANDATE_ID, base.except('idempotencyKey')) }
    assert_equal 2, sent.length
  end

  def test_delegation_refusal_is_an_api_error
    answer(400, { 'success' => false, 'code' => 'identity.agent_mandate.delegation_refused', 'message' => 'Refused.',
                  'details' => { 'field' => 'limits.totalMax', 'reason' => 'exceeds_parent' } })
    error = assert_raises(Lunixi::ApiError) do
      @identity.agent_mandates.create_delegation(MANDATE_ID, MANDATE.merge('agentProof' => PROOF, 'idempotencyKey' => 'delegate-0003'))
    end
    assert_equal [400, Lunixi::IdentityAgentErrorCode::MANDATE_DELEGATION_REFUSED], [error.status, error.code]
  end

  def test_chain_and_parent_mandate_filter
    answer(200, { 'success' => true, 'data' => { 'mandateId' => MANDATE_ID, 'depth' => 0, 'ancestors' => [], 'children' => [] } })
    answer(200, { 'success' => true, 'data' => [], 'pageInfo' => { 'hasMore' => false } })
    @identity.agent_mandates.get_chain(MANDATE_ID)
    assert_equal "#{MANDATES_PATH}/#{MANDATE_ID}/chain", sent.last[:uri].path
    @identity.agent_mandates.list(parent_mandate_id: MANDATE_ID)
    assert_includes sent.last[:uri].query, "parentMandateId=#{MANDATE_ID}"
    assert_refused('parentMandateId must be a UUID') { @identity.agent_mandates.list(parent_mandate_id: 'nope') }
  end

  def test_no_money_mandate
    request = MANDATE.except('limits').merge('actions' => [{ 'code' => 'account.balance_read' }, { 'code' => 'account.transactions_read' }])
    @identity.agent_mandates.create(request)
    refute sent_json(sent.last).key?('limits')
    @identity.agent_mandates.create(request.merge('limits' => { 'maxCount' => 20 }))
    assert_equal({ 'maxCount' => 20 }, sent_json(sent.last)['limits'])
    assert_refused('required unless actions lists only catalog actions') { @identity.agent_mandates.create(request.except('actions')) }
    assert_refused('required unless') { @identity.agent_mandates.create(request.merge('actions' => [{ 'code' => 'custom:report_export' }])) }
    assert_refused('confirmationAbove needs the money limits') { @identity.agent_mandates.create(request.merge('confirmationAbove' => '0')) }
    assert_refused('velocity[0].maxAmount needs the money limits') do
      @identity.agent_mandates.create(request.merge('velocity' => [{ 'windowSeconds' => 3600, 'maxAmount' => '100' }]))
    end
    assert_equal 2, sent.length
  end

  def test_verify_include_and_issuer_history
    base = { 'agentProof' => PROOF, 'surface' => 'mcp', 'idempotencyKey' => 'verify-test-0001' }
    @identity.agents.verify(base.merge('include' => %w[trust agentHistory]))
    assert_equal %w[trust agentHistory], sent_json(sent.last)['include']
    assert_refused('include[0] must be one of trust, agentHistory') { @identity.agents.verify(base.merge('include' => %w[score])) }
    assert_refused('include[1] is listed twice') { @identity.agents.verify(base.merge('include' => %w[trust trust])) }

    @identity.agents.get_issuer_history('agent.example.com', key_id: 'k1')
    assert_equal "#{AGENTS_PATH}/issuers/agent.example.com/history", sent.last[:uri].path
    assert_equal 'keyId=k1', sent.last[:uri].query
    answer(404, { 'success' => false, 'code' => 'identity.agent_history.issuer_not_found', 'message' => 'Agent issuer not found.' })
    error = assert_raises(Lunixi::ApiError) { @identity.agents.get_issuer_history('agent.example.com') }
    assert_equal [404, Lunixi::IdentityAgentErrorCode::HISTORY_ISSUER_NOT_FOUND], [error.status, error.code]
    assert_refused('issuerId has an invalid format') { @identity.agents.get_issuer_history('bad issuer') }
  end

  def test_endpoint_domains
    domain = { 'id' => DOMAIN_ID, 'domain' => 'mcp.shop.example' }
    answer(200, { 'success' => true, 'data' => { 'items' => [domain], 'maxItems' => 50 } })
    assert_equal 50, @identity.agents.list_endpoint_domains['maxItems']
    @identity.agents.add_endpoint_domain(domain: 'API.Shop.Example:8443')
    assert_equal({ 'domain' => 'API.Shop.Example:8443' }, sent_json(sent.last))
    @identity.agents.remove_endpoint_domain(DOMAIN_ID)
    assert_equal ['DELETE', "#{AGENTS_PATH}/endpoint-domains/#{DOMAIN_ID}"], [sent.last[:method], sent.last[:uri].path]
    assert_refused('domainId must be a UUID') { @identity.agents.remove_endpoint_domain('d-1') }
  end

  def test_endpoint_domain_is_checked_before_sending
    {
      'https://mcp.shop.example' => 'must not have a scheme', 'mcp.shop.example/path' => 'must not have a path',
      '*.shop.example' => 'must not be a wildcard', 'user@mcp.shop.example' => 'must not contain user info',
      'mcp shop.example' => 'must not contain whitespace', '192.0.2.10' => 'not an IP address',
      '[2001:db8::1]:443' => 'not an IP address', 'localhost' => 'invalid host name', 'mcp.shop.123' => 'invalid host name',
      '-mcp.shop.example' => 'invalid host name', 'mcp.shop.example:0' => 'invalid port', 'mcp.shop.example:08443' => 'invalid port',
      'mcp.shop.example:65536' => 'invalid port', '' => 'domain is required'
    }.each do |value, fragment|
      assert_refused(fragment) { @identity.agents.add_endpoint_domain(domain: value) }
    end
    assert_empty sent
  end

  def test_publisher_directory
    @identity.agents.list_publisher_directory
    assert_equal "#{AGENTS_PATH}/publisher-directory", sent.last[:uri].path
    @identity.agents.enable_publisher_directory_entry('example-agent')
    assert_equal ['POST', "#{AGENTS_PATH}/publisher-directory/example-agent/enable"], [sent.last[:method], sent.last[:uri].path]
    @identity.agents.disable_publisher_directory_entry('example-agent')
    assert_equal ['DELETE', "#{AGENTS_PATH}/publisher-directory/example-agent"], [sent.last[:method], sent.last[:uri].path]
    answer(409, { 'success' => false, 'code' => 'identity.agent_publisher_directory.entry_suspended', 'message' => 'Suspended.' })
    error = assert_raises(Lunixi::ApiError) { @identity.agents.enable_publisher_directory_entry('example-agent') }
    assert_equal [409, Lunixi::IdentityAgentErrorCode::PUBLISHER_DIRECTORY_ENTRY_SUSPENDED], [error.status, error.code]
    assert_refused('directoryId has an invalid format') { @identity.agents.enable_publisher_directory_entry('Example Agent') }
  end
end
