# frozen_string_literal: true

module DiffGuard
  # Computes engineering metrics:
  # - Code review duration (seconds)
  # - Risky change detection rate (Recall %)
  # - Review queue build time (ms)
  # - Jev decision time (ms)
  # - Min / Max / Avg summary statistics across independent runs
  class Metrics
    RISKY_LABELS = %w[HIGH MEDIUM].freeze

    def self.recall_percent(reviewed_changes, all_changes)
      total_risky = all_changes.count { |c| RISKY_LABELS.include?(c.ground_truth) }
      return 100.0 if total_risky.zero?

      detected_risky = reviewed_changes.count { |c| RISKY_LABELS.include?(c.ground_truth) }
      ((detected_risky.to_f / total_risky) * 100.0).round(2)
    end

    def self.summarize(values)
      return { avg: 0.0, min: 0.0, max: 0.0 } if values.empty?

      {
        avg: (values.sum.to_f / values.length).round(4),
        min: values.min.to_f.round(4),
        max: values.max.to_f.round(4)
      }
    end

    def self.production_rate_lines_per_day(changes, elapsed_seconds)
      total_lines = changes.sum(&:total_changed_lines)
      return 0.0 if elapsed_seconds <= 0.0

      ((total_lines / elapsed_seconds) * 86_400.0).round(2)
    end
  end
end
