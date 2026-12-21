# frozen_string_literal: true

# Confirms that new posts are live on the site and in the feed. The Crosspost
# workflow runs it after every successful deploy of main. Ruby standard
# library only.
#
#   ruby scripts/verify_live.rb                    # posts added by HEAD
#   ruby scripts/verify_live.rb _posts/FILE.md     # these posts, by hand
#
# Options: --interval SECONDS (20), --timeout SECONDS (600),
#          --base-url URL (https://laura.kassovic.com)
#
# A post counts as live when /data/posts.json has an entry with its title and
# date, that entry's URL returns HTTP 200, and /feed.xml contains the URL.
# All posts are polled together inside one shared timeout window.
#
# Output (stable: later jobs in the workflow read it):
#   - one "live: <title> <url>" line per live post
#   - a title/URL table appended to $GITHUB_STEP_SUMMARY
#   - posts=<JSON array> written to $GITHUB_OUTPUT, one object per live post:
#     {"path", "title", "date" (YYYY-MM-DD), "category", "url"}
# Exits 1 if any checked post is not live in time, otherwise 0.
#
# Known gaps, both covered by running it by hand with a post path:
#   - Only the commit's own additions (HEAD^1..HEAD) are found. If a deploy is
#     cancelled because a newer one superseded it, that deploy's posts are
#     never checked.
#   - A future-dated post goes live on the first deploy after its date, which
#     does not add the post, so it is not re-checked automatically.

require "date"
require "json"
require "net/http"
require "open3"
require "optparse"
require "uri"
require "yaml"

ROOT = File.expand_path("..", __dir__)
SITE_TIMEZONE = "America/Los_Angeles"

options = { interval: 20, timeout: 600, base_url: "https://laura.kassovic.com" }
OptionParser.new do |o|
  o.banner = "Usage: ruby scripts/verify_live.rb [options] [_posts/FILE.md ...]"
  o.on("--interval SECONDS", Integer) { |v| options[:interval] = v }
  o.on("--timeout SECONDS", Integer) { |v| options[:timeout] = v }
  o.on("--base-url URL", String) { |v| options[:base_url] = v.chomp("/") }
end.parse!

# Workflow commands treat %, CR and LF specially in messages.
def escape_data(text)
  text.to_s.gsub("%", "%25").gsub("\r", "%0D").gsub("\n", "%0A")
end

def escape_property(text)
  escape_data(text).gsub(":", "%3A").gsub(",", "%2C")
end

def annotate(level, path, message)
  puts "::#{level} file=#{escape_property(path)},line=1::#{escape_data(message)}"
end

def write_output(posts)
  out = ENV["GITHUB_OUTPUT"]
  return if out.nil? || out.empty?

  File.open(out, "a") { |f| f.puts "posts=#{JSON.generate(posts)}" }
end

def append_summary(lines)
  summary = ENV["GITHUB_STEP_SUMMARY"]
  return if summary.nil? || summary.empty?

  File.open(summary, "a") { |f| f.puts(lines) }
end

def git(*args)
  out, status = Open3.capture2("git", *args, chdir: ROOT)
  abort "git #{args.join(' ')} failed" unless status.success?
  out
end

def today_in_site_timezone
  previous = ENV["TZ"]
  ENV["TZ"] = SITE_TIMEZONE
  Time.now.to_date
ensure
  ENV["TZ"] = previous
end

def front_matter(path)
  lines = File.read(File.join(ROOT, path), encoding: "UTF-8").lines
  raise "front matter must open with a --- line" unless lines.first&.chomp == "---"

  close = lines[1..].index { |l| l.chomp == "---" }
  raise "front matter is not closed with a --- line" unless close

  data = YAML.safe_load(lines[1..close].join, permitted_classes: [Date])
  raise "front matter is not a mapping" unless data.is_a?(Hash)

  data
end

def fetch(url)
  uri = URI(url)
  query = [uri.query, "t=#{Time.now.to_i}"].compact.join("&")
  uri.query = query
  Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                                      open_timeout: 10, read_timeout: 20) do |http|
    http.request(Net::HTTP::Get.new(uri))
  end
