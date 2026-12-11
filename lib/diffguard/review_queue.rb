# frozen_string_literal: true

module DiffGuard
  # Builds prioritized review queues (HIGH -> MEDIUM -> LOW -> NONE)
  # and measures queue construction time in milliseconds.
  class ReviewQueue
    PRIORITY_ORDER = %w[HIGH MEDIUM LOW NONE].freeze

    attr_reader :buckets, :ordered_items, :build_time_ms

    def initialize(classified_items)
      started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)

      @buckets = PRIORITY_ORDER.each_with_object({}) { |level, hash| hash[level] = [] }
      classified_items.each do |item|
        level = @buckets.key?(item.decision.option) ? item.decision.option : "NONE"
        @buckets[level] << item
      end

      @ordered_items = PRIORITY_ORDER.flat_map { |level| @buckets[level] }
      @build_time_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started_at) * 1000.0).round(3)
    end

    def distribution
      PRIORITY_ORDER.each_with_object({}) do |level, counts|
        counts[level] = @buckets[level].length
      end
    end

    def total_count
      @ordered_items.length
    end

    def manual_review_items
      @buckets["NONE"]
    end
  end
end
