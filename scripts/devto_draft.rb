# frozen_string_literal: true

# Creates a dev.to draft for each newly live series post. Stage 2 of the
# Crosspost workflow: it reads the `posts` JSON that scripts/verify_live.rb
# wrote. Ruby standard library only.
#
#   POSTS='[{"path":"_posts/...","title":"...","date":"...","category":"...","url":"https://..."}]' \
#   DEVTO_API_KEY=... ruby scripts/devto_draft.rb [--dry-run] [--api-base URL]
#
# A post is cross-posted only when its category is a writing series (SERIES
# below) AND its front matter sets devto_tags. Everything else is left alone.
# Drafts are never published: published is always false.
#
# Each draft gets the post's title, description, devto_tags, its live URL as
# canonical_url, the series name as the dev.to series, and its image (as an
# absolute URL) as main_image. The body is the post's Markdown with the front
# matter removed, the era-card <div> wrappers removed, each photo gallery
# ({% include gallery.html %}) replaced by its first photo, kramdown
# attribute lists such as {: w="1600" h="1200" } removed, and site-relative
# links and images made absolute (images under media_subpath, if set).
#
# Before creating anything it lists your dev.to articles, drafts included, and
# skips any post whose URL is already some article's canonical_url, so a re-run
# never makes a second draft.
#
# Output (stable: later jobs in the workflow read it):
#   - one "created:" or "exists:" line per post
#   - a table appended to $GITHUB_STEP_SUMMARY
#   - drafts=<JSON array> written to $GITHUB_OUTPUT, one object per post:
#     {"path", "url", "devto_id", "devto_url", "status" ("created" | "existing")}
# Exits 1 if any dev.to request fails.

require "date"
require "json"
require "net/http"
require "optparse"
require "uri"
require "yaml"

ROOT = File.expand_path("..", __dir__)

# Must match the series names in scripts/check_front_matter.rb,
# scripts/share_issue.rb, index.html and _tabs/writing.md. Era categories are deliberately absent.
SERIES = ["Gradle to the Grave", "AI for the Rest of Us", "Stream of Kasso-ness"].freeze

ERA_OPEN = /\A\s*<div class="era" markdown="1">\s*\z/
DIV_CLOSE = %r{\A\s*</div>\s*\z}

options = { dry_run: false, api_base: "https://dev.to/api" }
OptionParser.new do |o|
  o.banner = "Usage: POSTS='[...]' DEVTO_API_KEY=... ruby scripts/devto_draft.rb [options]"
  o.on("--dry-run", "Print what would be sent; call nothing") { options[:dry_run] = true }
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

def write_output(drafts)
  out = ENV["GITHUB_OUTPUT"]
  return if out.nil? || out.empty?

  File.open(out, "a") { |f| f.puts "drafts=#{JSON.generate(drafts)}" }
end

def append_summary(lines)
  summary = ENV["GITHUB_STEP_SUMMARY"]
  return if summary.nil? || summary.empty?

  File.open(summary, "a") { |f| f.puts(lines) }
end

# Returns [front matter hash, body string].
def split_post(path)
  lines = File.read(File.join(ROOT, path), encoding: "UTF-8").lines
  raise "front matter must open with a --- line" unless lines.first&.chomp == "---"

  close = lines[1..].index { |l| l.chomp == "---" }
  raise "front matter is not closed with a --- line" unless close

  data = YAML.safe_load(lines[1..close].join, permitted_classes: [Date])
  [data, lines[(close + 2)..].join]
end

GALLERY_INCLUDE = /\{%-?\s*include\s+gallery\.html\b(.*?)-?%\}/m
# Chirpy's image sizing and placement, {: w="800" h="600" .left }, which dev.to
# would print as text. Only right after an image or link, or on a line of its
# own, so a Ruby hash like {:a => 1} in a code block is left alone.
IAL = /(?<=\))[ \t]*\{:[^}\n]*\}|^[ \t]*\{:[^}\n]*\}[ \t]*$/

