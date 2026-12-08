# frozen_string_literal: true

require_relative 'test_helper'

class FraudTest < Minitest::Test
  DECISION = { 'traceId' => 'trace_1', 'paymentId' => 'pay_1', 'decision' => 'allow' }.freeze

  def setup
    @decisions = [DECISION]
    @transport = RecordingTransport.new do |request|
      if request[:uri].path == '/api/v1/fraud/decision-logs'
        response(200, { 'data' => @decisions, 'pageInfo' => { 'hasMore' => false } })
      else
        response(200, { 'data' => {} })
      end
    end
    @sdk = client(transport: @transport)
  end

  def event(id = 'evt_1')
    { eventId: id, subjectType: 'CUSTOMER', eventType: 'payment.completed', occurredAt: '2026-11-15T10:00:00Z' }
  end

  def gateway_calls
    @transport.calls.reject { |request| request[:uri].path == '/api/v1/auth/token' }
  end

  def test_decision_log_list_and_get
    page = @sdk.fraud.decisions.list(paymentId: 'pay_1', decision: 'review', limit: 20, cursor: nil)
    assert_equal [DECISION], page['data']
    list = @transport.calls.last
    assert_equal ['GET', '/api/v1/fraud/decision-logs', 'paymentId=pay_1&decision=review&limit=20'],
                 [list[:method], list[:uri].path, list[:uri].query]

    @sdk.fraud.decisions.get('trace_1')
    assert_equal '/api/v1/fraud/decision-logs/trace_1', @transport.calls.last[:uri].path

    calls = gateway_calls.size
    assert_raises(Lunixi::ConfigurationError) { @sdk.fraud.decisions.list(tenantId: 'other') }
    assert_raises(Lunixi::ConfigurationError) { @sdk.fraud.decisions.get('') }
    assert_raises(Lunixi::ConfigurationError) { @sdk.fraud.decisions.get('trace/1') }
    assert_equal calls, gateway_calls.size
  end

  def test_latest_for_payment_reads_the_first_decision_or_nil
    assert_equal DECISION, @sdk.fraud.decisions.latest_for_payment('pay_1')
    assert_equal 'paymentId=pay_1&limit=1', @transport.calls.last[:uri].query
    @decisions = []
    assert_nil @sdk.fraud.decisions.latest_for_payment('pay_1')
    assert_raises(Lunixi::ConfigurationError) { @sdk.fraud.decisions.latest_for_payment(' ') }
  end

  def test_record_batch_sends_a_signed_json_array
    @sdk.fraud.events.record_batch([event('evt_1'), event('evt_2')], idempotency_key: idempotency_key)
    sent = @transport.calls.last
    assert_equal ['POST', '/api/v1/fraud/events/transactions/batch'], [sent[:method], sent[:uri].path]
    body = JSON.parse(sent[:body])
    assert_kind_of Array, body
    assert_equal(%w[evt_1 evt_2], body.map { |entry| entry['eventId'] })
    assert_equal idempotency_key, sent[:headers]['Idempotency-Key']
    assert sent[:headers].key?('X-Signature')
  end

  def test_record_batch_local_errors_send_nothing
    calls = gateway_calls.size
    [[], {}, [event.merge(eventId: nil)], ['evt_1'], Array.new(Lunixi::FraudEvents::BATCH_LIMIT + 1) { |index| event("evt_#{index}") }].each do |events|
      assert_raises(Lunixi::ConfigurationError) { @sdk.fraud.events.record_batch(events, idempotency_key: idempotency_key) }
    end
    assert_raises(Lunixi::ConfigurationError) { @sdk.fraud.events.record_batch([event], idempotency_key: nil) }
    assert_equal calls, gateway_calls.size
  end

  def test_record_event_and_events_record_use_the_same_signed_route
    @sdk.fraud.record_event(event, idempotency_key: idempotency_key)
    @sdk.fraud.events.record(event('evt_2'), idempotency_key: idempotency_key)
    gateway_calls.last(2).each do |sent|
      assert_equal '/api/v1/fraud/events/transactions', sent[:uri].path
      assert sent[:headers].key?('X-Signature')
    end
    assert_raises(Lunixi::ConfigurationError) { @sdk.fraud.events.record({ eventId: 'evt_3' }, idempotency_key: idempotency_key) }
  end

  def uk_claim
    { 'role' => 'sending', 'reportedAt' => '2026-11-24T09:15:00Z', 'externalClaimRef' => 'RCMS-2026-000123',
      'payerType' => 'individual', 'scamType' => 'impersonation_bank_police',
      'payments' => [{ 'executedAt' => '2026-11-23T16:02:00Z', 'amountMinor' => '250000', 'scheme' => 'faster_payments',
                       'receivingPspCode' => '040004' }] }
  end

  def claim_transport
    RecordingTransport.new do |request|
      if request[:uri].path == '/api/v1/fraud/uk-claims'
        response(201, { 'success' => true, 'data' => { 'id' => 'claim_1', 'caseId' => 'case_1', 'regime' => 'UK_APP_FPS',
                                                       'claimState' => 'open', 'channel' => 'api', 'deadlineAlerts' => [] } })
      else
        response(200, { 'data' => [], 'pageInfo' => {} })
      end
    end
  end

  def test_uk_claims_open_posts_the_claim_with_x_actor_id_and_unwraps_the_envelope
    transport = claim_transport
    claim = client(transport: transport).fraud.uk_claims.open(uk_claim, actor_id: 'analyst.7')
    assert_equal %w[claim_1 api], [claim['id'], claim['channel']]
    sent = api_calls(transport).last
    assert_equal ['POST', '/api/v1/fraud/uk-claims'], [sent[:method], sent[:uri].path]
    assert_equal 'analyst.7', sent[:headers]['X-Actor-Id']
    assert_equal '250000', JSON.parse(sent[:body])['payments'][0]['amountMinor']
  end

  def test_uk_claims_open_requires_a_valid_actor_id_before_any_request
    transport = claim_transport
    sdk = client(transport: transport)
    [nil, '', 'a:b', 'a b', 'x' * 65].each do |actor_id|
      error = assert_raises(Lunixi::ConfigurationError) { sdk.fraud.uk_claims.open(uk_claim, actor_id: actor_id) }
      assert_match(/X-Actor-Id/, error.message)
    end
    assert_empty api_calls(transport)
  end

  def test_uk_claims_open_rejects_unknown_fields_numeric_amounts_and_non_gbp_locally
    transport = claim_transport
    sdk = client(transport: transport)
    numeric = uk_claim.tap { |claim| claim['payments'][0]['amountMinor'] = 250_000 }
    staff = uk_claim.merge('payerStaffCount' => '12')
    turnover = uk_claim.merge('payerTurnoverOrBalanceEurMinor' => 100)
    {
      /merchantId/ => uk_claim.merge('merchantId' => 'other'),
      /tenantId/ => uk_claim.merge(tenantId: 'other'),
      /payments\[0\]\.amountMinor must be a minor-unit/ => numeric,
      /payerTurnoverOrBalanceEurMinor must be a minor-unit/ => turnover,
      /payerStaffCount/ => staff,
      /GBP/ => uk_claim.merge('currency' => 'EUR'),
      /1 to 200/ => uk_claim.merge('payments' => []),
      /role/ => uk_claim.merge('role' => 'payer'),
      /role is required/ => uk_claim.except('role'),
      /reportedAt/ => uk_claim.except('reportedAt'),
      /executedAt/ => uk_claim.tap { |claim| claim['payments'][0].delete('executedAt') },
      /amountMinor is required/ => uk_claim.tap { |claim| claim['payments'][0].delete('amountMinor') },
      /Unknown payments\[0\] field "iban"/ => uk_claim.tap { |claim| claim['payments'][0]['iban'] = 'GB00' }
    }.each do |message, claim|
      error = assert_raises(Lunixi::ConfigurationError, message.source) { sdk.fraud.uk_claims.open(claim, actor_id: 'analyst.7') }
      assert_match message, error.message
    end
    assert_empty api_calls(transport)
  end

  def test_uk_claims_open_accepts_1_to_200_payments
    transport = claim_transport
    sdk = client(transport: transport)
    payment = uk_claim['payments'][0]
    sdk.fraud.uk_claims.open(uk_claim.merge('payments' => Array.new(200) { payment }, 'payerStaffCount' => 4,
                                            payerAnnualIncomeGbpMinor: '0'), actor_id: ' analyst.7 ')
    assert_equal 'analyst.7', api_calls(transport).last[:headers]['X-Actor-Id']
    assert_raises(Lunixi::ConfigurationError) do
      sdk.fraud.uk_claims.open(uk_claim.merge('payments' => Array.new(201) { payment }), actor_id: 'analyst.7')
    end
    assert_equal 1, api_calls(transport).size
  end

  def test_x_actor_id_is_not_sent_on_other_fraud_calls
    transport = claim_transport
    client(transport: transport).fraud.decisions.list
    assert_nil api_calls(transport).last[:headers]['X-Actor-Id']
  end

  def test_fraud_webhook_event_types
    assert_equal 'fraud.uk_claim.deadline', Lunixi::FraudWebhookEvents::UK_CLAIM_DEADLINE
    assert_includes Lunixi::FRAUD_EVENT_TYPES, Lunixi::FraudWebhookEvents::UK_CLAIM_DEADLINE
    assert_equal %w[receiving_notify reimburse hard_close], Lunixi::UK_CLAIM_DEADLINE_KINDS
  end

  def test_card_present_evaluate_sends_point_of_sale
    point_of_sale = { 'terminalId' => 'T-0042', 'terminalLocation' => { 'country' => 'TR', 'city' => 'Istanbul' },
                      'entryMode' => 'contactless', 'original' => { 'paymentId' => 'pay_1', 'amount' => '125000', 'currency' => 'TRY' } }
    @sdk.fraud.evaluate({ 'channel' => Lunixi::CARD_PRESENT_CHANNEL, 'operationKind' => 'pos_refund', 'pointOfSale' => point_of_sale })
    body = JSON.parse(gateway_calls.last[:body])
    assert_equal ['card_present', 'pos_refund', point_of_sale], body.values_at('channel', 'operationKind', 'pointOfSale')
  end

  def test_point_of_sale_unknown_keys_fail_locally
    calls = gateway_calls.size
    [{ 'cardNumber' => '4111' }, { 'terminalLocation' => { 'street' => 'x' } }, { 'original' => { 'pan' => 'x' } }, 'T-1'].each do |pos|
      assert_raises(Lunixi::ConfigurationError) { @sdk.fraud.evaluate({ 'pointOfSale' => pos }) }
    end
    assert_equal calls, gateway_calls.size
  end

  def test_card_present_values
    assert_equal 11, Lunixi::POS_CONTEXT_EVENT_TYPES.size
    assert_equal 'settlement_reported', Lunixi::POS_CONTEXT_EVENT_TYPES.last
    assert_equal %w[chip contactless swipe manual qr other], Lunixi::POS_ENTRY_MODES
    assert_includes Lunixi::Fraud::FIELDS, 'pointOfSale'
  end
end
