# frozen_string_literal: true

require_relative "../examples"

module Examples
  module Renderers
    # A square grid of colored cells, scaled up with sharp edges, under the
    # legend strip and above the temperature bar. Used by pixel_sorting.rb.
    #
    # The state must respond to #cells: one color id per cell, row by row.
    # `colors` maps a color id to its [r, g, b] (0..255).
    class PixelGrid < Renderer
      def initialize(size:, scale:, colors:)
        super()
        @size = size
        @scale = scale
        @colors = colors
      end

      # Writes the state as a GRID x GRID raw PPM
      def capture(_frame, state)
        file = format("%05d.ppm", recorder.frames.size)
        Animation.write_ppm(File.join(recorder.frame_dir, file), @size, @size,
                            state.cells.flat_map { |cell| @colors[cell] }.pack("C*"))
        { file: file }
      end

      def render(frame)
        source = File.join(recorder.frame_dir, frame[:file])
        image = source.sub(/\.ppm\z/, ".png")
        width = @size * @scale
        picture = ["(", source, "-scale", "#{@scale * 100}%", ")"]
        command = ["magick", *picture]
        if recorder.overlay?
          sections = recorder.legend(frame)
          header, = Overlay.legend_strip(width, sections)
          fraction = frame[:temperature] / recorder.settings[:start_temp]
          command = ["magick", *header, *picture, *Overlay.gap(width, Overlay::TEMPERATURE_BAR_GAP),
                     *Overlay.temperature_strip(width, fraction, Overlay.initial_temperature(sections)),
                     "-background", "black", "-append", "+repage"]
        end
        system(*command, *Overlay.border, image, exception: true)
        File.basename(image)
      end

      # Every frame holds the same colors (the grid is a permutation), so the
      # first raw frame quantized to 221 colors makes a shared palette that keeps
      # the GIF from shimmering
      def palette_args(frames)
        self.class.palette_from(File.join(recorder.frame_dir, frames.first[:file]), overlay: recorder.overlay?)
      end

      class << self
        def composite_palette_args(composite)
          palette_from(File.join(composite.variants.first[:dir], composite.metas.first[:frames].first[:file]))
        end

        # The overlay needs grays for its text, plus slots for the rule, border
        # and temperature colors, which are not grays
        def palette_from(raw, overlay: true)
          return [raw, "+dither", "-colors", "256"] unless overlay

          [raw, "+dither", "-colors", "221", *Animation::GRAY_RAMP,
           "(", "xc:#{Overlay::RULE_COLOR}", "xc:#{Overlay::FRAME_COLOR}", "xc:#{Overlay::TEMPERATURE_FILL_COLOR}",
           "+append", ")"]
        end
      end
    end
  end
end
