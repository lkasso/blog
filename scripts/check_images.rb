# frozen_string_literal: true

# Checks every image under assets/img/posts/. CI runs it on every pull
# request, next to the front matter check. Ruby standard library only.
#
#   ruby scripts/check_images.rb
#
# Each image must be JPEG, PNG, WebP or GIF, at most 1 MB, at most 2400px on
# the long side, and must not carry GPS location data. Other metadata (camera,
# time taken) is a warning. scripts/optimize_images.rb fixes all of it.
# Prints one GitHub annotation per problem and exits 1 if any is an error.

require_relative "image_tools"

ROOT = File.expand_path("..", __dir__)
DIR = "assets/img/posts"
FIX = "run: ruby scripts/optimize_images.rb"

def annotation(level, path, message)
  text = message.gsub("%", "%25").gsub("\r", "%0D").gsub("\n", "%0A")
  puts "::#{level} file=#{path},line=1::#{text}"
end

files = Dir.glob(File.join(ROOT, DIR, "**", "*")).select { |f| File.file?(f) }.sort
files.reject! { |f| File.basename(f).start_with?(".") } # .DS_Store and the like
errors = 0
warnings = 0

files.each do |file|
  path = file.delete_prefix("#{ROOT}/")
  bytes = File.binread(file)
  format = ImageTools.format_of(bytes)
  report = lambda do |level, message|
    annotation(level, path, message)
    level == "error" ? errors += 1 : warnings += 1
  end

  unless ImageTools::FORMATS.include?(format)
    what = format == "heic" ? "HEIC, which most browsers can't show" : "not a JPEG, PNG, WebP or GIF"
    report.call("error", "#{path} is #{what}; #{FIX} #{path}")
    next
  end

  if bytes.bytesize > ImageTools::MAX_BYTES
    # The optimizer can't shrink a PNG much; a photo saved as PNG needs to be a JPEG.
    fix = if format == "png"
            "if it is a photo, convert it: sips -s format jpeg #{path} --out #{path.sub(/\.png\z/i, '.jpg')}"
          else
            "#{FIX} #{path}"
          end
    report.call("error", format("%s is %.1f MB; the limit is %.1f MB; %s",
                                path, bytes.bytesize / 1e6, ImageTools::MAX_BYTES / 1e6, fix))
  end

  width, height = ImageTools.dimensions(bytes, format)
  if width.nil?
    report.call("error", "#{path}: could not read the image size; the file may be damaged")
  elsif [width, height].max > ImageTools::MAX_EDGE
    report.call("error", "#{path} is #{width}x#{height}; the limit is #{ImageTools::MAX_EDGE}px on the long side; #{FIX} #{path}")
  end

  if ImageTools.gps?(bytes)
    report.call("error", "#{path} contains the GPS location where it was taken; #{FIX} #{path}")
  else
    found = ImageTools.metadata(bytes, format)
    report.call("warning", "#{path} carries metadata (#{found.uniq.join(', ')}); #{FIX} #{path}") unless found.empty?
  end
end

puts "Checked #{files.size} image#{'s' unless files.size == 1}: " \
     "#{errors} error#{'s' unless errors == 1}, #{warnings} warning#{'s' unless warnings == 1}"
exit(errors.positive? ? 1 : 0)
