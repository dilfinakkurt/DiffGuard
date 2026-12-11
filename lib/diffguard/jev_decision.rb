# frozen_string_literal: true

require "json"

module DiffGuard
  # Represents a parsed, validated Jev System 1 decision for a single CodeChange.
  JevDecision = Data.define(
    :option,
    :manual_review,
    :valid_response,
    :reason,
    :probabilities,
    :latency_ms,
    :raw_response
  )

  # Parses and validates Jev JSON responses against the closed option set.
  class JevDecisionParser
    def initialize(allowed_options:)
      @allowed_options = allowed_options.map(&:to_s).freeze
    end

    def parse(raw_json, latency_ms:)
      payload = JSON.parse(raw_json.to_s)
      unless payload.is_a?(Hash)
        return invalid_decision("JSON nesnesi bekleniyordu.", latency_ms, raw_json)
      end

      selected = extract_selected_option(payload)
      unless @allowed_options.include?(selected)
        return invalid_decision("Tanımsız seçenek: '#{selected}'.", latency_ms, raw_json)
      end

      probabilities = extract_real_probabilities(payload)
      reason = payload["reason"].is_a?(String) ? payload["reason"] : ""

      JevDecision.new(
        option: selected,
        manual_review: selected == "NONE",
        valid_response: true,
        reason: reason,
        probabilities: probabilities,
        latency_ms: latency_ms.round(3),
        raw_response: raw_json.to_s
      )
    rescue JSON::ParserError => e
      invalid_decision("Geçersiz JSON yanıtı: #{e.message}", latency_ms, raw_json)
    end

    private

    def extract_selected_option(payload)
      raw_choice = payload["decision"] || payload["risk"] || payload["option"]
      raw_choice.to_s.strip.upcase
    end

    # Only accepts real probability distributions returned by the model; never fabricates values.
    def extract_real_probabilities(payload)
      raw_probs = payload["probabilities"] || payload["option_probabilities"]
      return nil unless raw_probs.is_a?(Hash)

      cleaned = {}
      @allowed_options.each do |opt|
        val = raw_probs[opt] || raw_probs[opt.downcase]
        return nil unless val.is_a?(Numeric) && val >= 0.0 && val <= 1.0

        cleaned[opt] = val.to_f
      end
      cleaned
    end

    def invalid_decision(message, latency_ms, raw_json)
      JevDecision.new(
        option: "NONE",
        manual_review: true,
        valid_response: false,
        reason: "Güvenli yönlendirme (manuel inceleme): #{message}",
        probabilities: nil,
        latency_ms: latency_ms.round(3),
        raw_response: raw_json.to_s
      )
    end
  end
end
