# frozen_string_literal: true

require_relative "../examples"

module Examples
  module Renderers
    # The unscrambled picture, scaled up with sharp edges. Used by image_unscramble.rb.
    #
    # Two layouts, picked by PANELS:
    #   both   (default) the current state and the target side by side, legend over the picture
    #   state  one framed tile for the composite: a legend header strip, the picture, and a
    #          temperature bar that drains toward 0, inside a slate border
    #
    # The state must respond to #cells: for each cell, the index of the target pixel it shows.
    # `rgb` is the target as one [r, g, b] per cell. The composite starts with the target
    # image as a static tile, with an empty header and footer so the tiles line up.
    class ImageUnscramble < Renderer
      PAD = Overlay::PAD
      LINE_HEIGHT = Overlay::LINE_HEIGHT
      RULE_SPACE = 4 # px of black above and below the legend rule
      # Padding, 4 settings lines, rule, 3 measurement lines, padding
      HEADER_HEIGHT = (PAD * 2) + (7 * LINE_HEIGHT) + (RULE_SPACE * 2) + 1
      FOOTER_HEIGHT = Overlay::TEMPERATURE_BAR_GAP + Overlay::TEMPERATURE_BAR_HEIGHT
      TILE_FONT = ["-font", Overlay::FONT, "-pointsize", "11"].freeze

      # Crops `target` (a path, or an ImageMagick built-in such as rose:) to a
      # square, scales it to size x size and returns one [r, g, b] per cell
      def self.load_target(target, size)
        ppm = IO.popen(["magick", target, "-resize", "#{size}x#{size}^", "-gravity", "center", "-extent",
                        "#{size}x#{size}", "-depth", "8", "ppm:-"], &:read).b
        header = ppm[/\AP6\s+\d+\s+\d+\s+255\s/n] or abort "could not read #{target} as an image"
        pixels = ppm[header.size..].unpack("C*").each_slice(3).to_a.freeze
        abort "expected #{size * size} pixels from #{target}, got #{pixels.size}" unless pixels.size == size * size
        pixels
      end

      def initialize(size:, scale:, rgb:)
        super()
        @size = size
        @scale = scale
        @rgb = rgb
        @panels = case Env.string("PANELS", "both").downcase
                  when "both" then :both
                  when "state" then :state
                  else abort "PANELS must be both or state"
                  end
      end

      # The target, as a raw PPM, for the side-by-side layout and the composite's first tile
      def prepare
        write_ppm(target_ppm, @rgb)
      end

      def capture(_frame, state)
        file = format("%05d.ppm", recorder.frames.size)
        write_ppm(File.join(recorder.frame_dir, file), state.cells.map { |pixel| @rgb[pixel] })
        { file: file }
      end

      def render(frame)
        source = File.join(recorder.frame_dir, frame[:file])
        image = source.sub(/\.ppm\z/, ".png")
        scale = ["-scale", "#{@scale * 100}%"]
        size = @size * @scale
        command = ["magick"]
        if @panels == :state
          command += header(frame, size) if recorder.overlay?
          command += ["(", source, *scale, ")", *Overlay.gap(size, Overlay::TEMPERATURE_BAR_GAP),
                      *temperature_bar(frame, size), "-gravity", "NorthWest", "-append",
                      *Overlay.border, "-depth", "8"]
        else
          text = [*TILE_FONT, "-fill", "white", "-undercolor", "black", "-gravity", "NorthEast"]
          command += [source, *scale]
          command += [*text, "-annotate", "+3+3", overlay_text(frame)] if recorder.overlay?
          command += ["(", target_ppm, *scale, *text, "-annotate", "+3+3", "Target image", ")", "+append"]
        end
        system(*command, "+repage", image, exception: true)
        File.basename(image)
      end

      # Swaps never change the set of colors: the first raw frame quantized to
      # 224 plus grays for the text makes one palette that stops shimmering
      def palette_args(frames)
        raw = File.join(recorder.frame_dir, frames.first[:file])
        [raw, "+dither", "-colors", recorder.overlay? ? "224" : "256", *Animation::GRAY_RAMP]
      end

      private

      def target_ppm = File.join(recorder.frame_dir, "target.ppm")

      def write_ppm(path, pixels) = Animation.write_ppm(path, @size, @size, pixels.flatten.pack("C*"))

      # Side-by-side layout: plain text, labels left and values right, padded to equal widths
      def overlay_text(frame)
        rows = recorder.legend(frame).flatten(1)
        label_width = rows.map { |label, _| label.size }.max
        value_width = rows.map { |_, value| value.size }.max
        rows.map { |label, value| "#{label.ljust(label_width)}  #{value.rjust(value_width)}" }.join("\n")
      end

      # A black header strip holding the legend as drawn text, with a 1 px rule between sections
      def header(frame, width)
        settings_rows, measure_rows = recorder.legend(frame)
        args = ["(", "-size", "#{width}x#{HEADER_HEIGHT}", "xc:black", *TILE_FONT, "-fill", "white"]
        y = PAD
        settings_rows.each do |label, value|
          args += Overlay.row(label, value, y)
          y += LINE_HEIGHT
        end
        rule_y = y + RULE_SPACE
        args += ["+antialias", "-fill", Overlay::RULE_COLOR,
                 "-draw", "rectangle #{PAD},#{rule_y} #{width - PAD - 1},#{rule_y}", "-antialias", "-fill", "white"]
        y = rule_y + 1 + RULE_SPACE
        measure_rows.each do |label, value|
          args += Overlay.row(label, value, y)
          y += LINE_HEIGHT
        end
        args + [")"]
      end

      # The temperature draining toward 0: the filled share is current / initial temperature (linear)
      def temperature_bar(frame, width)
        height = Overlay::TEMPERATURE_BAR_HEIGHT
        start_temp = recorder.settings[:start_temp]
        filled = (width * frame[:temperature] / start_temp).round.clamp(0, width)
        args = ["(", "-size", "#{width}x#{height}", "xc:#{Overlay::TEMPERATURE_EMPTY_COLOR}"]
        if filled.positive?
          args += ["+antialias", "-fill", Overlay::TEMPERATURE_FILL_COLOR,
                   "-draw", "rectangle 0,0 #{filled - 1},#{height - 1}", "-antialias"]
        end
        args + [*TILE_FONT, *halo_text("West", "0", PAD), *halo_text("Center", "Temperature", 0),
                *halo_text("East", format("%.1f", start_temp), PAD), ")"]
      end

      # Text with a 1 px black halo: eight black copies one pixel away, then the white text on top
      def halo_text(gravity, text, inset)
        offsets = [-1, 0, 1].product([-1, 0, 1]).reject { |dx, dy| dx.zero? && dy.zero? }
        args = ["-gravity", gravity]
        offsets.each do |dx, dy|
          # East is measured from the right edge, so its x offset runs the other way
          x = gravity == "East" ? inset - dx : inset + dx
          args += ["-fill", "black", "-annotate", format("%+d%+d", x, dy), text]
        end
        args + ["-fill", "white", "-annotate", format("%+d%+d", inset, 0), text]
      end

      class << self
        # The composite starts from the same noise in every tile: workers draw the framed tile
        def worker_env(_composite) = { "PANELS" => "state" }

        # Swaps keep the picture's colors, so the first (noise) mosaic holds every one of them:
        # quantize it to 220 and add grays for the text plus the border, rule and bar colors
        def composite_palette_args(composite)
          [composite.mosaics.first, "+dither", "-colors", "220", *Animation::GRAY_RAMP,
           "xc:#{Overlay::FRAME_COLOR}", "xc:#{Overlay::RULE_COLOR}", "xc:#{Overlay::TEMPERATURE_FILL_COLOR}",
           "xc:#{Overlay::TEMPERATURE_EMPTY_COLOR}"]
        end

        # The target, captioned, in a header as tall as the variants', with the same border
        def leading_tiles(composite)
          size = composite.settings[:grid] * composite.settings[:scale]
          path = File.join(composite.work, "target.png")
          system("magick", "(", "-size", "#{size}x#{HEADER_HEIGHT}", "xc:black", *TILE_FONT, "-fill", "white",
                 "-gravity", "NorthWest", "-annotate", "+8+8", "Target image", ")",
                 "(", File.join(composite.variants.first[:dir], "target.ppm"), "-scale",
                 "#{size * 100 / composite.settings[:grid]}%", ")",
                 "(", "-size", "#{size}x#{FOOTER_HEIGHT}", "xc:black", ")",
                 "-gravity", "NorthWest", "-append", *Overlay.border, "+repage", path, exception: true)
          [path]
        end

        # A true-color photo would be posterized by a 256-color GIF
        def webp_source = :pngs
      end
    end
  end
end
