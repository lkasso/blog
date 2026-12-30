# frozen_string_literal: true

# Reads and rewrites post images without any gem: the size, the format and the
# metadata that matter for publishing. Used by scripts/optimize_images.rb
# (which changes files) and scripts/check_images.rb (which only reads them).

module ImageTools
  # Post images must stay within these. check_images.rb enforces them in CI;
  # optimize_images.rb brings a photo inside them.
  MAX_BYTES = 1_000_000
  MAX_EDGE = 2400 # longest side, in pixels, that CI allows
  TARGET_EDGE = 2000 # longest side optimize_images.rb resizes to
  JPEG_QUALITY = 82
  FORMATS = %w[jpeg png webp gif].freeze

  module_function

  def format_of(bytes)
    if bytes.start_with?("\xFF\xD8\xFF".b) then "jpeg"
    elsif bytes.start_with?("\x89PNG\r\n\x1A\n".b) then "png"
    elsif bytes.start_with?("GIF87a", "GIF89a") then "gif"
    elsif bytes[0, 4] == "RIFF" && bytes[8, 4] == "WEBP" then "webp"
    elsif bytes[4, 4] == "ftyp" && %w[heic heix mif1 msf1 hevc].include?(bytes[8, 4]) then "heic"
    end
  end

  # Width and height in pixels, as stored (before any EXIF rotation), or nil.
  def dimensions(bytes, format = format_of(bytes))
    case format
    when "png" then bytes[16, 8].unpack("NN")
    when "gif" then bytes[6, 4].unpack("vv")
    when "jpeg" then jpeg_dimensions(bytes)
    when "webp" then webp_dimensions(bytes)
    end
  end

  # The JPEG segments before the image data, as [marker, payload] pairs.
  def jpeg_segments(bytes)
    segments = []
    pos = 2
    while pos + 4 <= bytes.bytesize && bytes.getbyte(pos) == 0xFF
      marker = bytes.getbyte(pos + 1)
      if marker == 0xFF # fill byte
        pos += 1
        next
      end
      length = bytes[pos + 2, 2].unpack1("n")
      segments << [marker, bytes[pos + 4, length - 2], pos]
      break if marker == 0xDA # start of scan: image data follows

      pos += 2 + length
    end
    segments
  end

  def jpeg_dimensions(bytes)
    sof = jpeg_segments(bytes).find { |marker, _, _| (0xC0..0xCF).cover?(marker) && ![0xC4, 0xC8, 0xCC].include?(marker) }
    return unless sof

    height, width = sof[1][1, 4].unpack("nn")
    [width, height]
  end

  def webp_dimensions(bytes)
    case bytes[12, 4]
    when "VP8X"
      w = bytes[24, 3].unpack("C3")
      h = bytes[27, 3].unpack("C3")
      [1 + w[0] + (w[1] << 8) + (w[2] << 16), 1 + h[0] + (h[1] << 8) + (h[2] << 16)]
    when "VP8 "
      bytes[26, 4].unpack("vv").map { |v| v & 0x3FFF }
    when "VP8L"
      b = bytes[21, 4].unpack1("V")
      [(b & 0x3FFF) + 1, ((b >> 14) & 0x3FFF) + 1]
    end
  end

  # The EXIF block (TIFF header onwards) in any supported format, or nil.
  def exif(bytes, format = format_of(bytes))
    case format
    when "jpeg"
      seg = jpeg_segments(bytes).find { |marker, payload, _| marker == 0xE1 && payload.start_with?("Exif\0\0") }
      seg && seg[1][6..]
    when "png"
      chunk = png_chunks(bytes).find { |type, _| type == "eXIf" }
      chunk && chunk[1]
    when "webp"
      chunk = webp_chunks(bytes).find { |type, _| type == "EXIF" }
      chunk && chunk[1].delete_prefix("Exif\0\0")
    end
  end

  # Reads one IFD0 tag from a TIFF block. Returns [type, count, value_or_offset].
  def tiff_tag(tiff, tag)
    return unless tiff && tiff.bytesize >= 8

    fmt = case tiff[0, 2]
          when "II" then { s: "v", l: "V" }
          when "MM" then { s: "n", l: "N" }
          else return
          end
    ifd = tiff[4, 4].unpack1(fmt[:l])
    count = tiff[ifd, 2]&.unpack1(fmt[:s]) or return
    count.times do |i|
      entry = tiff[ifd + 2 + (i * 12), 12] or return
      next unless entry[0, 2].unpack1(fmt[:s]) == tag

      type = entry[2, 2].unpack1(fmt[:s])
      value = type == 3 ? entry[8, 2].unpack1(fmt[:s]) : entry[8, 4].unpack1(fmt[:l])
      return [type, entry[4, 4].unpack1(fmt[:l]), value]
    end
    nil
  end

  GPS_TAG = 0x8825
  ORIENTATION_TAG = 0x0112

  def gps?(bytes)
    !tiff_tag(exif(bytes), GPS_TAG).nil?
  end

  def orientation(bytes)
    tag = tiff_tag(exif(bytes), ORIENTATION_TAG)
    tag ? tag[2] : 1
  end

  # Every metadata block a post image should not carry: EXIF (camera, time,
  # GPS), XMP and other text. Returns the names found.
  def metadata(bytes, format = format_of(bytes))
    case format
    when "jpeg"
      jpeg_segments(bytes).filter_map do |marker, payload, _|
        next unless (0xE1..0xEF).cover?(marker) || marker == 0xFE
        next if marker == 0xE2 && payload.start_with?("ICC_PROFILE\0") # colour profile: keep
        next if marker == 0xEE && payload.start_with?("Adobe") # colour transform: keep

        marker == 0xFE ? "comment" : payload[/\A[[:print:]]{1,30}/] || format("APP%d", marker - 0xE0)
      end
    when "png"
      png_chunks(bytes).map(&:first) & %w[eXIf tEXt zTXt iTXt]
    when "webp"
      webp_chunks(bytes).map(&:first) & %w[EXIF XMP\ ]
    else
      []
    end
  end

  # Rewrites a JPEG without its metadata segments (see metadata above),
  # keeping the colour profile and the image data untouched.
  def strip_jpeg(bytes)
    out = +"\xFF\xD8".b
    rest_from = nil
    jpeg_segments(bytes).each do |marker, payload, pos|
      if marker == 0xDA
        rest_from = pos
        break
      end
      drop = ((0xE1..0xEF).cover?(marker) &&
              !(marker == 0xE2 && payload.start_with?("ICC_PROFILE\0")) &&
              !(marker == 0xEE && payload.start_with?("Adobe"))) || marker == 0xFE
      out << bytes[pos, payload.bytesize + 4] unless drop
    end
    raise "no image data found" unless rest_from

    out << bytes[rest_from..]
  end

  def png_chunks(bytes)
    chunks = []
    pos = 8
    while pos + 8 <= bytes.bytesize
      length, type = bytes[pos, 8].unpack("Na4")
      chunks << [type, bytes[pos + 8, length], pos, length + 12]
      break if type == "IEND"

      pos += length + 12
    end
    chunks
  end

  def strip_png(bytes)
    out = bytes[0, 8].dup
    png_chunks(bytes).each do |type, _, pos, size|
      out << bytes[pos, size] unless %w[eXIf tEXt zTXt iTXt].include?(type)
    end
    out
  end

  def webp_chunks(bytes)
    chunks = []
    pos = 12
    while pos + 8 <= bytes.bytesize
      type, length = bytes[pos, 8].unpack("a4V")
      chunks << [type, bytes[pos + 8, length]]
      pos += 8 + length + (length.odd? ? 1 : 0)
    end
    chunks
  end
end
