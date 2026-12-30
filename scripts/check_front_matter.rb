# frozen_string_literal: true

# Checks the front matter of every post in _posts. CI runs it on every pull
# request, before the site is built. Ruby standard library only.
#
#   ruby scripts/check_front_matter.rb
#
# Prints one GitHub annotation per problem and exits 1 if any is an error.

require "date"
require "yaml"

# A post's one category must be one of these, case included.
# A new era also needs _data/journey.yml and README.md.
# A new series also needs index.html, _tabs/writing.md, README.md and the
# SERIES lists in scripts/devto_draft.rb, scripts/share_issue.rb,
# scripts/bluesky_post.rb and scripts/x_post.rb.
CATEGORIES = [
  "Intel", "MbientLab", "Unit21", "Gradle", "Beacon",
  "Gradle to the Grave", "AI for the Rest of Us", "Stream of Kasso-ness"
].freeze

DESCRIPTION_MAX = 160
KNOWN_KEYS = %w[title date description categories tags image galleries devto_tags permalink redirect_from media_subpath].freeze
IMAGE_KEYS = %w[path alt lqip no_bg].freeze
PHOTO_KEYS = %w[path alt].freeze
GALLERY_NAME = /\A[a-z0-9][a-z0-9-]*\z/
# {% include gallery.html name="workshop" columns=2 %}, with ' or " and any spacing.
GALLERY_INCLUDE = /\{%-?\s*include\s+gallery\.html\b(.*?)-?%\}/m
FILENAME = /\A(\d{4}-\d{2}-\d{2})-([a-z0-9-]+)\.md\z/
PLAIN_DATE = "date must be a plain YYYY-MM-DD date, without a time"

ROOT = File.expand_path("..", __dir__)

