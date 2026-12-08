# frozen_string_literal: true

require_relative 'test_helper'

# Lunixi::IdentityAgents.arguments_digest. The vectors are a copy of
# contracts/vectors/identity-arguments-digest.json of the SDK monorepo: every Lunixi SDK must produce the
# same digests and refuse the same inputs.
class IdentityArgumentsDigestTest < Minitest::Test
  VECTORS = JSON.parse(<<~'JSON')
    {
      "algorithm": "sha256 over canonical JSON (RFC 8785; integers only)",
      "vectors": [
        {
          "name": "empty object",
          "value": {},
          "canonical": "{}",
          "digest": "sha256:44136fa355b3678a1146ad16f7e8649e94fb4fc21fe77e8310c060f61caaff8a"
        },
        {
          "name": "key order",
          "value": {
            "b": 1,
            "a": "x"
          },
          "canonical": "{\"a\":\"x\",\"b\":1}",
          "digest": "sha256:cdab067e9f3beb32d1252cfd63e492592fecbf591b0d08cadb24bb17f3864246"
        },
        {
          "name": "payment tool call",
          "value": {
            "amount": "12500",
            "currency": "TRY",
            "recipient": {
              "iban": "TR000000000000000000000001",
              "name": "Örnek Alıcı"
            },
            "note": null,
            "instant": true
          },
          "canonical": "{\"amount\":\"12500\",\"currency\":\"TRY\",\"instant\":true,\"note\":null,\"recipient\":{\"iban\":\"TR000000000000000000000001\",\"name\":\"Örnek Alıcı\"}}",
          "digest": "sha256:f75a53b46eb6bfa9075d76a10ba6f7133bcb3ea78245c51e2bf54eedc8ef17e0"
        },
        {
          "name": "nested arrays",
          "value": {
            "items": [
              {
                "sku": "A-1",
                "qty": 2
              },
              {
                "sku": "B-2",
                "qty": 1
              }
            ],
            "tags": [],
            "meta": {}
          },
          "canonical": "{\"items\":[{\"qty\":2,\"sku\":\"A-1\"},{\"qty\":1,\"sku\":\"B-2\"}],\"meta\":{},\"tags\":[]}",
          "digest": "sha256:aad0f65baa5ccd7250d86d074ab6467ddb07f72ff4a586eee419d2d02bd87c30"
        },
        {
          "name": "string escapes",
          "value": {
            "text": "line1\nline2\t\"quoted\" back\\slash \u000f ",
            "slash": "a/b"
          },
          "canonical": "{\"slash\":\"a/b\",\"text\":\"line1\\nline2\\t\\\"quoted\\\" back\\\\slash \\u000f \"}",
          "digest": "sha256:ec832a4fd8b1bc627c9a0a494bf65b3d501ac3355a0f64897dee5e6b36dceb56"
        },
        {
          "name": "non-ascii text",
          "value": {
            "city": "İstanbul",
            "price": "€ 10",
            "emoji": "😀"
          },
          "canonical": "{\"city\":\"İstanbul\",\"emoji\":\"😀\",\"price\":\"€ 10\"}",
          "digest": "sha256:4a12cd50eea36c830062e3eeea565ff53cfdd241e9d8ab0cb416ee5d70d4348b"
        },
        {
          "name": "utf16 key order",
          "value": {
            "דּ": 1,
            "😀": 2,
            "z": 3,
            "é": 4,
            "A": 5
          },
          "canonical": "{\"A\":5,\"z\":3,\"é\":4,\"😀\":2,\"דּ\":1}",
          "digest": "sha256:cfe52c2abea67e10dbb735856d53b4e8780cc54c4aedcbfa010383f083380b95"
        },
        {
          "name": "integers",
          "value": {
            "zero": 0,
            "negative": -42,
            "max": 9007199254740991,
            "min": -9007199254740991
          },
          "canonical": "{\"max\":9007199254740991,\"min\":-9007199254740991,\"negative\":-42,\"zero\":0}",
          "digest": "sha256:b91682325dc74686709e11ae286a14fb749aad1f0bd5a8867ed8e1dae798d9b9"
        },
        {
          "name": "booleans and null",
          "value": {
            "a": true,
            "b": false,
            "c": null
          },
          "canonical": "{\"a\":true,\"b\":false,\"c\":null}",
          "digest": "sha256:58ea9f23c715c4f8fee078efd41139485403f053775482d58b6f4f454b34ecf0"
        },
        {
          "name": "top-level array",
          "value": [
            1,
            "two",
            {
              "three": 3
            }
          ],
          "canonical": "[1,\"two\",{\"three\":3}]",
          "digest": "sha256:5638683081b5aceda62f960bcb919a2c773077b6fdcb2e434beba64c36d0f8d9"
        }
      ],
      "rejected": [
        {
          "name": "fraction",
          "json": "{\"amount\":12.5}"
        },
        {
          "name": "exponent fraction",
          "json": "{\"rate\":1e-7}"
        },
        {
          "name": "beyond safe integer",
          "json": "{\"n\":9007199254740993}"
        }
      ]
    }
  JSON

  def digest(value)
    Lunixi::IdentityAgents.arguments_digest(value)
  end

  def test_every_vector_matches
    refute_empty VECTORS.fetch('vectors')
    VECTORS.fetch('vectors').each do |vector|
      assert_equal vector['canonical'], Lunixi::IdentityArgumentsDigest.canonical(vector['value']), vector['name']
      assert_equal vector['digest'], digest(vector['value']), vector['name']
      symbols = JSON.parse(JSON.generate(vector['value']), symbolize_names: true)
      assert_equal vector['digest'], digest(symbols), "#{vector['name']} with Symbol keys"
    end
  end

  def test_every_rejected_input_fails
    refute_empty VECTORS.fetch('rejected')
    VECTORS.fetch('rejected').each do |rejected|
      error = assert_raises(Lunixi::ConfigurationError, rejected['name']) { digest(JSON.parse(rejected['json'])) }
      assert_includes error.message, 'pass amounts and decimals as strings'
      refute_includes error.message, '12.5'
    end
  end

  # Whole-valued numbers are integers whatever their type (the "equivalent" section of the shared vector file).
  def test_whole_valued_numbers_are_integers
    value = JSON.parse('{"n":1.0,"m":-0.0,"k":1e3}')
    assert_equal '{"k":1000,"m":0,"n":1}', Lunixi::IdentityArgumentsDigest.canonical(value)
    assert_equal 'sha256:32bf1dbb47e6334a2af3d7753a9e73ecd26c7982d79969fb9fe220fa19854427', digest(value)
    assert_equal '0', Lunixi::IdentityArgumentsDigest.canonical(-0.0)
  end

  def test_ruby_values
    expected = digest(JSON.parse('{"amount":"12500","count":2,"ok":true,"note":null,"tags":["a"]}'))
    assert_equal expected, digest({ amount: '12500', count: 2, ok: true, note: nil, tags: ['a'] })
    assert_equal expected, digest({ 'tags' => [:a], count: 2.0, 'ok' => true, 'note' => nil, 'amount' => '12500' })
    assert_match(/\Asha256:[0-9a-f]{64}\z/, expected)
    # <, >, & and U+2028 / U+007F stay raw.
    assert_equal "{\"q\":\"<a&b>\u2028\u007f\"}", Lunixi::IdentityArgumentsDigest.canonical({ q: "<a&b>\u2028\u007f" })
    assert_equal '"\\u0001\\u001f"', Lunixi::IdentityArgumentsDigest.canonical("\u0001\u001f")
    assert_equal "\"caf\u00e9\"", Lunixi::IdentityArgumentsDigest.canonical('café'.encode(Encoding::ISO_8859_1))
  end

  def test_refused_values
    [12.5, Float::NAN, Float::INFINITY, 9_007_199_254_740_992, -9_007_199_254_740_992, Rational(1, 2), Time.now, Object.new,
     { 1 => 'a' }, { 'a' => 1, a: 2 }, "\xff".b, "\xff".dup.force_encoding(Encoding::UTF_8)].each do |value|
      assert_raises(Lunixi::ConfigurationError, value.class.name) { digest(value) }
    end
  end

  def test_agents_client_exposes_the_helper
    assert_equal digest({ 'a' => 1 }), client(transport: RecordingTransport.new { response }).identity.agents.arguments_digest({ 'a' => 1 })
  end
end
