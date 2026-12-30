# frozen_string_literal: true

# The text for each channel (LinkedIn, Bluesky, X, Substack Note), built from
# templates and fitted to each channel's length rules. Shared by
# scripts/share_issue.rb, which puts it in the Share issue, and
# scripts/bluesky_post.rb, which posts the Bluesky text. Ruby standard
# library only.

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
