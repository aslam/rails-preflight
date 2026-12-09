require 'json'
require_relative 'json_report'
require_relative 'markdown_report'

module RailsPreflight
  # Compares two JSON reports as Markdown: findings only in one, changed between them, or in both. For the two
  # sides of a dual boot (Gemfile and Gemfile.next) or for one app at two points in time.
  # A finding matches across reports by its rule id; one without (gems, Ruby, config) by section, gem and message
  # with the numbers taken out, so "nsa 0.2.7 caps Rails at 6.0" and "nsa 0.3.0 caps Rails at 6.1" are one finding.
  # Findings "ahead" of the target are left out: they depend on the target, not the app.
  class ReportComparison < MarkdownReport
    KINDS = { "broken" => "Already removed", "blocker" => "Blocker", "to_fix" => "To fix", "unknown" => "Couldn't check", "tip" => "Tip" }.freeze

    # reports: two [path, JSON text] pairs, older or current lane first.
    def initialize(*reports)
      @paths = reports.map(&:first)
      @reports = reports.map do |path, json|
        report = JSON.parse(json)
        raise Error, "#{path} isn't a rails-preflight JSON report." unless report.is_a?(Hash) && report["schema"]
        raise Error, "#{path} has report schema #{report['schema']}; this version reads schema #{JsonReport::SCHEMA}." unless report["schema"] == JsonReport::SCHEMA

        report
      rescue JSON::ParserError
        raise Error, "#{path} isn't valid JSON."
      end
    end

    def generate
      a, b = @reports.map { |report| findings(report) }
      only_a, only_b, changed, same = [], [], [], []
      (a.keys | b.keys).sort_by { |key| order((b[key] || a[key]).first) }.each do |key|
        left, right = a.fetch(key, []), b.fetch(key, [])
        left.zip(right).each { |x, y| y.nil? ? only_a << x : (changes(x, y).empty? ? same : changed) << [x, y] }
        only_b.concat(right.drop(left.size))
      end

      @labels = labels
      out = ["# Comparing #{@labels[0]} with #{@labels[1]}", header]
      if @reports.map { |report| report["target_rails"] }.uniq.size > 1
        out << "The targets differ, so a step only one of them reaches shows up on one side only."
      end
      out << section_for("Only with #{@labels[0]}", only_a.map { |x| line(x) })
      out << section_for("Only with #{@labels[1]}", only_b.map { |y| line(y) })
      out << section_for("Changed", changed.map { |x, y| "#{line(y)}\n  - #{changes(x, y).join('; ')}" })
      out << section_for("In both", same.map { |_, y| line(y) })
      out << "No differences." if only_a.empty? && only_b.empty? && changed.empty?
      "#{out.compact.join("\n\n")}\n"
    end

    private

    def header
      rows = {
        "Report" => @paths.map { |path| code(File.basename(path)) },
        "Lockfile" => @reports.map { |r| r.dig("scanned", "lockfile") || "none" },
        "Commit" => @reports.map do |r|
          commit = r.dig("scanned", "commit")
          commit ? "#{commit[0, 7]}#{' + uncommitted changes' if r.dig('scanned', 'uncommitted_changes')}" : "unknown"
        end,
        "Rails" => @reports.map { |r| "#{r['current_rails'] || 'unknown'} to #{r['target_rails']}" }
      }
      KINDS.each_key do |kind|
        counts = @reports.map { |r| all(r).count { |f| f["kind"] == kind } }
        rows[KINDS[kind]] = counts if counts.any?(&:positive?)
      end
      ["| | #{@labels.join(' | ')} |", "|---|---|---|", *rows.map { |name, (x, y)| "| #{name} | #{x} | #{y} |" }].join("\n")
    end

    # The lockfiles name the two sides of a dual boot; commits name two runs of one app; file names do otherwise.
    def labels
      [@reports.map { |r| r.dig("scanned", "lockfile") }, @reports.map { |r| r.dig("scanned", "commit")&.slice(0, 7) },
       @paths.map { |path| File.basename(path) }].find { |pair| pair.all? && pair.uniq.size == 2 } || @paths
    end

    def section_for(title, lines)
      "## #{title} (#{lines.size})\n\n#{lines.join("\n")}" if lines.any?
    end

    def line(finding)
      "- #{[KINDS.fetch(finding['kind'], finding['kind']), (step(finding) if finding['step']), text(finding['message'])].compact.join(' · ')}"
    end

    def step(finding)
      { "before" => "Before you start", nil => "Couldn't check" }.fetch(finding["step"]) { "Rails #{finding['step']}" }
    end

    def changes(x, y)
      list = []
      list << "#{KINDS.fetch(x['kind'], x['kind'])} → #{KINDS.fetch(y['kind'], y['kind'])}" if x["kind"] != y["kind"]
      list << "#{step(x)} → #{step(y)}" if x["step"] != y["step"]
      list << "#{x['gem']} #{x['version']} → #{y['version']}" if x["gem"] && x["version"] != y["version"]
      sizes = [x, y].map { |f| f["files"]&.size.to_i }
      list << "#{sizes[0]} → #{sizes[1]} matches" if sizes.uniq.size > 1
      list
    end

    # Worst kind first, then by step: before you start, each Rails version, couldn't check.
    def order(finding)
      step = finding["step"]
      [KINDS.keys.index(finding["kind"]) || KINDS.size, Gem::Version.new(step == "before" ? "0" : step || "999")]
    end

    def all(report)
      report.fetch("before", []).map { |f| f.merge("step" => "before") } +
        report.fetch("steps", []).flat_map { |s| s.fetch("findings", []).map { |f| f.merge("step" => s["version"]) } } +
        report.fetch("cant_see", []).map { |f| f.merge("step" => nil) }
    end

    def findings(report)
      all(report).group_by { |f| f["rule"] || [f["section"], f["gem"], f["message"].to_s.gsub(/\d[\d.]*/, "#")] }
    end
  end
end
