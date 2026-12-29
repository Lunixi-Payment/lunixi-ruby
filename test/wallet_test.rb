# frozen_string_literal: true

require_relative 'test_helper'

# Wallet calls go through WALLET_ROUTES: path, method, body and key rule are checked before sending.
# Ids and values are synthetic.
class WalletTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- one test per wallet route contract
  END_USER = '0d8f6b1c-1111-4222-8333-444455556666'
  ACCOUNT = '0d8f6b1c-2222-4222-8333-444455556666'
  OPERATION = '0d8f6b1c-3333-4222-8333-444455556666'
  KEY = 'wallet-key-1'

  def setup
    @transport = RecordingTransport.new { response(200, { 'data' => { 'ok' => true } }) }
    @wallet = client(transport: @transport).wallet
  end

  def test_create_end_user_is_signed_with_the_key_and_the_body
    result = @wallet.end_users.create({ programId: 'prog_1', account_type: 'PERSONAL', phone: '+905550000000' }, idempotency_key: " #{KEY} ")
    call = api_calls(@transport).fetch(0)
    assert_equal({ 'ok' => true }, result)
    assert_equal ['POST', '/api/v1/wallet/end-users'], [call[:method], call[:uri].path]
    assert_equal({ 'programId' => 'prog_1', 'accountType' => 'PERSONAL', 'phone' => '+905550000000' }, sent_json(call))
    assert_equal KEY, call[:headers]['Idempotency-Key']
    assert call[:headers].key?('X-Signature')
  end

  def test_card_topup_requires_the_buyer_and_billing_address
    details = order_details
    request = { creditWalletAccountId: ACCOUNT, amount: '12550', currency: 'TRY' }
    error = assert_raises(Lunixi::ConfigurationError) { @wallet.topups.start_card(request, idempotency_key: KEY) }
    assert_equal 'startCardTopup requires buyer, billingAddress.', error.message
    error = assert_raises(Lunixi::ConfigurationError) do
      @wallet.topups.start_card(request.merge(buyer: details[:buyer].except(:ip), billing_address: details[:billingAddress]), idempotency_key: KEY)
    end
    assert_equal 'A wallet card top-up requires the order details: buyer.ip.', error.message
    assert_empty api_calls(@transport)

    @wallet.topups.start_card(request.merge(buyer: details[:buyer], billingAddress: details[:billingAddress]), idempotency_key: KEY)
    call = api_calls(@transport).fetch(0)
    assert_equal ['POST', '/api/v1/wallet/topups/card'], [call[:method], call[:uri].path]
    assert_equal %w[creditWalletAccountId amount currency buyer billingAddress], sent_json(call).keys
  end

  def test_reads_are_signed_and_filters_are_checked
    @wallet.end_users.list(programId: 'prog_1', limit: 20)
    call = api_calls(@transport).fetch(0)
    assert_equal '/api/v1/wallet/end-users', call[:uri].path
    assert_equal 'programId=prog_1&limit=20', call[:uri].query
    assert call[:headers].key?('X-Signature')
    assert_raises(Lunixi::ConfigurationError) { @wallet.end_users.list(sort: 'name') }
  end

  def test_business_end_user_without_phone_cancel_and_operation_lookup
    @wallet.end_users.create({ programId: 'prog_1', accountType: 'BUSINESS', externalCustomerId: 'biz-1' }, idempotency_key: KEY)
    @wallet.transfers.cancel_w2w(OPERATION, { endUserId: END_USER })
    @wallet.operations.list(createdFrom: '2026-12-22T00:00:00Z', orderRefPrefix: 'TABLE-12-', idempotencyKey: 'ord-1')
    create, cancel, lookup = api_calls(@transport)
    assert_equal({ 'programId' => 'prog_1', 'accountType' => 'BUSINESS', 'externalCustomerId' => 'biz-1' }, sent_json(create))
    assert_equal ['POST', "/api/v1/wallet/transfers/w2w/#{OPERATION}/cancel"], [cancel[:method], cancel[:uri].path]
    assert_nil cancel[:headers]['Idempotency-Key']
    assert_equal({ 'endUserId' => END_USER }, sent_json(cancel))
    assert_equal({ 'createdFrom' => '2026-12-22T00:00:00Z', 'orderRefPrefix' => 'TABLE-12-', 'idempotencyKey' => 'ord-1' },
                 URI.decode_www_form(lookup[:uri].query).to_h)
    error = assert_raises(Lunixi::ConfigurationError) do
      @wallet.end_users.create({ programId: 'prog_1', accountType: 'BUSINESS' }, idempotency_key: KEY)
    end
    assert_equal 'createEndUser requires externalCustomerId for a BUSINESS end user without phone.', error.message
    assert_equal 3, api_calls(@transport).size
  end

  def test_local_errors_send_nothing
    assert_raises(Lunixi::ConfigurationError) { @wallet.end_users.create({ programId: 'p', accountType: 'PERSONAL', phone: '1' }) }
    assert_raises(Lunixi::ConfigurationError) { @wallet.end_users.create({ programId: 'p', accountType: 'PERSONAL' }, idempotency_key: KEY) }
    assert_raises(Lunixi::ConfigurationError) do
      @wallet.end_users.create({ programId: 'p', accountType: 'PERSONAL', phone: '1', merchantId: 'm' }, idempotency_key: KEY)
    end
    assert_raises(Lunixi::ConfigurationError) { @wallet.transfers.quote_w2w(transfer(amount: 12_550)) }
    assert_raises(Lunixi::ConfigurationError) { @wallet.transfers.quote_w2w(transfer(amount: '125.50')) }
    assert_raises(Lunixi::ConfigurationError) { @wallet.transfers.quote_w2w(transfer(amount: '0')) }
    assert_raises(Lunixi::ConfigurationError) { @wallet.topups.refund(OPERATION, { reason: 'r', requesterPrincipal: 'a' }) }
    assert_raises(Lunixi::ConfigurationError) { @wallet.qr.revoke('') }
    assert_raises(Lunixi::ConfigurationError) { @wallet.end_users.freeze_end_user(END_USER, idempotency_key: "bad\nkey") }
    assert_raises(Lunixi::ConfigurationError) { @wallet.end_users.freeze_end_user(END_USER, idempotency_key: 'k' * 129) }
    assert_empty api_calls(@transport)
  end

  def test_a_route_without_a_key_refuses_one
    invoker = Lunixi::WalletInvoker.new(client(transport: @transport))
    assert_raises(Lunixi::ConfigurationError) { invoker.call('lookupWallet', body: { 'phone' => '1' }, idempotency_key: KEY) }
    assert_empty api_calls(@transport)
  end

  def test_short_wallet_keys_are_accepted
    @wallet.end_users.freeze_end_user(END_USER, reason: 'fraud check', idempotency_key: 'k1')
    call = api_calls(@transport).fetch(0)
    assert_equal "/api/v1/wallet/end-users/#{END_USER}/freeze", call[:uri].path
    assert_equal 'k1', call[:headers]['Idempotency-Key']
    assert_equal({ 'reason' => 'fraud check' }, sent_json(call))
  end

  def test_complete_puts_the_operation_id_in_the_body
    @wallet.transfers.complete_w2w(OPERATION, { endUserId: END_USER, integrityHash: 'h', nonce: 'n', otpCode: '123456' }, idempotency_key: KEY)
    call = api_calls(@transport).fetch(0)
    assert_equal "/api/v1/wallet/transfers/w2w/#{OPERATION}/complete", call[:uri].path
    assert_equal OPERATION, sent_json(call)['operationId']
    assert_raises(Lunixi::ConfigurationError) do
      @wallet.withdrawals.complete(OPERATION, { endUserId: END_USER, operationId: 'other', integrityHash: 'h', nonce: 'n' }, idempotency_key: KEY)
    end
  end

  def test_initiate_iban_transfer
    @wallet.transfers.initiate_w2_iban(transfer(amount: '12550').merge(beneficiaryName: 'Test Person', iban: 'TR000000000000000000000000'),
                                       idempotency_key: KEY)
    call = api_calls(@transport).fetch(0)
    assert_equal '/api/v1/wallet/transfers/w2iban', call[:uri].path
    assert_equal '12550', sent_json(call)['amount']
  end

  def test_bulk_payout_items_are_checked_row_by_row
    base = { programId: 'prog_1', sourceWalletAccountId: ACCOUNT, currency: 'TRY' }
    @wallet.bulk_payouts.create(base.merge(items: [{ targetType: 'WALLET', targetRef: 'W1', amount: '100' }]), idempotency_key: KEY)
    assert_equal [{ 'targetType' => 'WALLET', 'targetRef' => 'W1', 'amount' => '100' }], sent_json(api_calls(@transport).fetch(0))['items']
    assert_raises(Lunixi::ConfigurationError) { @wallet.bulk_payouts.create(base.merge(items: []), idempotency_key: KEY) }
    assert_raises(Lunixi::ConfigurationError) do
      @wallet.bulk_payouts.create(base.merge(items: [{ targetType: 'WALLET', targetRef: 'W1', amount: 100 }]), idempotency_key: KEY)
    end
    assert_raises(Lunixi::ConfigurationError) do
      @wallet.corporate.import_employees('corp_1', [{ phone: '1', iban: 'x' }], idempotency_key: KEY)
    end
  end

  def test_qr_image_is_bytes
    transport = RecordingTransport.new { response(200, '<svg/>', 'content-type' => 'image/svg+xml') }
    image = client(transport: transport).wallet.qr.image('qr_1', format: 'svg', scale: 4)
    call = api_calls(transport).fetch(0)
    assert_equal '<svg/>', image
    assert_equal 'format=svg&scale=4', call[:uri].query
    assert_match(%r{image/svg\+xml}, call[:headers]['Accept'])
    assert_raises(Lunixi::ConfigurationError) { @wallet.qr.image('qr_1', format: 'gif') }
    assert_raises(Lunixi::ConfigurationError) { @wallet.qr.image('qr_1', scale: 21) }
  end

  def test_lists_are_pages
    transport = RecordingTransport.new do
      response(200, { 'data' => { 'operations' => [{ 'operationId' => OPERATION }], 'nextCursor' => 'c2' } })
    end
    page = client(transport: transport).wallet.operations.list(endUserId: END_USER)
    assert_equal [{ 'operationId' => OPERATION }], page.items
    assert_equal 'c2', page.next_cursor
    assert page.has_more?
  end

  def test_freeze_does_not_replace_object_freeze
    resource = @wallet.end_users
    assert_same resource, resource.freeze
    assert resource.frozen?
    assert_empty api_calls(@transport)
  end

  def test_fee_quote_takes_the_customer_and_initiate_takes_the_signed_quote_back
    @wallet.fees.quote({ programId: 'prog_1', operationType: Lunixi::WalletFeeOperationType::W2IBAN_WITHDRAW, currency: 'TRY',
                         amount: '50000', endUserId: END_USER, rail: Lunixi::WalletFeeRail::FAST, recipientType: 'PERSONAL',
                         merchantEndUserId: ACCOUNT })
    iban = transfer(amount: '50000').merge(beneficiaryName: 'Ada', iban: 'TR330006100519786457841326', feeQuoteToken: 'signed.quote')
    @wallet.transfers.initiate_w2_iban(iban, idempotency_key: KEY)
    @wallet.withdrawals.initiate(iban, idempotency_key: KEY)
    calls = api_calls(@transport)
    assert_equal 'FAST', sent_json(calls.fetch(0))['rail']
    assert_equal END_USER, sent_json(calls.fetch(0))['endUserId']
    assert_equal 'signed.quote', sent_json(calls.fetch(1))['feeQuoteToken']
    assert_equal 'signed.quote', sent_json(calls.fetch(2))['feeQuoteToken']
  end

  def test_a_card_spending_quote_carries_the_merchant_code_spend_region_and_card_entry_mode
    @wallet.fees.quote({ programId: 'prog_1', operationType: Lunixi::WalletFeeOperationType::CARD_AUTH, currency: 'TRY',
                         amount: '50000', merchantCode: '5411', spendRegion: Lunixi::WalletFeeSpendRegion::INTERNATIONAL,
                         cardEntryMode: Lunixi::WalletFeeCardEntryMode::CONTACTLESS })
    body = sent_json(api_calls(@transport).fetch(0))
    assert_equal 'CARD_AUTH', body['operationType']
    assert_equal '5411', body['merchantCode']
    assert_equal 'INTERNATIONAL', body['spendRegion']
    assert_equal 'CONTACTLESS', body['cardEntryMode']
    assert_equal %w[DOMESTIC INTERNATIONAL], Lunixi::WalletFeeSpendRegion::ALL
    assert_equal %w[CONTACTLESS CHIP ECOMMERCE OTHER], Lunixi::WalletFeeCardEntryMode::ALL
  end

  def test_a_card_top_up_quote_flags_an_amount_the_fee_would_consume
    transport = RecordingTransport.new do
      response(200, { 'data' => { 'feeAmount' => '500', 'taxTotal' => '0', 'totalCharge' => '500', 'amountTooLow' => true } })
    end
    fees = client(transport: transport).wallet.fees
    quote = fees.quote({ programId: 'prog_1', operationType: Lunixi::WalletFeeOperationType::TOPUP_CARD, currency: 'TRY', amount: '300' })
    assert_same true, quote['amountTooLow']
    assert_equal 'WALLET_TOPUP_AMOUNT_TOO_LOW', Lunixi::WalletFeeErrorCode::TOPUP_AMOUNT_TOO_LOW
  end

  def test_fee_values_follow_the_gateway
    assert_equal 15, Lunixi::WalletFeeOperationType::ALL.size
    assert_includes Lunixi::WalletFeeOperationType::ALL, 'CARD_AUTH'
    %w[CASHOUT_ATM CASHOUT_QR TOPUP_TRANSFER BULK_PAYOUT_WALLET BULK_PAYOUT_IBAN CRYPTO_SWAP CRYPTO_TRANSFER].each do |value|
      assert_includes Lunixi::WalletFeeOperationType::ALL, value
    end
    assert_includes Lunixi::WalletOperationType::ALL, 'FEE_GOODWILL_CREDIT'
    assert_equal %w[NO_TARIFF TARIFF OWN_FEE DISCOUNT FREE ALLOWANCE], Lunixi::WalletFeeResultKind::ALL
    assert_equal %w[NO_FEE TARIFF OWN_FEE DISCOUNT FREE ALLOWANCE], Lunixi::WalletFeeReason::ALL
    assert_equal 14, Lunixi::WalletInitiationChannel::ALL.size
    assert_equal 'WALLET_BULK_INSUFFICIENT_FUNDS', Lunixi::WalletFeeErrorCode::BULK_INSUFFICIENT_FUNDS
  end

  def test_a_changed_fee_asks_for_a_new_quote
    ['quote expired: fee changed since quote — re-quote required',
     'quote expired: fee quote is no longer valid — re-quote required',
     'quote expired: fee schedule version changed since quote — re-quote required'].each do |message|
      assert Lunixi::WalletFeeErrorCode.requote_required?('WALLET_VALIDATION', message), message
    end
    assert Lunixi::WalletFeeErrorCode.requote_required?('WALLET_INTEGRITY_INVALID')
    refute Lunixi::WalletFeeErrorCode.requote_required?('WALLET_VALIDATION', 'amount must be positive')
    refute Lunixi::WalletFeeErrorCode.requote_required?('WALLET_LIMIT_EXCEEDED', 'quote expired: re-quote required')
    refute Lunixi::WalletFeeErrorCode.requote_required?('WALLET_VALIDATION')
  end

  def test_a_fee_requote_and_a_bulk_shortfall_are_read_without_keeping_the_message
    transport = RecordingTransport.new do
      response(400, { 'code' => 'WALLET_VALIDATION', 'message' => 'quote expired: fee changed since quote — re-quote required' })
    end
    wallet = client(transport: transport).wallet
    iban = transfer(amount: '50000').merge(beneficiaryName: 'Ada', iban: 'TR330006100519786457841326', feeQuoteToken: 'signed.quote')
    error = assert_raises(Lunixi::ApiError) { wallet.transfers.initiate_w2_iban(iban, idempotency_key: KEY) }
    assert_equal 'fee_requote_required', error.reason
    assert Lunixi::WalletFeeErrorCode.requote_required_error?(error)
    refute_includes error.message, 'quote expired'

    details = { 'requiredMinor' => '150310', 'availableMinor' => '150000', 'shortfallMinor' => '310', 'amountMinor' => '150000',
                'feeTotalMinor' => '300', 'taxTotalMinor' => '10', 'currency' => 'TRY' }
    transport = RecordingTransport.new { response(422, { 'code' => 'WALLET_BULK_INSUFFICIENT_FUNDS', 'message' => 'short', 'details' => details }) }
    error = assert_raises(Lunixi::ApiError) { client(transport: transport).wallet.bulk_payouts.approve('batch-1') }
    assert_equal details, error.details
    refute Lunixi::WalletFeeErrorCode.requote_required_error?(error)
  end

  def test_card_fee_status_and_fee_refund_purpose
    assert_equal %w[NONE RESERVED CHARGED RETURNED], Lunixi::WalletCardFeeStatus::ALL
    assert_equal 'CASHOUT_ATM', Lunixi::WalletFeeRefund.movement_of('FEE_REFUND:CASHOUT_ATM')
    [nil, '', 'ORDER', 'FEE_REFUND:', 'FEE_REFUND:x y'].each { |purpose| assert_nil Lunixi::WalletFeeRefund.movement_of(purpose) }
  end

  def test_price_basket_is_unkeyed_and_the_payment_carries_the_quote
    basket = [basket_item('10050')]
    @wallet.payments.price_basket({ amount: '10050', currency: 'TRY', basketItems: basket, buyerWalletNo: '5810763412' })
    @wallet.payments.request({ amount: '10050', currency: 'TRY', paymentPurpose: 'ORDER', basketItems: basket, buyerWalletNo: '5810763412',
                               priceQuoteId: 'q-1' }, idempotency_key: KEY)
    @wallet.payments.collect({ code: '123456', amount: '10050', currency: 'TRY', basketItems: basket, priceQuoteId: 'q-1' }, idempotency_key: KEY)
    price, pay, collect = api_calls(@transport)
    assert_equal ['POST', '/api/v1/wallet/baskets/price'], [price[:method], price[:uri].path]
    assert_nil price[:headers]['Idempotency-Key']
    assert_equal %w[amount currency basketItems buyerWalletNo], sent_json(price).keys
    assert_equal 'q-1', sent_json(pay)['priceQuoteId']
    assert_equal 'q-1', sent_json(collect)['priceQuoteId']
    assert_raises(Lunixi::ConfigurationError) do
      @wallet.payments.price_basket({ amount: '10050', currency: 'TRY', basketItems: basket, businessAccountId: ACCOUNT })
    end
    assert_raises(Lunixi::ConfigurationError) { @wallet.payments.price_basket({ amount: '10050', currency: 'TRY' }) }
    assert_equal 3, api_calls(@transport).size
  end

  def test_funding_cards_setup_state_list_and_removal
    details = order_details
    @wallet.end_users.start_funding_card_setup(END_USER, { buyer: details[:buyer], billingAddress: details[:billingAddress],
                                                           returnUrl: 'https://shop.example/cards' }, idempotency_key: 'fc-setup-1')
    @wallet.end_users.get_funding_card_setup(END_USER, 'setup-1')
    @wallet.end_users.list_funding_cards(END_USER)
    @wallet.end_users.delete_funding_card(END_USER, 'card-1')
    setup, state, list, removal = api_calls(@transport)
    base = "/api/v1/wallet/end-users/#{END_USER}/funding-cards"
    assert_equal ['POST', "#{base}/setup", 'fc-setup-1'], [setup[:method], setup[:uri].path, setup[:headers]['Idempotency-Key']]
    assert_equal %w[buyer billingAddress returnUrl], sent_json(setup).keys
    assert_equal ['GET', "#{base}/setups/setup-1"], [state[:method], state[:uri].path]
    assert_equal ['GET', base], [list[:method], list[:uri].path]
    assert_equal ['DELETE', "#{base}/card-1"], [removal[:method], removal[:uri].path]
    assert_nil removal[:headers]['Idempotency-Key']
    assert_raises(Lunixi::ConfigurationError) do
      @wallet.end_users.start_funding_card_setup(END_USER, { buyer: details[:buyer], billingAddress: details[:billingAddress] })
    end
    error = assert_raises(Lunixi::ConfigurationError) do
      @wallet.end_users.start_funding_card_setup(END_USER, { buyer: details[:buyer].except(:ip), billingAddress: details[:billingAddress] },
                                                 idempotency_key: 'fc-setup-1')
    end
    assert_equal 'A wallet funding card setup requires the order details: buyer.ip.', error.message
    assert_equal 4, api_calls(@transport).size
  end

  def test_claim_code_and_partner_coupons
    @wallet.coupons.claim_code('camp-1', { programId: 'prog_1', endUserId: END_USER, requestRef: 'claim-1' })
    @wallet.coupons.verify_partner({ programId: 'prog_1', couponCode: 'AB12-CD34' })
    @wallet.coupons.redeem_partner({ programId: 'prog_1', couponCode: 'AB12-CD34', partnerReference: 'till-7' }, idempotency_key: 'partner-redeem-1')
    @wallet.coupons.list_redemptions(channel: 'PARTNER')
    claim, verify, redeem, redemptions = api_calls(@transport)
    assert_equal ['POST', '/api/v1/wallet/campaigns/camp-1/claim-code', nil], [claim[:method], claim[:uri].path, claim[:headers]['Idempotency-Key']]
    assert_equal({ 'programId' => 'prog_1', 'endUserId' => END_USER, 'requestRef' => 'claim-1' }, sent_json(claim))
    assert_equal ['/api/v1/wallet/coupons/partner/verify', nil], [verify[:uri].path, verify[:headers]['Idempotency-Key']]
    assert_equal ['/api/v1/wallet/coupons/partner/redeem', 'partner-redeem-1'], [redeem[:uri].path, redeem[:headers]['Idempotency-Key']]
    assert_equal 'till-7', sent_json(redeem)['partnerReference']
    assert_equal 'channel=PARTNER', redemptions[:uri].query
    assert_raises(Lunixi::ConfigurationError) { @wallet.coupons.redeem_partner({ programId: 'prog_1', couponCode: 'AB12-CD34' }) }
    assert_equal 4, api_calls(@transport).size
  end

  def test_card_topup_methods_and_campaign_apply_mode_scope_and_channel
    details = order_details
    @wallet.topups.start_card({ creditWalletAccountId: ACCOUNT, amount: '12550', currency: 'TRY', buyer: details[:buyer],
                                billingAddress: details[:billingAddress], paymentMethods: %w[CARD BANK_TRANSFER] }, idempotency_key: KEY)
    scope = { categories: ['GROCERY'], storeCodes: ['S-1'] }
    @wallet.campaigns.create({ programId: 'prog_1', name: 'Instant', asset: 'TRY', applyMode: Lunixi::WalletCampaignApplyMode::INSTANT,
                               rewardSpendScope: scope, calculatorType: Lunixi::WalletCampaignCalculatorType::NTH_ITEM_DISCOUNT })
    @wallet.campaigns.create({ programId: 'prog_1', name: 'Partner', asset: 'TRY', kind: 'COUPON',
                               redemptionChannel: Lunixi::WalletCouponRedemptionChannel::PARTNER, partnerName: 'Partner Cafe' })
    topup, instant, partner = api_calls(@transport)
    assert_equal %w[CARD BANK_TRANSFER], sent_json(topup)['paymentMethods']
    assert_equal ['INSTANT', 'nth_item_discount', { 'categories' => ['GROCERY'], 'storeCodes' => ['S-1'] }],
                 sent_json(instant).values_at('applyMode', 'calculatorType', 'rewardSpendScope')
    assert_equal ['PARTNER', 'Partner Cafe'], sent_json(partner).values_at('redemptionChannel', 'partnerName')
    assert_equal %w[CARD BANK_TRANSFER OPEN_BANKING SHOPPING_LOAN], Lunixi::WalletTopupFormMethod::ALL
    assert_equal %w[VALID REDEEMED EXPIRED INACTIVE NOT_CLAIMED], Lunixi::WalletPartnerCouponStatus::ALL
    assert_equal 'WALLET_PRICE_QUOTE_EXPIRED', Lunixi::WalletPriceQuoteErrorCode::EXPIRED
  end

  def test_topup_methods_method_banks_loan_resend_and_consent
    details = order_details
    consent = { 'textId' => 'loan-consent-tr', 'version' => '2026-12-01', 'acceptedAt' => '2026-12-27T10:15:00Z' }
    @wallet.topups.get_methods('prog_1')
    @wallet.topups.list_method_banks(programId: 'prog_1', method: 'OPEN_BANKING')
    @wallet.topups.resend_loan_verification(OPERATION)
    @wallet.topups.start_loan(OPERATION, { offerId: 'offer-1', consent: consent }, idempotency_key: KEY)
    @wallet.topups.start_card({ creditWalletAccountId: ACCOUNT, amount: '12550', currency: 'TRY', buyer: details[:buyer],
                                billingAddress: details[:billingAddress], fundingCardId: 'fc-1', endUserId: END_USER }, idempotency_key: KEY)
    methods, banks, resend, start, card = api_calls(@transport)
    assert_equal ['GET', '/api/v1/wallet/programs/prog_1/topup-methods'], [methods[:method], methods[:uri].path]
    assert_equal ['GET', '/api/v1/wallet/topups/method/banks', 'programId=prog_1&method=OPEN_BANKING'],
                 [banks[:method], banks[:uri].path, banks[:uri].query]
    assert_equal ['POST', "/api/v1/wallet/topups/#{OPERATION}/loan/verification/resend", nil],
                 [resend[:method], resend[:uri].path, resend[:headers]['Idempotency-Key']]
    assert_equal({ 'offerId' => 'offer-1', 'consent' => consent }, sent_json(start))
    assert_equal ['fc-1', END_USER], sent_json(card).values_at('fundingCardId', 'endUserId')
    assert_raises(Lunixi::ConfigurationError) { @wallet.topups.list_method_banks(programId: 'prog_1') }
    assert_equal 5, api_calls(@transport).size
    assert_equal %w[WALLET_LOAN_CODE_INVALID WALLET_OTP_MAX_ATTEMPTS WALLET_OTP_EXPIRED WALLET_OTP_NOT_FOUND WALLET_OTP_COOLDOWN
                    WALLET_OTP_RESEND_LIMIT WALLET_LOAN_APPLICANT_INVALID WALLET_LOAN_NOT_ELIGIBLE WALLET_OPERATION_STATE_INVALID
                    WALLET_PAYMENT_UNAVAILABLE], Lunixi::WalletLoanTopupErrorCode::ALL
  end

  private

  def transfer(amount:)
    { endUserId: END_USER, sourceWalletAccountId: ACCOUNT, amount: amount, currency: 'TRY' }
  end
end
