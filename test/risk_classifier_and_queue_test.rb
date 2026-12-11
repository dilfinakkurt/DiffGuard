# frozen_string_literal: true

$LOAD_PATH.unshift("test") if File.directory?("test")
require "test_helper"

class RiskClassifierAndQueueTest < Minitest::Test
  def test_risk_classification_and_review_queue_ordering
    classifier = DiffGuard::RiskClassifier.new

    items = [
      build_classified(classifier, "C-1", "LOW"),
      build_classified(classifier, "C-2", "NONE"),
      build_classified(classifier, "C-3", "HIGH"),
      build_classified(classifier, "C-4", "MEDIUM")
    ]

    queue = DiffGuard::ReviewQueue.new(items)

    assert_equal %w[HIGH MEDIUM LOW NONE], queue.ordered_items.map { |i| i.decision.option }
    assert_equal({ "HIGH" => 1, "MEDIUM" => 1, "LOW" => 1, "NONE" => 1 }, queue.distribution)
    assert queue.build_time_ms >= 0.0
    assert_equal 1, queue.manual_review_items.length
    assert_equal "Manuel inceleme", queue.manual_review_items.first.queue_name
  end

  private

  def build_classified(classifier, id, option)
    change = DiffGuard::CodeChange.new(
      id: id, file_path: "app/sample.rb", hunk_header: "@@ -1,1 +1,1 @@",
      segment_index: 1, lines: ["+code"], added_lines: 1, removed_lines: 0, ground_truth: option
    )
    decision = DiffGuard::JevDecision.new(
      option: option,
      manual_review: option == "NONE",
      valid_response: true,
      reason: "test",
      probabilities: nil,
      latency_ms: 0.1,
      raw_response: "{}"
    )
    classifier.classify(change, decision)
  end
end
