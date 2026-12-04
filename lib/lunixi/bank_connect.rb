# frozen_string_literal: true

require 'securerandom'

module Lunixi
  # Bank accounts (/api/v1/bank-connect, product BANK_CONNECT): your connected bank accounts, balances
  # and transactions.
  #
  # Every call is signed, reads included (an unsigned request is 401 AUTH_HEADERS_MISSING). Scopes:
  # bank-connect:view for banks, connections, accounts and request_sync; bank-connect:transactions:view
  # for balances and transactions. The key decides the environment: a TEST key reads only test accounts,
  # a LIVE key only live ones. Connecting a bank and entering bank credentials happen in the Lunixi
  # dashboard only; another organisation's or environment's record is 404 like a missing one.
  #
  # Filters are checked before anything is sent (BANK_CONNECT_FILTERS): an unknown filter, a value
  # outside its set, limit outside 1–100, more than 100 account ids, a malformed amount or a bad date
  # window raises ConfigurationError. Filter keys are the wire names (snake_case works too).
  #
  # Money movement is on transfers (Lunixi::BankConnectTransfers), transfer_recipients
  # (Lunixi::BankConnectTransferRecipients) and fx (Lunixi::BankConnectFx), for a connection whose
  # capabilities include OUTGOING_TRANSFER / FX_EXCHANGE. The bank's merchant (POS) records are read on
  # pos_accounts (Lunixi::BankConnectPosAccounts) for a connection with POS_ACQUIRING.
  #
  # Answers are the envelope's data; lists return a Lunixi::ListPage.
  class BankConnect
    BASE = '/api/v1/bank-connect'
    attr_reader :transfers, :fx, :transfer_recipients, :pos_accounts

    def initialize(client, max_retries:, backoff:)
      @client = client
      invoker = BankTransferInvoker.new(client, max_retries: max_retries, backoff: backoff)
      @transfers = BankConnectTransfers.new(invoker)
      @fx = BankConnectFx.new(invoker)
      @transfer_recipients = BankConnectTransferRecipients.new(invoker)
      @pos_accounts = BankConnectPosAccounts.new(client)
    end

    # The bank catalogue: whether each bank can be connected and what is read from it. Each bank's
    # providers lists the providers it can be connected through (providerCode, displayName, kind
    # BankProviderKind, capabilities, onboardingMode BankOnboardingMode, recommended), the recommended one
    # first; empty for a COMING_SOON bank. The bank's capabilities are those of the recommended provider.
    # The provider is chosen in the Lunixi dashboard.
    def list_banks(**filters)
      page('/banks', 'listBanks', filters)
    end

    def iterate_banks(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list_banks(**query) }
    end

    # Your bank connections, newest first. status takes one value or an Array. A connection carries its
    # provider (providerCode, providerDisplayName), capabilities (only the ENABLED features) and
    # capabilityStatus — { capability, status, reason?, since? } per feature (BankCapabilityStatus,
    # BankCapabilityStatusReason). Changing the provider and turning features on or off happen in the
    # Lunixi dashboard only.
    def list_connections(**filters)
      page('/connections', 'listConnections', filters)
    end

    def iterate_connections(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list_connections(**query) }
    end

    # 404 bank_connect.connection.not_found for an unknown connection.
    def get_connection(connection_id)
      read("/connections/#{segment(connection_id, 'connectionId')}")
    end

    # Your connected accounts, newest first, each with its data freshness.
    def list_accounts(**filters)
      page('/accounts', 'listAccounts', filters)
    end

    def iterate_accounts(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list_accounts(**query) }
    end

    # 404 bank_connect.account.not_found for an unknown account.
    def get_account(account_id)
      read("/accounts/#{segment(account_id, 'accountId')}")
    end

    # Asks for a fresh read of the account from the bank (HTTP 202). It never reads earlier than the
    # bank's minimum interval: the answer is then SCHEDULED with scheduledAt, and a request while one is
    # waiting joins it. Nothing is written, so no Idempotency-Key. New transactions arrive by the
    # bank_account.transaction.received webhook. 409 bank_connect.connection.not_active when the
    # connection is not ACTIVE or DEGRADED; 429 RATE_LIMITED (RateLimitError, retry_after in seconds).
    def request_sync(account_id)
      RouteResponse.unwrap(@client.request('POST', "#{BASE}/accounts/#{segment(account_id, 'accountId')}/sync"))
    end

    # The latest balance of each account (bank-connect:transactions:view). Without accountId, every active
    # account of the key's environment.
    def list_balances(**filters)
      page('/balances', 'listBalances', filters)
    end

    def iterate_balances(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list_balances(**query) }
    end

    # Transactions, newest recorded first (receivedAt, which never changes, so paging forward never
    # skips a transaction that arrives late with an older bank date). bookedFrom (inclusive) / bookedTo
    # (exclusive) filter on the bank date: a Time or an ISO 8601 string with a time zone, at most 92 days
    # apart; bookedTo needs bookedFrom (bookedFrom alone runs up to now). minAmountMinor / maxAmountMinor
    # are inclusive minor-unit strings.
    def list_transactions(**filters)
      page('/transactions', 'listTransactions', filters)
    end

    def iterate_transactions(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list_transactions(**query) }
    end

    # One transaction with its detail fields (balanceAfterMinor, documentNo, bank).
    def get_transaction(transaction_id)
      read("/transactions/#{segment(transaction_id, 'transactionId')}")
    end

    def inspect
      '#<Lunixi::BankConnect>'
    end

    private

    def page(path, route, filters)
      RouteResponse.page(@client.request('GET', BASE + path, query: BankConnectFilters.read_query!(filters, route)))
    end

    def read(path)
      RouteResponse.unwrap(@client.request('GET', BASE + path))
    end

    def segment(value, field)
      RouteRequest.path!(":#{field}", field => value)
    end
  end

  # bank_connect.transfers: outgoing transfers from a connected account (/api/v1/bank-connect/transfers).
  #
  # Every route, reads included, is signed and needs bank-connect:transfer; the key must have an IP
  # allowlist and the request must come from a listed IP (403 bank_connect.auth.ip_allowlist_required /
  # ip_not_allowed); when the feature is turned off on the connection (capabilityStatus) the call is 409
  # bank_connect.capability.disabled (details.capability). With an API key there is no e-mail code: create answers SUBMITTED and the transfer
  # is queued for the bank. Follow it with get or the bank_transfer.* webhooks. The rail (own account,
  # same bank, FAST or EFT) is set when the transfer is created; preview shows it beforehand. Lunixi does
  # not check the balance.
  #
  # The receiver is exactly one of receiverIban (typed IBAN), recipientId (a saved recipient, see
  # bank_connect.transfer_recipients) or receiverAccountId (your own account on the same connection:
  # internal transfer).
  class BankConnectTransfers
    def initialize(invoker)
      @invoker = invoker
    end

    # Payment purpose codes the bank accepts on this connection: { items: [{ code, name, order }] }. Pass
    # one as paymentPurpose to create; leave it out for the bank's default.
    def list_purposes(connection_id)
      @invoker.data('listTransferPurposes', query: { 'connectionId' => RouteValue.text!(connection_id, 'connectionId') })
    end

    # Route preview: { rail, arrival, receiverBank, receiverIbanMasked, ownAccount, fastStatus, notes }.
    # Stores nothing and sends nothing to the bank. request: accountId, amountMinor, exactly one receiver
    # field (receiverIban | recipientId | receiverAccountId), optional currency. rail UNKNOWN: the bank
    # offers no preview; the transfer can still be sent. Creating the transfer applies the same rule
    # (transfer.plannedRail). notes are BankTransferPreviewNote codes.
    def preview(request)
      body = @invoker.body!('previewTransfer', request)
      BankTransferInvoker.check_receiver!('previewTransfer', body)
      body['currency'] = RouteValue.currency!(body['currency'], 'currency') if body.key?('currency')
      @invoker.post('previewTransfer', body)
    end

    # Creates an outgoing transfer (HTTP 201): { transfer, stepUp, replayed }. request: accountId, exactly
    # one receiver field — receiverIban (TR IBAN, at most 42 characters), recipientId (saved recipient) or
    # receiverAccountId (your own account, internal transfer) —, receiverName (2–140 characters; required
    # with receiverIban, otherwise the saved / account name is used when left out), amountMinor (a
    # positive minor-unit string: "150075" = 1,500.75 TRY), optional currency, paymentPurpose, description
    # (at most 140 characters) and saveRecipient ({ nickname: }: add or update the receiver in your saved
    # recipients once the bank accepts the transfer; ignored with receiverAccountId). The transfer
    # carries plannedRail, railFallbackFrom, recipientId and receiverAccountId.
    #
    # idempotency_key (8–200 printable ASCII) is generated (UUID v4) when nil; a network error or a 5xx
    # is retried with the same key and body. Keep your own key (e.g. your payout id) to retry safely
    # across processes: the same key and body answer the existing transfer with replayed: true, another
    # body is 409 bank_connect.transfer.idempotency_conflict. The key used is in transfer.idempotencyKey
    # and on ApiError#idempotency_key.
    def create(request, idempotency_key: nil)
      body = @invoker.body!('createTransfer', request)
      BankTransferInvoker.check_transfer!(body)
      @invoker.keyed('createTransfer', body, idempotency_key)
    end

    # Transfers, newest first. Filters: accountId, status (one or an Array of BankTransferStatus),
    # createdFrom (inclusive) / createdTo (exclusive) as a Time or an ISO 8601 string, limit 1–100, cursor.
    def list(**filters)
      @invoker.page('listTransfers', query: BankConnectFilters.transfer_query!(filters, 'listTransfers'))
    end

    def iterate(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list(**query) }
    end

    # 404 bank_connect.transfer.not_found for an unknown id.
    def get(transfer_id)
      @invoker.data('getTransfer', params: { 'transferId' => transfer_id })
    end

    def inspect
      '#<Lunixi::BankConnectTransfers>'
    end
  end

  # bank_connect.transfer_recipients: saved recipients (/api/v1/bank-connect/transfer-recipients). Same
  # scope and IP allowlist rule as transfers. The full IBAN is never returned (only ibanMasked); send
  # money to a saved recipient with transfers.create(recipientId: ...). One recipient per IBAN and
  # environment: creating an existing IBAN is 409 bank_connect.transfer.recipient_exists
  # (details.recipientId).
  class BankConnectTransferRecipients
    def initialize(invoker)
      @invoker = invoker
    end

    # Saved recipients, newest first. Filters: q (1–64 characters; name, nickname or bank name), limit
    # 1–100, cursor.
    def list(**filters)
      @invoker.page('listTransferRecipients', query: BankConnectFilters.transfer_query!(filters, 'listTransferRecipients'))
    end

    def iterate(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list(**query) }
    end

    # Adds a recipient (HTTP 201). request: iban (TR IBAN), name (2–140 characters), optional nickname (at
    # most 64 characters).
    def create(request)
      body = @invoker.body!('createTransferRecipient', request)
      body['name'] = BankTransferInvoker.name!('name', body['name'])
      body['nickname'] = BankTransferInvoker.nickname!(body['nickname']) if body.key?('nickname')
      @invoker.post('createTransferRecipient', body)
    end

    # Changes name and/or nickname; the IBAN cannot change. nickname: '' removes the nickname (sent as is).
    def update(recipient_id, changes)
      given = RouteRequest.wire_keys!(changes, %w[name nickname], 'updateTransferRecipient')
      body = {}
      body['name'] = BankTransferInvoker.name!('name', given['name']) if given.key?('name')
      body['nickname'] = BankTransferInvoker.nickname!(given['nickname']) if given.key?('nickname')
      raise ConfigurationError, 'updateTransferRecipient needs name or nickname.' if body.empty?

      @invoker.post('updateTransferRecipient', body, params: { 'recipientId' => recipient_id })
    end

    # Removes a recipient: { deleted: true }. Past transfers are not affected and the IBAN can be added
    # again.
    def delete(recipient_id)
      @invoker.data('deleteTransferRecipient', params: { 'recipientId' => recipient_id })
    end

    def inspect
      '#<Lunixi::BankConnectTransferRecipients>'
    end
  end

  # bank_connect.fx: currency exchange between two active accounts of one connection in different
  # currencies (/api/v1/bank-connect/fx). Same scope and IP allowlist rule as transfers; 409
  # bank_connect.capability.disabled when FX_EXCHANGE is turned off on the connection.
  #
  # Flow: list_rates (optional), create_quote, then create_order with the quote id before
  # quote.expiresAt (the bank sets the validity; see validForSeconds). The order is SUBMITTED and queued;
  # follow it with get_order. Exchange orders have no webhook.
  class BankConnectFx
    def initialize(invoker)
      @invoker = invoker
    end

    # Current rates on the connection: { items, refreshSeconds, fetchedAt }; rates are decimal strings.
    def list_rates(connection_id)
      @invoker.data('listFxRates', query: { 'connectionId' => RouteValue.text!(connection_id, 'connectionId') })
    end

    # Quotes an exchange (HTTP 201). request: sourceAccountId (you sell from it), targetAccountId (you buy
    # into it) and exactly one of sourceAmountMinor / targetAmountMinor (a positive minor-unit string of
    # that account's currency). Nothing is booked; a quote is used by one order.
    def create_quote(request)
      body = @invoker.body!('createFxQuote', request)
      if body.key?('sourceAmountMinor') == body.key?('targetAmountMinor')
        raise ConfigurationError, 'createFxQuote takes exactly one of sourceAmountMinor and targetAmountMinor.'
      end
      raise ConfigurationError, 'createFxQuote needs two different accounts.' if body['sourceAccountId'] == body['targetAccountId']

      @invoker.post('createFxQuote', body)
    end

    # Executes a quote (HTTP 201): { order, replayed }. request: quoteId, optional description (at most
    # 140 characters). idempotency_key follows the rule of transfers.create and is generated when nil.
    # 409 bank_connect.fx.quote_expired / quote_used: ask for a new quote.
    def create_order(request, idempotency_key: nil)
      body = @invoker.body!('createFxOrder', request)
      BankTransferInvoker.check_description!(body['description']) if body.key?('description')
      @invoker.keyed('createFxOrder', body, idempotency_key)
    end

    # Exchange orders, newest first. Filters: status (one or an Array of BankFxOrderStatus), limit, cursor.
    def list_orders(**filters)
      @invoker.page('listFxOrders', query: BankConnectFilters.transfer_query!(filters, 'listFxOrders'))
    end

    def iterate_orders(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list_orders(**query) }
    end

    # 404 bank_connect.fx.order_not_found for an unknown id.
    def get_order(order_id)
      @invoker.data('getFxOrder', params: { 'orderId' => order_id })
    end

    def inspect
      '#<Lunixi::BankConnectFx>'
    end
  end

  # Sends one route of BANK_TRANSFER_ROUTES, signed. The keyed writes (createTransfer, createFxOrder)
  # take the caller's key (checked) or a new UUID v4, and are retried with the same key and body after
  # a network error or a 5xx. Not a public API.
  class BankTransferInvoker
    # Exactly one of receiverIban / recipientId / receiverAccountId (the gateway answers 400
    # receiver.exactly_one_required otherwise); returns the receiver field.
    def self.check_receiver!(name, body)
      given = BANK_TRANSFER_RECEIVER_FIELDS.select { |key| body.key?(key) }
      raise ConfigurationError, "#{name} takes exactly one of #{BANK_TRANSFER_RECEIVER_FIELDS.join(', ')}." unless given.length == 1

      field = given.first
      body[field] = RouteValue.text!(body[field], field)
      if field == 'receiverIban' && body[field].length > BANK_TRANSFER_IBAN_MAX
        raise ConfigurationError, "'receiverIban' must be at most #{BANK_TRANSFER_IBAN_MAX} characters."
      end

      field
    end

    def self.check_transfer!(body)
      receiver = check_receiver!('createTransfer', body)
      raise ConfigurationError, 'createTransfer requires receiverName with receiverIban.' if receiver == 'receiverIban' && !body.key?('receiverName')

      body['receiverName'] = name!('receiverName', body['receiverName']) if body.key?('receiverName')
      body['saveRecipient'] = save_recipient!(body['saveRecipient']) if body.key?('saveRecipient')
      body['currency'] = RouteValue.currency!(body['currency'], 'currency') if body.key?('currency')
      if body.key?('paymentPurpose') && !(body['paymentPurpose'].is_a?(String) && body['paymentPurpose'].match?(BANK_TRANSFER_PAYMENT_PURPOSE_PATTERN))
        raise ConfigurationError, "'paymentPurpose' must be a code from list_purposes (letters, digits, underscore; at most 64)."
      end

      check_description!(body['description']) if body.key?('description')
      body
    end

    # A receiver or recipient name: 2–140 characters, trimmed.
    def self.name!(field, value)
      name = RouteValue.text!(value, field)
      return name if name.length.between?(BANK_TRANSFER_RECEIVER_NAME_MIN, BANK_TRANSFER_RECEIVER_NAME_MAX)

      raise ConfigurationError, "'#{field}' must be #{BANK_TRANSFER_RECEIVER_NAME_MIN}-#{BANK_TRANSFER_RECEIVER_NAME_MAX} characters."
    end

    # A saved recipient nickname: a String of at most 64 characters, trimmed ('' is kept).
    def self.nickname!(value)
      return value.strip if value.is_a?(String) && value.strip.length <= BANK_TRANSFER_RECIPIENT_NICKNAME_MAX

      raise ConfigurationError, "'nickname' must be a string of at most #{BANK_TRANSFER_RECIPIENT_NICKNAME_MAX} characters."
    end

    # saveRecipient: a Hash with an optional nickname; sent as {} or { 'nickname' => ... }.
    def self.save_recipient!(value)
      unless value.is_a?(Hash) && value.keys.all? { |key| key.to_s == 'nickname' }
        raise ConfigurationError, "'saveRecipient' must be a Hash with an optional nickname."
      end

      nickname = value.find { |key, _| key.to_s == 'nickname' }&.last
      nickname.nil? || nickname == '' ? {} : { 'nickname' => nickname!(nickname) }
    end

    def self.check_description!(value)
      return if value.is_a?(String) && value.length <= BANK_TRANSFER_DESCRIPTION_MAX

      raise ConfigurationError, "'description' must be a string of at most #{BANK_TRANSFER_DESCRIPTION_MAX} characters."
    end

    # The caller's key (checked) or a new UUID v4 for nil / ''.
    def self.idempotency_key_for(key)
      return SecureRandom.uuid if key.nil? || key == ''

      RouteRequest.printable_idempotency_key!(key)
    end

    def initialize(client, max_retries:, backoff:)
      @client = client
      @max_retries = max_retries
      @backoff = backoff
    end

    # The body of a write route: unknown or missing fields fail before sending; nil and '' are left out;
    # amounts are positive canonical minor-unit strings; other required fields non-empty strings (trimmed).
    def body!(name, request)
      route = BANK_TRANSFER_ROUTES.fetch(name)
      given = RouteRequest.wire_keys!(request, route['required'] + route['optional'], name)
      body = given.reject { |_, value| value == '' }
      body.each_key { |key| body[key] = amount!(key, body[key]) if BANK_TRANSFER_AMOUNT_FIELDS.include?(key) }
      missing = route['required'].reject { |key| body.key?(key) }
      raise ConfigurationError, "#{name} requires #{missing.join(', ')}." unless missing.empty?

      route['required'].each { |key| body[key] = RouteValue.text!(body[key], key) unless BANK_TRANSFER_AMOUNT_FIELDS.include?(key) }
      body
    end

    def data(name, params: {}, query: {})
      route = BANK_TRANSFER_ROUTES.fetch(name)
      RouteResponse.unwrap(@client.request(route['method'], RouteRequest.path!(route['path'], params), query: query))
    end

    def page(name, query:)
      route = BANK_TRANSFER_ROUTES.fetch(name)
      RouteResponse.page(@client.request(route['method'], route['path'], query: query))
    end

    def post(name, body, params: {})
      route = BANK_TRANSFER_ROUTES.fetch(name)
      RouteResponse.unwrap(@client.request(route['method'], RouteRequest.path!(route['path'], params), body: body))
    end

    # 1 + max_retries attempts with the same key and body; a network error or a 5xx is retried, anything
    # else is raised at once. An answered error carries the key as idempotency_key.
    def keyed(name, body, idempotency_key)
      key = self.class.idempotency_key_for(idempotency_key)
      path = BANK_TRANSFER_ROUTES.fetch(name)['path']
      attempt = 0
      begin
        RouteResponse.unwrap(@client.request('POST', path, body: body, idempotency_key: key, max_retries: 0))
      rescue TransportError, ApiError => e
        raise with_key(e, key), cause: nil unless retryable?(e) && attempt < @max_retries

        @backoff.call(attempt)
        attempt += 1
        retry
      end
    end

    private

    def amount!(key, value)
      Money.minor(value, positive: true)
    rescue ConfigurationError
      raise ConfigurationError, "'#{key}' must be a positive canonical minor-unit string such as \"150075\" (not a number).", cause: nil
    end

    def retryable?(error)
      error.is_a?(TransportError) || error.status.to_i >= 500
    end

    def with_key(error, key)
      return error unless error.is_a?(ApiError)

      error.class.new(status: error.status, code: error.code, request_id: error.request_id, retry_after: error.retry_after,
                      details: error.details, idempotency_key: key, message: error.message)
    end
  end
end
