# frozen_string_literal: true

# Posts each newly live series post to X. Stage 2c of the Crosspost workflow,
# beside dev.to and Bluesky: it reads the `posts` JSON that
# scripts/verify_live.rb wrote. Ruby standard library only.
#
#   POSTS='[...]' X_CLIENT_ID=... X_CLIENT_SECRET=... X_REFRESH_TOKEN=... \
#     X_REFRESH_TOKEN_OUT=/path/to/file ruby scripts/x_post.rb [--dry-run]
#
# This publishes: the post is public as soon as it is made. The text is
# exactly the X text in the Share issue (scripts/share_text.rb).
#
# Auth is OAuth 2.0 user context, the only kind X allows for new apps
# (OAuth 1.0a is off for them and retires on 2027-03-31). An access token
# lasts two hours, so each run trades the stored refresh token for a new
# one at POST /2/oauth2/token, as a confidential client (HTTP Basic with the
# client ID and secret). The refresh token must have been issued with the
# scopes tweet.read tweet.write users.read offline.access.
#
# X may rotate the refresh token: when the response carries a new one, it is
# masked in the log and written to X_REFRESH_TOKEN_OUT, and the workflow's
# next step saves it as the X_REFRESH_TOKEN secret. That happens straight
# after the refresh, before anything can fail, so a failed post never loses
# the new token. When no series post is due, nothing is refreshed.
#
# Before posting it reads your last 10 posts and skips any post whose URL is
# already linked from one of them (compared by the expanded URL, since X
# shortens links to t.co), so a re-run never posts twice.
#
# A refresh token lasts 6 months and is replaced on every use, so it only
# expires after 6 months without a run. --refresh-only logs in, saves the new
# token and posts nothing; the "X login refresh" workflow runs it monthly.
#
# Cost under X's pay-per-use pricing (docs.x.com, checked 2026-12-30): a post
# with a URL is $0.20; the duplicate check reads your account ($0.01) and up
# to 10 of your own posts ($0.001 each).
#
# Output (stable: later jobs in the workflow read it):
#   - one "posted:" or "exists:" line per post
#   - a table appended to $GITHUB_STEP_SUMMARY
#   - x=<JSON array> written to $GITHUB_OUTPUT, one object per post:
#     {"path", "url", "x_id", "x_url", "status" ("posted" | "existing")}
# Exits 1 if any X request fails.

require "base64"
require "date"
require "json"
require "net/http"
require "optparse"
require "uri"
require "yaml"

require_relative "crosspost_markdown"
require_relative "share_text"

# Must match scripts/share_issue.rb, scripts/devto_draft.rb,
# scripts/bluesky_post.rb, scripts/check_front_matter.rb, index.html and
# _tabs/writing.md.
SERIES = ["Gradle to the Grave", "AI for the Rest of Us", "Stream of Kasso-ness"].freeze

options = { dry_run: false, refresh_only: false, api_base: "https://api.x.com" }
OptionParser.new do |o|
  o.banner = "Usage: POSTS='[...]' X_CLIENT_ID=... X_CLIENT_SECRET=... X_REFRESH_TOKEN=... ruby scripts/x_post.rb [options]"
  o.on("--dry-run", "Print the posts that would be made; call nothing") { options[:dry_run] = true }
  o.on("--refresh-only", "Only refresh the login and save a rotated refresh token; post nothing") { options[:refresh_only] = true }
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

def write_output(results)
  out = ENV["GITHUB_OUTPUT"]
  return if out.nil? || out.empty?

  File.open(out, "a") { |f| f.puts "x=#{JSON.generate(results)}" }
end

def append_summary(lines)
  summary = ENV["GITHUB_STEP_SUMMARY"]
  return if summary.nil? || summary.empty?

  File.open(summary, "a") { |f| f.puts(lines) }
end

