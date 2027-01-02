# frozen_string_literal: true

require "minitest/autorun"
require "prai"

class InlineReviewTest < Minitest::Test
  def test_line_numbers_survive_renames_multiple_hunks_and_header_like_content
    review = Prai::InlineReview.new(<<~DIFF, [])
      diff --git a/old file b/new file
      --- a/old file
      +++ b/new file
      @@ -4,3 +4,4 @@
       context
      --- a/pretend
      +++ b/pretend
      +repeated
       trailing
      @@ -20 +21,2 @@
       context
      +repeated
    DIFF
    review.parse(JSON.generate(findings: (1..4).map { |anchor| { anchor: anchor, body: "issue" } }))
    positions = review.comments.keys
    assert_equal [5, 5, 6, 22], positions.map(&:line)
    assert_equal %w[LEFT RIGHT RIGHT RIGHT], positions.map(&:side)
    assert_equal ["old file"], positions.map(&:old_path).uniq
    assert_equal ["new file"], positions.map(&:path).uniq
    assert_equal 4, positions.map(&:fingerprint).uniq.size
  end

  def test_file_creation_and_deletion_use_the_existing_path_on_both_sides
    review = Prai::InlineReview.new(<<~DIFF, [])
      diff --git a/old b/old
      --- a/old
      +++ /dev/null
      @@ -1 +0,0 @@
      -gone
      diff --git a/new b/new
      --- /dev/null
      +++ b/new
      @@ -0,0 +1 @@
      +here
    DIFF
    review.parse(JSON.generate(findings: [{ anchor: 1, body: "removed" }, { anchor: 2, body: "added" }]))
    assert_equal [%w[old old LEFT], %w[new new RIGHT]], review.comments.keys.map { |p| [p.old_path, p.path, p.side] }
  end

  def test_invalid_structured_reviews_fail_and_unknown_anchors_cannot_choose_paths
    review = Prai::InlineReview.new("", [])
    assert_raises(Prai::Error) { review.parse('{"findings":') }
    assert_raises(Prai::Error) { review.parse('{"findings":[{"body":null}]}') }
    review.parse('{"findings":[{"anchor":999,"body":"unplaced","path":"other.rb","line":2}]}')
    assert_equal ["unplaced"], review.general
    assert_empty review.comments
  end
end
