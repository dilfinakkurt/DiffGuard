# frozen_string_literal: true

$LOAD_PATH.unshift("test") if File.directory?("test")
require "test_helper"

class BenchmarkAndGamificationTest < Minitest::Test
  def test_benchmark_runs_at_least_five_independent_runs_and_improves_recall
    runner = DiffGuard::BenchmarkRunner.new
    report = runner.run(runs: 5, save_report: false)

    assert_equal 5, report[:runs_count]
    assert_equal 5, report[:before_runs].length
    assert_equal 5, report[:after_runs].length

    before_recall = report[:summary][:before][:recall_percent][:avg]
    after_recall = report[:summary][:after][:recall_percent][:avg]
    assert_operator after_recall, :>, before_recall

    assert_operator report[:summary][:after][:queue_build_ms][:avg], :>=, 0.0
    assert_operator report[:summary][:after][:jev_decision_ms][:avg], :>=, 0.0
    assert_operator report[:gamification][:total_score], :>, 0
  end

  def test_rejects_fewer_than_five_runs
    runner = DiffGuard::BenchmarkRunner.new
    assert_raises(ArgumentError) { runner.run(runs: 3, save_report: false) }
  end

  def test_gamification_scoring_rules
    classifier = DiffGuard::RiskClassifier.new
    items = [
      classified_pair(classifier, "HIGH", "HIGH"),   # +10
      classified_pair(classifier, "MEDIUM", "LOW"),  # -15 (missed risky)
      classified_pair(classifier, "NONE", "NONE"),   # +5
      classified_pair(classifier, "LOW", "HIGH")     # -5 (unnecessary HIGH)
    ]

    card = DiffGuard::Gamification.new.evaluate(items)
    assert_equal(-5, card.total_score)
    assert_equal 1, card.critical_caught
    assert_equal 1, card.risky_missed
    assert_equal 1, card.none_routed_correctly
    assert_equal 1, card.unnecessary_high
  end

  private

  def classified_pair(classifier, truth, predicted)
    change = DiffGuard::CodeChange.new(
      id: "G-1", file_path: "f.rb", hunk_header: "@@ -1,1 +1,1 @@",
      segment_index: 1, lines: ["+x"], added_lines: 1, removed_lines: 0, ground_truth: truth
    )
    decision = DiffGuard::JevDecision.new(
      option: predicted,
      manual_review: predicted == "NONE",
      valid_response: true,
      reason: "test",
      probabilities: nil,
      latency_ms: 0.1,
      raw_response: "{}"
    )
    classifier.classify(change, decision)
  end
end
