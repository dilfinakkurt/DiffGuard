# frozen_string_literal: true

require "open3"

module DiffGuard
  # Represents a single diff hunk inside a file.
  Hunk = Data.define(:file_path, :header, :old_start, :new_start, :lines, :added_lines, :removed_lines)

  # Represents all hunks belonging to one modified file.
  FileDiff = Data.define(:path, :hunks)

  # Parses unified git diff output into structured FileDiff and Hunk objects.
  class DiffParser
    DIFF_HEADER_RE = %r{\Adiff --git a/(.+?) b/(.+)\z}
    HUNK_HEADER_RE = /\A@@ -(\d+)(?:,\d+)? \+(\d+)(?:,\d+)? @@(.*)\z/

    # Reads git diff from a local git repository path.
    def self.read_from_repo(repo_path)
      expanded = File.expand_path(repo_path)
      unless Dir.exist?(expanded)
        raise GitError, "Belirtilen depo yolu bulunamadı: #{expanded}"
      end

      stdout, stderr, status = Open3.capture3("git", "-C", expanded, "rev-parse", "--is-inside-work-tree")
      unless status.success? && stdout.strip == "true"
        raise GitError, "Geçerli bir Git deposu değil (#{expanded}): #{stderr.strip}"
      end

      # Try diff against HEAD first (covers staged + unstaged); fallback to plain git diff if no commits.
      diff_out, diff_err, diff_status = Open3.capture3("git", "-C", expanded, "diff", "HEAD")
      unless diff_status.success?
        diff_out, diff_err, diff_status = Open3.capture3("git", "-C", expanded, "diff")
        unless diff_status.success?
          raise GitError, "git diff çalıştırılamadı: #{diff_err.strip}"
        end
      end

      diff_out
    end

    def parse(diff_text)
      return [] if diff_text.nil? || diff_text.strip.empty?

      files = []
      current_path = nil
      current_hunks = []
      current_hunk_lines = nil
      current_hunk_meta = nil

      flush_hunk = lambda do
        return unless current_hunk_meta && current_path

        added = current_hunk_lines.count { |l| l.start_with?("+") && !l.start_with?("+++") }
        removed = current_hunk_lines.count { |l| l.start_with?("-") && !l.start_with?("---") }
        current_hunks << Hunk.new(
          file_path: current_path,
          header: current_hunk_meta[:header],
          old_start: current_hunk_meta[:old_start],
          new_start: current_hunk_meta[:new_start],
          lines: current_hunk_lines.dup,
          added_lines: added,
          removed_lines: removed
        )
        current_hunk_meta = nil
        current_hunk_lines = nil
      end

      flush_file = lambda do
        flush_hunk.call
        if current_path
          files << FileDiff.new(path: current_path, hunks: current_hunks.dup)
        end
        current_path = nil
        current_hunks = []
      end

      diff_text.each_line do |raw_line|
        line = raw_line.chomp
        if (match = DIFF_HEADER_RE.match(line))
          flush_file.call
          current_path = match[2]
        elsif line.start_with?("+++ b/")
          current_path = line.delete_prefix("+++ b/")
        elsif (hunk_match = HUNK_HEADER_RE.match(line))
          flush_hunk.call
          current_hunk_meta = {
            header: line,
            old_start: hunk_match[1].to_i,
            new_start: hunk_match[2].to_i
          }
          current_hunk_lines = []
        elsif current_hunk_meta
          current_hunk_lines << line
        end
      end

      flush_file.call
      files
    end
  end
end
