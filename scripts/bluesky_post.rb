# frozen_string_literal: true

# Posts each newly live series post to Bluesky. Stage 2b of the Crosspost
# workflow, beside the dev.to drafts: it reads the `posts` JSON that
# scripts/verify_live.rb wrote. Ruby standard library only.
#
#   POSTS='[...]' BLUESKY_HANDLE=you.bsky.social BLUESKY_APP_PASSWORD=... \
#     ruby scripts/bluesky_post.rb [--dry-run] [--service URL]
#
# Unlike dev.to, this publishes: the post is public as soon as it is made.
# The text is exactly the Bluesky text in the Share issue (scripts/share_text.rb).
# The link and hashtags are marked as facets so they are clickable, and the
# post carries a link card (app.bsky.embed.external) with the post's title,
# description and hero image. Bluesky makes no card on its own for posts made
# through the API, so without the embed there would be none. A hero over the
# lexicon's 1,000,000-byte thumb limit is left off the card.
#
# Before posting it reads your recent posts and skips any post whose URL is
# already the link of one of them, so a re-run never posts twice.
#
# Log in with an app password (Settings > Privacy and security > App
# passwords), never the account password.
#
# Output (stable: later jobs in the workflow read it):
#   - one "posted:" or "exists:" line per post
#   - a table appended to $GITHUB_STEP_SUMMARY
#   - bluesky=<JSON array> written to $GITHUB_OUTPUT, one object per post:
#     {"path", "url", "bluesky_uri", "bluesky_url", "status" ("posted" | "existing")}
# Exits 1 if any Bluesky request fails.

require "date"
require "json"
require "net/http"
require "optparse"
require "time"
require "uri"
require "yaml"

require_relative "crosspost_markdown"
require_relative "share_text"

# Must match scripts/share_issue.rb, scripts/devto_draft.rb, scripts/x_post.rb,
# scripts/check_front_matter.rb, index.html and _tabs/writing.md.
SERIES = ["Gradle to the Grave", "AI for the Rest of Us", "Stream of Kasso-ness"].freeze

THUMB_MAX_BYTES = 1_000_000 # app.bsky.embed.external#external.thumb maxSize
THUMB_TYPES = { ".jpg" => "image/jpeg", ".jpeg" => "image/jpeg", ".png" => "image/png",
                ".webp" => "image/webp", ".gif" => "image/gif" }.freeze
# How far back to look for an earlier post of the same URL.
FEED_PAGES = 5

options = { dry_run: false, service: ENV.fetch("BLUESKY_SERVICE", "https://bsky.social") }
OptionParser.new do |o|
  o.banner = "Usage: POSTS='[...]' BLUESKY_HANDLE=... BLUESKY_APP_PASSWORD=... ruby scripts/bluesky_post.rb [options]"
  o.on("--dry-run", "Print the records that would be posted; call nothing") { options[:dry_run] = true }
  o.on("--service URL", String, "PDS to log in to (default https://bsky.social)") { |v| options[:service] = v.chomp("/") }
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

def write_output(results)
  out = ENV["GITHUB_OUTPUT"]
  return if out.nil? || out.empty?

  File.open(out, "a") { |f| f.puts "bluesky=#{JSON.generate(results)}" }
end

def append_summary(lines)
  summary = ENV["GITHUB_STEP_SUMMARY"]
  return if summary.nil? || summary.empty?

  File.open(summary, "a") { |f| f.puts(lines) }
end

# Byte range of a character range, as facets count it (UTF-8 bytes).
def byte_slice(text, char_start, char_end)
  { "byteStart" => text[0...char_start].bytesize, "byteEnd" => text[0...char_end].bytesize }
end

