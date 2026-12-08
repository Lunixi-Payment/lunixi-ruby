# frozen_string_literal: true

require_relative 'test_helper'

class FraudHistoryImportsTest < Minitest::Test
  BASE = '/api/v1/fraud/history-imports'
  JOB_ID = '0b9e3c1d-2a4f-4e6b-8c7d-5f1a2b3c4d5e'
  ACTOR = 'ops.jane'
  JOB = { 'rangeFrom' => '2025-11-01T00:00:00Z' }.freeze
  PROFILE = { 'customerId' => 'C-1', 'declaredAt' => '2026-01-01T00:00:00Z' }.freeze

  def job_view(extra = {})
    { 'id' => JOB_ID, 'status' => 'OPEN', 'kinds' => %w[events customer_profiles], 'label' => '2025 backfill',
      'rangeFrom' => '2025-11-01T00:00:00Z', 'cutoverAt' => '2026-12-01T00:00:00+03:00', 'counters' => {},
      'lastBatchSeq' => 0 }.merge(extra)
  end

  def batch_result(batch_seq, received, rejections = [])
    { 'data' => { 'jobId' => JOB_ID, 'kind' => 'events', 'batchSeq' => batch_seq, 'received' => received,
                  'inserted' => received - rejections.length, 'deduplicated' => 0, 'rejected' => rejections.length,
                  'rejections' => rejections, 'lastBatchSeq' => batch_seq, 'replayed' => false } }
  end

  def answer(request)
    path = request[:uri].path
    if path == BASE && request[:method] == 'GET'
      return response(200, { 'data' => [job_view], 'pageInfo' => { 'hasMore' => true, 'nextCursor' => 'c_2', 'totalCount' => 3 } })
    end
    if path.end_with?('/rejections')
      return response(200, { 'data' => [{ 'id' => 'r1', 'kind' => 'labels', 'batchSeq' => 1, 'code' => 'event_not_found' }],
                             'pageInfo' => { 'hasMore' => false, 'nextCursor' => nil } })
    end
    return batch(request) if path.match?(%r{/(events|labels|list-entries|customer-profiles)\z})

    response(200, { 'data' => job_view })
  end

  def batch(request)
    body = JSON.parse(request[:body])
    seq = body['batchSeq']
    rows = body.values.find { |value| value.is_a?(Array) }
    rejections = seq == 4 && rows.length == 500 ? [{ 'index' => 7, 'ref' => 'e508', 'code' => 'out_of_range' }] : []
    response(200, batch_result(seq, rows.length, rejections))
  end

  def setup
    @transport = RecordingTransport.new { |request| answer(request) }
    @imports = client(transport: @transport).fraud.history_imports
  end

  def sent
    api_calls(@transport)
  end

  def test_create_get_and_actions_use_the_documented_paths_and_actor
    job = @imports.create({ rangeFrom: '2025-11-01T00:00:00Z', kinds: %w[events customer_profiles] },
                          actor_id: ACTOR, idempotency_key: 'hist-import-2025-backfill')
    assert_equal JOB_ID, job['id']
    @imports.get(JOB_ID)
    @imports.seal(JOB_ID, actor_id: ACTOR)
    @imports.cancel(JOB_ID, actor_id: ACTOR)
    @imports.rollback(JOB_ID, actor_id: ACTOR)
    @imports.retry_rebuild(JOB_ID, actor_id: ACTOR)

    assert_equal([['POST', BASE], ['GET', "#{BASE}/#{JOB_ID}"], ['POST', "#{BASE}/#{JOB_ID}/seal"], ['POST', "#{BASE}/#{JOB_ID}/cancel"],
                  ['POST', "#{BASE}/#{JOB_ID}/rollback"], ['POST', "#{BASE}/#{JOB_ID}/retry-rebuild"]],
                 sent.map { |call| [call[:method], call[:uri].path] })
    assert_equal 'hist-import-2025-backfill', sent.first[:headers]['Idempotency-Key']
    assert_equal %w[events customer_profiles], JSON.parse(sent.first[:body])['kinds']
    assert_nil sent[1][:headers]['X-Actor-Id']
    assert((sent[0, 1] + sent[2..]).all? { |call| call[:headers]['X-Actor-Id'] == ACTOR })
    assert(sent[2..].all? { |call| call[:body].nil? })
  end

  def test_list_and_rejections_read_the_page_envelope
    page = @imports.list(limit: 20, status: 'OPEN')
    assert_equal JOB_ID, page.items.first['id']
    assert_equal [true, 'c_2', 3], [page.has_more, page.next_cursor, page.total_count]
    assert_equal "#{BASE}?limit=20&status=OPEN", sent.last[:uri].request_uri

    rejections = @imports.list_rejections(JOB_ID, limit: 500, cursor: '120')
    assert_equal 'event_not_found', rejections.items.first['code']
    assert_equal [false, nil], [rejections.has_more, rejections.next_cursor]
    assert_equal "#{BASE}/#{JOB_ID}/rejections?limit=500&cursor=120", sent.last[:uri].request_uri
  end

  def test_batches_send_batch_seq_and_the_kind_body_key
    profile = PROFILE.merge('declaredMonthlyIncome' => { 'amount' => '2500000', 'currency' => 'TRY' })
    cases = [
      [:record_events, 'events', 'events', { 'eventId' => 'e1', 'eventType' => 'payment' }],
      [:record_labels, 'labels', 'labels', { 'eventId' => 'e1', 'label' => 'fraud', 'labeledAt' => '2026-01-02T10:00:00Z' }],
      [:record_list_entries, 'list-entries', 'entries', { 'listType' => 'block', 'dataType' => 'email', 'value' => 'x@example.com' }],
      [:record_customer_profiles, 'customer-profiles', 'profiles', profile]
    ]
    cases.each do |method, segment, key, row|
      assert_equal 1, @imports.public_send(method, JOB_ID, 2, [row], actor_id: ACTOR)['received']
      call = sent.last
      assert_equal ['POST', "#{BASE}/#{JOB_ID}/#{segment}"], [call[:method], call[:uri].path]
      assert_equal ACTOR, call[:headers]['X-Actor-Id']
      assert_equal({ 'batchSeq' => 2, key => [row] }, JSON.parse(call[:body]))
    end
  end

  def test_upload_splits_rows_into_numbered_batches
    rows = Array.new(1201) { |i| { 'eventId' => "e#{i}" } }
    summary = @imports.upload(JOB_ID, 'events', rows, actor_id: ACTOR, start_batch_seq: 3)
    bodies = sent.map { |call| JSON.parse(call[:body]) }
    assert_equal([3, 4, 5], bodies.map { |body| body['batchSeq'] })
    assert_equal([500, 500, 201], bodies.map { |body| body['events'].length })
    assert_equal({ 'batches' => 3, 'lastBatchSeq' => 5, 'received' => 1201, 'inserted' => 1200, 'deduplicated' => 0, 'rejected' => 1,
                   'rejections' => [{ 'index' => 7, 'ref' => 'e508', 'code' => 'out_of_range', 'batchSeq' => 4 }] }, summary)
  end

  def test_writes_require_a_valid_actor_id_before_any_request
    [nil, '', 'a:b', 'x' * 65].each do |actor_id|
      assert_raises(Lunixi::ConfigurationError) { @imports.create(JOB, actor_id: actor_id) }
      assert_raises(Lunixi::ConfigurationError) { @imports.record_events(JOB_ID, 1, [{ 'eventId' => 'e1' }], actor_id: actor_id) }
      error = assert_raises(Lunixi::ConfigurationError) { @imports.seal(JOB_ID, actor_id: actor_id) }
      assert_match(/X-Actor-Id/, error.message)
    end
    assert_empty sent
  end

  def test_the_contract_is_validated_locally
    cases = {
      /rangeFrom/ => -> { @imports.create({}, actor_id: ACTOR) },
      /explicit offset/ => -> { @imports.create({ 'rangeFrom' => '2025-11-01T00:00:00' }, actor_id: ACTOR) },
      /cutoverAt/ => -> { @imports.create(JOB.merge('cutoverAt' => '2026-12-01'), actor_id: ACTOR) },
      /kinds/ => -> { @imports.create(JOB.merge('kinds' => []), actor_id: ACTOR) },
      /kinds must be/ => -> { @imports.create(JOB.merge('kinds' => ['payments']), actor_id: ACTOR) },
      /label/ => -> { @imports.create(JOB.merge('label' => 'x' * 121), actor_id: ACTOR) },
      /merchantId/ => -> { @imports.create(JOB.merge('merchantId' => 'm'), actor_id: ACTOR) },
      /UUID/ => -> { @imports.get('not-a-uuid') },
      /limit/ => -> { @imports.list(limit: 101) },
      /status/ => -> { @imports.list(status: 'open') },
      /limit must be an integer from 1 to 500/ => -> { @imports.list_rejections(JOB_ID, limit: 501) },
      /cursor/ => -> { @imports.list_rejections(JOB_ID, cursor: 'abc') },
      /batch_seq/ => -> { @imports.record_events(JOB_ID, 0, [{ 'eventId' => 'e1' }], actor_id: ACTOR) },
      /batch_seq must be/ => -> { @imports.record_events(JOB_ID, 2_147_483_648, [{ 'eventId' => 'e1' }], actor_id: ACTOR) },
      /1-500/ => -> { @imports.record_events(JOB_ID, 1, [], actor_id: ACTOR) },
      /must be an object/ => -> { @imports.record_events(JOB_ID, 1, ['e1'], actor_id: ACTOR) },
      /batch must hold 1-500/ => -> { @imports.record_events(JOB_ID, 1, Array.new(501) { { 'eventId' => 'e' } }, actor_id: ACTOR) },
      /amount/ => -> { @imports.record_labels(JOB_ID, 1, [{ 'eventId' => 'e1', 'amount' => '1' }], actor_id: ACTOR) },
      /row 0 field "merchantId"/ => -> { @imports.record_list_entries(JOB_ID, 1, [{ 'value' => 'x', 'merchantId' => 'm' }], actor_id: ACTOR) },
      /declaredMonthlyIncome/ => -> { record_profile('declaredMonthlyIncome' => { 'amount' => 2_500_000, 'currency' => 'TRY' }) },
      /expectedMonthlyVolume/ => -> { record_profile('expectedMonthlyVolume' => { 'amount' => '01', 'currency' => 'TRY' }) },
      /expectedMonthlyVolume must be/ => -> { record_profile('expectedMonthlyVolume' => { 'amount' => '100', 'currency' => '' }) },
      /kind must be/ => -> { @imports.upload(JOB_ID, 'payments', [{ 'eventId' => 'e1' }], actor_id: ACTOR) },
      /rows/ => -> { @imports.upload(JOB_ID, 'events', [], actor_id: ACTOR) },
      /batch_seq must be an integer/ => -> { @imports.upload(JOB_ID, 'events', [{ 'eventId' => 'e1' }], actor_id: ACTOR, start_batch_seq: 0) }
    }
    cases.each do |message, call|
      error = assert_raises(Lunixi::ConfigurationError, message.source) { call.call }
      assert_match message, error.message
    end
    assert_empty sent
  end

  def record_profile(money)
    @imports.record_customer_profiles(JOB_ID, 1, [PROFILE.merge(money)], actor_id: ACTOR)
  end

  def test_values_match_the_gateway_contract
    assert_equal %w[events labels list_entries customer_profiles], Lunixi::HISTORY_IMPORT_KINDS
    assert_equal %w[OPEN SEALED REBUILDING DONE FAILED CANCELLED ROLLED_BACK], Lunixi::HISTORY_IMPORT_STATUSES
    assert_equal %w[fraud legit loss_non_fraud], Lunixi::HISTORY_IMPORT_LABEL_OUTCOMES
    assert_equal %w[block trusted], Lunixi::HISTORY_IMPORT_LIST_TYPES
    assert_equal [500, 1000, 2_147_483_647], Lunixi::HISTORY_IMPORT_LIMITS.values_at('eventsPerBatch', 'customerProfilesPerBatch', 'batchSeqMax')
    assert_match Lunixi::HISTORY_IMPORT_TIMESTAMP_PATTERN, '2026-01-01T00:00:00.123+0300'
    refute_match Lunixi::HISTORY_IMPORT_TIMESTAMP_PATTERN, '2026-01-01T00:00:00'
    assert_equal %w[field_missing], Lunixi::FRAUD_DECISION_WARNING_CODES
    assert_equal 7, Lunixi::FRAUD_DECISION_WARNING_AFFECTS.length
  end
end
