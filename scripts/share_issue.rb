# frozen_string_literal: true

# Opens a "Share" issue for each newly live series post: a checklist plus
# ready-to-paste text for LinkedIn, Bluesky, X and Substack, each fitted to
# that channel's length rules, plus the whole post ready to paste into a
# Substack post. Stage 3 of the Crosspost workflow. Nothing is
# posted anywhere; the issue is a reminder with the text ready. Ruby standard
# library only.
#
#   POSTS='[...]' DRAFTS='[...]' GITHUB_TOKEN=... GITHUB_REPOSITORY=owner/repo \
#     ruby scripts/share_issue.rb [--dry-run] [--api-base URL]
#
# POSTS is verify's `posts` output; DRAFTS is devto's `drafts` output (may be
# empty or missing when that job was skipped or failed). DEVTO_RESULT is the
# devto job's result, so a failed draft is called out in the issue.
#
# The Substack post section is the post converted the same way as the dev.to
# body (scripts/crosspost_markdown.rb), rendered in the issue so it can be
# selected and copied as rich text. Substack has no canonical URL setting, so
# the body opens with an "Originally published at" line. A body too long for
# an issue is left out, with a pointer to the live post instead.
#
# Only series posts (SERIES below) get an issue. Each issue body carries a
# hidden marker with the post's path; a post that already has an issue, open
# or closed, is skipped, so re-running never opens a second one.
#
# The channel text is built from templates (title, description, URL,
# devto_tags as hashtags). Having an LLM write each version instead is a
# deliberately deferred option; it should keep this issue format.
#
# Output (stable, for any later stage):
#   - one "opened:" or "exists:" line per post
#   - a table appended to $GITHUB_STEP_SUMMARY
#   - issues=<JSON array> written to $GITHUB_OUTPUT, one object per post:
#     {"path", "url", "issue_number", "issue_url", "status" ("opened" | "existing")}
# Exits 1 if any GitHub request fails.

require "date"
require "json"
require "net/http"
require "optparse"
require "uri"
require "yaml"

require_relative "crosspost_markdown"

# Must match scripts/devto_draft.rb, scripts/check_front_matter.rb,
# index.html and _tabs/writing.md.
SERIES = ["Gradle to the Grave", "AI for the Rest of Us", "Stream of Kasso-ness"].freeze

MARKER = "crosspost-share"

# Limits. X and Bluesky are from the platforms' own sources: X's
# twitter-text config v3 (280 weighted, every URL counts 23, characters
# outside the Latin/punctuation ranges count double) and Bluesky's
# app.bsky.feed.post lexicon (300 graphemes). LinkedIn and Substack Notes
# publish no limit we could verify; the templates stay far under 3000 for
# LinkedIn and under a self-imposed 300 for a Note.
X_LIMIT = 280
X_URL_LENGTH = 23
X_LIGHT_RANGES = [0..4351, 8192..8205, 8208..8223, 8242..8247].freeze
BLUESKY_LIMIT = 300
LINKEDIN_LIMIT = 3000 # unverified
SUBSTACK_LIMIT = 300  # self-imposed

options = { dry_run: false, api_base: "https://api.github.com" }
OptionParser.new do |o|
  o.banner = "Usage: POSTS='[...]' DRAFTS='[...]' ruby scripts/share_issue.rb [options]"
  o.on("--dry-run", "Print the issues instead of opening them") { options[:dry_run] = true }
  o.on("--api-base URL", String) { |v| options[:api_base] = v.chomp("/") }
end.parse!

def escape_data(text)
  text.to_s.gsub("%", "%25").gsub("\r", "%0D").gsub("\n", "%0A")
end

def escape_property(text)
  escape_data(text).gsub(":", "%3A").gsub(",", "%2C")
end

def annotate(level, path, message)
  puts "::#{level} file=#{escape_property(path)},line=1::#{escape_data(message)}"
end

def write_output(issues)
  out = ENV["GITHUB_OUTPUT"]
  return if out.nil? || out.empty?

  File.open(out, "a") { |f| f.puts "issues=#{JSON.generate(issues)}" }
