# frozen_string_literal: true

require 'ipaddr'

module Lunixi
  # Field checks shared by the wallet merchant client and the wallet portal client: per-field rules,
  # checked query parameters, customerContact and the end-user IP. Every check runs before anything is
  # sent and fails with a ConfigurationError that names the field, never its value (passwords and codes
  # included). Not a public API.
  module WalletRules
    EMAIL = /\A[^\s@]+@[^\s@]+\.[^\s@]+\z/

    module_function

    # Applies the rules to the fields that are present:
    #   pattern  the string must match
    #   min/max  string length (UTF-16 code units, as the gateway counts)
    #   trim     the gateway trims the value; the trimmed value is checked and sent
    #   oneOf    one of the listed strings
    #   int      { min, max }: an integer (Integer or digit string), sent as an Integer
    #   list     { max, pattern }: an Array of strings (or a comma-separated String), sent comma-separated
    # Returns a copy with the values to send.
    def apply!(label, rules, values)
      values.to_h do |field, value|
        rule = rules[field]
        [field, rule ? check!("#{label}.#{field}", rule, value) : value]
      end
    end

    def check!(label, rule, value)
      return integer!(label, rule['int'], value) if rule['int']
      return list!(label, rule['list'], value) if rule['list']
      raise ConfigurationError, "#{label} must be a string." unless value.is_a?(String)

      text = rule['trim'] ? value.strip : value
      length = utf16_length(text)
      raise ConfigurationError, "#{label} must be at least #{rule['min']} characters." if rule['min'] && length < rule['min']
      raise ConfigurationError, "#{label} must be at most #{rule['max']} characters." if rule['max'] && length > rule['max']
      raise ConfigurationError, "#{label} must be one of #{rule['oneOf'].join(', ')}." if rule['oneOf'] && !rule['oneOf'].include?(text)
      raise ConfigurationError, "#{label} has an invalid format." if rule['pattern'] && !matches?(rule['pattern'], text)

      text
    end

    def integer!(label, bounds, value)
      number = value.is_a?(String) && value.match?(/\A\d+\z/) ? value.to_i : value
      min = bounds['min']
      max = bounds['max']
      unless number.is_a?(Integer) && (min.nil? || number >= min) && (max.nil? || number <= max)
        raise ConfigurationError, "#{label} must be an integer#{" #{min}" if min}#{"-#{max}" if max}."
      end

      number
    end

    def list!(label, spec, value)
      items = value.is_a?(String) ? value.split(',', -1) : value
      unless items.is_a?(Array) && !items.empty? && (spec['max'].nil? || items.length <= spec['max'])
        raise ConfigurationError, "#{label} must be a list of 1-#{spec['max']} values."
      end

      items.each do |item|
        raise ConfigurationError, "#{label} has an invalid value." unless item.is_a?(String) && (spec['pattern'].nil? || matches?(spec['pattern'], item))
      end
      items.join(',')
    end

    # The accepted query parameters of a route: unknown filters are refused, nil and '' are left out,
    # requiredQuery must be present and the rules are applied.
    def query!(name, route, filters)
      given = RouteRequest.wire_keys!(filters || {}, route['query'] || [], name, 'filter').reject { |_, value| value == '' }
      missing = (route['requiredQuery'] || []).reject { |key| given.key?(key) }
      raise ConfigurationError, "#{name} requires #{missing.join(', ')}." unless missing.empty?

      checked = route['rules'] ? apply!(name, route['rules'], given) : given
      checked.each do |key, value|
        unless value.is_a?(String) || value.is_a?(Integer) || value == true || value == false
          raise ConfigurationError, "#{name} filter '#{key}' must be a string, an integer or a boolean."
        end
      end
      checked
    end

    # customerContact: { email } pins the address the customer session code goes to; it cannot be changed
    # through the API later. The gateway requires externalCustomerId and accountType PERSONAL with it.
    def customer_contact!(name, plain)
      contact = plain['customerContact']
      raise ConfigurationError, "#{name}.customerContact must be a Hash." unless contact.is_a?(Hash)

      fields = RouteRequest.wire_keys!(contact, WALLET_CUSTOMER_CONTACT_FIELDS, "#{name}.customerContact")
      email = fields['email'].is_a?(String) ? fields['email'].strip : ''
      unless !email.empty? && email.length <= WALLET_CUSTOMER_CONTACT_EMAIL_MAX && email.match?(EMAIL)
        raise ConfigurationError, "#{name}.customerContact.email must be an e-mail address of at most #{WALLET_CUSTOMER_CONTACT_EMAIL_MAX} characters."
      end

      external = plain['externalCustomerId']
      raise ConfigurationError, "#{name} requires externalCustomerId with customerContact." unless external.is_a?(String) && !external.strip.empty?
      raise ConfigurationError, "#{name} takes customerContact only with accountType PERSONAL." unless plain['accountType'] == WalletAccountType::PERSONAL

      { 'email' => email }
    end

    # phone is required for PERSONAL. A BUSINESS end user may be opened without it; then externalCustomerId is required
    # (the wallet cannot be found by phone).
    def end_user_phone!(name, plain)
      phone = plain['phone']
      return if phone.is_a?(String) && !phone.strip.empty?

      account_type = plain['accountType']
      raise ConfigurationError, "#{name} requires phone for accountType #{account_type}." unless account_type == WalletAccountType::BUSINESS

      external = plain['externalCustomerId']
      return if external.is_a?(String) && !external.strip.empty?

      raise ConfigurationError, "#{name} requires externalCustomerId for a BUSINESS end user without phone."
    end

    # X-Lunixi-End-User-Ip: the end user's IP as you saw it (IPv4 or IPv6), a signal only (not signed).
    def end_user_ip!(value)
      text = value.is_a?(String) ? value.strip : ''
      raise ConfigurationError, 'end_user_ip must be an IPv4 or IPv6 address.' unless !text.empty? && !text.include?('/') && valid_ip?(text)

      text
    end

    def valid_ip?(text)
      IPAddr.new(text)
      true
    rescue ArgumentError # IPAddr::Error is an ArgumentError
      false
    end

    # String length in UTF-16 code units (the gateway's count).
    def utf16_length(text)
      text.each_char.sum { |char| char.ord > 0xFFFF ? 2 : 1 }
    rescue ArgumentError, EncodingError
      text.length
    end

    def matches?(pattern, text)
      text.match?(pattern)
    rescue ArgumentError, EncodingError
      false
    end
  end
end
