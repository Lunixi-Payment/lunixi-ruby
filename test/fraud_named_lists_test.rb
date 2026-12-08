# frozen_string_literal: true

require_relative 'test_helper'

class FraudNamedListsTest < Minitest::Test
  BASE = '/api/v1/fraud/named-lists'
  LIST_ID = '6c1f0e2a-8b4d-4f3e-9a7c-1d2e3f4a5b6c'
  ACTOR = 'ops.jane'
  LIST = { 'slug' => 'vip_customers', 'label' => 'VIP', 'valueKind' => 'customer_id' }.freeze

  def list_view(extra = {})
    { 'id' => LIST_ID, 'slug' => 'vip_customers', 'reference' => '@list:vip_customers', 'label' => 'VIP customers',
      'valueKind' => 'customer_id', 'scope' => 'merchant', 'readOnly' => false, 'status' => 'ACTIVE', 'version' => 1,
      'itemCount' => 0 }.merge(extra)
  end

  def answer(request)
    path = request[:uri].path
    return response(200, { 'removed' => 1, 'notFound' => 0, 'invalid' => 0, 'listVersion' => 3, 'itemCount' => 1 }) if path.end_with?('/items/remove')
    if path.end_with?('/items') && request[:method] == 'GET'
      return response(200, { 'data' => { 'list' => list_view, 'items' => [], 'total' => 0, 'limit' => 100, 'offset' => 200 } })
    end
    if path.end_with?('/items')
      return response(201, { 'dryRun' => false, 'listVersion' => 2, 'itemCount' => 2, 'added' => 2, 'duplicates' => 0, 'invalid' => 1,
                             'rows' => [{ 'index' => 0, 'verdict' => 'new', 'value' => 'C-10045' },
                                        { 'index' => 1, 'verdict' => 'invalid', 'reason' => 'invalid_value' }] })
    end
    return response(200, { 'success' => true, 'data' => { 'lists' => [list_view] } }) if path == BASE && request[:method] == 'GET'

    response(200, { 'success' => true, 'data' => list_view('status' => request[:method] == 'DELETE' ? 'ARCHIVED' : 'ACTIVE') })
  end

  def setup
    @transport = RecordingTransport.new { |request| answer(request) }
    @lists = client(transport: @transport).fraud.named_lists
  end

  def sent
    api_calls(@transport)
  end

  def test_list_reads_the_lists_array_and_sends_include_archived_only_when_true
    assert_equal '@list:vip_customers', @lists.list.first['reference']
    @lists.list(include_archived: true)
    assert_equal([BASE, "#{BASE}?includeArchived=true"], sent.map { |call| call[:uri].request_uri })
    assert_nil sent.first[:headers]['X-Actor-Id']
  end

  def test_list_items_sends_the_page_query_without_actor
    page = @lists.list_items(LIST_ID, limit: 100, offset: 200, search: 'a@b.co')
    assert_equal 200, page['offset']
    call = sent.last
    assert_equal 'GET', call[:method]
    assert_equal "#{BASE}/#{LIST_ID}/items?limit=100&offset=200&search=a%40b.co", call[:uri].request_uri
    assert_nil call[:headers]['X-Actor-Id']
  end

  def test_writes_use_the_documented_method_path_and_actor
    assert_equal LIST_ID, @lists.create({ 'slug' => 'vip_customers', 'label' => 'VIP customers', 'valueKind' => 'customer_id' },
                                        actor_id: ACTOR)['id']
    @lists.update(LIST_ID, { label: 'VIP' }, actor_id: ACTOR)
    assert_equal 'ARCHIVED', @lists.archive(LIST_ID, actor_id: ACTOR)['status']
    added = @lists.add_items(LIST_ID, [{ 'value' => 'C-10045', 'note' => 'Corporate account' }, { 'value' => '??' }], actor_id: ACTOR)
    assert_equal 'invalid_value', added['rows'][1]['reason']
    assert_equal 1, @lists.remove_items(LIST_ID, values: ['C-10046'], actor_id: ACTOR)['removed']

    assert_equal([['POST', BASE], ['PATCH', "#{BASE}/#{LIST_ID}"], ['DELETE', "#{BASE}/#{LIST_ID}"],
                  ['POST', "#{BASE}/#{LIST_ID}/items"], ['POST', "#{BASE}/#{LIST_ID}/items/remove"]],
                 sent.map { |call| [call[:method], call[:uri].path] })
    assert(sent.all? { |call| call[:headers]['X-Actor-Id'] == ACTOR })
    assert_equal({ 'label' => 'VIP' }, JSON.parse(sent[1][:body]))
    assert_nil sent[2][:body]
    refute JSON.parse(sent[3][:body]).key?('dryRun')
    assert_equal({ 'values' => ['C-10046'] }, JSON.parse(sent[4][:body]))
  end

  def test_add_items_sends_dry_run
    @lists.add_items(LIST_ID, [{ 'value' => 'TR' }], actor_id: ACTOR, dry_run: true)
    assert_equal true, JSON.parse(sent.last[:body])['dryRun']
  end

  def test_writes_require_a_valid_actor_id_before_any_request
    [nil, '', 'a:b', 'x' * 65].each do |actor_id|
      assert_raises(Lunixi::ConfigurationError) { @lists.create(LIST, actor_id: actor_id) }
      assert_raises(Lunixi::ConfigurationError) { @lists.archive(LIST_ID, actor_id: actor_id) }
      error = assert_raises(Lunixi::ConfigurationError) { @lists.add_items(LIST_ID, [{ 'value' => 'x' }], actor_id: actor_id) }
      assert_match(/X-Actor-Id/, error.message)
    end
    assert_empty sent
  end

  def test_the_contract_is_validated_locally
    cases = {
      /slug/ => -> { @lists.create(LIST.merge('slug' => 'VIP'), actor_id: ACTOR) },
      /slug.*/ => -> { @lists.create(LIST.merge('slug' => '1ab'), actor_id: ACTOR) },
      /valueKind/ => -> { @lists.create(LIST.merge('valueKind' => 'iban'), actor_id: ACTOR) },
      /label/ => -> { @lists.create(LIST.merge('label' => 'x' * 121), actor_id: ACTOR) },
      /merchantId/ => -> { @lists.create(LIST.merge('merchantId' => 'm'), actor_id: ACTOR) },
      %r{label and/or} => -> { @lists.update(LIST_ID, {}, actor_id: ACTOR) },
      /valueKind.*400/ => -> { @lists.update(LIST_ID, { 'valueKind' => 'ip' }, actor_id: ACTOR) },
      /UUID/ => -> { @lists.update('not-a-uuid', { 'label' => 'A' }, actor_id: ACTOR) },
      /1 to 5000/ => -> { @lists.add_items(LIST_ID, [], actor_id: ACTOR) },
      /items must hold 1 to 5000/ => -> { @lists.add_items(LIST_ID, Array.new(5001) { |i| { 'value' => i.to_s } }, actor_id: ACTOR) },
      /note/ => -> { @lists.add_items(LIST_ID, [{ 'value' => 'x', 'note' => 'n' * 201 }], actor_id: ACTOR) },
      /expiresAt/ => -> { @lists.add_items(LIST_ID, [{ 'value' => 'x', 'expiresAt' => 'soon' }], actor_id: ACTOR) },
      /items\[0\].*merchantId/ => -> { @lists.add_items(LIST_ID, [{ 'value' => 'x', 'merchantId' => 'm' }], actor_id: ACTOR) },
      /together/ => -> { @lists.remove_items(LIST_ID, actor_id: ACTOR) },
      /item UUIDs/ => -> { @lists.remove_items(LIST_ID, item_ids: ['x'], actor_id: ACTOR) },
      /limit/ => -> { @lists.list_items(LIST_ID, limit: 501) },
      /offset/ => -> { @lists.list_items(LIST_ID, offset: -1) }
    }
    cases.each do |message, call|
      error = assert_raises(Lunixi::ConfigurationError, message.source) { call.call }
      assert_match message, error.message
    end
    assert_empty sent
  end

  def test_values_match_the_gateway_contract
    assert_equal 13, Lunixi::NAMED_LIST_VALUE_KINDS.length
    assert_equal %w[email phone tc_number card_fingerprint], Lunixi::NAMED_LIST_PERSONAL_DATA_KINDS
    assert_equal %w[new duplicate_in_request already_listed invalid], Lunixi::NAMED_LIST_ITEM_VERDICTS
    assert_equal %w[invalid_value note_too_long invalid_expires_at], Lunixi::NAMED_LIST_ITEM_REASONS
    assert_equal [200, 100_000, 5000], Lunixi::NAMED_LIST_LIMITS.values_at('listsPerMerchant', 'itemsPerList', 'itemsPerCall')
    assert_equal '@list:', Lunixi::NAMED_LIST_REFERENCE_PREFIX
  end
end
