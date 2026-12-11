# frozen_string_literal: true

module DiffGuard
  # Small, independent unit of code change produced by TRIZ Principle 1 (Segmentation).
  CodeChange = Data.define(
    :id,
    :file_path,
    :hunk_header,
    :segment_index,
    :lines,
    :added_lines,
    :removed_lines,
    :ground_truth
  ) do
    def total_changed_lines
      added_lines + removed_lines
    end

    def content
      lines.join("\n")
    end
  end

  # TRIZ Principle 1 (Segmentation): splits large file diffs and oversized hunks
  # into small, independent code changes suitable for fast System 1 evaluation.
  class Segmenter
    DEFAULT_MAX_LINES = 25

    def initialize(max_lines: DEFAULT_MAX_LINES)
      raise ArgumentError, "max_lines pozitif olmalıdır" unless max_lines.is_a?(Integer) && max_lines > 0

      @max_lines = max_lines
    end

    def segment(file_diffs)
      segments = []
      counter = 0

      file_diffs.each do |file_diff|
        file_diff.hunks.each do |hunk|
          chunks = split_hunk_lines(hunk.lines)
          chunks.each_with_index do |chunk_lines, idx|
            counter += 1
            added = chunk_lines.count { |l| l.start_with?("+") && !l.start_with?("+++") }
            removed = chunk_lines.count { |l| l.start_with?("-") && !l.start_with?("---") }
            segments << CodeChange.new(
              id: format("CHG-%03d", counter),
              file_path: file_diff.path,
              hunk_header: hunk.header,
              segment_index: idx + 1,
              lines: chunk_lines,
              added_lines: added,
              removed_lines: removed,
              ground_truth: nil
            )
          end
        end
      end

      segments
    end

    private

    def split_hunk_lines(lines)
      return [lines] if lines.length <= @max_lines

      lines.each_slice(@max_lines).to_a
    end
  end
end
