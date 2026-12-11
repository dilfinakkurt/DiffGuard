# frozen_string_literal: true

$LOAD_PATH.unshift("test") if File.directory?("test")
require "test_helper"

class JevDecisionAndFakeModelTest < Minitest::Test
  def setup
    @config = DiffGuard::Config.new
    @parser = DiffGuard::JevDecisionParser.new(allowed_options: @config.allowed_codes)
    @fake_model = DiffGuard::FakeModel.new(allowed_options: @config.allowed_codes)
  end

  def test_parses_high_medium_low_decisions_with_real_probabilities
    raw = JSON.generate({
      decision: "HIGH",
      reason: "SQL enjeksiyon riski",
      probabilities: { "HIGH" => 0.88, "MEDIUM" => 0.08, "LOW" => 0.02, "NONE" => 0.02 }
    })
    decision = @parser.parse(raw, latency_ms: 1.25)

    assert_equal "HIGH", decision.option
    assert decision.valid_response
    refute decision.manual_review
    assert_in_delta 0.88, decision.probabilities["HIGH"], 0.0001
    assert_equal 1.25, decision.latency_ms
  end

  def test_parses_none_decision_and_routes_to_manual_review
    raw = JSON.generate({ decision: "NONE", reason: "Belirsiz bağlam" })
    decision = @parser.parse(raw, latency_ms: 0.9)

    assert_equal "NONE", decision.option
    assert decision.valid_response
    assert decision.manual_review
    assert_nil decision.probabilities
  end

  def test_invalid_json_routes_safely_to_manual_review
    decision = @parser.parse("{bozuk_json", latency_ms: 0.5)

    assert_equal "NONE", decision.option
    refute decision.valid_response
    assert decision.manual_review
    assert_nil decision.probabilities
  end

  def test_unknown_option_routes_safely_to_manual_review
    raw = JSON.generate({ decision: "CRITICAL_CUSTOM" })
    decision = @parser.parse(raw, latency_ms: 0.4)

    assert_equal "NONE", decision.option
    refute decision.valid_response
    assert decision.manual_review
  end

  def test_fake_model_classifies_high_medium_low_and_none_without_api
    high_change = DiffGuard::CodeChange.new(
      id: "T-1", file_path: "app/db.rb", hunk_header: "@@ -1,1 +1,2 @@",
      segment_index: 1, lines: ['+db.execute("SELECT * FROM users WHERE id = #{id}")'],
      added_lines: 1, removed_lines: 0, ground_truth: "HIGH"
    )
    medium_change = DiffGuard::CodeChange.new(
      id: "T-2", file_path: "app/net.rb", hunk_header: "@@ -1,1 +1,2 @@",
      segment_index: 1, lines: ["+http.read_timeout = 5"],
      added_lines: 1, removed_lines: 0, ground_truth: "MEDIUM"
    )
    low_change = DiffGuard::CodeChange.new(
      id: "T-3", file_path: "README.md", hunk_header: "@@ -1,1 +1,2 @@",
      segment_index: 1, lines: ["+# küçük açıklama"],
      added_lines: 1, removed_lines: 0, ground_truth: "LOW"
    )
    none_change = DiffGuard::CodeChange.new(
      id: "T-4", file_path: "app/hook.rb", hunk_header: "@@ -1,1 +1,2 @@",
      segment_index: 1, lines: ["+dynamic_dispatch(payload)"],
      added_lines: 1, removed_lines: 0, ground_truth: "NONE"
    )

    assert_equal "HIGH", @fake_model.decide(high_change).option
    assert_equal "MEDIUM", @fake_model.decide(medium_change).option
    assert_equal "LOW", @fake_model.decide(low_change).option
    none_decision = @fake_model.decide(none_change)
    assert_equal "NONE", none_decision.option
    assert none_decision.manual_review
  end

  def test_jev_client_raises_configuration_error_when_api_settings_missing
    client = DiffGuard::JevClient.new(config: @config)
    sample = DiffGuard::CodeChange.new(
      id: "T-5", file_path: "a.rb", hunk_header: "@@ -1,1 +1,1 @@",
      segment_index: 1, lines: ["+x = 1"], added_lines: 1, removed_lines: 0, ground_truth: nil
    )

    assert_raises(DiffGuard::ConfigurationError) { client.decide(sample) }
  end

  def test_extracts_gemini_candidate_json_without_network
    client = DiffGuard::JevClient.new(config: @config)
    gemini_response = JSON.generate({
      candidates: [
        {
          content: {
            parts: [{ text: '{"decision":"HIGH","reason":"SQL enjeksiyonu"}' }]
          }
        }
      ]
    })

    extracted = client.extract_decision_json(gemini_response)
    decision = @parser.parse(extracted, latency_ms: 12.4)
    assert_equal "HIGH", decision.option
    assert decision.valid_response
  end
end