class XApi
  class Error < StandardError; end

  def initialize(api_base)
    @base = api_base
  end

  def http(req, uri)
    req["user-agent"] = "blog-crosspost"
    Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                                        open_timeout: 10, read_timeout: 30) { |h| h.request(req) }
  rescue StandardError => e
    raise Error, "#{req.method} #{uri.path} failed: #{e.message}"
  end

  # Returns the token response: access_token, and refresh_token if X rotated it.
  def refresh(client_id, client_secret, refresh_token)
    uri = URI("#{@base}/2/oauth2/token")
    req = Net::HTTP::Post.new(uri)
    req["authorization"] = "Basic #{Base64.strict_encode64("#{client_id}:#{client_secret}")}"
    req.set_form_data("grant_type" => "refresh_token", "refresh_token" => refresh_token)
    res = http(req, uri)
    unless res.code.start_with?("2")
      # The body can echo nothing secret, but keep it short.
      raise Error, "refreshing the X token returned HTTP #{res.code}: #{res.body.to_s[0, 200]}. " \
                   "If the refresh token expired or was already used, issue a new one and update the X_REFRESH_TOKEN secret."
    end
    token = JSON.parse(res.body)
    raise Error, "the X token response has no access_token" unless token["access_token"].is_a?(String)

    token
  rescue JSON::ParserError
    raise Error, "the X token response is not JSON"
  end

  def access_token=(token)
    @token = token
  end

  def request(method, path, body = nil)
    uri = URI("#{@base}#{path}")
    req = (method == :post ? Net::HTTP::Post : Net::HTTP::Get).new(uri)
    req["authorization"] = "Bearer #{@token}"
    if body
      req["content-type"] = "application/json"
      req.body = JSON.generate(body)
    end
    res = http(req, uri)
    unless res.code.start_with?("2")
      if res.body.to_s.include?("credits-depleted")
        billing = (JSON.parse(res.body)["billing_url"] rescue nil)
        raise Error, "X API credits are used up; buy more in the X developer console#{" (#{billing})" if billing}"
      end
      raise Error, "#{method.upcase} #{uri.path} returned HTTP #{res.code}: #{res.body.to_s[0, 300]}"
    end

    JSON.parse(res.body)
  rescue JSON::ParserError
    raise Error, "#{method.upcase} #{uri.path} returned a body that is not JSON"
  end

  def me
    request(:get, "/2/users/me")["data"]
  end

  # Expanded URL => post id, over your last 10 posts.
  def recent_by_link(user_id)
    page = request(:get, "/2/users/#{user_id}/tweets?max_results=10&exclude=replies,retweets&tweet.fields=entities")
    found = {}
    Array(page["data"]).each do |tweet|
      Array(tweet.dig("entities", "urls")).each do |u|
        [u["expanded_url"], u["unwound_url"]].compact.each { |l| found[l.chomp("/")] ||= tweet["id"] }
      end
    end
    found
  end

  def create_post(text)
    request(:post, "/2/tweets", { "text" => text })["data"]
  end
end

# Trades X_REFRESH_TOKEN for an access token and hands any rotated refresh
# token to the workflow's save step. Returns an XApi ready to call; exits 1
# on missing credentials or a failed refresh.
def logged_in_x(api_base)
  client_id = ENV["X_CLIENT_ID"].to_s
  client_secret = ENV["X_CLIENT_SECRET"].to_s
  refresh_token = ENV["X_REFRESH_TOKEN"].to_s
  if [client_id, client_secret, refresh_token].any?(&:empty?)
    puts "::error::X_CLIENT_ID, X_CLIENT_SECRET and X_REFRESH_TOKEN must all be set"
    write_output([])
    exit 1
  end

  x = XApi.new(api_base)
  token = x.refresh(client_id, client_secret, refresh_token)
  rotated = token["refresh_token"]
  if rotated.is_a?(String) && !rotated.empty? && rotated != refresh_token
    puts "::add-mask::#{rotated}"
    out = ENV["X_REFRESH_TOKEN_OUT"].to_s
    if out.empty?
      puts "::warning::X issued a new refresh token and X_REFRESH_TOKEN_OUT is not set, so it was not saved"
    else
      File.write(out, rotated, perm: 0o600)
      puts "X issued a new refresh token; it will be saved to the X_REFRESH_TOKEN secret"
    end
  end
  puts "::add-mask::#{token['access_token']}"
  x.access_token = token["access_token"]
  x
rescue XApi::Error => e
  puts "::error::#{escape_data(e.message)}"
  write_output([])
  exit 1
end

if options[:refresh_only]
  logged_in_x(options[:api_base])
  puts "X login refreshed"
  exit 0
end

posts = JSON.parse(ENV.fetch("POSTS", "[]"))

candidates = []
posts.each do |post|
  unless SERIES.include?(post["category"])
    puts "not a series post, skipped: #{post['path']}"
    next
  end

  data, = split_post(post["path"])
  candidates << { "post" => post, "text" => channel_texts(post, data || {})["X"][:text] }
end

if candidates.empty?
  puts "No series posts to post to X"
  append_summary("No posts to post to X.")
  write_output([])
  exit 0
end

if options[:dry_run]
  candidates.each do |c|
    puts "would post #{c['post']['path']} (#{x_length(c['text'])} / #{X_LIMIT} weighted characters):"
    puts JSON.pretty_generate({ "text" => c["text"] })
  end
  exit 0
end

x = logged_in_x(options[:api_base])
begin
  user = x.me
  existing = x.recent_by_link(user["id"])
rescue XApi::Error => e
  puts "::error::#{escape_data(e.message)}"
  write_output([])
  exit 1
end

failed = false
results = []

candidates.each do |c|
  post = c["post"]
  if (id = existing[post["url"].chomp("/")])
    url = "https://x.com/#{user['username']}/status/#{id}"
    puts "exists: #{post['title']} #{url}"
    results << { "path" => post["path"], "url" => post["url"], "x_id" => id, "x_url" => url, "status" => "existing" }
    next
  end

  begin
    created = x.create_post(c["text"])
    url = "https://x.com/#{user['username']}/status/#{created['id']}"
    puts "posted: #{post['title']} #{url}"
    results << { "path" => post["path"], "url" => post["url"], "x_id" => created["id"], "x_url" => url, "status" => "posted" }
  rescue XApi::Error => e
    annotate("error", post["path"], "#{post['path']}: not posted to X: #{e.message}")
    failed = true
  end
end

unless results.empty?
  rows = results.map do |r|
    title = posts.find { |p| p["path"] == r["path"] }["title"].gsub("|", "\\|")
    "| #{title} | #{r['status']} | #{r['x_url']} |"
  end
  append_summary(["### X", "", "| Title | Status | X |", "| --- | --- | --- |", *rows, ""])
end
write_output(results)

exit(failed ? 1 : 0)
