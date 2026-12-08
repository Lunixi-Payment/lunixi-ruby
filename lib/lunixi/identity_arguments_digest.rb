# frozen_string_literal: true

require 'digest'

module Lunixi
  # Canonical JSON and SHA-256 digest of a tool call's arguments (argumentsDigest of agents.verify and
  # agents.commit_reservation). Canonical JSON is RFC 8785 restricted to integers: object members sorted by
  # key in UTF-16 code-unit order, no whitespace, strings escaped only for the quote, the backslash and
  # control characters, integers up to 2**53 - 1 in magnitude. Every Lunixi SDK returns the same digest for
  # the same arguments. Public entry point: Lunixi::IdentityAgents.arguments_digest. Not a public API.
  module IdentityArgumentsDigest
    MAX_INTEGER = 9_007_199_254_740_991
    NUMBER_MESSAGE = 'argumentsDigest accepts integers between -9007199254740991 and 9007199254740991 only; ' \
                     'pass amounts and decimals as strings.'
    TYPE_MESSAGE = 'argumentsDigest accepts nil, true, false, strings, integers, Hashes with String or Symbol keys ' \
                   'and Arrays only; pass amounts and decimals as strings.'
    ESCAPES = { '"' => '\\"', '\\' => '\\\\', "\b" => '\\b', "\t" => '\\t', "\n" => '\\n', "\f" => '\\f', "\r" => '\\r' }.freeze

    module_function

    # "sha256:" + lowercase hex of SHA-256 over the UTF-8 canonical JSON of value.
    def digest(value)
      "sha256:#{Digest::SHA256.hexdigest(canonical(value))}"
    end

    # The canonical JSON text (UTF-8) of value.
    def canonical(value)
      out = +''
      write(out, value)
      out
    end

    def write(out, value)
      case value
      when nil then out << 'null'
      when true then out << 'true'
      when false then out << 'false'
      when String, Symbol then write_string(out, value)
      when Integer then out << integer(value).to_s
      when Float then out << whole_float(value).to_s
      when Hash then write_object(out, value)
      when Array then write_array(out, value)
      else raise ConfigurationError, TYPE_MESSAGE
      end
    end

    def integer(value)
      raise ConfigurationError, NUMBER_MESSAGE unless value.between?(-MAX_INTEGER, MAX_INTEGER)

      value
    end

    # A Float whose value is whole within range is that integer (1.0 -> 1, 1e3 -> 1000, -0.0 -> 0); a fraction,
    # NaN or Infinity is refused.
    def whole_float(value)
      raise ConfigurationError, NUMBER_MESSAGE unless value.finite? && value == value.truncate && value.abs <= MAX_INTEGER

      value.to_i
    end

    def write_array(out, value)
      out << '['
      value.each_with_index do |entry, index|
        out << ',' if index.positive?
        write(out, entry)
      end
      out << ']'
    end

    # Members sorted by key in UTF-16 code-unit order (RFC 8785 §3.2.3): comparing the UTF-16BE bytes is the
    # same order. A Symbol key is its String; a key given both ways is refused.
    def write_object(out, value)
      members = value.each_with_object({}) do |(key, entry), keyed|
        raise ConfigurationError, 'argumentsDigest accepts Hash keys that are Strings or Symbols only.' unless key.is_a?(String) || key.is_a?(Symbol)

        text = utf8(key.to_s)
        raise ConfigurationError, 'argumentsDigest got the same key twice (as a String and a Symbol).' if keyed.key?(text)

        keyed[text] = entry
      end
      out << '{'
      members.keys.sort_by { |key| key.encode(Encoding::UTF_16BE).b }.each_with_index do |key, index|
        out << ',' if index.positive?
        write_string(out, key)
        out << ':'
        write(out, members[key])
      end
      out << '}'
    end

    # RFC 8785 §3.2.2.2: only the quote, the backslash and control characters below U+0020 are escaped
    # (\b \t \n \f \r short, others as lowercase \u00xx); everything else is raw UTF-8.
    def write_string(out, value)
      text = utf8(value.to_s)
      escaped = text.gsub(/["\\\x00-\x1f]/) { |character| ESCAPES.fetch(character) { format('\\u%04x', character.ord) } }
      out << '"' << escaped << '"'
    end

    def utf8(text)
      converted = text.encoding == Encoding::UTF_8 ? text : text.encode(Encoding::UTF_8)
      raise ConfigurationError, 'argumentsDigest accepts valid UTF-8 text only.' unless converted.valid_encoding?

      converted
    rescue EncodingError
      raise ConfigurationError, 'argumentsDigest accepts valid UTF-8 text only.'
    end
  end
end