end

def append_summary(lines)
  summary = ENV["GITHUB_STEP_SUMMARY"]
  return if summary.nil? || summary.empty?

  File.open(summary, "a") { |f| f.puts(lines) }
end

def parse_json_array(text)
  value = JSON.parse(text.to_s.empty? ? "[]" : text)
  value.is_a?(Array) ? value : []
rescue JSON::ParserError
  []
end

# GitHub rejects an issue body over 65,536 characters; the rest of the issue
# needs a few thousand.
SUBSTACK_BODY_MAX = 55_000

def site_of(url)
  uri = URI(url)
  "#{uri.scheme}://#{uri.host}#{":#{uri.port}" unless [80, 443].include?(uri.port)}"
end

# GitHub issues render each newline as a line break, and posts are written a
# sentence per line, so consecutive prose lines are joined into one. Lines
# that start a heading, list, quote, table, image, caption, HTML or code fence
# are left alone, and so is everything inside a code fence.
STRUCTURAL = /\A\s*(?:[#>|!<_*+-]|\d+[.)]\s|```|~~~)|\A\s*\z/

def unwrap_prose(text)
  out = []
  fenced = false
  prev_prose = false
  text.each_line(chomp: true) do |line|
    if line.match?(/\A\s*(```|~~~)/)
      fenced = !fenced
      out << line
      prev_prose = false
    elsif fenced || line.match?(STRUCTURAL)
      out << line
      prev_prose = false
    elsif prev_prose
      out[-1] = "#{out[-1]} #{line.strip}"
    else
      out << line
      prev_prose = true
    end
  end
  "#{out.join("\n")}\n"
end

# The Substack post section: title and subtitle to paste into their own
# fields, then the body rendered (not fenced) so it copies as rich text.
def substack_section(post, data, body)
  subpath = data["media_subpath"].is_a?(String) ? data["media_subpath"] : nil
  text = unwrap_prose(crosspost_body(body, site_of(post["url"]), data["galleries"], subpath))
  intro = "_Originally published at [#{post['url'].sub(%r{\Ahttps?://}, '')}](#{post['url']})._"
  rendered = "#{intro}\n\n#{text}"

  lines = ["### Substack post", "",
           "Title and subtitle go in their own fields. For the body, open the section below, " \
           "select from the first line to the last and paste into the Substack editor; " \
           "images and links come along. Check the photos uploaded before publishing.", "",
           "**Title**", "", "```text", post["title"], "```", "",
           "**Subtitle**", "", "```text", data["description"].to_s, "```", ""]
  if rendered.length > SUBSTACK_BODY_MAX
    lines + ["_The post is too long to include here (#{rendered.length} characters). " \
             "Copy the body from the live post: #{post['url']}_", ""]
  else
    lines + ["<details>", "<summary>Body</summary>", "",
             rendered, "", "</details>", ""]
  end
end

# ---- Length counting -------------------------------------------------------

URL_PATTERN = %r{https?://\S+}

def x_length(text)
  urls = text.scan(URL_PATTERN).size
  rest = text.gsub(URL_PATTERN, "")
  weight = rest.grapheme_clusters.sum do |g|
    X_LIGHT_RANGES.any? { |r| r.cover?(g.ord) } && g.length == 1 ? 1 : 2
  end
  weight + (urls * X_URL_LENGTH)
end

# Counted with the URL at full length, which is never shorter than what the
# Bluesky app counts.
def bluesky_length(text)
  text.grapheme_clusters.size
end

def plain_length(text)
  text.grapheme_clusters.size
end

# Shortens text, at a word boundary and with an ellipsis, until `measure`
# (which may measure it inside a larger frame) is at most `max`.
def fit(text, max, &measure)
  return text if measure.call(text) <= max

  words = text.split(" ")
  words.pop while words.any? && measure.call("#{words.join(' ')}…") > max
  words.empty? ? "" : "#{words.join(' ').sub(/[[:punct:]]+\z/, '')}…"
end

# Builds "head\n\nbody\n\ntail" (a nil head is left out), shortening only
# `body` to fit, then appends hashtags, after `tag_separator`, while they
# still fit.
def compose(head, body, tail, hashtags, max, tag_separator: "\n\n", &measure)
  frame = ->(b) { [head, b, tail].reject { |part| part.to_s.empty? }.join("\n\n") }
  # Measured on the whole composed text, separators included.
  body = fit(body, max) { |b| measure.call(frame.call(b)) }
  text = frame.call(body)
  tags = hashtags.dup
  while tags.any?
    with_tags = "#{text}#{tag_separator}#{tags.join(' ')}"
    return with_tags if measure.call(with_tags) <= max

    tags.pop
  end
  text
end

def hashtags(tags)
  Array(tags).map { |t| "##{t}" }
end

def channel_texts(post, data)
  title = post["title"]
  description = data["description"].to_s
  url = post["url"]
  series = post["category"]
  tags = hashtags(data["devto_tags"])

  {
    "LinkedIn" => {
      text: compose(title, "#{description}\n\nThe latest in my #{series} series.", "Read it here: #{url}",
                    tags, LINKEDIN_LIMIT) { |t| plain_length(t) },
      count: ->(t) { "#{plain_length(t)} / #{LINKEDIN_LIMIT} characters (limit unverified)" }
    },
    "Bluesky" => {
      # X and Bluesky: no title, and the hashtags follow the link on its line.
      text: compose(nil, description, url, tags.first(2), BLUESKY_LIMIT, tag_separator: " ") { |t| bluesky_length(t) },
      count: ->(t) { "#{bluesky_length(t)} / #{BLUESKY_LIMIT} graphemes (link counted in full)" }
    },
    "X" => {
      text: compose(nil, description, url, tags.first(2), X_LIMIT, tag_separator: " ") { |t| x_length(t) },
      count: ->(t) { "#{x_length(t)} / #{X_LIMIT} weighted characters (link counts as #{X_URL_LENGTH})" }
    },
    "Substack Note" => {
      text: compose("New in #{series}: #{title}", description, url, [], SUBSTACK_LIMIT) { |t| plain_length(t) },
      count: ->(t) { "#{plain_length(t)} / #{SUBSTACK_LIMIT} characters (self-imposed)" }
    }
  }
end

def issue_body(post, data, body, draft, devto_failed)
  checklist = []
  if draft
    checklist << "- [ ] Publish the dev.to draft: #{draft['devto_url']}"
  elsif devto_failed && data["devto_tags"]
    checklist << "- [ ] dev.to draft was **not** created (the dev.to step failed; see the Crosspost run)"
  end
  checklist += ["- [ ] Substack post", "- [ ] LinkedIn", "- [ ] Bluesky", "- [ ] X", "- [ ] Substack Note"]

  sections = channel_texts(post, data).map do |name, c|
    # A fence longer than any backtick run in the text, so it can't close early.
    fence = "`" * [3, (c[:text].scan(/`+/).map(&:length).max || 0) + 1].max
    ["### #{name}", "", "_#{c[:count].call(c[:text])}_", "", "#{fence}text", c[:text], fence, ""]
  end

  [
    "<!-- #{MARKER}: #{post['path']} -->",
    "**Live:** #{post['url']}",
    ("**dev.to draft:** #{draft['devto_url']}" if draft),
    "**Series:** #{post['category']}",
    "",
    "## Checklist",
    "",
    *checklist,
    "",
    "## Text for each channel",
    "",
    "Edit before posting if you like. Counts are for the text exactly as written.",
    "",
    *substack_section(post, data, body),
    *sections.flatten,
    "Close this issue once it has been shared."
  ].compact.join("\n")
end

class GitHub
  class Error < StandardError; end

  def initialize(api_base, token, repo)
    @base = api_base
    @token = token
    @repo = repo
  end

  def request(method, path, body = nil)
    uri = URI("#{@base}#{path}")
    req = (method == :post ? Net::HTTP::Post : Net::HTTP::Get).new(uri)
    req["authorization"] = "Bearer #{@token}"
    req["accept"] = "application/vnd.github+json"
    req["x-github-api-version"] = "2022-11-28"
    req["user-agent"] = "blog-crosspost"
    if body
      req["content-type"] = "application/json"
      req.body = JSON.generate(body)
    end
    res = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                                              open_timeout: 10, read_timeout: 30) { |http| http.request(req) }
    raise Error, "#{method.upcase} #{path} returned HTTP #{res.code}: #{res.body.to_s[0, 300]}" unless res.code.start_with?("2")

    JSON.parse(res.body)
  rescue JSON::ParserError
    raise Error, "#{method.upcase} #{path} returned a body that is not JSON"
  rescue Error
    raise
  rescue StandardError => e
    raise Error, "#{method.upcase} #{path} failed: #{e.message}"
  end

  # post path => issue, for every issue (open or closed) carrying the marker.
  def existing_by_path
    found = {}
    page = 1
    loop do
      batch = request(:get, "/repos/#{@repo}/issues?state=all&per_page=100&page=#{page}")
      batch.each do |issue|
        next if issue["pull_request"]

        match = issue["body"].to_s.match(/<!-- #{MARKER}: (\S+) -->/)
        found[match[1]] ||= issue if match
      end
      break if batch.size < 100

      page += 1
    end
    found
  end

  def open_issue(title, body)
    request(:post, "/repos/#{@repo}/issues", { "title" => title, "body" => body })
  end
end

posts = parse_json_array(ENV["POSTS"])
drafts = parse_json_array(ENV["DRAFTS"])
devto_failed = ENV["DEVTO_RESULT"] == "failure"

candidates = posts.select { |p| SERIES.include?(p["category"]) }
(posts - candidates).each { |p| puts "not a series post, skipped: #{p['path']}" }

if candidates.empty?
  puts "No series posts to share"
  append_summary("No series posts to share.")
  write_output([])
  exit 0
end

prepared = candidates.map do |post|
  data, body = split_post(post["path"])
  data ||= {}
  draft = drafts.find { |d| d["path"] == post["path"] }
  { "post" => post, "title" => "Share: #{post['title']}", "body" => issue_body(post, data, body, draft, devto_failed) }
end

if options[:dry_run]
  prepared.each do |p|
    puts "===== would open issue: #{p['title']}"
    puts p["body"]
  end
  exit 0
end

token = ENV["GITHUB_TOKEN"].to_s
repo = ENV["GITHUB_REPOSITORY"].to_s
if token.empty? || repo.empty?
  puts "::error::GITHUB_TOKEN and GITHUB_REPOSITORY must be set"
  exit 1
end

github = GitHub.new(options[:api_base], token, repo)
failed = false
issues = []

begin
  existing = github.existing_by_path
rescue GitHub::Error => e
  puts "::error::Could not list issues: #{escape_data(e.message)}"
  write_output([])
  exit 1
end

prepared.each do |p|
  post = p["post"]
  if (issue = existing[post["path"]])
    puts "exists: #{post['title']} #{issue['html_url']}"
    issues << { "path" => post["path"], "url" => post["url"], "issue_number" => issue["number"],
                "issue_url" => issue["html_url"], "status" => "existing" }
    next
  end

  begin
    created = github.open_issue(p["title"], p["body"])
    puts "opened: #{post['title']} #{created['html_url']}"
    issues << { "path" => post["path"], "url" => post["url"], "issue_number" => created["number"],
                "issue_url" => created["html_url"], "status" => "opened" }
  rescue GitHub::Error => e
    annotate("error", post["path"], "#{post['path']}: Share issue not opened: #{e.message}")
    failed = true
  end
end

unless issues.empty?
  rows = issues.map do |i|
    title = posts.find { |p| p["path"] == i["path"] }["title"].gsub("|", "\\|")
    "| #{title} | #{i['status']} | #{i['issue_url']} |"
  end
  append_summary(["### Share issues", "", "| Title | Status | Issue |", "| --- | --- | --- |", *rows, ""])
end
write_output(issues)

exit(failed ? 1 : 0)
