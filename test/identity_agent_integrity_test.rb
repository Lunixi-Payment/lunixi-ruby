# frozen_string_literal: true

require_relative 'test_helper'

# Identity agents: integrity requirement (P16), transaction binding, confirmation statement and receipt (P17).
#
# Contract source: api-gateway dtos/create-agent-mandate.dto.ts (integrity, actions[].requireBodyBound),
# dtos/agent-mandate-reservation.dto.ts (commit binding fields, challenge body recipientDisplay),
# identity-agent.controller.ts (GET .../reservations/:reservationId/receipt); identity-service
# services/agent-confirmation.policy.ts, interfaces/agent-mandate.interface.ts, interfaces/agent-policy.interface.ts.
# Same scenarios as the Node SDK test/identity-agent-integrity.test.js. Shared vectors:
# contracts/vectors/identity-confirmation-challenge.json of the SDK monorepo (skipped when this checkout has no
# contracts/ folder). Every id, key, digest and reference here is made up.
class IdentityAgentIntegrityTest < Minitest::Test
  MANDATE_ID = '3b2e8f4a-1c5d-4e7f-9a0b-c1d2e3f4a5b6'
  RESERVATION_ID = '7c9e6679-7425-40de-944b-e07fc1f90ae7'
  CHALLENGE_ID = '9a8b7c6d-5e4f-4a3b-8c2d-1e0f9a8b7c6d'
  AGENTS_PATH = '/api/v1/identity/agents'
  MANDATE = {
    'subject' => { 'type' => 'account', 'id' => 'customer-001' }, 'agent' => { 'issuerId' => 'agent.example' },
    'limits' => { 'perTransactionMax' => '50000', 'totalMax' => '200000', 'currency' => 'TRY' },
    'validUntil' => '2027-01-08T00:00:00Z'
  }.freeze
  VECTOR_FILE = File.expand_path('../../contracts/vectors/identity-confirmation-challenge.json', __dir__)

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
    assert_equal 'body_not_bound', Lunixi::IDENTITY_AGENT_MANDATE_REASON_CODES[26]
    assert_equal %w[confirmed currency_mismatch action_mismatch recipient_mismatch agent_key_mismatch],
                 Lunixi::IDENTITY_AGENT_RESERVATION_OUTCOMES[9, 5]
    assert_equal 'body_not_bound', Lunixi::IDENTITY_AGENT_RECOMMENDATION_REASON_CODES[7]
    assert_equal %w[currency action recipientRef agentKeyId], Lunixi::IDENTITY_AGENT_RESERVATION_COMMIT_FIELDS.last(4)
    assert_equal %w[requireBodyBound], Lunixi::IDENTITY_AGENT_MANDATE_INTEGRITY_FIELDS
    assert_equal 'requireBodyBound', Lunixi::IDENTITY_AGENT_MANDATE_ACTION_FIELDS.last
    assert_includes Lunixi::IDENTITY_AGENT_MANDATE_CREATE_FIELDS, 'integrity'
    assert_equal %w[recipientDisplay], Lunixi::IDENTITY_AGENT_RESERVATION_CHALLENGE_FIELDS
    assert_equal %w[action amount currency recipient agentPublisher], Lunixi::IDENTITY_AGENT_CONFIRMATION_STATEMENT_FIELDS
    assert_equal 12, Lunixi::IDENTITY_AGENT_CONFIRMATION_CONTEXT_FIELDS.length
    assert_equal 'identity.agent_mandate.receipt_not_found', Lunixi::IdentityAgentErrorCode::RECEIPT_NOT_FOUND
    assert_equal ['GET', "#{AGENTS_PATH}/reservations/:reservationId/receipt"],
                 Lunixi::IDENTITY_ROUTES.fetch('getAgentReservationReceipt').values_at('method', 'path')
  end

  def test_create_sends_integrity_and_action_require_body_bound
    @identity.agent_mandates.create(MANDATE.merge('integrity' => { require_body_bound: true },
                                                  'actions' => [{ 'code' => 'transfer.fast', 'require_body_bound' => false },
                                                                { 'code' => 'account.balance_read' }]))
    body = sent_json(sent.last)
    assert_equal({ 'requireBodyBound' => true }, body['integrity'])
    assert_equal [{ 'code' => 'transfer.fast', 'requireBodyBound' => false }, { 'code' => 'account.balance_read' }], body['actions']
    @identity.agent_mandates.create(MANDATE)
    refute sent_json(sent.last).key?('integrity')
  end

  def test_malformed_integrity_is_refused_before_sending
    mandates = @identity.agent_mandates
    assert_refused('integrity.requireBodyBound must be a boolean') { mandates.create(MANDATE.merge('integrity' => {})) }
    assert_refused('must be a boolean') { mandates.create(MANDATE.merge('integrity' => { 'requireBodyBound' => 'yes' })) }
    assert_refused('integrity does not accept strict') do
      mandates.create(MANDATE.merge('integrity' => { 'requireBodyBound' => true, 'strict' => true }))
    end
    assert_refused('integrity must be an object') { mandates.create(MANDATE.merge('integrity' => true)) }
    assert_refused('actions[0].requireBodyBound must be a boolean') do
      mandates.create(MANDATE.merge('actions' => [{ 'code' => 'transfer.fast', 'requireBodyBound' => 1 }]))
    end
    assert_empty sent
  end

  def test_commit_sends_the_binding_fields_only_when_given
    step = { 'reservationId' => RESERVATION_ID, 'outcome' => 'action_mismatch', 'applied' => false }
    answer(200, { 'success' => true, 'data' => step })
    result = @identity.agents.commit_reservation(RESERVATION_ID, idempotency_key: 'commit-test-0201', amount: '12500', currency: 'TRY',
                                                                 action: 'transfer.fast', recipient_ref: 'beneficiary-42',
                                                                 agent_key_id: 'agent-key-2026-01')
    assert_equal step, result
    assert_equal({ 'amount' => '12500', 'idempotencyKey' => 'commit-test-0201', 'currency' => 'TRY', 'action' => 'transfer.fast',
                   'recipientRef' => 'beneficiary-42', 'agentKeyId' => 'agent-key-2026-01' }, sent_json(sent.last))
    @identity.agents.commit_reservation(RESERVATION_ID, idempotency_key: 'commit-test-0202')
    assert_equal({ 'idempotencyKey' => 'commit-test-0202' }, sent_json(sent.last))
  end

  def test_commit_binding_fields_are_checked_without_echoing_them
    agents = @identity.agents
    base = { idempotency_key: 'commit-test-0203' }
    assert_refused('currency has an invalid format') { agents.commit_reservation(RESERVATION_ID, base.merge(currency: 'try')) }
    assert_refused('action has an invalid format') { agents.commit_reservation(RESERVATION_ID, base.merge(action: 'Transfer')) }
    error = assert_refused('recipientRef') { agents.commit_reservation(RESERVATION_ID, base.merge(recipient_ref: ' TR001 ')) }
    refute_includes error.message, 'TR001'
    assert_refused('agentKeyId has an invalid format') { agents.commit_reservation(RESERVATION_ID, base.merge(agent_key_id: 'key with space')) }
    assert_empty sent
  end

  def test_challenge_recipient_display_and_statement
    statement = { 'action' => 'transfer.fast', 'amount' => '12500', 'currency' => 'TRY', 'recipient' => 'TR** **** **26',
                  'agentPublisher' => 'agent.example' }
    answer(200, { 'success' => true, 'data' => { 'challengeId' => CHALLENGE_ID } })
    answer(200, { 'success' => true, 'data' => { 'challengeId' => CHALLENGE_ID, 'statement' => statement } })
    @identity.agents.create_reservation_confirmation_challenge(RESERVATION_ID)
    assert_nil sent.last[:body]
    got = @identity.agents.create_reservation_confirmation_challenge(RESERVATION_ID, recipient_display: 'TR** **** **26')
    assert_equal ['POST', "#{AGENTS_PATH}/reservations/#{RESERVATION_ID}/confirmation-challenge"], [sent.last[:method], sent.last[:uri].path]
    assert_equal({ 'recipientDisplay' => 'TR** **** **26' }, sent_json(sent.last))
    assert_equal statement, got['statement']
  end

  def test_recipient_display_follows_the_server_rules
    agents = @identity.agents
    [['TR12 3456 7890 1234 5678 9012 34', 'must be masked: at most 6 digits'], ['٠١٢٣٤٥٦', 'must be masked'],
     ['   ', '1 to 128 characters'], ['x' * 129, '1 to 128 characters'], ["A*** Y\a***", 'invalid format'], [42, 'must be a string']]
      .each do |value, fragment|
        error = assert_refused(fragment) { agents.create_reservation_confirmation_challenge(RESERVATION_ID, recipient_display: value) }
        refute_includes error.message, value if value.is_a?(String) && !value.strip.empty?
      end
    assert_empty sent
  end

  def test_get_reservation_receipt
    receipt = { 'reservationId' => RESERVATION_ID, 'mandateId' => MANDATE_ID, 'receipt' => nil, 'receiptDigest' => 'b' * 64,
                'signingAlg' => 'ES256', 'verifiable' => false, 'createdAt' => '2026-12-11T10:01:00.000Z' }
    answer(200, { 'success' => true, 'data' => receipt })
    answer(404, { 'success' => false, 'code' => 'identity.agent_mandate.receipt_not_found', 'message' => 'Receipt not found.',
                  'meta' => { 'statusCode' => 404 } })
    assert_equal receipt, @identity.agents.get_reservation_receipt(RESERVATION_ID)
    assert_equal ['GET', "#{AGENTS_PATH}/reservations/#{RESERVATION_ID}/receipt"], [sent.last[:method], sent.last[:uri].path]
    error = assert_raises(Lunixi::ApiError) { @identity.agents.get_reservation_receipt(RESERVATION_ID) }
    assert_equal [404, Lunixi::IdentityAgentErrorCode::RECEIPT_NOT_FOUND], [error.status, error.code]
    assert_refused('reservationId must be a UUID') { @identity.agents.get_reservation_receipt('res-1') }
  end

  def test_confirmation_challenge_shared_vectors
    skip 'contracts/ is not in this checkout' unless File.file?(VECTOR_FILE)

    suite = JSON.parse(File.read(VECTOR_FILE))
    assert_operator suite['vectors'].length, :>=, 3
    assert_operator suite['rejected'].length, :>=, 3
    suite['vectors'].each do |vector|
      assert_equal vector['canonical'], Lunixi::IdentityArgumentsDigest.canonical(vector['context']), vector['name']
      assert_equal vector['contextDigest'], Lunixi::ConfirmationChallenge.context_digest(vector['context']), vector['name']
      assert_equal vector['challenge'], Lunixi::ConfirmationChallenge.derive(vector['serverNonce'], vector['contextDigest']), vector['name']
      assert Lunixi::ConfirmationChallenge.verify(vector), vector['name']
      assert Lunixi::IdentityAgents.verify_confirmation_challenge(vector.except('contextDigest')), vector['name']
    end
    suite['rejected'].each { |rejected| refute Lunixi::ConfirmationChallenge.verify(rejected), rejected['name'] }
  end

  def test_a_challenge_that_is_not_derived_is_false
    refute Lunixi::ConfirmationChallenge.verify({ 'challengeId' => CHALLENGE_ID, 'challenge' => 'Y2hhbGxlbmdl', 'purpose' => 'mandate_create' })
    refute Lunixi::ConfirmationChallenge.verify({ 'serverNonce' => '!', 'context' => {}, 'challenge' => 'x' })
    assert_raises(Lunixi::ConfigurationError) { Lunixi::ConfirmationChallenge.verify(nil) }
    assert_refused('serverNonce must be the base64url of 32 bytes') { Lunixi::ConfirmationChallenge.derive('short', 'a' * 64) }
    assert_refused('contextDigest must be 64 lowercase hex') { Lunixi::ConfirmationChallenge.derive('A' * 43, 'A' * 64) }
  end
end
