# frozen_string_literal: true

$LOAD_PATH.unshift("test") if File.directory?("test")
require "test_helper"

class DiffParserAndSegmenterTest < Minitest::Test
  SAMPLE_DIFF = <<~DIFF
    diff --git a/app/controllers/users_controller.rb b/app/controllers/users_controller.rb
    index 1111111..2222222 100644
    --- a/app/controllers/users_controller.rb
    +++ b/app/controllers/users_controller.rb
    @@ -10,3 +10,5 @@ class UsersController
     def index
    +  rows = db.execute("SELECT * FROM users WHERE name = '\#{params[:q]}'")
    +  render json: rows
     end
    @@ -30,2 +32,3 @@ class UsersController
     def ping
    +  # health check
     end
    diff --git a/README.md b/README.md
    index 3333333..4444444 100644
    --- a/README.md
    +++ b/README.md
    @@ -1,2 +1,3 @@
     # DiffGuard
    +Yeni dokümantasyon satırı
  DIFF

  def test_parses_multiple_files_and_hunks
    files = DiffGuard::DiffParser.new.parse(SAMPLE_DIFF)
    assert_equal 2, files.length
    assert_equal "app/controllers/users_controller.rb", files[0].path
    assert_equal 2, files[0].hunks.length
    assert_equal 2, files[0].hunks[0].added_lines
    assert_equal "README.md", files[1].path
    assert_equal 1, files[1].hunks.length
  end

  def test_segments_large_hunks_into_small_independent_changes
    files = DiffGuard::DiffParser.new.parse(SAMPLE_DIFF)
    segmenter = DiffGuard::Segmenter.new(max_lines: 2)
    segments = segmenter.segment(files)

    assert_equal 5, segments.length
    assert_equal "CHG-001", segments[0].id
    assert segments.all? { |seg| seg.lines.length <= 2 }
  end
end
