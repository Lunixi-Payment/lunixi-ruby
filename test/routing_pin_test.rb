# frozen_string_literal: true

require_relative 'test_helper'

class RoutingPinTest < Minitest::Test
  CREDENTIAL_ID = '8b1f2c3d-4e5f-4a6b-8c7d-9e0f1a2b3c4d'

  def setup
    @transport = RecordingTransport.new { response(200, { 'data' => { 'connections' => [] } }) }
    @sdk = client(transport: @transport)
  end

  def order(body)
    { basketItems: [basket_item('10000')] }.merge(order_details).merge(body)
  end

  def test_values_match_the_contract
    assert_equal %w[PREFER STRICT], Lunixi::RoutingPinMode::ALL
    assert_equal %w[APPLIED FALLBACK], Lunixi::RoutingPinOutcome::ALL
    assert_equal 'payment.routing.pin_not_eligible', Lunixi::RoutingPinErrorCode::PIN_NOT_ELIGIBLE
    assert_equal 'payment.routing.pin_violation', Lunixi::RoutingPinErrorCode::PIN_VIOLATION
    assert_equal %w[PROVIDER_CREDENTIAL BLOCK_PROVIDER PAYMENT_METHOD ENVIRONMENT], Lunixi::RoutingPinMismatch::ALL
    assert_equal 'payment.connection.status_changed', Lunixi::PaymentConnectionEvents::STATUS_CHANGED
    assert_equal %w[ACTIVE MAINTENANCE INACTIVE DELETED], Lunixi::PaymentConnectionStatus::ALL
    assert_equal %w[credentialId merchantId providerCode displayName environment status previousStatus],
                 Lunixi::PAYMENT_CONNECTION_STATUS_CHANGED_FIELDS
    assert_includes Lunixi::DIRECT_METHOD_PAYMENT_FIELDS, 'routing'
    assert_includes Lunixi::SPLIT_PAYMENT_LEG_FIELDS, 'routing'
    assert_equal %w[environment], Lunixi::PAYMENT_LINK_CREATE_ONLY_FIELDS
    assert_equal 'subscription.routing_pin_blocked', Lunixi::SubscriptionEvents::ROUTING_PIN_BLOCKED
    assert_equal %w[requested blocked], Lunixi::SUBSCRIPTION_ROUTING_FIELDS
    assert_equal %w[code reason at], Lunixi::SUBSCRIPTION_ROUTING_BLOCK_FIELDS
    assert_equal %w[subscriptionId invoiceId routing code reason blockedAt], Lunixi::SUBSCRIPTION_ROUTING_PIN_BLOCKED_FIELDS
  end

  def test_an_invalid_pin_is_refused_locally
    [{}, { mode: 'STRICT' }, { credentialId: 'x' }, { providerCode: 'p', mode: 'ALWAYS' }, { providerCode: 'p', extra: 1 }, 'p'].each do |value|
      assert_raises(Lunixi::ConfigurationError) { Lunixi::RoutingPin.pin!(value) }
    end
  end

  def test_direct_payment_pin_rules
    card = order(paymentMethod: 'CARD', amount: '10000', currency: 'TRY', orderId: 'order_1', card: { cardUserKey: 'u', cardToken: 't' },
                 routing: { credentialId: CREDENTIAL_ID, mode: 'STRICT' })
    assert_equal({ 'credentialId' => CREDENTIAL_ID, 'mode' => 'STRICT' }, Lunixi::DirectMethodPaymentRequest.payload!(card)['routing'])
    wallet = order(paymentMethod: 'WALLET', amount: '10000', currency: 'TRY', orderId: 'order_1', wallet: { providerCode: 'wallet_a' },
                   routing: { providerCode: 'wallet_b' })
    assert_raises(Lunixi::ConfigurationError) { Lunixi::DirectMethodPaymentRequest.payload!(wallet) }
    transfer = order(paymentMethod: 'BANK_TRANSFER', amount: '10000', currency: 'TRY', orderId: 'order_1', bankTransfer: { bankCode: '0062' },
                     routing: { credentialId: CREDENTIAL_ID })
    assert_raises(Lunixi::ConfigurationError) { Lunixi::DirectMethodPaymentRequest.payload!(transfer) }
  end

  def test_split_leg_pin_names_its_path
    leg = { 'paymentMethod' => 'WALLET', 'amount' => '100', 'wallet' => { 'providerCode' => 'a' }, 'routing' => { 'providerCode' => 'b' } }
    error = assert_raises(Lunixi::ConfigurationError) { Lunixi::SplitPaymentRules.leg!(leg, 'legs[0]') }
    assert_match(/legs\[0\]\.routing/, error.message)
  end

  def test_installment_quote_carries_the_pin
    request = Lunixi::InstallmentOptionsRequest.new('1000', 'TRY').with_routing(providerCode: 'test_bank')
    assert_equal({ 'providerCode' => 'test_bank' }, request.to_h['routing'])
  end

  def test_connections_list_is_a_signed_get
    @sdk.payments.connections.list(payment_method: 'QR')
    call = api_calls(@transport).last
    assert_equal 'GET', call.fetch(:method)
    assert_equal '/api/v1/payments/connections', call.fetch(:uri).path
    assert_equal 'paymentMethod=QR_CODE', call.fetch(:uri).query
  end

  def test_routing_result_and_status_changed_event
    result = Lunixi::RoutingPin.result({ 'data' => { 'routing' => { 'outcome' => 'FALLBACK', 'reason' => 'NEW_REASON' } } })
    assert_equal 'NEW_REASON', result['reason']
    assert_nil Lunixi::RoutingPin.result({ 'data' => { 'paymentId' => 'p' } })
    change = Lunixi::PaymentConnectionStatusChanged.from_event(
      'payment.connection.status_changed',
      { 'credentialId' => CREDENTIAL_ID, 'merchantId' => 'm-1', 'providerCode' => 'p', 'displayName' => 'Next day',
        'environment' => 'LIVE', 'status' => 'DELETED', 'previousStatus' => 'ACTIVE' }
    )
    assert change.deleted?
    assert_equal ['m-1', 'Next day', 'LIVE', 'ACTIVE'], [change.merchant_id, change.display_name, change.environment, change.previous_status]
    assert_raises(Lunixi::ConfigurationError) { Lunixi::PaymentConnectionStatusChanged.from_event('connection.status_changed', {}) }
  end

  def test_installment_quote_routing_without_outcome
    routing = { 'requested' => { 'providerCode' => nil, 'credentialId' => CREDENTIAL_ID, 'mode' => 'STRICT' }, 'outcome' => nil,
                'reason' => 'MAINTENANCE' }
    result = Lunixi::RoutingPin.result({ 'data' => { 'binding' => false, 'routing' => routing } })
    assert_nil result['outcome']
    assert_equal 'MAINTENANCE', result['reason']
  end

  def test_payment_link_pin_is_in_checkout
    @sdk.payment_links.update('link-1', 1, { checkout: { paymentMethods: [], routing: { credentialId: CREDENTIAL_ID } } })
    assert_equal({ 'credentialId' => CREDENTIAL_ID }, sent_json(api_calls(@transport).last)['checkout']['routing'])
    assert_raises(Lunixi::ConfigurationError) { @sdk.payment_links.update('link-1', 1, { routing: { credentialId: CREDENTIAL_ID } }) }
    assert_raises(Lunixi::ConfigurationError) { @sdk.payment_links.update('link-1', 1, { checkout: { routing: { mode: 'STRICT' } } }) }
  end

  def test_subscription_update_routing
    answer = { 'data' => { 'id' => 'sub_1', 'status' => 'PAST_DUE', 'routing' => {
      'requested' => { 'providerCode' => nil, 'credentialId' => CREDENTIAL_ID, 'mode' => 'STRICT' },
      'blocked' => { 'code' => 'payment.routing.pin_not_eligible', 'reason' => 'TWO_D_NOT_SUPPORTED', 'at' => '2026-11-25T10:00:00.000Z' }
    } } }
    transport = RecordingTransport.new { response(200, answer) }
    sdk = client(transport: transport)
    subscription = sdk.subscriptions.update_routing('sub_1', { credentialId: CREDENTIAL_ID, mode: 'STRICT' }, reason: 'new account')
    sdk.subscriptions.update_routing('sub_1', nil)
    first, second = api_calls(transport).last(2)
    assert_equal 'POST', first.fetch(:method)
    assert_equal '/api/v1/subscriptions/subscriptions/sub_1/routing', first.fetch(:uri).path
    assert_equal({ 'routing' => { 'credentialId' => CREDENTIAL_ID, 'mode' => 'STRICT' }, 'reason' => 'new account' }, sent_json(first))
    assert_equal({ 'routing' => nil }, sent_json(second))
    routing = Lunixi::SubscriptionRouting.from_subscription(subscription)
    assert routing.blocked?
    assert_equal 'payment.routing.pin_not_eligible', routing.block_code
    assert_equal({ 'credentialId' => CREDENTIAL_ID, 'mode' => 'STRICT' }, routing.requested)
    assert_raises(Lunixi::ConfigurationError) { sdk.subscriptions.update_routing('sub_1', { mode: 'STRICT' }) }
    assert_raises(Lunixi::ConfigurationError) { sdk.subscriptions.update_routing('sub_1', nil, reason: 'x' * 501) }
    blocked = Lunixi::SubscriptionRoutingPinBlocked.from_event(
      'subscription.routing_pin_blocked',
      { 'subscriptionId' => 'sub_1', 'invoiceId' => 'inv_1', 'routing' => { 'credentialId' => CREDENTIAL_ID, 'mode' => 'STRICT' },
        'code' => 'payment.routing.pin_not_eligible', 'reason' => nil, 'blockedAt' => '2026-11-25T10:00:00.000Z' }
    )
    assert_equal 'inv_1', blocked.invoice_id
    assert_nil blocked.reason
  end
end
