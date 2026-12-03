# frozen_string_literal: true

require 'digest'
require 'securerandom'

module Lunixi
  # Bulk screening (/api/v1/sanction/batches) of Lunixi::Sanction: screen a whole customer file or many
  # API rows as one job and download signed reports. Writes need sanction:batch_screen and actor_id, sent
  # as X-Actor-Id (the person in your organization acting; required with an API key); reads need
  # sanction:batch_view. Requests are checked against SANCTION_ROUTES like the screening calls.
  module SanctionBatch # rubocop:disable Metrics/ModuleLength -- one method per catalog operation
    BATCH_KEY = /\A[\x21-\x7e]{8,160}\z/
    BATCH_FILE_TYPES = {
      '.csv' => 'text/csv',
      '.xlsx' => 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
    }.freeze

    # The lists a bulk screening job can cover: { lists }.
    def list_catalog(risk_domain: nil)
      RouteResponse.unwrap(invoke('listCatalog', query: RouteRequest.compact('riskDomain' => risk_domain)))
    end

    # Opens a job (DRAFT): { name, retentionDays?, defaultSubjectType?, listScope?, headlineGroups? }.
    # idempotency_key (8–160 printable characters) makes a retry return the same job; without one a random
    # key is sent, so the SDK's own retries cannot open a second job. Returns { batch }.
    def create_batch(request, actor_id:, idempotency_key: nil)
      key = idempotency_key.nil? ? "sanction-batch-#{SecureRandom.uuid}" : idempotency_key
      RouteResponse.unwrap(invoke('createBatch', body: request, actor_id: actor_id, idempotency_key: key))
    end

    # Adds API rows to a DRAFT job (chunk_no 0–99, at most 5000 rows): { accepted, rowCount }.
    def append_batch_rows(batch_id, chunk_no:, rows:, actor_id:)
      batch_write('appendBatchRows', batch_id, { 'chunkNo' => chunk_no, 'rows' => rows }, actor_id)
    end

    # File upload, step 1: { uploadId, partSize, expiresAt, parts }. upload_batch_file runs the whole upload.
    def create_batch_upload_session(batch_id, file_name:, content_type:, bytes:, sha256:, actor_id:)
      body = { 'fileName' => file_name, 'contentType' => content_type, 'bytes' => bytes, 'sha256' => sha256 }
      batch_write('createBatchUploadSession', batch_id, body, actor_id)
    end

    # File upload, last step (parts: [{ partNo, etag }]): { batch, columns, suggestedMapping, ... }.
    def complete_batch_upload(batch_id, upload_id:, parts:, actor_id:)
      batch_write('completeBatchUpload', batch_id, { 'uploadId' => upload_id, 'parts' => parts }, actor_id)
    end

    # Uploads a .csv or .xlsx file in one call: its sha256, the upload session, a PUT of every part to its
    # signed URL and the completion. The PUTs go straight to the storage host with only the body and its
    # Content-Length, never the access token. A failed PUT is not retried and the upload is not completed;
    # call upload_batch_file again (a new session replaces the open one).
    def upload_batch_file(batch_id, path, actor_id:, file_name: nil, content_type: nil)
      actor = actor!(actor_id)
      name = (file_name || File.basename(path.to_s)).strip
      type = BATCH_FILE_TYPES[File.extname(name).downcase]
      raise ConfigurationError, "file_name must end in .csv or .xlsx; got #{name.inspect}." if type.nil?
      raise ConfigurationError, 'The batch file cannot be read.' unless File.file?(path) && File.readable?(path)

      size = File.size(path)
      raise ConfigurationError, 'The batch file is empty.' if size.zero?

      session = create_batch_upload_session(batch_id, file_name: name, content_type: content_type || type, bytes: size,
                                                      sha256: Digest::SHA256.file(path).hexdigest, actor_id: actor)
      parts = upload_parts!(session, size)
      uploaded = File.open(path, 'rb') do |file|
        parts.map do |part|
          data = file.read(part['bytes'])
          raise ConfigurationError, 'The batch file became shorter while it was being uploaded.' unless data&.bytesize == part['bytes']

          { 'partNo' => part['partNo'], 'etag' => put_part(part, data) }
        end
      end
      complete_batch_upload(batch_id, upload_id: session['uploadId'], parts: uploaded, actor_id: actor)
    end

    # Confirms which file column is which field: { batch } (VALIDATING).
    def set_batch_column_mapping(batch_id, mapping:, actor_id:, default_subject_type: nil)
      raise ConfigurationError, 'mapping must be a Hash of column header to field.' unless mapping.is_a?(Hash)

      body = RouteRequest.compact('mapping' => mapping, 'defaultSubjectType' => default_subject_type)
      batch_write('setBatchColumnMapping', batch_id, body, actor_id)
    end

    # Validation summary: { status, counts, invalidByReason, samples }.
    def get_batch_validation(batch_id)
      batch_read('getBatchValidation', batch_id)
    end

    # What the job will cost: { estimateRows, estimateAmountMinor, unitFeeMinor, currency, pricingSource }.
    def get_batch_estimate(batch_id)
      batch_read('getBatchEstimate', batch_id)
    end

    # Queues the job, confirming the shown estimate (409 sanction.batch.estimate_mismatch when it changed).
    def submit_batch(batch_id, estimate_amount_minor:, actor_id:)
      unless estimate_amount_minor.is_a?(String) && estimate_amount_minor.match?(/\A(0|[1-9][0-9]*)\z/)
        raise ConfigurationError, "estimate_amount_minor must be the estimate's integer string in minor units."
      end

      batch_write('submitBatch', batch_id, { 'confirmEstimate' => true, 'estimateAmountMinor' => estimate_amount_minor }, actor_id)
    end

    # Cancels the job; rows screened before stay billed: { batch, note }.
    def cancel_batch(batch_id, actor_id:, reason: nil)
      batch_write('cancelBatch', batch_id, RouteRequest.compact('reason' => reason), actor_id)
    end

    # Your jobs, newest first. Filters: limit, cursor, status (one or a list).
    def list_batches(**filters)
      page('listBatches', csv(filters, 'status'))
    end

    def iterate_batches(**filters, &block)
      RouteResponse.each_item(filters, block) { |query| list_batches(**query) }
    end

    # One job: { batch }.
    def get_batch(batch_id)
      batch_read('getBatch', batch_id)
    end

    # Result rows without hits. Filters: limit, cursor, decision, tier, group, listId, basis,
    # customerReference, status (decision and status: one or a list).
    def list_batch_results(batch_id, **filters)
      RouteResponse.page(invoke('listBatchResults', params: { 'batchId' => batch_id }, query: csv(filters, 'decision', 'status')))
    end

    def iterate_batch_results(batch_id, **filters, &block)
      RouteResponse.each_item(filters, block) { |query| list_batch_results(batch_id, **query) }
    end

    # One result row with its hits: { row }. row_no starts at 1. A row may carry jurisdictionRisk: its countries on
    # the country risk lists, each { field, country, listCode, listName, effect, listDate } (absent on older rows;
    # field may be empty).
    def get_batch_result_row(batch_id, row_no)
      raise ConfigurationError, 'row_no must be a positive integer.' unless row_no.is_a?(Integer) && row_no.positive?

      RouteResponse.unwrap(invoke('getBatchResultRow', params: { 'batchId' => batch_id, 'rowNo' => row_no.to_s }))
    end

    # A signed report URL (300 s): { url, expiresAt, sha256, bytes, fileName }. lang (tr, en) picks the pdf language.
    def get_batch_report_url(batch_id, format, lang: nil)
      raise ConfigurationError, "format must be one of #{SanctionBatchReportFormat::ALL.join(', ')}." unless SanctionBatchReportFormat::ALL.include?(format)
      raise ConfigurationError, 'lang must be tr or en.' unless lang.nil? || %w[tr en].include?(lang)

      params = { 'batchId' => batch_id, 'format' => format }
      RouteResponse.unwrap(invoke('getBatchReportUrl', params: params, query: RouteRequest.compact('lang' => lang)))
    end

    # Erases the job's rows, results and reports now: { certificate }.
    def erase_batch(batch_id, actor_id:, reason: nil)
      batch_write('eraseBatch', batch_id, RouteRequest.compact('reason' => reason), actor_id)
    end

    # The erasure certificate of an erased job: { certificate }.
    def get_batch_erasure_certificate(batch_id)
      batch_read('getBatchErasureCertificate', batch_id)
    end

    private

    def batch_write(name, batch_id, body, actor_id)
      RouteResponse.unwrap(invoke(name, params: { 'batchId' => batch_id }, body: body, actor_id: actor_id))
    end

    def batch_read(name, batch_id)
      RouteResponse.unwrap(invoke(name, params: { 'batchId' => batch_id }))
    end

    def batch_key!(key)
      return key if key.is_a?(String) && key.match?(BATCH_KEY)

      raise ConfigurationError, 'idempotency_key must be 8-160 printable ASCII characters without spaces.'
    end

    # One value or a list, sent comma-separated (the gateway splits it).
    def csv(filters, *keys)
      keys.each_with_object(filters.dup) do |key, out|
        found = out.keys.find { |name| name.to_s == key }
        next if found.nil? || !out[found].is_a?(Array)

        joined = out[found].map { |value| value.to_s.strip }.reject(&:empty?).join(',')
        out[found] = joined.empty? ? '' : joined
      end
    end

    # The session's parts, used only if they are 1..n with http(s) URLs adding up to the file.
    def upload_parts!(session, size) # rubocop:disable Metrics/CyclomaticComplexity,Metrics/PerceivedComplexity -- multipart upload state machine
      parts = session.is_a?(Hash) ? session['parts'] : nil
      usable = session.is_a?(Hash) && session['uploadId'].is_a?(String) && !session['uploadId'].empty? && parts.is_a?(Array) && !parts.empty?
      usable &&= parts.each_with_index.all? do |part, index|
        part.is_a?(Hash) && part['partNo'] == index + 1 && part['url'].is_a?(String) && part['url'].match?(%r{\Ahttps?://}i) &&
          part['bytes'].is_a?(Integer) && part['bytes'].positive?
      end
      return parts if usable && parts.sum { |part| part['bytes'] } == size

      raise ApiError.new(status: 0, message: 'The batch upload session did not return usable upload parts.')
    end

    # The PUT of one part to its signed URL. It deliberately does not use Client#request: the access token
    # must never reach the storage host. Only the body and its Content-Length are sent; returns the ETag.
    def put_part(part, data)
      raise ConfigurationError, 'The batch file upload needs a storage transport.' if @storage_transport.nil?

      response = @storage_transport.call(method: 'PUT', uri: URI.parse(part['url']), headers: { 'Content-Length' => data.bytesize.to_s }.freeze, body: data)
      raise TransportError, 'Batch file upload to storage returned an invalid response' unless response.is_a?(Response) && response.status.is_a?(Integer)
      raise ApiError.new(status: response.status, code: PaymentLinkImageRules.storage_error_code(response.body)) unless response.status.between?(200, 299)

      etag = response.headers.is_a?(Hash) ? response.headers.find { |name, _| name.to_s.casecmp?('etag') }&.last : nil
      etag = etag.first if etag.is_a?(Array)
      raise ApiError.new(status: response.status, code: 'STORAGE_ETAG_MISSING') if etag.nil? || etag.to_s.empty?

      etag.to_s
    end
  end
end
