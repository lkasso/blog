# frozen_string_literal: true

# Turns a post's Markdown into plain Markdown that reads correctly off the
# site: on dev.to (scripts/devto_draft.rb) and pasted into Substack from a
# Share issue (scripts/share_issue.rb). Ruby standard library only.
#
# The front matter is removed, the era-card <div> wrappers removed, each photo
# gallery ({% include gallery.html %}) replaced by its first photo, kramdown
# attribute lists such as {: w="1600" h="1200" } removed, and site-relative
# links and images made absolute (images under media_subpath, if set).

require "date"
require "yaml"

ROOT = File.expand_path("..", __dir__) unless defined?(ROOT)

ERA_OPEN = /\A\s*<div class="era" markdown="1">\s*\z/
DIV_CLOSE = %r{\A\s*</div>\s*\z}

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

def crosspost_body(body, site, galleries = nil, subpath = nil)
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
