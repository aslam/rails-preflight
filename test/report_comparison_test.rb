require "minitest/autorun"
require "json"
require_relative "../lib/rails_preflight"

class ReportComparisonTest < Minitest::Test
  def report(lockfile:, steps:, before: [], cant_see: [], commit: nil)
    { schema: 1, current_rails: "6.0.6", target_rails: "7.0",
      scanned: { lockfile: lockfile, commit: commit, uncommitted_changes: commit && false },
      before: before, steps: steps.map { |version, findings| { version: version, findings: findings } }, cant_see: cant_see }.to_json
  end

  def compare(a, b, paths: %w[a.json b.json])
    RailsPreflight::ReportComparison.new([paths[0], a], [paths[1], b]).generate
  end

  def gem_cap(version, step)
    { section: "Gem Compatibility", kind: "blocker", gem: "nsa", version: version,
      message: "nsa #{version} requires activesupport < #{step}, so it doesn't install on Rails #{step}." }
  end

  def force_ssl(kind, files)
    { section: "Deprecation Warnings", kind: kind, rule: "controller_force_ssl", message: "'force_ssl' was removed in Rails 6.1.",
      files: Array.new(files) { |i| { file: "app/controllers/c#{i}.rb", line: 1 } } }
  end

  def test_sorts_findings_into_only_changed_and_both
    current = report(lockfile: "Gemfile.lock", steps: { "6.1" => [gem_cap("0.2.7", "6.1"), force_ssl("blocker", 2)] },
                     before: [{ section: "Ruby Version", kind: "to_fix", message: "Ruby 2.7.2 is end-of-life." }],
                     cant_see: [{ section: "Gem Compatibility", kind: "unknown", message: "Private gems (2): compatibility is unknown" }])
    following = report(lockfile: "Gemfile.next.lock", steps: { "7.0" => [gem_cap("0.2.8", "7.0")] },
                       before: [force_ssl("broken", 1), { section: "Ruby Version", kind: "to_fix", message: "Ruby 2.7.2 is end-of-life." },
                                { section: "Config", kind: "to_fix", message: "load_defaults 5.2 is behind Rails 6.1." }])

    out = compare(current, following)

    assert out.start_with?("# Comparing Gemfile.lock with Gemfile.next.lock\n")
    assert_includes out, "| Blocker | 2 | 1 |"
    assert_includes out, "## Only with Gemfile.lock (1)\n\n- Couldn't check · Private gems (2): compatibility is unknown"
    assert_includes out, "## Only with Gemfile.next.lock (1)\n\n- To fix · Before you start · load_defaults 5.2 is behind Rails 6.1."
    assert_includes out, "## Changed (2)\n\n- Already removed · Before you start · `force_ssl` was removed in Rails 6.1.\n" \
                         "  - Blocker → Already removed; Rails 6.1 → Before you start; 2 → 1 matches\n" \
                         "- Blocker · Rails 7.0 · nsa 0.2.8"
    assert_includes out, "  - Rails 6.1 → Rails 7.0; nsa 0.2.7 → 0.2.8"
    assert_includes out, "## In both (1)\n\n- To fix · Before you start · Ruby 2.7.2 is end-of-life."
    refute_includes out, "No differences"
  end

  def test_names_sides_by_commit_then_file_when_lockfiles_match
    a = report(lockfile: "Gemfile.lock", steps: {}, commit: "aaaaaaa1")
    b = report(lockfile: "Gemfile.lock", steps: {}, commit: "bbbbbbb2")
    assert compare(a, b).start_with?("# Comparing aaaaaaa with bbbbbbb\n")
    assert compare(a, a, paths: %w[old.json new.json]).start_with?("# Comparing old.json with new.json\n")
    assert compare(a, a).end_with?("No differences.\n")
  end

  def test_rejects_what_isnt_a_schema_1_report
    error = assert_raises(RailsPreflight::Error) { RailsPreflight::ReportComparison.new(["x.json", "{"], ["y.json", "{}"]) }
    assert_equal "x.json isn't valid JSON.", error.message
    error = assert_raises(RailsPreflight::Error) { RailsPreflight::ReportComparison.new(["x.json", '{"schema": 2}'], ["y.json", "{}"]) }
    assert_includes error.message, "schema 2"
    error = assert_raises(RailsPreflight::Error) { RailsPreflight::ReportComparison.new(["x.json", "[]"], ["y.json", "{}"]) }
    assert_includes error.message, "isn't a rails-preflight JSON report"
  end
end
