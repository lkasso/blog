# frozen_string_literal: true

# Gets post images ready to commit: run it on a post's image folder before
# you commit, then commit what it leaves.
#
#   ruby scripts/optimize_images.rb assets/img/posts/my-post/
#   ruby scripts/optimize_images.rb photo1.jpg photo2.heic
#
# For each image it:
#   - converts HEIC (iPhone photos) to JPEG, since most browsers can't show
#     HEIC, and deletes the HEIC;
#   - turns the photo upright for good, so it no longer relies on the camera's
#     rotation flag, which is about to be removed;
#   - shrinks it to 2000px on the long side if it is bigger;
#   - re-saves a JPEG at quality 82 when it was resized or is over 1 MB,
#     lowering the quality step by step if it is still over;
#   - removes the metadata: camera, time taken, and the GPS location where it
#     was taken, which would otherwise be published with the post. The colour
#     profile is kept.
#
# It changes files in place, so it is meant for copies you have not
# committed. Images it can't make fit are reported, and the script exits 1.
# Uses sips, which comes with macOS, and the Ruby standard library.

require "fileutils"
require "open3"
require_relative "image_tools"

EXTENSIONS = %w[.jpg .jpeg .png .webp .gif .heic .heif].freeze

# How sips turns each EXIF orientation upright: degrees clockwise, then a flip.
# Found by testing all eight against an EXIF-aware decoder.
UPRIGHT = {
  2 => [0, "horizontal"], 3 => [180, nil], 4 => [0, "vertical"],
  5 => [90, "vertical"], 6 => [90, nil], 7 => [90, "horizontal"], 8 => [270, nil]
}.freeze

def sips(*args)
  out, status = Open3.capture2e("sips", *args)
  raise "sips #{args.join(' ')} failed: #{out.strip}" unless status.success?
end

def kb(bytes)
  format("%d KB", (bytes / 1000.0).round)
end

def files_from(args)
  args.flat_map do |arg|
    if File.directory?(arg)
      Dir.glob(File.join(arg, "**", "*")).select { |f| EXTENSIONS.include?(File.extname(f).downcase) }.sort
    elsif File.file?(arg)
      [arg]
    else
      warn "not found: #{arg}"
      []
    end
  end
end

def optimize(path)
  notes = []
  before = File.size(path)
  bytes = File.binread(path)
  format = ImageTools.format_of(bytes)

  if format == "heic"
    jpg = path.sub(/\.hei[cf]\z/i, ".jpg")
    raise "#{jpg} already exists; move it before converting #{path}" if File.exist?(jpg)

    sips("-s", "format", "jpeg", "-s", "formatOptions", ImageTools::JPEG_QUALITY.to_s, path, "--out", jpg)
    File.delete(path)
    notes << "converted from HEIC to #{File.basename(jpg)} (update the post to use it)"
    path = jpg
    bytes = File.binread(path)
    format = "jpeg"
  end

  case format
  when "jpeg", "png"
    orientation = format == "jpeg" ? ImageTools.orientation(bytes) : 1
    if UPRIGHT.key?(orientation)
      degrees, flip = UPRIGHT[orientation]
      args = []
      args += ["-r", degrees.to_s] if degrees.positive?
      args += ["-f", flip] if flip
      sips(*args, path)
      notes << "turned upright"
    end

    width, height = ImageTools.dimensions(File.binread(path))
    resized = [width, height].max > ImageTools::TARGET_EDGE
    if resized
      sips("-Z", ImageTools::TARGET_EDGE.to_s, path)
      notes << "resized from #{width}x#{height}"
    end

    if format == "jpeg" && (resized || UPRIGHT.key?(orientation) || File.size(path) > ImageTools::MAX_BYTES)
      [ImageTools::JPEG_QUALITY, 75, 68, 60].each do |quality|
        sips("-s", "formatOptions", quality.to_s, path)
        break if File.size(path) <= ImageTools::MAX_BYTES

        notes << "quality #{quality} still over #{kb(ImageTools::MAX_BYTES)}" if quality == 60
      end
    end

    bytes = File.binread(path)
    found = ImageTools.metadata(bytes, format)
    unless found.empty?
      File.binwrite(path, format == "jpeg" ? ImageTools.strip_jpeg(bytes) : ImageTools.strip_png(bytes))
      notes << "removed metadata (#{found.uniq.join(', ')})"
    end
  when "webp", "gif"
    notes << "#{format.upcase} left as it is; only checked"
  else
    raise "not an image this site supports (JPEG, PNG, WebP or GIF)"
  end

  problems = problems_with(path)
  [path, before, File.size(path), notes, problems]
end

def problems_with(path)
  bytes = File.binread(path)
  format = ImageTools.format_of(bytes)
  width, height = ImageTools.dimensions(bytes, format)
  problems = []
  problems << "#{kb(bytes.bytesize)}, over the #{kb(ImageTools::MAX_BYTES)} limit" if bytes.bytesize > ImageTools::MAX_BYTES
  if width && [width, height].max > ImageTools::MAX_EDGE
    problems << "#{width}x#{height}, over #{ImageTools::MAX_EDGE}px on the long side"
  end
  problems << "still has GPS location data" if ImageTools.gps?(bytes)
  if format == "png" && bytes.bytesize > ImageTools::MAX_BYTES
    problems << "a photo saved as PNG; convert it: sips -s format jpeg #{path} --out #{path.sub(/\.png\z/i, '.jpg')}"
  end
  problems
end

if ARGV.empty? || ARGV.include?("-h") || ARGV.include?("--help")
  puts File.read(__FILE__)[/\A.*?\n\n(.*?)\n\nrequire/m, 1].gsub(/^# ?/, "")
  exit(ARGV.empty? ? 1 : 0)
end

failed = false
files_from(ARGV).each do |file|
  path, before, after, notes, problems = optimize(file)
  puts "#{path}: #{kb(before)} -> #{kb(after)}#{notes.empty? ? ', already fine' : "; #{notes.join('; ')}"}"
  problems.each do |problem|
    puts "  problem: #{problem}"
    failed = true
  end
rescue StandardError => e
  puts "#{file}: #{e.message}"
  failed = true
end
exit(failed ? 1 : 0)
