# frozen_string_literal: true

require_relative 'test_helper'

# Bank accounts, transfers, saved recipients, FX and POS accounts: filters and bodies are checked before
# sending; transfer and order writes carry a generated or given key and are retried with it. Ids and
# values are synthetic.
class BankConnectTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- one test per catalog operation
  ACCOUNT = '0d8f6b1c-1111-4222-8333-444455556666'
  OTHER_ACCOUNT = '0d8f6b1c-2222-4222-8333-444455556666'
  POS_ACCOUNT = '0d8f6b1c-3333-4222-8333-444455556666'
  RECIPIENT = '0d8f6b1c-4444-4222-8333-444455556666'
  UUID_V4 = /\A[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}\z/
  SECRET = 'whsec_synthetic_test_only'

  def setup
    @transport = RecordingTransport.new { response(200, page_body) }
    @bank = client(transport: @transport).bank_connect
  end

  def test_list_transactions_builds_the_query_and_signs
    page = @bank.list_transactions(accountId: [ACCOUNT, OTHER_ACCOUNT], canonical_type: %w[FEE TAX], direction: 'DEBIT',
                                   bookedFrom: '2026-10-01T00:00:00Z', bookedTo: Time.utc(2026, 10, 31), minAmountMinor: '0', limit: 50)
    call = api_calls(@transport).fetch(0)
    assert_equal '/api/v1/bank-connect/transactions', call[:uri].path
    query = URI.decode_www_form(call[:uri].query).to_h
    assert_equal "#{ACCOUNT},#{OTHER_ACCOUNT}", query['accountId']
    assert_equal 'FEE,TAX', query['canonicalType']
    assert_equal '2026-10-31T00:00:00.000Z', query['bookedTo']
    assert call[:headers].key?('X-Signature')
    assert_equal [{ 'transactionId' => 'tx_1' }], page.items
    assert_equal 'c2', page.next_cursor
    assert page.has_more?
  end

  def test_filter_rules_fail_before_sending
    [
      -> { @bank.list_banks(sort: 'name') },
      -> { @bank.list_banks(limit: 0) },
      -> { @bank.list_banks(limit: 101) },
      -> { @bank.list_accounts(status: 'DEGRADED') },
      -> { @bank.list_connections(status: %w[ACTIVE PAUSED]) },
      -> { @bank.list_balances(accountId: Array.new(101) { |index| "acc_#{index}" }) },
      -> { @bank.list_balances(accountId: 'a,b') },
      -> { @bank.list_transactions(minAmountMinor: 100) },
      -> { @bank.list_transactions(minAmountMinor: '10.5') },
      -> { @bank.list_transactions(minAmountMinor: '500', maxAmountMinor: '100') },
      -> { @bank.list_transactions(bookedTo: '2026-10-31T00:00:00Z') },
      -> { @bank.list_transactions(bookedFrom: '2026-10-31T00:00:00Z', bookedTo: '2026-10-01T00:00:00Z') },
      -> { @bank.list_transactions(bookedFrom: '2026-01-01T00:00:00Z', bookedTo: '2026-05-01T00:00:00Z') },
      -> { @bank.list_transactions(direction: 'IN') },
      -> { @bank.list_accounts(currency: 'TL') }
    ].each { |call| assert_raises(Lunixi::ConfigurationError) { call.call } }
    assert_empty api_calls(@transport)
  end

  def test_request_sync_posts_without_a_key
    @bank.request_sync(ACCOUNT)
    call = api_calls(@transport).fetch(0)
    assert_equal ['POST', "/api/v1/bank-connect/accounts/#{ACCOUNT}/sync"], [call[:method], call[:uri].path]
    refute call[:headers].key?('Idempotency-Key')
  end

  def test_transfer_create_generates_a_uuid_key
    @bank.transfers.create(transfer_request)
    call = api_calls(@transport).fetch(0)
    assert_equal ['POST', '/api/v1/bank-connect/transfers'], [call[:method], call[:uri].path]
    assert_match UUID_V4, call[:headers]['Idempotency-Key']
    assert_equal({ 'accountId' => ACCOUNT, 'receiverIban' => 'TR330006100519786457841326', 'receiverName' => 'Test Receiver',
                   'amountMinor' => '150075', 'currency' => 'TRY', 'description' => 'Invoice 42' }, sent_json(call))
  end

  def test_transfer_create_sends_the_given_key_and_checks_it
    @bank.transfers.create(transfer_request, idempotency_key: 'payout-0001')
    assert_equal 'payout-0001', api_calls(@transport).fetch(0)[:headers]['Idempotency-Key']
    assert_raises(Lunixi::ConfigurationError) { @bank.transfers.create(transfer_request, idempotency_key: 'short') }
    assert_raises(Lunixi::ConfigurationError) { @bank.transfers.create(transfer_request, idempotency_key: 'has a space') }
    assert_equal 1, api_calls(@transport).size
  end

  def test_transfer_body_rules
    [
      transfer_request.merge(amountMinor: 150_075),
      transfer_request.merge(amountMinor: '0'),
      transfer_request.merge(receiverName: 'A'),
      transfer_request.merge(receiverIban: "TR#{'0' * 41}"),
      transfer_request.merge(paymentPurpose: 'not valid!'),
      transfer_request.merge(description: 'x' * 141),
      transfer_request.merge(environment: 'LIVE'),
      transfer_request.except(:accountId)
    ].each { |request| assert_raises(Lunixi::ConfigurationError) { @bank.transfers.create(request) } }
    assert_empty api_calls(@transport)
  end

  def test_a_5xx_or_network_error_is_retried_with_the_same_key_and_body
    answers = [:network, response(500, { 'code' => 'INTERNAL' }), response(201, { 'data' => { 'transfer' => { 'id' => 'bt_1' } } })]
    transport = RecordingTransport.new do
      answer = answers.shift
      raise Lunixi::TransportError, 'down' if answer == :network

      answer
    end
    result = client(transport: transport).bank_connect.transfers.create(transfer_request)
    calls = api_calls(transport)
    assert_equal({ 'transfer' => { 'id' => 'bt_1' } }, result)
    assert_equal 3, calls.size
    assert_equal 1, calls.map { |call| call[:headers]['Idempotency-Key'] }.uniq.size
    assert_equal 1, calls.map { |call| call[:body] }.uniq.size
  end

  def test_a_4xx_is_not_retried_and_carries_the_key
    transport = RecordingTransport.new { response(409, { 'code' => 'bank_connect.transfer.idempotency_conflict' }) }
    error = assert_raises(Lunixi::ApiError) { client(transport: transport).bank_connect.transfers.create(transfer_request, idempotency_key: 'payout-0001') }
    assert_equal 1, api_calls(transport).size
    assert_equal 'payout-0001', error.idempotency_key
    assert_equal 'bank_connect.transfer.idempotency_conflict', error.code
  end

  def test_retries_stop_after_the_budget
    transport = RecordingTransport.new { response(503, { 'code' => 'UNAVAILABLE' }) }
    error = assert_raises(Lunixi::ApiError) { client(transport: transport, max_retries: 1).bank_connect.fx.create_order({ quoteId: 'q_1' }) }
    assert_equal 2, api_calls(transport).size
    assert_match UUID_V4, error.idempotency_key
  end

  def test_transfer_list_filters
    @bank.transfers.list(status: %w[SUBMITTED COMPLETED], createdFrom: Time.utc(2026, 10, 1), limit: 10)
    query = URI.decode_www_form(api_calls(@transport).fetch(0)[:uri].query).to_h
    assert_equal({ 'status' => 'SUBMITTED,COMPLETED', 'createdFrom' => '2026-10-01T00:00:00.000Z', 'limit' => '10' }, query)
    assert_raises(Lunixi::ConfigurationError) { @bank.transfers.list(status: 'DONE') }
    assert_raises(Lunixi::ConfigurationError) { @bank.fx.list_orders(status: 'PROCESSING') }
  end

  def test_transfer_preview_sends_one_receiver_without_a_key
    @bank.transfers.preview(accountId: ACCOUNT, recipient_id: RECIPIENT, amountMinor: '150075', currency: 'try')
    call = api_calls(@transport).fetch(0)
    assert_equal ['POST', '/api/v1/bank-connect/transfers/preview'], [call[:method], call[:uri].path]
    refute call[:headers].key?('Idempotency-Key')
    assert call[:headers].key?('X-Signature')
    assert_equal({ 'accountId' => ACCOUNT, 'recipientId' => RECIPIENT, 'amountMinor' => '150075', 'currency' => 'TRY' }, sent_json(call))
    base = { accountId: ACCOUNT, amountMinor: '100' }
    [
      base,
      base.merge(receiverIban: 'TR330006100519786457841326', recipientId: RECIPIENT),
      base.merge(receiverAccountId: '   '),
      base.merge(receiverIban: "TR#{'0' * 41}"),
      base.merge(recipientId: RECIPIENT, receiverName: 'Test Receiver')
    ].each { |request| assert_raises(Lunixi::ConfigurationError) { @bank.transfers.preview(request) } }
    assert_equal 1, api_calls(@transport).size
  end

  def test_transfer_create_to_a_saved_recipient_or_own_account
    @bank.transfers.create({ accountId: ACCOUNT, recipientId: RECIPIENT, amountMinor: '5000' }, idempotency_key: 'payout-0001')
    assert_equal({ 'accountId' => ACCOUNT, 'recipientId' => RECIPIENT, 'amountMinor' => '5000' }, sent_json(api_calls(@transport).fetch(0)))
    @bank.transfers.create({ accountId: ACCOUNT, receiver_account_id: OTHER_ACCOUNT, amountMinor: '5000' })
    assert_equal({ 'accountId' => ACCOUNT, 'receiverAccountId' => OTHER_ACCOUNT, 'amountMinor' => '5000' }, sent_json(api_calls(@transport).fetch(1)))
    @bank.transfers.create(transfer_request.merge(saveRecipient: { nickname: '  Supplier  ' }))
    assert_equal({ 'nickname' => 'Supplier' }, sent_json(api_calls(@transport).fetch(2))['saveRecipient'])
    @bank.transfers.create(transfer_request.merge(save_recipient: {}))
    assert_equal({}, sent_json(api_calls(@transport).fetch(3))['saveRecipient'])
  end

  def test_transfer_receiver_rules
    [
      transfer_request.except(:receiverName),
      transfer_request.merge(recipientId: RECIPIENT),
      transfer_request.merge(saveRecipient: { alias: 'x' }),
      transfer_request.merge(saveRecipient: 'yes'),
      transfer_request.merge(saveRecipient: { nickname: 'n' * 65 })
    ].each { |request| assert_raises(Lunixi::ConfigurationError) { @bank.transfers.create(request) } }
    assert_empty api_calls(@transport)
  end

  def test_recipients_list_create_update_delete
    recipients = @bank.transfer_recipients
    page = recipients.list(q: '  Test ', limit: 10)
    call = api_calls(@transport).fetch(0)
    assert_equal ['GET', '/api/v1/bank-connect/transfer-recipients'], [call[:method], call[:uri].path]
    assert_equal({ 'q' => 'Test', 'limit' => '10' }, URI.decode_www_form(call[:uri].query).to_h)
    assert call[:headers].key?('X-Signature')
    assert_equal 'c2', page.next_cursor

    recipients.create(iban: 'TR330006100519786457841326', name: ' Test Receiver ', nickname: 'Supplier')
    call = api_calls(@transport).fetch(1)
    assert_equal ['POST', '/api/v1/bank-connect/transfer-recipients'], [call[:method], call[:uri].path]
    assert_equal({ 'iban' => 'TR330006100519786457841326', 'name' => 'Test Receiver', 'nickname' => 'Supplier' }, sent_json(call))
    refute call[:headers].key?('Idempotency-Key')

    recipients.update(RECIPIENT, nickname: '')
    call = api_calls(@transport).fetch(2)
    assert_equal ['PATCH', "/api/v1/bank-connect/transfer-recipients/#{RECIPIENT}"], [call[:method], call[:uri].path]
    assert_equal({ 'nickname' => '' }, sent_json(call))

    recipients.delete(RECIPIENT)
    call = api_calls(@transport).fetch(3)
    assert_equal ['DELETE', "/api/v1/bank-connect/transfer-recipients/#{RECIPIENT}"], [call[:method], call[:uri].path]
    assert_nil call[:body]
  end

  def test_recipient_rules_fail_before_sending
    recipients = @bank.transfer_recipients
    [
      -> { recipients.list(q: 'q' * 65) },
      -> { recipients.list(status: 'ACTIVE') },
      -> { recipients.create(iban: 'TR330006100519786457841326') },
      -> { recipients.create(iban: 'TR330006100519786457841326', name: 'X') },
      -> { recipients.create(iban: 'TR1', name: 'Test', nickname: 'n' * 65) },
      -> { recipients.update(RECIPIENT, {}) },
      -> { recipients.update(RECIPIENT, iban: 'TR1') },
      -> { recipients.update(' ', name: 'Test Receiver') },
      -> { recipients.delete('') }
    ].each { |call| assert_raises(Lunixi::ConfigurationError) { call.call } }
    assert_empty api_calls(@transport)
  end

  def test_pos_transactions_build_the_query_and_sign
    page = @bank.pos_accounts.list_transactions(POS_ACCOUNT, terminal_id: 'T-01', from: Time.utc(2026, 11, 1), to: '2026-11-15T00:00:00+03:00',
                                                             type: %w[SALE REFUND], cardBrand: ' VISA ', minAmountMinor: '0',
                                                             maxAmountMinor: '500000', provisional: false, limit: 25)
    call = api_calls(@transport).fetch(0)
    assert_equal ['GET', "/api/v1/bank-connect/pos-accounts/#{POS_ACCOUNT}/transactions"], [call[:method], call[:uri].path]
    assert_equal({ 'terminalId' => 'T-01', 'from' => '2026-11-01T00:00:00.000Z', 'to' => '2026-11-15T00:00:00+03:00', 'type' => 'SALE,REFUND',
                   'cardBrand' => 'VISA', 'minAmountMinor' => '0', 'maxAmountMinor' => '500000', 'provisional' => 'false', 'limit' => '25' },
                 URI.decode_www_form(call[:uri].query).to_h)
    assert call[:headers].key?('X-Signature')
    assert_equal [{ 'transactionId' => 'tx_1' }], page.items
  end

  def test_pos_filter_rules_fail_before_sending
    pos = @bank.pos_accounts
    [
      -> { pos.list_transactions(POS_ACCOUNT, connectionId: 'c_1') },
      -> { pos.list_transactions(POS_ACCOUNT, type: 'PURCHASE') },
      -> { pos.list_transactions(POS_ACCOUNT, cardBrand: 'VISA-1') },
      -> { pos.list_transactions(POS_ACCOUNT, minAmountMinor: '-1') },
      -> { pos.list_transactions(POS_ACCOUNT, minAmountMinor: '500', maxAmountMinor: '100') },
      -> { pos.list_transactions(POS_ACCOUNT, provisional: 'true') },
      -> { pos.list_transactions(POS_ACCOUNT, from: '2026-11-15T00:00:00Z', to: '2026-11-01T00:00:00Z') },
      -> { pos.list_transactions(POS_ACCOUNT, from: '2026-01-01T00:00:00Z', to: '2026-06-01T00:00:00Z') },
      -> { pos.list_statement(POS_ACCOUNT, from: '2026-12-01T00:00:00Z') },
      -> { pos.list_terminals(POS_ACCOUNT, terminalId: 'T-01') },
      -> { pos.get_day_summary(POS_ACCOUNT, '02.12.2026') },
      -> { pos.get_account('') }
    ].each { |call| assert_raises(Lunixi::ConfigurationError) { call.call } }
    assert_empty api_calls(@transport)
  end

  def test_pos_accounts_terminals_statement_day_and_sync
    pos = @bank.pos_accounts
    pos.list_accounts(connection_id: 'c_1')
    pos.get_account(POS_ACCOUNT)
    pos.list_terminals(POS_ACCOUNT, limit: 5)
    pos.list_statement(POS_ACCOUNT, from: '2026-12-01', to: '2026-12-31')
    pos.get_day_summary(POS_ACCOUNT, '2026-12-02')
    pos.request_sync(POS_ACCOUNT)
    calls = api_calls(@transport)
    base = '/api/v1/bank-connect/pos-accounts'
    assert_equal([['GET', base], ['GET', "#{base}/#{POS_ACCOUNT}"], ['GET', "#{base}/#{POS_ACCOUNT}/terminals"],
                  ['GET', "#{base}/#{POS_ACCOUNT}/statement"], ['GET', "#{base}/#{POS_ACCOUNT}/days/2026-12-02"],
                  ['POST', "#{base}/#{POS_ACCOUNT}/sync"]], calls.map { |call| [call[:method], call[:uri].path] })
    assert_equal({ 'connectionId' => 'c_1' }, URI.decode_www_form(calls.fetch(0)[:uri].query).to_h)
    assert_equal({ 'from' => '2026-12-01', 'to' => '2026-12-31' }, URI.decode_www_form(calls.fetch(3)[:uri].query).to_h)
    assert_nil calls.fetch(5)[:body]
    refute calls.fetch(5)[:headers].key?('Idempotency-Key')
  end

  def test_fx_quote_takes_exactly_one_amount_and_two_accounts
    @bank.fx.create_quote(sourceAccountId: ACCOUNT, targetAccountId: OTHER_ACCOUNT, sourceAmountMinor: '10000')
    call = api_calls(@transport).fetch(0)
    assert_equal '/api/v1/bank-connect/fx/quotes', call[:uri].path
    refute call[:headers].key?('Idempotency-Key')
    base = { sourceAccountId: ACCOUNT, targetAccountId: OTHER_ACCOUNT }
    assert_raises(Lunixi::ConfigurationError) { @bank.fx.create_quote(base) }
    assert_raises(Lunixi::ConfigurationError) { @bank.fx.create_quote(base.merge(sourceAmountMinor: '1', targetAmountMinor: '1')) }
    assert_raises(Lunixi::ConfigurationError) { @bank.fx.create_quote(base.merge(targetAccountId: ACCOUNT, sourceAmountMinor: '1')) }
    assert_equal 1, api_calls(@transport).size
  end

  def test_transaction_webhook_is_read_after_the_signature
    data = { transactionId: 'tx_1', accountId: ACCOUNT, amountMinor: '2500', direction: 'CREDIT', extra: 'dropped' }
    body, headers = signed_webhook({ id: 'evt_1', type: Lunixi::BankConnectEvents::TRANSACTION_RECEIVED, environment: 'TEST', data: data }, SECRET)
    event = Lunixi::BankConnectWebhook.parse(body, headers, verifier)
    assert_equal ['evt_1', 'bank_account.transaction.received', 'TEST'], [event.id, event.type, event.environment]
    assert_equal '2500', event['amountMinor']
    assert_nil event['receiptNo']
    refute event.data.key?('extra')
    assert_equal Lunixi::BANK_ACCOUNT_TRANSACTION_RECEIVED_FIELDS, event.data.keys
  end

  def test_transfer_webhook_and_wrong_types
    body, headers = signed_webhook({ id: 'evt_1', type: Lunixi::BankTransferEvents::FAILED,
                                     data: { transferId: 'bt_1', amountMinor: '150075', failureCode: 'bank_connect.transfer.rejected' } }, SECRET)
    event = Lunixi::BankTransferWebhook.parse(body, headers, verifier)
    assert_equal 'bank_connect.transfer.rejected', event['failureCode']
    assert_raises(Lunixi::WebhookError) { Lunixi::BankConnectWebhook.parse(body, headers, verifier) }
    body, headers = signed_webhook({ id: 'evt_1', type: 'payment.bank_transfer.received', data: { amount: '1' } }, SECRET)
    assert_raises(Lunixi::WebhookError) { Lunixi::BankTransferWebhook.parse(body, headers, verifier) }
    body, headers = signed_webhook({ id: 'evt_1', type: Lunixi::BankTransferEvents::CREATED, data: { amountMinor: 150_075 } }, SECRET)
    assert_raises(Lunixi::WebhookError) { Lunixi::BankTransferWebhook.parse(body, headers, verifier) }
    assert_raises(Lunixi::WebhookError) { Lunixi::BankTransferWebhook.parse(body, headers.merge('X-Lunixi-Signature' => "v2=#{'0' * 64}"), verifier) }
  end

  def test_pos_day_closed_webhook
    data = { acquiringAccountId: POS_ACCOUNT, businessDate: '2026-12-02', saleCount: 12, saleAmountMinor: '150000', refundCount: 1,
             refundAmountMinor: '5000', netAmountMinor: '145000', commissionAmountMinor: '2900', currency: 'TRY' }
    body, headers = signed_webhook({ id: 'evt_1', type: Lunixi::BankPosEvents::DAY_CLOSED, data: data }, SECRET)
    event = Lunixi::BankPosWebhook.parse(body, headers, verifier)
    assert_equal 'bank_pos.day_closed', event.type
    assert_equal [POS_ACCOUNT, 12, '145000'], [event['acquiringAccountId'], event['saleCount'], event['netAmountMinor']]
    assert_nil event['merchantNumber']
    assert_equal Lunixi::BANK_POS_DAY_CLOSED_FIELDS, event.data.keys
    assert_raises(Lunixi::WebhookError) { Lunixi::BankTransferWebhook.parse(body, headers, verifier) }
  end

  def test_provider_changed_webhook
    data = { previousConnectionId: 'conn_old', connectionId: 'conn_new', bankEftCode: '0134', bankName: 'Test Bank',
             previousProviderCode: 'AGGREGATOR_A', providerCode: 'BANK_A', providerDisplayName: nil, status: 'ACTIVE',
             accountLinks: [{ fromAccountId: ACCOUNT, toAccountId: OTHER_ACCOUNT, matchedBy: 'IBAN' }, 'not-a-link'],
             changedAt: '2026-12-04T10:00:00.000Z', extra: 'dropped' }
    body, headers = signed_webhook({ id: 'evt_1', type: Lunixi::BankConnectionEvents::PROVIDER_CHANGED, data: data }, SECRET)
    event = Lunixi::BankConnectionWebhook.parse(body, headers, verifier)
    assert_equal 'bank_connection.provider_changed', event.type
    assert_equal %w[conn_old conn_new AGGREGATOR_A BANK_A], event.data.values_at('previousConnectionId', 'connectionId', 'previousProviderCode',
                                                                                 'providerCode')
    assert_nil event['providerDisplayName']
    refute event.data.key?('extra')
    assert_equal Lunixi::BANK_CONNECTION_PROVIDER_CHANGED_FIELDS, event.data.keys
    assert_equal [{ 'fromAccountId' => ACCOUNT, 'toAccountId' => OTHER_ACCOUNT, 'matchedBy' => 'IBAN' }],
                 Lunixi::BankConnectionWebhook.account_links(event)
    assert_raises(Lunixi::WebhookError) { Lunixi::BankPosWebhook.parse(body, headers, verifier) }
    body, headers = signed_webhook({ id: 'evt_2', type: Lunixi::BankPosEvents::DAY_CLOSED, data: {} }, SECRET)
    assert_raises(Lunixi::WebhookError) { Lunixi::BankConnectionWebhook.parse(body, headers, verifier) }
  end

  def test_provider_changed_webhook_without_links
    body, headers = signed_webhook({ id: 'evt_1', type: Lunixi::BankConnectionEvents::PROVIDER_CHANGED, data: { accountLinks: nil } }, SECRET)
    assert_equal [], Lunixi::BankConnectionWebhook.account_links(Lunixi::BankConnectionWebhook.parse(body, headers, verifier))
  end

  def test_provider_choice_values
    assert_equal 'bank_connection.*', Lunixi::BankConnectionEvents::PATTERN
    assert_equal ['bank_connection.provider_changed'], Lunixi::BankConnectionEvents::ALL
    assert_equal %w[BANK_DIRECT AGGREGATOR SIMULATOR], Lunixi::BankProviderKind::ALL
    assert_equal %w[MANUAL API], Lunixi::BankOnboardingMode::ALL
    assert_equal %w[ENABLED DISABLED SETUP_REQUIRED BANK_DENIED UNAVAILABLE], Lunixi::BankCapabilityStatus::ALL
    assert_equal %w[merchant_disabled credential_fields signing_certificate provider_denied not_supported_by_provider],
                 Lunixi::BankCapabilityStatusReason::ALL
    assert_equal 'provider_migrated', Lunixi::BankConnectionStatusReason::PROVIDER_MIGRATED
    assert_equal %w[IBAN ACCOUNT_NUMBER], Lunixi::BankAccountLinkMatchedBy::ALL
  end

  def test_connection_provider_fields_pass_through
    connection = { 'connectionId' => 'conn_1', 'status' => 'ACTIVE', 'providerCode' => 'BANK_A', 'providerDisplayName' => 'Bank A',
                   'capabilities' => %w[ACCOUNT_LIST],
                   'capabilityStatus' => [{ 'capability' => 'POS_ACQUIRING', 'status' => 'DISABLED', 'reason' => 'merchant_disabled' },
                                          { 'capability' => 'FX_EXCHANGE', 'status' => 'SOMETHING_NEW' }] }
    transport = RecordingTransport.new { response(200, { 'data' => connection }) }
    answer = client(transport: transport).bank_connect.get_connection('conn_1')
    assert_equal 'BANK_A', answer['providerCode']
    assert_equal Lunixi::BankCapabilityStatusReason::MERCHANT_DISABLED, answer['capabilityStatus'][0]['reason']
    assert_equal 'SOMETHING_NEW', answer['capabilityStatus'][1]['status']
  end

  private

  def verifier
    Lunixi::WebhookVerifier.new(secret: SECRET, clock: -> { NOW })
  end

  def page_body
    { 'data' => { 'items' => [{ 'transactionId' => 'tx_1' }] }, 'pageInfo' => { 'hasMore' => true, 'nextCursor' => 'c2', 'totalCount' => nil } }
  end

  def transfer_request
    { accountId: ACCOUNT, receiverIban: 'TR330006100519786457841326', receiverName: ' Test Receiver ', amountMinor: '150075',
      currency: 'try', description: 'Invoice 42' }
  end
end
