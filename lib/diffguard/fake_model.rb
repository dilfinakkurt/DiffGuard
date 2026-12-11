# frozen_string_literal: true

require "json"

module DiffGuard
  # Deterministic, API-free Fake Model for offline testing and benchmarking.
  # Uses no rand() and no fixed probabilities; measures real execution time in ms.
  class FakeModel
    HIGH_PATTERNS = [
      /eval\s*\(/i,
      /system\s*\(/i,
      /exec\s*\(/i,
      /`[^`]+`/,
      /SELECT\s+.*\#\{/i,
      /WHERE\s+.*\#\{/i,
      /password\s*=\s*["'][^"']+["']/i,
      /secret\s*=\s*["'][^"']+["']/i,
      /api_key\s*=\s*["'][^"']+["']/i,
      /verify_ssl\s*[:=]\s*false/i,
      /OpenSSL::SSL::VERIFY_NONE/,
      /skip_before_action\s+:verify_authenticity_token/,
      /authenticate|authorize|permission|admin_only/i,
      /DROP\s+TABLE|DELETE\s+FROM/i
    ].freeze

    MEDIUM_PATTERNS = [
      /rescue\s*$/i,
      /timeout/i,
      /retry/i,
      /cache/i,
      /transaction/i,
      /migration|add_column|remove_column|change_column/i,
      /http|Net::HTTP|URI\.parse/i,
      /ENV\.fetch|ENV\[/i,
      /validate|schema|serialize/i
    ].freeze

    LOW_PATTERNS = [
      /\A[+\-\s]*#/,
      /README|\.md\z/i,
      /puts\s|logger\.debug/i,
      /rubocop|format|whitespace|indent/i,
      /rename|typo|comment/i
    ].freeze

    AMBIGUOUS_PATTERNS = [
      /TODO:\s*review/i,
      /unknown_external_hook/i,
      /dynamic_dispatch/i,
      /binary_blob|opaque_payload/i
    ].freeze

    def initialize(allowed_options: %w[HIGH MEDIUM LOW NONE], stub_responses: {})
      @parser = JevDecisionParser.new(allowed_options: allowed_options)
      @stub_responses = stub_responses
    end

    def decide(code_change)
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      raw_json = @stub_responses.fetch(code_change.id) { evaluate_change(code_change) }
      elapsed_ms = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000.0

      @parser.parse(raw_json, latency_ms: elapsed_ms)
    end

    private

    def evaluate_change(code_change)
      text = "#{code_change.file_path}\n#{code_change.content}"
      added_text = code_change.lines.select { |l| l.start_with?("+") }.join("\n")

      decision, reason = if AMBIGUOUS_PATTERNS.any? { |re| text.match?(re) }
                           ["NONE", "Belirsiz veya opak değişiklik; manuel inceleme gerekli."]
                         elsif HIGH_PATTERNS.any? { |re| added_text.match?(re) }
                           ["HIGH", "Güvenlik, yetkilendirme veya kritik veri riski tespit edildi."]
                         elsif MEDIUM_PATTERNS.any? { |re| added_text.match?(re) || text.match?(re) }
                           ["MEDIUM", "İş mantığı, hata yönetimi veya yapılandırma etkisi tespit edildi."]
                         elsif LOW_PATTERNS.any? { |re| added_text.match?(re) || code_change.file_path.match?(re) }
                           ["LOW", "Dokümantasyon, yorum veya düşük etkili değişiklik."]
                         else
                           ["NONE", "Otomatik risk sınıfı belirlenemedi; manuel incelemeye yönlendirildi."]
                         end

      JSON.generate({ decision: decision, reason: reason })
    end
  end
end
