# frozen_string_literal: true

require "json"
require "fileutils"

module DiffGuard
  # Runs independent before/after benchmark comparisons on the same synthetic dataset.
  class BenchmarkRunner
    DEFAULT_DATASET_PATH = File.expand_path("../../data/benchmark_dataset.json", __dir__)
    DEFAULT_REPORT_PATH = File.expand_path("../../reports/latest_benchmark.json", __dir__)
    MIN_RUNS = 5

    # Simulated human review cost per line (seconds) when inspecting raw vs segmented changes.
    RAW_LINE_REVIEW_SECONDS = 0.08
    PRIORITIZED_LINE_REVIEW_SECONDS = 0.04

    def initialize(dataset_path: DEFAULT_DATASET_PATH, model: nil, config: Config.new)
      @dataset = JSON.parse(File.read(dataset_path, encoding: "UTF-8"))
      @config = config
      @model = model || FakeModel.new(allowed_options: config.allowed_codes)
      @classifier = RiskClassifier.new
      @gamification = Gamification.new
    end

    def run(runs: MIN_RUNS, save_report: true)
      raise ArgumentError, "En az #{MIN_RUNS} bağımsız koşu gereklidir." if runs < MIN_RUNS

      changes = build_changes(@dataset.fetch("changes"))
      capacity_ratio = Float(@dataset.fetch("review_capacity_ratio", 0.5))
      budget_count = [(changes.length * capacity_ratio).ceil, 1].max

      before_runs = []
      after_runs = []
      last_queue = nil
      last_card = nil

      runs.times do |idx|
        before_runs << execute_before_run(changes, budget_count, idx + 1)
        after_result = execute_after_run(changes, budget_count, idx + 1)
        after_runs << after_result[:metrics]
        last_queue = after_result[:queue]
        last_card = after_result[:report_card]
      end

      report = {
        generated_at: Time.now.utc.iso8601,
        dataset_name: @dataset.fetch("dataset_name"),
        total_changes: changes.length,
        review_budget_count: budget_count,
        runs_count: runs,
        before_runs: before_runs,
        after_runs: after_runs,
        summary: {
          before: summarize_runs(before_runs),
          after: summarize_runs(after_runs)
        },
        last_distribution: last_queue.distribution,
        gamification: {
          total_score: last_card.total_score,
          grade: last_card.grade,
          critical_caught: last_card.critical_caught,
          risky_missed: last_card.risky_missed,
          none_routed_correctly: last_card.none_routed_correctly,
          unnecessary_high: last_card.unnecessary_high,
          breakdown: last_card.breakdown
        }
      }

      save(report) if save_report
      report
    end

    private

    def build_changes(raw_changes)
      raw_changes.each_with_index.map do |item, idx|
        lines = item.fetch("lines")
        added = lines.count { |l| l.start_with?("+") }
        removed = lines.count { |l| l.start_with?("-") }
        CodeChange.new(
          id: item.fetch("id"),
          file_path: item.fetch("file_path"),
          hunk_header: item.fetch("hunk_header"),
          segment_index: idx + 1,
          lines: lines,
          added_lines: added,
          removed_lines: removed,
          ground_truth: item.fetch("ground_truth")
        )
      end
    end

    def execute_before_run(changes, budget_count, run_number)
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      # Before: unprioritized sequential review up to reviewer capacity
      reviewed = changes.first(budget_count)
      recall = Metrics.recall_percent(reviewed, changes)
      processing_seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at
      review_duration_s = (processing_seconds + (reviewed.sum(&:total_changed_lines) * RAW_LINE_REVIEW_SECONDS)).round(4)

      {
        run: run_number,
        review_duration_s: review_duration_s,
        recall_percent: recall,
        queue_build_ms: 0.0,
        jev_decision_ms: 0.0
      }
    end

    def execute_after_run(changes, budget_count, run_number)
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      jev_started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      classified = changes.map do |change|
        decision = @model.decide(change)
        @classifier.classify(change, decision)
      end
      jev_elapsed_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - jev_started) * 1000.0).round(3)

      queue = ReviewQueue.new(classified)
      prioritized_reviewed = queue.ordered_items.first(budget_count).map(&:change)
      recall = Metrics.recall_percent(prioritized_reviewed, changes)

      processing_seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at
      review_duration_s = (processing_seconds + (prioritized_reviewed.sum(&:total_changed_lines) * PRIORITIZED_LINE_REVIEW_SECONDS)).round(4)
      card = @gamification.evaluate(classified)

      {
        metrics: {
          run: run_number,
          review_duration_s: review_duration_s,
          recall_percent: recall,
          queue_build_ms: queue.build_time_ms,
          jev_decision_ms: jev_elapsed_ms
        },
        queue: queue,
        report_card: card
      }
    end

    def summarize_runs(run_list)
      {
        review_duration_s: Metrics.summarize(run_list.map { |r| r[:review_duration_s] }),
        recall_percent: Metrics.summarize(run_list.map { |r| r[:recall_percent] }),
        queue_build_ms: Metrics.summarize(run_list.map { |r| r[:queue_build_ms] }),
        jev_decision_ms: Metrics.summarize(run_list.map { |r| r[:jev_decision_ms] })
      }
    end

    def save(report)
      FileUtils.mkdir_p(File.dirname(DEFAULT_REPORT_PATH))
      File.write(DEFAULT_REPORT_PATH, JSON.pretty_generate(report), encoding: "UTF-8")
    end
  end
end