# dev.to can't show the tile grid, and photos stacked one after another read
# badly, so a gallery becomes its first photo, with its alt text. Put the
# photo you want on dev.to first in the gallery.
def gallery_markdown(args, galleries, subpath)
  name = args[/\bname\s*=\s*["']([^"']*)["']/, 1]
  photos = galleries.is_a?(Hash) ? galleries[name] : nil
  return "" unless photos.is_a?(Array)

  photo = photos.find { |p| p.is_a?(Hash) && p["path"].is_a?(String) }
  photo ? "![#{photo['alt']}](#{media_path(photo['path'], subpath)})" : ""
end

# A media path as Chirpy serves it: under the post's media_subpath unless it
# is a URL. Site-relative, starting with /.
def media_path(path, subpath)
  return path if path.match?(%r{\A[a-z]+://}i)

  "/#{[subpath, path].compact.join('/')}".squeeze("/")
end

def dev_to_body(body, site, galleries = nil, subpath = nil)
  body = body.gsub(GALLERY_INCLUDE) { gallery_markdown(Regexp.last_match(1), galleries, subpath) }
  # Relative Markdown images are under media_subpath, as Chirpy renders them.
  body = body.gsub(%r{(!\[[^\]]*\]\()(?![a-z]+://|/)}i) { "#{Regexp.last_match(1)}#{media_path('', subpath).chomp('/')}/" } if subpath
  body = body.gsub(IAL, "")
  depth = 0
  kept = body.lines.reject do |line|
    text = line.chomp
    if text.match?(ERA_OPEN)
      depth += 1
      true
    elsif depth.positive? && text.match?(DIV_CLOSE)
      depth -= 1
      true
    else
      false
    end
  end
  text = kept.join
  # Site-relative links, images and HTML attributes become absolute.
  # (?!/) leaves protocol-relative //host URLs alone.
  text = text.gsub(%r{(\]\()/(?!/)}) { "#{Regexp.last_match(1)}#{site}/" }
  text = text.gsub(%r{((?:src|href)=["'])/(?!/)}) { "#{Regexp.last_match(1)}#{site}/" }
  text = text.gsub(/\n{3,}/, "\n\n").strip + "\n"
  # dev.to reads a leading --- block as its own front matter; a leading
  # horizontal rule is rewritten as *** so it stays a rule.
  text = text.sub(/\A---[ \t]*\n/, "***\n")
  text
end

def absolute(url_or_path, site)
  return url_or_path if url_or_path.match?(%r{\Ahttps?://})

  "#{site}/#{url_or_path.delete_prefix('/')}"
end

class DevTo
  class Error < StandardError; end

  def initialize(api_base, key)
    @base = api_base
    @key = key
  end

  def request(method, path, body = nil, retried: false)
    uri = URI("#{@base}#{path}")
    req = (method == :post ? Net::HTTP::Post : Net::HTTP::Get).new(uri)
    req["api-key"] = @key
    req["accept"] = "application/vnd.forem.api-v1+json"
    req["user-agent"] = "blog-crosspost"
    if body
      req["content-type"] = "application/json"
      req.body = JSON.generate(body)
    end
    res = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https",
                                              open_timeout: 10, read_timeout: 30) { |http| http.request(req) }

    if res.code == "429" && !retried
      wait = res["retry-after"].to_i
      wait = 30 unless wait.between?(1, 120)
      puts "dev.to rate limit; retrying in #{wait}s"
      sleep wait
      return request(method, path, body, retried: true)
    end
    raise Error, "DEVTO_API_KEY was rejected by dev.to (HTTP 401)" if res.code == "401"
    raise Error, "#{method.upcase} #{path} returned HTTP #{res.code}: #{res.body.to_s[0, 300]}" unless res.code.start_with?("2")

    JSON.parse(res.body)
  rescue JSON::ParserError
    raise Error, "#{method.upcase} #{path} returned a body that is not JSON"
  rescue Error
    raise
  rescue StandardError => e
    raise Error, "#{method.upcase} #{path} failed: #{e.message}"
  end

  # canonical_url => article, across every page of the user's articles.
  def existing_by_canonical
    found = {}
    page = 1
    loop do
      batch = request(:get, "/articles/me/all?per_page=1000&page=#{page}")
      batch.each do |a|
        url = a["canonical_url"].to_s.chomp("/")
        found[url] = a unless url.empty?
      end
      break if batch.size < 1000

      page += 1
    end
    found
  end
end

posts = JSON.parse(ENV.fetch("POSTS", "[]"))

# Pick the posts to cross-post and build each payload.
candidates = []
posts.each do |post|
  path = post["path"]
  unless SERIES.include?(post["category"])
    puts "not a series post, skipped: #{path}"
    next
  end

  data, body = split_post(path)
  tags = data["devto_tags"]
  unless tags.is_a?(Array) && !tags.empty?
    annotate("notice", path, "#{path} has no devto_tags; not cross-posted to dev.to")
    next
  end

  uri = URI(post["url"])
  site = "#{uri.scheme}://#{uri.host}#{":#{uri.port}" unless [80, 443].include?(uri.port)}"
  subpath = data["media_subpath"].is_a?(String) ? data["media_subpath"] : nil
  image = data["image"].is_a?(Hash) ? data["image"]["path"] : nil

  article = {
    "title" => post["title"],
    "body_markdown" => dev_to_body(body, site, data["galleries"], subpath),
    "published" => false,
    "description" => data["description"].to_s,
    # Forem permits tags only as an array ({ tags: [] }); a comma-separated
    # string is dropped without an error and the draft gets no tags.
    "tags" => tags.map(&:to_s),
    "canonical_url" => post["url"],
    "series" => post["category"]
  }
  article["main_image"] = absolute(media_path(image, subpath), site) if image.is_a?(String) && !image.empty?
  candidates << { "post" => post, "article" => article }
end

if candidates.empty?
  puts "No series posts with devto_tags to cross-post"
  append_summary("No posts to cross-post to dev.to.")
  write_output([])
  exit 0
end

if options[:dry_run]
  candidates.each do |c|
    puts "would create draft for #{c['post']['path']}:"
    puts JSON.pretty_generate({ "article" => c["article"] })
  end
  exit 0
end

key = ENV["DEVTO_API_KEY"].to_s
if key.empty?
  puts "::error::DEVTO_API_KEY is not set"
  exit 1
end

devto = DevTo.new(options[:api_base], key)
failed = false
drafts = []

begin
  existing = devto.existing_by_canonical
rescue DevTo::Error => e
  puts "::error::Could not list dev.to articles: #{escape_data(e.message)}"
  write_output([])
  exit 1
end

candidates.each do |c|
  post = c["post"]
  if (article = existing[post["url"].chomp("/")])
    puts "exists: #{post['title']} #{article['url']}"
    drafts << { "path" => post["path"], "url" => post["url"], "devto_id" => article["id"],
                "devto_url" => article["url"], "status" => "existing" }
    next
  end

  begin
    created = devto.request(:post, "/articles", { "article" => c["article"] })
    puts "created: #{post['title']} #{created['url']}"
    drafts << { "path" => post["path"], "url" => post["url"], "devto_id" => created["id"],
                "devto_url" => created["url"], "status" => "created" }
  rescue DevTo::Error => e
    annotate("error", post["path"], "#{post['path']}: dev.to draft not created: #{e.message}")
    failed = true
  end
end

unless drafts.empty?
  rows = drafts.map do |d|
    title = posts.find { |p| p["path"] == d["path"] }["title"].gsub("|", "\\|")
    "| #{title} | #{d['status']} | #{d['devto_url']} |"
  end
  append_summary(["### dev.to drafts", "", "| Title | Status | dev.to |", "| --- | --- | --- |", *rows, ""])
end
write_output(drafts)

exit(failed ? 1 : 0)
