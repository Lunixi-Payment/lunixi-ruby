# frozen_string_literal: true

module Lunixi
  # Wallet (/api/v1/wallet/*): the merchant, server-to-server surface of the closed-loop wallet.
  #
  # Every call is signed, reads included; the merchant, its programs and its end users come from the
  # signing key. The key needs the WALLET_SERVICE product (403 PRODUCT_NOT_ENABLED otherwise) and the
  # wallet permission of the route (403 WALLET_INSUFFICIENT_SCOPE otherwise): wallet:*:read for reads,
  # wallet:program|enduser|limit|fee:manage for set-up, wallet:operation:intervene to move money inside
  # the wallet, wallet:bank-payout:operate for IBAN transfers and bank withdrawals, wallet:qr:manage,
  # wallet:bulk:create, wallet:bulk:approve and wallet:enduser:kyc-override for the KYC level.
  #
  # Bodies and filters are checked against WALLET_ROUTES before anything is sent: an unknown field, a
  # missing required field, a non-canonical amount (a number or a decimal) or a missing Idempotency-Key
  # raises ConfigurationError. Keys are the wire names (String or Symbol; snake_case works too). Amounts
  # are minor units as digit strings ("12550" = 125.50 TRY). A call that moves money for an end user names
  # that end user (endUserId, buyerEndUserId); the source account must belong to them (404
  # WALLET_NOT_FOUND otherwise).
  #
  # Answers are the envelope's data; lists return a Lunixi::ListPage.
  #
  # Customer sessions: customer_sessions opens a merchant-vouched session for an end user created with
  # customerContact (permission wallet:customer-session:create); portal(customer_key:, token_store:) then
  # calls the customer's own portal routes with that session.
  class Wallet
    attr_reader :programs, :end_users, :wallets, :deposits, :corporate, :fees, :transfers, :withdrawals, :operations, :topups,
                :payments, :qr, :bulk_payouts, :rewards, :promo_credits, :segments, :loyalty, :referrals, :coupons, :quests,
                :leaderboards, :campaigns, :customer_sessions

    def initialize(client, clock: -> { Time.now.utc }, sleeper: ->(seconds) { sleep(seconds) })
      @client = client
      @invoker = WalletInvoker.new(client)
      @programs = WalletPrograms.new(@invoker)
      @end_users = WalletEndUsers.new(@invoker)
      @wallets = WalletAccounts.new(@invoker)
      @deposits = WalletDeposits.new(@invoker)
      @corporate = WalletCorporate.new(@invoker)
      @fees = WalletFees.new(@invoker)
      @transfers = WalletTransfers.new(@invoker)
      @withdrawals = WalletWithdrawals.new(@invoker)
      @operations = WalletOperations.new(@invoker)
      @topups = WalletTopups.new(@invoker)
      @payments = WalletPayments.new(@invoker)
      @qr = WalletQr.new(@invoker)
      @bulk_payouts = WalletBulkPayouts.new(@invoker)
      @rewards = WalletRewards.new(@invoker)
      @promo_credits = WalletPromoCredits.new(@invoker)
      @segments = WalletSegments.new(@invoker)
      @loyalty = WalletLoyalty.new(@invoker)
      @referrals = WalletReferrals.new(@invoker)
      @coupons = WalletCoupons.new(@invoker)
      @quests = WalletQuests.new(@invoker)
      @leaderboards = WalletLeaderboards.new(@invoker)
      @campaigns = WalletCampaigns.new(@invoker)
      @customer_sessions = WalletCustomerSessions.new(@invoker)
      # One refresher per client: the single-flight lock is per customer across every portal client this
      # Lunixi::Client hands out.
      @customer_tokens = WalletCustomerTokens.new(@customer_sessions, clock: clock, sleeper: sleeper)
    end

    # Checks that the key reaches the wallet (signature, product, a wallet:*:manage permission).
    def ping
      @invoker.data('ping')
    end

    # The customer's own portal routes (/api/portal/v1/wallet/me/*) with a merchant-vouched session. Every
    # call carries Authorization: Bearer <accessToken> and the Ed25519 signature of this client's key (the
    # key that opened the session); the merchant access token is never sent.
    #
    # customer_key names the customer in token_store (for example "#{program_id}:#{external_customer_id}");
    # token_store keeps the session tokens (get / set / delete, optional with_lock; encrypted at rest by
    # you). The access token is refreshed when it expires within refresh_skew_seconds (0–600) or the
    # gateway reports it expired, one refresh at a time per customer.
    # end_user_ip: the end user's IP (IPv4 or IPv6), sent as X-Lunixi-End-User-Ip on every portal call.
    def portal(customer_key:, token_store:, refresh_skew_seconds: WalletPortal::DEFAULT_REFRESH_SKEW_SECONDS, end_user_ip: nil)
      WalletPortal.new(@client, @customer_tokens, customer_key: customer_key, token_store: token_store,
                                                  refresh_skew_seconds: refresh_skew_seconds, end_user_ip: end_user_ip)
    end

    def inspect
      '#<Lunixi::Wallet>'
    end
  end

  # Sends one route of WALLET_ROUTES, signed, after checking the path segments, the body (field list,
  # amounts, nested rows), the filters and the Idempotency-Key rule. Not a public API.
  class WalletInvoker
    ROUTE = %r{\A/api/v1/wallet(?:[/?]|\z)}
    QR_IMAGE_ACCEPT = 'image/svg+xml, image/png, application/json'
    CONTROL_CHARACTERS = /[\x00-\x1f\x7f]/

    # The Idempotency-Key of a wallet route: 1–128 characters without control characters, trimmed (the
    # gateway trims the header too).
    def self.idempotency_key!(key, operation = nil)
      value = key.is_a?(String) ? key.strip : ''
      if value.empty?
        raise ConfigurationError, "A stable Idempotency-Key is required#{" for #{operation}" if operation}. Reuse the same key when " \
                                  'retrying the same operation.'
      end
      if value.length > WALLET_IDEMPOTENCY_KEY_MAX || value.match?(CONTROL_CHARACTERS)
        raise ConfigurationError, "The Idempotency-Key must be 1-#{WALLET_IDEMPOTENCY_KEY_MAX} characters without control characters."
      end

      value
    end

    # Minor units only: a positive canonical digit string of at most 18 digits. A number or a decimal is
    # refused, never rounded.
    def self.amount!(value, field)
      return value if value.is_a?(String) && value.match?(WALLET_AMOUNT_PATTERN) && value.match?(/\A[1-9]/)

      raise ConfigurationError, "'#{field}' must be minor units as a digit string (e.g. \"12550\" for 125.50), not a number."
    end

    def initialize(client)
      @client = client
    end

    # The raw answer of one route. params: path segments by name; body: the request Hash; query: filters.
    # end_user_ip is sent as X-Lunixi-End-User-Ip; max_retries: 0 sends a single attempt; reauth: false
    # turns the 401 re-authentication off (see Client#request).
    def call(name, params: {}, body: nil, query: nil, idempotency_key: nil, end_user_ip: nil, max_retries: nil, reauth: true)
      route = WALLET_ROUTES.fetch(name)
      path = RouteRequest.path!(route['path'], params)
      filters = filters_for(name, route, query)
      payload = body_for(name, route, body)
      key = key_for(name, route, idempotency_key)
      ip = WalletRules.end_user_ip!(end_user_ip) unless end_user_ip.nil?
      binary = route['binary'] == true
      @client.request(route['method'], path, body: payload, query: filters, idempotency_key: key, binary: binary,
                                             accept: binary ? QR_IMAGE_ACCEPT : Client::ACCEPT_JSON,
                                             max_retries: max_retries, reauth: reauth, end_user_ip: ip)
    end

    def data(name, **)
      RouteResponse.unwrap(call(name, **))
    end

    def page(name, **)
      RouteResponse.page(call(name, **))
    end

    # The complete routes require operationId in the body as well; the path wins on the server.
    def with_operation_id(name, operation_id, request)
      route = WALLET_ROUTES.fetch(name)
      given = RouteRequest.wire_keys!(request || {}, route['required'] + route['optional'], name)
      if given.key?('operationId') && given['operationId'] != operation_id
        raise ConfigurationError, 'operationId in the body must match the operation being completed.'
      end

      given.merge('operationId' => operation_id)
    end

    private

    def filters_for(name, route, query)
      return WalletRules.query!(name, route, query) if route.key?('rules') || route.key?('requiredQuery')

      RouteRequest.query!(query, route['query'] || [], name)
    end

    def body_for(name, route, body)
      unless route.key?('required') || route.key?('optional')
        raise ConfigurationError, "#{name} takes no body." unless body.nil? || body == {}

        return nil
      end

      plain = RouteRequest.fields!(body || {}, route['required'] || [], route['optional'] || [], name)
      plain.keys.each do |field|
        plain[field] = self.class.amount!(plain[field], "#{name}.#{field}") if WALLET_AMOUNT_FIELDS.include?(field)
        nested = WALLET_NESTED_FIELDS["#{name}.#{field}"]
        plain[field] = rows!(plain[field], nested, "#{name}.#{field}") if nested
      end
      plain = WalletRules.apply!(name, route['rules'], plain) if route['rules']
      plain['customerContact'] = WalletRules.customer_contact!(name, plain) if plain.key?('customerContact')
      WalletRules.end_user_phone!(name, plain) if name == 'createEndUser'
      plain
    end

    def rows!(rows, spec, label)
      raise ConfigurationError, "'#{label}' must be a non-empty array." unless rows.is_a?(Array) && !rows.empty?

      rows.each_with_index.map do |row, index|
        path = "#{label}[#{index}]"
        plain = RouteRequest.fields!(row, spec['required'], spec['optional'], path)
        plain['amount'] = self.class.amount!(plain['amount'], "#{path}.amount") if plain.key?('amount')
        plain
      end
    end

    def key_for(name, route, key)
      return self.class.idempotency_key!(key, name) if route['idempotencyKey']
      return nil if key.nil?
      raise ConfigurationError, "#{name} does not take an Idempotency-Key." unless route['idempotencyKeyOptional']

      self.class.idempotency_key!(key, name)
    end
  end
end
