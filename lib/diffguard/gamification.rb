# frozen_string_literal: true

module DiffGuard
  # Calculates gamification score and report card based on real analysis/benchmark outcomes.
  class Gamification
    POINTS_CRITICAL_CAUGHT = 10
    POINTS_RISKY_MISSED = -15
    POINTS_NONE_MANUAL_ROUTE = 5
    POINTS_UNNECESSARY_HIGH = -5

    ReportCard = Data.define(
      :total_score,
      :grade,
      :critical_caught,
      :risky_missed,
      :none_routed_correctly,
      :unnecessary_high,
      :breakdown
    )

    def evaluate(classified_items)
      critical_caught = 0
      risky_missed = 0
      none_routed_correctly = 0
      unnecessary_high = 0

      classified_items.each do |item|
        truth = item.change.ground_truth
        predicted = item.decision.option
        next if truth.nil? || truth.empty?

        if truth == "HIGH" && predicted == "HIGH"
          critical_caught += 1
        elsif %w[HIGH MEDIUM].include?(truth) && %w[LOW NONE].include?(predicted)
          risky_missed += 1
        elsif truth == "NONE" && predicted == "NONE" && item.decision.manual_review
          none_routed_correctly += 1
        elsif predicted == "HIGH" && %w[LOW NONE].include?(truth)
          unnecessary_high += 1
        end
      end

      score = (critical_caught * POINTS_CRITICAL_CAUGHT) +
              (risky_missed * POINTS_RISKY_MISSED) +
              (none_routed_correctly * POINTS_NONE_MANUAL_ROUTE) +
              (unnecessary_high * POINTS_UNNECESSARY_HIGH)

      ReportCard.new(
        total_score: score,
        grade: letter_grade(score, classified_items.length),
        critical_caught: critical_caught,
        risky_missed: risky_missed,
        none_routed_correctly: none_routed_correctly,
        unnecessary_high: unnecessary_high,
        breakdown: {
          critical_caught_points: critical_caught * POINTS_CRITICAL_CAUGHT,
          risky_missed_points: risky_missed * POINTS_RISKY_MISSED,
          none_manual_points: none_routed_correctly * POINTS_NONE_MANUAL_ROUTE,
          unnecessary_high_points: unnecessary_high * POINTS_UNNECESSARY_HIGH
        }
      )
    end

    # When ground truth is unavailable (live git diff analysis), scores queue hygiene
    # without fabricating accuracy metrics.
    def evaluate_live(review_queue)
      high_count = review_queue.buckets["HIGH"].length
      manual_count = review_queue.buckets["NONE"].length
      score = (high_count * POINTS_CRITICAL_CAUGHT) + (manual_count * POINTS_NONE_MANUAL_ROUTE)

      ReportCard.new(
        total_score: score,
        grade: "CANLI",
        critical_caught: high_count,
        risky_missed: 0,
        none_routed_correctly: manual_count,
        unnecessary_high: 0,
        breakdown: {
          high_prioritized_points: high_count * POINTS_CRITICAL_CAUGHT,
          manual_routed_points: manual_count * POINTS_NONE_MANUAL_ROUTE
        }
      )
    end

    private

    def letter_grade(score, item_count)
      return "N/A" if item_count.zero?
      return "A+" if score >= 50
      return "A" if score >= 35
      return "B" if score >= 20
      return "C" if score >= 5

      "D"
    end
  end
end
