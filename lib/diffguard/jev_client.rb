# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

module DiffGuard
  # Net::HTTP + JSON client for a configurable Jev System 1 decision model.
  class JevClient
    def initialize(config:, parser: nil)
      @config = config
      @parser = parser || JevDecisionParser.new(allowed_options: config.allowed_codes)
    end

    def decide(code_change)
      missing = @config.missing_api_settings
      unless missing.empty?
        raise ConfigurationError,
              "Jev API yapılandırması eksik: #{missing.join(', ')}. " \
              "Gerçek API bağlantısı için config/jev.json ve #{@config.api_key_env} ortam değişkenini yapılandırın."
      end

      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      raw_body = perform_request(build_payload(code_change))
      elapsed_ms = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000.0

      decision_json = extract_decision_json(raw_body)
      @parser.parse(decision_json, latency_ms: elapsed_ms)
    end

    def extract_decision_json(raw_body)
      return raw_body unless @config.provider == "gemini"

      parsed = JSON.parse(raw_body.to_s)
      text = parsed.dig("candidates", 0, "content", "parts", 0, "text")
      text.nil? ? raw_body : text
    rescue JSON::ParserError
      raw_body
    end

    private

    def build_payload(code_change)
      return build_gemini_payload(code_change) if @config.provider == "gemini"

      {
        model: @config.model,
        provider: @config.provider,
        allowed_options: @config.allowed_codes,
        input: {
          change_id: code_change.id,
          file_path: code_change.file_path,
          hunk_header: code_change.hunk_header,
          added_lines: code_change.added_lines,
          removed_lines: code_change.removed_lines,
          diff_content: code_change.content
        }
      }
    end

    def build_gemini_payload(code_change)
      prompt = <<~PROMPT
        Sen DiffGuard Jev System 1 risk sınıflandırıcısısın.
        Aşağıdaki Git diff segmentini incele ve yalnızca şu kapalı seçeneklerden birini seç: #{@config.allowed_codes.join(', ')}.
        - HIGH: Kritik güvenlik, SQL/komut enjeksiyonu, kimlik doğrulama/yetkilendirme veya veri kaybı riski.
        - MEDIUM: İş mantığı, ağ/zaman aşımı, veritabanı migrasyonu veya hata yönetimi etkisi.
        - LOW: Dokümantasyon, yorum, biçimlendirme veya düşük etkili değişiklik.
        - NONE: Karar verilemeyen/belirsiz değişiklik (manuel inceleme).

        Yüzde veya olasılık uydurma. Yanıtı yalnızca geçerli JSON olarak ver:
        {"decision": "HIGH|MEDIUM|LOW|NONE", "reason": "kısa Türkçe gerekçe"}

        Dosya: #{code_change.file_path}
        Hunk: #{code_change.hunk_header}
        Diff:
        #{code_change.content}
      PROMPT

      {
        contents: [{ parts: [{ text: prompt }] }],
        generationConfig: {
          responseMimeType: "application/json",
          temperature: 0
        }
      }
    end

    def perform_request(payload)
      uri = URI.parse(@config.endpoint_url)
      unless uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)
        raise ConfigurationError, "Geçersiz Jev endpoint URL: #{@config.endpoint_url}"
      end

      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = (uri.scheme == "https")
      http.open_timeout = @config.timeout_seconds
      http.read_timeout = @config.timeout_seconds

      request = Net::HTTP::Post.new(uri.request_uri)
      @config.headers.each { |k, v| request[k] = v }
      if @config.provider == "gemini"
        request["x-goog-api-key"] = @config.api_key
      else
        request["Authorization"] ||= "Bearer #{@config.api_key}"
      end
      request.body = JSON.generate(payload)

      attempts = 0
      loop do
        attempts += 1
        response = http.request(request)
        return response.body if response.is_a?(Net::HTTPSuccess)

        if %w[429 503].include?(response.code) && attempts <= 2
          sleep(2 * attempts)
          next
        end

        raise ApiError, "Jev API HTTP #{response.code}: #{response.body}"
      end
    end
  end
end