class PostCheck
  attr_reader :problems

  def initialize(path)
    @path = path
    @problems = []
  end

  def run
    file_date = check_filename
    lines = File.read(File.join(ROOT, @path), encoding: "UTF-8").lines.map(&:chomp)
    front = front_matter(lines) or return self
    data = parse(front) or return self
    check_keys(data, file_date)
    self
  end

  private

  def error(message, key = nil)
    @problems << [:error, line_of(key), message]
  end

  def warning(message, key = nil)
    @problems << [:warning, line_of(key), message]
  end

  def error_at(line, message)
    @problems << [:error, line, message]
  end

  # The file line of a top-level key, so the annotation lands on it; else line 1.
  def line_of(key)
    return 1 unless key && @front

    index = @front.index { |line| line.match?(/\A#{Regexp.escape(key)}\s*:/) }
    index ? index + 2 : 1
  end

  def check_filename
    name = File.basename(@path)
    match = FILENAME.match(name)
    unless match
      error("filename must be YYYY-MM-DD-slug.md, with a slug of lowercase letters, digits and hyphens")
      return nil
    end
    Date.strptime(match[1], "%Y-%m-%d")
  rescue Date::Error
    error("filename date #{match[1]} is not a real date")
    nil
  end

  def front_matter(lines)
    close = lines.each_index.find { |i| i.positive? && lines[i] == "---" }
    if lines.first != "---" || close.nil?
      error("front matter must open and close with --- lines")
      return nil
    end
    @body_start = close + 2 # file line number of the first body line
    @body = lines[(close + 1)..]
    @front = lines[1...close]
  end

  def parse(front)
    data = YAML.safe_load(@front.join("\n"), permitted_classes: [Date])
    return data if data.is_a?(Hash)

    error("front matter must be a set of key: value lines")
    nil
  rescue Psych::DisallowedClass => e
    e.message.include?("Time") ? error(PLAIN_DATE, "date") : error("front matter does not parse: #{e.message}")
    nil
  rescue Psych::SyntaxError => e
    @problems << [:error, e.line + 1, "front matter does not parse as YAML: #{e.problem}"]
    nil
  rescue Psych::BadAlias # aliases stay disabled
    error("front matter could not be read: YAML anchors and aliases (&name, *name) are not allowed")
    nil
  rescue Psych::Exception => e
    error("front matter could not be read: #{e.message}")
    nil
  end

  def check_keys(data, file_date)
    check_text(data, "title")
    check_date(data["date"], file_date)
    check_description(data["description"])
    check_categories(data["categories"])
    error("tags are not used on this site; remove tags:", "tags") if data.key?("tags")
    check_image(data["image"], data["media_subpath"]) if data.key?("image")
    check_galleries(data["galleries"], data["media_subpath"]) if data.key?("galleries")
    check_gallery_includes(data["galleries"])
    check_devto_tags(data["devto_tags"]) if data.key?("devto_tags")
    check_permalink(data["permalink"]) if data.key?("permalink")
    if data.key?("media_subpath") && !data["media_subpath"].is_a?(String)
      error("media_subpath must be a string", "media_subpath")
    end
    (data.keys - KNOWN_KEYS).each { |key| warning("unknown front matter key #{key}", key) }
  end

  def text?(value)
    value.is_a?(String) && !value.strip.empty?
  end

  def check_text(data, key)
    error("#{key} is required and must be non-empty text", key) unless text?(data[key])
  end

  def check_date(value, file_date)
    if value.nil?
      error("date is required", "date")
    elsif value.is_a?(String) && value.match?(/\A\d{4}-\d{2}-\d{2}\z/)
      # A quoted date, or an impossible one YAML left as text: Jekyll accepts the first.
      begin
        check_date(Date.iso8601(value), file_date)
      rescue Date::Error
        error("date #{value} is not a real date", "date")
      end
    elsif !value.is_a?(Date)
      error(PLAIN_DATE, "date")
    elsif file_date && value != file_date
      error("date is #{value.iso8601} but the filename says #{file_date.iso8601}", "date")
    end
  end

  def check_description(value)
    if !text?(value)
      error("description is required and must be non-empty text", "description")
    elsif value.length > DESCRIPTION_MAX
      error("description is #{value.length} characters; the limit is #{DESCRIPTION_MAX}", "description")
    end
  end

  def check_categories(value)
    unless value.is_a?(Array) && value.size == 1
      return error("categories is required: a list with exactly one value, like [Gradle]", "categories")
    end

    category = value.first
    return if CATEGORIES.include?(category)

    near = CATEGORIES.find { |c| c.casecmp?(category.to_s) }
    hint = near ? "; did you mean #{near}? (case matters)" : "; use one of: #{CATEGORIES.join(', ')}"
    error("category #{category} is not a known era or series#{hint}", "categories")
  end

  # Chirpy 7 puts the post's media_subpath (none on this site) in front of the
  # path and serves it from the site root, with or without a leading /.
  def check_image(value, subpath)
    unless value.is_a?(Hash)
      return error("image must be a mapping with path: and alt: (without alt Chirpy shows \"Preview Image\")",
                   "image")
    end

    (value.keys - IMAGE_KEYS).each { |key| warning("unknown image key #{key}", "image") }
    error("image needs a non-empty alt", "image") unless text?(value["alt"])
    path = value["path"]
    return error("image needs a path", "image") unless text?(path)
    return if path.include?(":") # a full URL: Chirpy uses it as it is

    file = media_file(path, subpath)
    error("image path #{path} not found (looked for #{file})", "image") unless File.file?(File.join(ROOT, file))
  end

  def media_file(path, subpath)
    [subpath.is_a?(String) ? subpath : nil, path].compact.join("/").squeeze("/").delete_prefix("/")
  end

  # galleries: { name: [ {path:, alt:}, ... ] }, rendered by _includes/gallery.html.
  # Paths resolve like image: (and like Chirpy's media-url.html), but must be
  # files in the repo: the lightbox opens the same file, so no URLs.
  def check_galleries(value, subpath)
    unless value.is_a?(Hash) && !value.empty?
      return error("galleries must be a mapping of gallery names to lists of photos", "galleries")
    end

    value.each do |name, photos|
      unless name.is_a?(String) && name.match?(GALLERY_NAME)
        error("gallery name #{name.inspect} must be lowercase letters, digits and hyphens", "galleries")
        next
      end
      unless photos.is_a?(Array) && !photos.empty?
        error("gallery #{name} must be a list of photos, each with path: and alt:", "galleries")
        next
      end

      photos.each_with_index do |photo, i|
        label = "gallery #{name}, photo #{i + 1}"
        unless photo.is_a?(Hash)
          error("#{label} must be a mapping with path: and alt:", "galleries")
          next
        end
        (photo.keys - PHOTO_KEYS).each { |key| warning("#{label}: unknown key #{key}", "galleries") }
        error("#{label} needs a non-empty alt", "galleries") unless text?(photo["alt"])
        path = photo["path"]
        next error("#{label} needs a path", "galleries") unless text?(path)
        next error("#{label}: path must be a file in the repo, not a URL", "galleries") if path.include?(":")

        file = media_file(path, subpath)
        error("#{label}: #{path} not found (looked for #{file})", "galleries") unless File.file?(File.join(ROOT, file))
      end
    end
  end

  # Every {% include gallery.html %} must name a gallery the front matter
  # defines (the include renders nothing otherwise), with columns 2 or 3.
  # A defined gallery that is never placed is a warning.
  def check_gallery_includes(galleries)
    defined = galleries.is_a?(Hash) ? galleries.keys.select { |k| k.is_a?(String) && k.match?(GALLERY_NAME) } : []
    used = []
    @body.each_with_index do |line, i|
      line.scan(GALLERY_INCLUDE) do |(args)|
        at = @body_start + i
        name = args[/\bname\s*=\s*["']([^"']*)["']/, 1]
        columns = args[/\bcolumns\s*=\s*["']?([^"'\s%]+)/, 1]
        if name.nil?
          error_at(at, 'gallery include needs a name: {% include gallery.html name="..." %}')
        elsif !defined.include?(name)
          error_at(at, "gallery #{name} is not defined under galleries: in the front matter")
        else
          used << name
        end
        error_at(at, "gallery columns must be 2 or 3, not #{columns}") if columns && !%w[2 3].include?(columns)
      end
    end
    (defined - used).each { |name| warning("gallery #{name} is defined but never placed with {% include gallery.html %}", "galleries") }
  end

  def check_devto_tags(value)
    return if value.is_a?(Array) && (1..4).cover?(value.size) &&
              value.all? { |tag| tag.is_a?(String) && tag.match?(/\A[a-z0-9]+\z/) }

    error("devto_tags must be a list of 1 to 4 tags of lowercase letters and digits", "devto_tags")
  end

  def check_permalink(value)
    error("permalink must be a string starting with /", "permalink") unless value.is_a?(String) && value.start_with?("/")
  end
end

# GitHub annotation messages must escape %, CR and LF.
def annotation(level, path, line, message)
  text = message.gsub("%", "%25").gsub("\r", "%0D").gsub("\n", "%0A")
  "::#{level} file=#{path},line=#{line}::#{text}"
end

def count(number, word)
  "#{number} #{word}#{number == 1 ? '' : 's'}"
end

posts = Dir.children(File.join(ROOT, "_posts")).select { |name| name.end_with?(".md") }.sort.map { |name| "_posts/#{name}" }
problems = posts.flat_map { |path| PostCheck.new(path).run.problems.map { |problem| [path, *problem] } }
problems.each { |path, level, line, message| puts annotation(level, path, line, message) }
errors = problems.count { |problem| problem[1] == :error }
puts "Checked #{count(posts.size, 'post')}: #{count(errors, 'error')}, #{count(problems.size - errors, 'warning')}"
exit(errors.positive? ? 1 : 0)
