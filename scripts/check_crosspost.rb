# frozen_string_literal: true

# Runs every Crosspost stage in --dry-run mode against every post, so a broken
# crosspost script fails the pull request instead of a real post after deploy.
# Nothing is sent anywhere and no secret is needed. Ruby standard library only.
#
#   ruby scripts/check_crosspost.rb
#
# Each post is fed to the stages the way scripts/verify_live.rb would describe
# it once live. The URL follows the site's permalink pattern (or the post's
# own permalink:); it only shapes the text, so it need not be live.
# Exits 1 if any stage fails or prints a Ruby warning.

require "date"
require "json"
require "open3"
require "rbconfig"
require "yaml"

ROOT = File.expand_path("..", __dir__)
SITE = "https://laura.kassovic.com"
STAGES = %w[devto_draft bluesky_post x_post share_issue].freeze

def slugify(text)
  text.downcase.gsub(/[^a-z0-9]+/, "-").gsub(/\A-|-\z/, "")
end

posts = Dir[File.join(ROOT, "_posts", "*.md")].sort.map do |file|
  data = YAML.safe_load(File.read(file).split(/^---\s*$/, 3)[1], permitted_classes: [Date])
  date = Date.parse(data["date"].to_s)
  category = Array(data["categories"]).first.to_s
  slug = File.basename(file, ".md").sub(/\A\d{4}-\d{2}-\d{2}-/, "")
  path = data["permalink"] || "/#{slugify(category)}/#{date.strftime('%Y/%m/%d')}/#{slug}.html"
  { "path" => file.delete_prefix("#{ROOT}/"), "title" => data["title"], "date" => date.to_s,
    "category" => category, "url" => "#{SITE}#{path}" }
end

env = { "POSTS" => JSON.generate(posts), "GITHUB_OUTPUT" => nil, "GITHUB_STEP_SUMMARY" => nil }
failed = false
STAGES.each do |stage|
  out, err, status = Open3.capture3(env, RbConfig.ruby, "-W", File.join(ROOT, "scripts", "#{stage}.rb"), "--dry-run")
  if status.success? && err.strip.empty?
    puts "ok: #{stage} (#{posts.size} posts)"
  else
    failed = true
    puts "::error::#{stage}.rb --dry-run failed (exit #{status.exitstatus})"
    puts out.lines.last(20).join, err
  end
end

exit(failed ? 1 : 0)