rescue StandardError => e
  e
end

# 1. Which posts.
paths =
  if ARGV.any?
    ARGV
  else
    git("diff", "--name-only", "--diff-filter=A", "HEAD^1", "HEAD", "--", "_posts/*.md").lines.map(&:chomp)
  end

if paths.empty?
  sha = git("rev-parse", "--short", "HEAD").strip
  puts "No new posts in #{sha}"
  append_summary("No new posts in #{sha}.")
  write_output([])
  exit 0
end

# 2. Read each post; skip unpublished and future-dated ones.
failed = false
today = today_in_site_timezone
pending = []

paths.each do |path|
  unless path.start_with?("_posts/") && path.end_with?(".md") && File.file?(File.join(ROOT, path))
    annotate("error", path, "#{path} is not a post file in _posts")
    failed = true
    next
  end

  begin
    data = front_matter(path)
    date = data["date"].is_a?(Date) ? data["date"] : Date.iso8601(data["date"].to_s)
  rescue StandardError => e
    annotate("error", path, "#{path}: front matter could not be read: #{e.message}")
    failed = true
    next
  end

  if data["published"] == false
    annotate("notice", path, "#{path} has published: false; skipped")
    next
  end

  if date > today
    annotate("warning", path,
             "#{path} is dated #{date}, after today (#{today}, #{SITE_TIMEZONE}). Jekyll will publish it on " \
             "the first deploy after that date; this workflow will not re-check it. Run Crosspost by hand " \
             "with this path once it is live.")
    next
  end

  pending << {
    "path" => path,
    "title" => data["title"].to_s,
    "date" => date.iso8601,
    "category" => Array(data["categories"]).first.to_s
  }
end

# 3–4. Poll until each post is in posts.json, its URL returns 200, and the
# feed contains the URL, or the shared window runs out.
base = options[:base_url]
deadline = Time.now + options[:timeout]
live = []
missing = {}

until pending.empty?
  index_response = fetch("#{base}/data/posts.json")
  entries =
    if index_response.is_a?(Net::HTTPOK)
      begin
        JSON.parse(index_response.body)
      rescue JSON::ParserError
        nil
      end
    end
  feed_response = fetch("#{base}/feed.xml")
  feed = feed_response.is_a?(Net::HTTPOK) ? feed_response.body : nil

  pending.reject! do |post|
    entry = entries&.find { |e| e["title"] == post["title"] && e["date"] == post["date"] }
    if entries.nil?
      missing[post["path"]] = "posts.json could not be read (#{index_response.is_a?(Exception) ? index_response.message : "HTTP #{index_response.code}"})"
      next false
    end
    unless entry
      missing[post["path"]] = "no entry in posts.json with this title and date"
      next false
    end

    url = entry["url"]
    page = fetch(url)
    unless page.is_a?(Net::HTTPOK)
      missing[post["path"]] = "#{url} returned #{page.is_a?(Exception) ? page.message : "HTTP #{page.code}"}"
      next false
    end
    unless feed&.include?(url)
      missing[post["path"]] = feed ? "#{url} is not in feed.xml" : "feed.xml could not be read"
      next false
    end

    live << post.merge("url" => url)
    missing.delete(post["path"])
    puts "live: #{post['title']} #{url}"
    true
  end

  break if pending.empty? || Time.now >= deadline

  sleep [options[:interval], deadline - Time.now].min.clamp(0, nil)
end

# 5. Report.
minutes = options[:timeout] / 60.0
window = minutes == minutes.floor ? "#{minutes.to_i} minute#{'s' unless minutes == 1}" : "#{options[:timeout]} seconds"
pending.each do |post|
  annotate("error", post["path"], "#{post['path']} not live after #{window}: #{missing[post['path']]}")
  failed = true
end

unless live.empty?
  rows = live.map { |p| "| #{p['title'].gsub('|', '\\|')} | #{p['url']} |" }
  append_summary(["### Live posts", "", "| Title | URL |", "| --- | --- |", *rows, ""])
end
write_output(live)

exit(failed ? 1 : 0)
