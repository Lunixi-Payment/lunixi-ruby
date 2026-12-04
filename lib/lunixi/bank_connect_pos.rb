# frozen_string_literal: true

module Lunixi
  # bank_connect.pos_accounts: your merchant (acquiring) records at a connected bank
  # (/api/v1/bank-connect/pos-accounts) — merchant accounts, terminals, POS transactions, the value date
  # calendar and the end-of-day summary.
  #
  # These are the bank's records: every terminal of yours at the bank is included (other devices, virtual
  # POS, e-commerce). They are read only while the connection's capabilities has POS_ACQUIRING (it can be
  # turned off in the Lunixi dashboard; records already read stay readable). Card numbers are masked;
  # amounts are minor-unit strings; a field without a value is nil.
  #
  # Scopes: bank-connect:view for accounts, terminals and request_sync; bank-connect:transactions:view for
  # transactions, the statement and the day summary. Every call is signed, reads included. 404
  # bank_connect.acquiring_account.not_found for an unknown POS account; 400
  # bank_connect.acquiring.range_invalid for a range the service rejects. Filters are checked against
  # BANK_POS_FILTERS before anything is sent.
  class BankConnectPosAccounts
    BASE = '/api/v1/bank-connect/pos-accounts'

    def initialize(client)
      @client = client
    end

    # Your POS accounts. connectionId narrows to one connection.
    def list_accounts(**filters)
      page('', 'listPosAccounts', filters)
    end

    def iterate_accounts(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list_accounts(**query) }
    end

    # 404 bank_connect.acquiring_account.not_found for an unknown POS account.
    def get_account(pos_account_id)
      read(account_path(pos_account_id))
    end

    def list_terminals(pos_account_id, **filters)
      page("#{account_path(pos_account_id)}/terminals", 'listPosTerminals', filters)
    end

    def iterate_terminals(pos_account_id, **filters, &block)
      RouteResponse.each_item(filters, block) { |query| list_terminals(pos_account_id, **query) }
    end

    # POS transactions (bank-connect:transactions:view). from (inclusive) / to (exclusive) filter on the
    # transaction time: a Time or an ISO 8601 string with a time zone, at most 92 days apart; without them
    # the last 30 days. type takes one value or an Array of BankPosTransactionType. minAmountMinor /
    # maxAmountMinor are non-negative minor-unit strings. provisional true returns only intraday rows,
    # false only final ones; an intraday row is updated in place by the bank's end-of-day record.
    def list_transactions(pos_account_id, **filters)
      page("#{account_path(pos_account_id)}/transactions", 'listPosTransactions', filters)
    end

    def iterate_transactions(pos_account_id, **filters, &block)
      RouteResponse.each_item(filters, block) { |query| list_transactions(pos_account_id, **query) }
    end

    # The value date calendar: amounts to be credited per value date (gross, commission, service fee,
    # net), oldest value date first. from / to are YYYY-MM-DD value dates, both inclusive; without from
    # today, without to 60 days after today.
    def list_statement(pos_account_id, **filters)
      page("#{account_path(pos_account_id)}/statement", 'listPosStatement', filters)
    end

    def iterate_statement(pos_account_id, **filters, &block)
      RouteResponse.each_item(filters, block) { |query| list_statement(pos_account_id, **query) }
    end

    # End-of-day status and totals of one day (YYYY-MM-DD, Turkey time).
    def get_day_summary(pos_account_id, business_date)
      day = BankPosFilters.day!(business_date, 'businessDate')
      read("#{account_path(pos_account_id)}/days/#{day}")
    end

    # Brings the intraday read forward (no body, no Idempotency-Key). SCHEDULED with scheduledAt when the
    # bank's read interval has not passed; a request while one is waiting joins it (coalesced: true). 409
    # bank_connect.capability.disabled when POS_ACQUIRING is turned off on the connection.
    def request_sync(pos_account_id)
      RouteResponse.unwrap(@client.request('POST', "#{BASE}#{account_path(pos_account_id)}/sync"))
    end

    def inspect
      '#<Lunixi::BankConnectPosAccounts>'
    end

    private

    def page(path, route, filters)
      RouteResponse.page(@client.request('GET', BASE + path, query: BankPosFilters.query!(filters, route)))
    end

    def read(path)
      RouteResponse.unwrap(@client.request('GET', BASE + path))
    end

    def account_path(pos_account_id)
      "/#{RouteRequest.path!(':posAccountId', 'posAccountId' => pos_account_id)}"
    end
  end

  # Local checks of the POS account filters (BANK_POS_FILTERS). Not a public API.
  module BankPosFilters
    DAY = /\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/

    module_function

    # The query of a POS account list: unknown filters, a type outside BankPosTransactionType, a bad card
    # brand, a negative or malformed amount, a non-boolean provisional, limit outside 1–100 or a from … to
    # window over 92 days raise ConfigurationError. The statement's from / to are YYYY-MM-DD value dates.
    def query!(filters, route)
      given = RouteRequest.wire_keys!(filters || {}, BANK_POS_FILTERS.fetch(route), 'POS account', 'filter')
      query = given.each_with_object({}) do |(key, value), out|
        out[key] = filter_value(key, value, route) if RouteRequest.present?(value)
      end
      check_window!(query) if route == 'listPosTransactions'
      query
    end

    # A YYYY-MM-DD date (trimmed).
    def day!(value, field)
      raise ConfigurationError, "'#{field}' must be a date in YYYY-MM-DD form." unless value.is_a?(String) && value.strip.match?(DAY)

      value.strip
    end

    def filter_value(key, value, route)
      case key
      when 'limit', 'cursor' then BankConnectFilters.page_value(key, value)
      when 'connectionId', 'terminalId' then RouteValue.text!(value, key)
      when 'from', 'to' then route == 'listPosStatement' ? day!(value, key) : RouteValue.iso_time!(value, key)
      when 'type' then BankConnectFilters.list_of(key, value, BankPosTransactionType::ALL)
      when 'cardBrand' then card_brand(value)
      when 'provisional'
        raise ConfigurationError, "'provisional' must be true or false." unless [true, false].include?(value)

        value.to_s
      else BankConnectFilters.amount(key, value)
      end
    end

    def card_brand(value)
      unless value.is_a?(String) && value.strip.match?(BANK_POS_CARD_BRAND_PATTERN)
        raise ConfigurationError, "'cardBrand' must be a card brand such as VISA, MASTERCARD, TROY or AMEX."
      end

      value.strip
    end

    # When both are readable from <= to and at most 92 days apart; minAmountMinor <= maxAmountMinor.
    def check_window!(query)
      from = RouteValue.instant(query['from'])
      to = RouteValue.instant(query['to'])
      if from && to
        raise ConfigurationError, "'from' must not be after 'to'." if from > to
        if to - from > BANK_POS_TRANSACTION_RANGE_MAX_DAYS * BankConnectFilters::DAY_SECONDS
          raise ConfigurationError, "'from' and 'to' may be at most #{BANK_POS_TRANSACTION_RANGE_MAX_DAYS} days apart."
        end
      end
      return unless query.key?('minAmountMinor') && query.key?('maxAmountMinor')
      return unless query['minAmountMinor'].to_i > query['maxAmountMinor'].to_i

      raise ConfigurationError, "'minAmountMinor' must not be greater than 'maxAmountMinor'."
    end
  end
end