# A link facet for every URL and a tag facet for every hashtag outside a URL.
def facets(text)
  found = []
  urls = []
  text.scan(URL_PATTERN) do
    m = Regexp.last_match
    urls << (m.begin(0)...m.end(0))
    found << { "index" => byte_slice(text, m.begin(0), m.end(0)),
               "features" => [{ "$type" => "app.bsky.richtext.facet#link", "uri" => m[0] }] }
  end
  text.scan(/(?<![[:alnum:]_&])#([[:alnum:]_]+)/) do
    m = Regexp.last_match
    next if urls.any? { |r| r.cover?(m.begin(0)) }
    next if m[1].match?(/\A\d+\z/) # Bluesky does not treat #2026 as a tag

    found << { "index" => byte_slice(text, m.begin(0), m.end(0)),
               "features" => [{ "$type" => "app.bsky.richtext.facet#tag", "tag" => m[1] }] }
  end
  found.sort_by { |f| f["index"]["byteStart"] }
end

# [repo file, mime type] for the post's hero, or nil when it can't be a thumb.
def thumb_file(data)
  image = data["image"].is_a?(Hash) ? data["image"]["path"] : nil
  return nil unless image.is_a?(String) && !image.empty? && !image.match?(%r{\A[a-z]+://}i)

  subpath = data["media_subpath"].is_a?(String) ? data["media_subpath"] : nil
  file = File.join(ROOT, media_path(image, subpath))
  type = THUMB_TYPES[File.extname(file).downcase]
  return nil unless type && File.file?(file)
  return nil if File.size(file) > THUMB_MAX_BYTES

  [file, type]
end

class Bluesky
  class Error < StandardError; end

  attr_reader :did, :handle

  def initialize(service)
    @service = service
  end

  def request(method, nsid, body: nil, raw: nil, content_type: nil, query: nil)
    uri = URI("#{@service}/xrpc/#{nsid}")
    uri.query = URI.encode_www_form(query) if query
    req = (method == :post ? Net::HTTP::Post : Net::HTTP::Get).new(uri)
    req["authorization"] = "Bearer #{@token}" if @token
    req["user-agent"] = "blog-crosspost"
    if body
      req["content-type"] = "application/json"
      req.body = JSON.generate(body)
    elsif raw
      req["content-type"] = content_type
      req.body = raw
    end
    res = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                                              open_timeout: 10, read_timeout: 30) { |http| http.request(req) }
    if res.code == "401" && nsid == "com.atproto.server.createSession"
      raise Error, "Bluesky rejected BLUESKY_HANDLE / BLUESKY_APP_PASSWORD (HTTP 401)"
    end
    raise Error, "#{nsid} returned HTTP #{res.code}: #{res.body.to_s[0, 300]}" unless res.code.start_with?("2")

    JSON.parse(res.body)
  rescue JSON::ParserError
    raise Error, "#{nsid} returned a body that is not JSON"
  rescue Error
    raise
  rescue StandardError => e
    raise Error, "#{nsid} failed: #{e.message}"
  end

  def login(identifier, password)
    session = request(:post, "com.atproto.server.createSession",
                      body: { "identifier" => identifier, "password" => password })
    @token = session["accessJwt"]
    @did = session["did"]
    @handle = session["handle"]
  end

  # Link URL => post, over your most recent posts.
  def recent_by_link
    found = {}
    cursor = nil
    FEED_PAGES.times do
      query = { "actor" => @did, "limit" => 100, "filter" => "posts_no_replies" }
      query["cursor"] = cursor if cursor
      page = request(:get, "app.bsky.feed.getAuthorFeed", query: query)
      Array(page["feed"]).each do |item|
        post = item["post"] || {}
        record = post["record"] || {}
        links = [record.dig("embed", "external", "uri")]
        Array(record["facets"]).each do |f|
          Array(f["features"]).each { |feat| links << feat["uri"] if feat["$type"] == "app.bsky.richtext.facet#link" }
        end
        links.compact.each { |l| found[l.chomp("/")] ||= post }
      end
      cursor = page["cursor"]
      break if cursor.nil? || Array(page["feed"]).empty?
    end
    found
  end

  def upload_blob(bytes, content_type)
    request(:post, "com.atproto.repo.uploadBlob", raw: bytes, content_type: content_type)["blob"]
  end

  def create_post(record)
    request(:post, "com.atproto.repo.createRecord",
            body: { "repo" => @did, "collection" => "app.bsky.feed.post", "record" => record })
  end

  # Built from the DID, not the handle: BLUESKY_HANDLE is a secret, and
  # GitHub drops a job's whole output when any value contains one, which
  # would leave the Share issue without the link. bsky.app accepts either.
  def web_url(at_uri)
    "https://bsky.app/profile/#{@did}/post/#{at_uri.split('/').last}"
  end
end

posts = JSON.parse(ENV.fetch("POSTS", "[]"))

candidates = []
posts.each do |post|
  unless SERIES.include?(post["category"])
    puts "not a series post, skipped: #{post['path']}"
    next
  end

  data, = split_post(post["path"])
  data ||= {}
  text = channel_texts(post, data)["Bluesky"][:text]
  record = {
    "$type" => "app.bsky.feed.post",
    "text" => text,
    "facets" => facets(text),
    "langs" => ["en"],
    "embed" => {
      "$type" => "app.bsky.embed.external",
      "external" => { "uri" => post["url"], "title" => post["title"], "description" => data["description"].to_s }
    }
  }
  candidates << { "post" => post, "record" => record, "thumb" => thumb_file(data) }
end

if candidates.empty?
  puts "No series posts to post to Bluesky"
  append_summary("No posts to post to Bluesky.")
  write_output([])
  exit 0
end

if options[:dry_run]
  candidates.each do |c|
    puts "would post #{c['post']['path']} (#{bluesky_length(c['record']['text'])} / #{BLUESKY_LIMIT} graphemes):"
    puts JSON.pretty_generate(c["record"])
    thumb = c["thumb"]
    puts thumb ? "card image: #{thumb[0].delete_prefix("#{ROOT}/")} (#{File.size(thumb[0])} bytes, #{thumb[1]})" : "card image: none"
  end
  exit 0
end

handle = ENV["BLUESKY_HANDLE"].to_s
password = ENV["BLUESKY_APP_PASSWORD"].to_s
if handle.empty? || password.empty?
  puts "::error::BLUESKY_HANDLE and BLUESKY_APP_PASSWORD must be set"
  write_output([])
  exit 1
end

bsky = Bluesky.new(options[:service])
begin
  bsky.login(handle, password)
  existing = bsky.recent_by_link
rescue Bluesky::Error => e
  puts "::error::#{escape_data(e.message)}"
  write_output([])
  exit 1
end

failed = false
results = []

candidates.each do |c|
  post = c["post"]
  if (found = existing[post["url"].chomp("/")])
    url = bsky.web_url(found["uri"])
    puts "exists: #{post['title']} #{url}"
    results << { "path" => post["path"], "url" => post["url"], "bluesky_uri" => found["uri"],
                 "bluesky_url" => url, "status" => "existing" }
    next
  end

  begin
    record = c["record"].merge("createdAt" => Time.now.utc.iso8601(3))
    if (thumb = c["thumb"])
      record["embed"]["external"]["thumb"] = bsky.upload_blob(File.binread(thumb[0]), thumb[1])
    end
    created = bsky.create_post(record)
    url = bsky.web_url(created["uri"])
    puts "posted: #{post['title']} #{url}"
    results << { "path" => post["path"], "url" => post["url"], "bluesky_uri" => created["uri"],
                 "bluesky_url" => url, "status" => "posted" }
  rescue Bluesky::Error => e
    annotate("error", post["path"], "#{post['path']}: not posted to Bluesky: #{e.message}")
    failed = true
  end
end

unless results.empty?
  rows = results.map do |r|
    title = posts.find { |p| p["path"] == r["path"] }["title"].gsub("|", "\\|")
    "| #{title} | #{r['status']} | #{r['bluesky_url']} |"
  end
  append_summary(["### Bluesky", "", "| Title | Status | Bluesky |", "| --- | --- | --- |", *rows, ""])
end
write_output(results)

exit(failed ? 1 : 0)
