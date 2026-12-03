# frozen_string_literal: true

require_relative 'test_helper'

# Refund to wallet: the signed refund and the read-only eligibility check (mirrors node/test/refund-to-wallet.test.js).
class RefundToWalletTest < Minitest::Test
  INTENT = 'pi_01HZX'
  KEY = 'rtw-order-key-0001'

  def setup
    @transport = RecordingTransport.new { response(200, { 'data' => { 'id' => INTENT, 'status' => 'REFUNDED' } }) }
    @sdk = client(transport: @transport)
  end

  # Verifies a request the way the gateway's signature guard does (Digest when there is a body).
  def signature_ok?(call)
    headers = call.fetch(:headers)
    body = call.fetch(:body)
    return false if body && headers['Digest'] != Lunixi::Signer.digest(body)
    return false if body.nil? && headers.key?('Digest')

    canonical = Lunixi::Signer.canonical(call.fetch(:method), call.fetch(:uri).request_uri, headers.fetch('X-Date'), headers.fetch('X-Nonce'),
                                         headers['Digest'])
    TEST_KEY.verify(nil, Base64.strict_decode64(headers.fetch('X-Signature')), canonical)
  end

  def test_the_field_lists_and_values_match_the_gateway
    assert_equal %w[amount reason programId customerId], Lunixi::REFUND_TO_WALLET_FIELDS
    assert_equal %w[customerId programId], Lunixi::REFUND_TO_WALLET_ELIGIBILITY_FIELDS
    assert_equal %w[STRONG WEAK NONE], Lunixi::RefundToWalletMatchStrength::ALL
    assert_equal %w[CUSTOMER_ID PHONE NONE], Lunixi::RefundToWalletMatchedBy::ALL
    assert_equal %w[MATCHED NO_CANDIDATE NOT_FOUND LOOKUP_UNAVAILABLE MARKETPLACE_EXCLUDED WALLET_REQUIRES_LIVE_PAYMENT],
                 Lunixi::RefundToWalletEligibilityReason::ALL
    assert_equal 'payment.refund.wallet_partial_unsupported', Lunixi::WALLET_PARTIAL_REFUND_UNSUPPORTED
  end

  def test_refund_to_wallet_is_signed_with_the_key_and_the_given_fields
    @sdk.payments.refund_to_wallet(INTENT, { amount: '1500', reason: 'store credit', program_id: 'wp_1', 'customerId' => 'cust_10241' },
                                   idempotency_key: KEY)
    call = api_calls(@transport).last
    assert_equal 'POST', call[:method]
    assert_equal "/api/v1/payments/#{INTENT}/refund-to-wallet", call[:uri].path
    assert_equal({ 'amount' => '1500', 'reason' => 'store credit', 'programId' => 'wp_1', 'customerId' => 'cust_10241' }, sent_json(call))
    assert_equal KEY, call[:headers]['Idempotency-Key']
    assert signature_ok?(call)
  end

  def test_an_empty_refund_to_wallet_sends_no_body
    @sdk.payments.refund_to_wallet(INTENT, idempotency_key: KEY)
    @sdk.payments.refund_to_wallet(INTENT, { amount: nil }, idempotency_key: 'rtw-order-key-0002')
    api_calls(@transport).each do |call|
      assert_nil call[:body], 'no amount: the remaining refundable amount, no body'
      assert signature_ok?(call)
    end
  end

  def test_eligibility_posts_the_customer_id_without_a_key
    answer = { 'eligible' => true, 'matchedBy' => 'CUSTOMER_ID', 'matchStrength' => 'STRONG', 'maskedTarget' => 'A*** L***',
               'defaultDestination' => 'CARD', 'reason' => 'MATCHED' }
    transport = RecordingTransport.new { response(200, { 'data' => answer }) }
    sdk = client(transport: transport)
    result = sdk.payments.refund_to_wallet_eligibility(INTENT, { customerId: 'cust_10241' })
    assert_equal 'CARD', result.dig('data', 'defaultDestination')
    call = api_calls(transport).last
    assert_equal 'POST', call[:method]
    assert_equal "/api/v1/payments/#{INTENT}/refund-to-wallet/eligibility", call[:uri].path
    assert_equal({ 'customerId' => 'cust_10241' }, sent_json(call))
    refute call[:headers].key?('Idempotency-Key')
    assert signature_ok?(call)

    sdk.payments.refund_to_wallet_eligibility(INTENT)
    assert_equal '{}', api_calls(transport).last[:body], 'an empty body is sent (signed)'
    assert signature_ok?(api_calls(transport).last)
  end

  def test_refund_to_wallet_calls_are_checked_before_sending
    payments = @sdk.payments
    cases = [
      [-> { payments.refund_to_wallet(INTENT, { amount: '1500' }, idempotency_key: nil) }, /Idempotency key/],
      [-> { payments.refund_to_wallet(INTENT, { amount: '1500' }, idempotency_key: 'short') }, /Idempotency key/],
      [-> { payments.refund_to_wallet(INTENT, { amount: 1500 }, idempotency_key: KEY) }, /positive canonical minor-unit/],
      [-> { payments.refund_to_wallet(INTENT, { amount: '0' }, idempotency_key: KEY) }, /positive canonical minor-unit/],
      [-> { payments.refund_to_wallet(INTENT, { amount: '15.00' }, idempotency_key: KEY) }, /positive canonical minor-unit/],
      [-> { payments.refund_to_wallet(INTENT, { phone: '+905551112233' }, idempotency_key: KEY) }, /does not accept phone/],
      [-> { payments.refund_to_wallet(INTENT, { paymentIntentId: INTENT }, idempotency_key: KEY) }, /does not accept paymentIntentId/],
      [-> { payments.refund_to_wallet(INTENT, { customerId: '' }, idempotency_key: KEY) }, /customerId must be a non-empty string/],
      [-> { payments.refund_to_wallet(INTENT, { programId: 7 }, idempotency_key: KEY) }, /programId must be a non-empty string/],
      [-> { payments.refund_to_wallet(INTENT, { customerId: 'a', customer_id: 'b' }, idempotency_key: KEY) }, /customerId is given twice/],
      [-> { payments.refund_to_wallet(INTENT, 'amount=1500', idempotency_key: KEY) }, /request must be a Hash/],
      [-> { payments.refund_to_wallet('', {}, idempotency_key: KEY) }, /Invalid resource identifier/],
      [-> { payments.refund_to_wallet('pi/../x', {}, idempotency_key: KEY) }, /Invalid resource identifier/],
      [-> { payments.refund_to_wallet_eligibility(INTENT, { amount: '1500' }) }, /does not accept amount/],
      [-> { payments.refund_to_wallet_eligibility(INTENT, { customerId: ' ' }) }, /customerId must be a non-empty string/],
      [-> { payments.refund_to_wallet_eligibility(' ') }, /Invalid resource identifier/]
    ]
    cases.each do |call, message|
      error = assert_raises(Lunixi::ConfigurationError) { call.call }
      assert_match message, error.message
    end
    assert_empty @transport.calls
  end
end
