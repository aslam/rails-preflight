require "minitest/autorun"
require "json"
require "digest"
require "open3"
require "tmpdir"
require "fileutils"

class CliTest < Minitest::Test
  BIN = File.expand_path("../bin/rails-preflight", __dir__)
  APP = File.expand_path("../fixtures/valid_app", __dir__) # Ruby 2.5.9: Rails 8.1 is blocked, nothing is broken

  def test_stdout_prints_json_and_fail_on_sets_the_exit_code
    out, err, status = rails_preflight("--format", "json", "--stdout", "--fail-on", "blockers")

    assert out.start_with?("{"), "no JSON on stdout; stderr: #{err}"
    report = JSON.parse(out)
    assert_equal 1, report["schema"]
    assert_equal({ "broken" => 0, "blockers" => 1 }, report["counts"].slice("broken", "blockers"))
    blocker = report["steps"].last["findings"].find { |finding| finding["kind"] == "blocker" }
    assert_equal %w[section kind message], blocker.keys.first(3)
    refute blocker.key?("status")
    assert_includes err, "Starting Audit"
    assert_equal 1, status.exitstatus
    refute File.exist?(File.join(APP, "rails_preflight_report.html"))

    assert_equal 0, rails_preflight("--format", "json", "--stdout", "--fail-on", "broken")[2].exitstatus
    assert_equal 0, rails_preflight("--format", "json", "--stdout")[2].exitstatus
  end

  def test_each_format_is_written_into_the_app
    Dir.mktmpdir do |dir|
      app = File.join(dir, "app")
      FileUtils.cp_r(APP, app)
      { "markdown" => "rails_preflight_report.md", "json" => "rails_preflight_report.json" }.each do |format, file|
        out, = rails_preflight("--format", format, app: app)

        assert_includes out, "Report generated at: #{File.join(app, file)}"
        refute_includes out, "browser"
      end
      assert File.read(File.join(app, "rails_preflight_report.md")).start_with?("# app: Rails")
      assert_equal 1, JSON.parse(File.read(File.join(app, "rails_preflight_report.json")))["schema"]
      refute File.exist?(File.join(app, "rails_preflight_report.html"))
    end
  end

  def test_json_says_what_it_scanned
    Dir.mktmpdir do |dir|
      app = File.join(dir, "app")
      FileUtils.cp_r(APP, app)
      scanned = -> { rails_preflight("--format", "json", app: app) && JSON.parse(File.read(File.join(app, "rails_preflight_report.json")))["scanned"] }

      assert_equal({ "lockfile" => "Gemfile.lock", "lockfile_sha256" => Digest::SHA256.file(File.join(app, "Gemfile.lock")).hexdigest, "commit" => nil, "uncommitted_changes" => nil }, scanned.call)

      git = ->(*args) { Open3.capture2e("git", "-C", app, "-c", "user.name=t", "-c", "user.email=t@example.com", "-c", "commit.gpgsign=false", *args) }
      File.delete(File.join(app, "rails_preflight_report.json")) # so later runs write it untracked
      git.call("init", "-q")
      git.call("add", ".")
      git.call("commit", "-q", "-m", "app")
      head = git.call("rev-parse", "HEAD")[0].strip
      scanned.call
      assert_equal [head, false], scanned.call.values_at("commit", "uncommitted_changes"), "the last run's report isn't a change"

      File.write(File.join(app, "Gemfile"), "# edited\n", mode: "a")
      assert_equal [head, true], scanned.call.values_at("commit", "uncommitted_changes")
    end
  end

  def test_rejects_unknown_options_values
    assert_includes rails_preflight("--format", "pdf")[1], "--format must be html, markdown or json"
    assert_includes rails_preflight("--fail-on", "warnings")[1], "--fail-on must be blockers or broken"
  end

  def test_compare_prints_markdown_for_two_json_reports
    Dir.mktmpdir do |dir|
      report = File.join(dir, "a.json")
      File.write(report, rails_preflight("--format", "json", "--stdout")[0])

      out, err, status = Open3.capture3(RbConfig.ruby, BIN, "compare", report, report)
      assert status.success?, err
      assert out.start_with?("# Comparing ")
      assert out.end_with?("No differences.\n")

      _, err, status = Open3.capture3(RbConfig.ruby, BIN, "compare", report)
      assert_equal [1, "Usage: rails-preflight compare A.json B.json\n"], [status.exitstatus, err]
      _, err, = Open3.capture3(RbConfig.ruby, BIN, "compare", report, File.join(dir, "missing.json"))
      assert_includes err, "No such file"
    end
  end

  def test_runs_from_inside_an_app_bundled_with_bundler_1
    out, err, status = Open3.capture3(RbConfig.ruby, BIN, "--offline", "--format", "json", "--stdout", "8.1", chdir: APP)

    assert status.success?, err
    assert_equal "5.2.0", JSON.parse(out)["current_rails"]
  end

  private

  def rails_preflight(*args, app: APP)
    Open3.capture3(RbConfig.ruby, BIN, "--offline", *args, "8.1", app)
  end
end
