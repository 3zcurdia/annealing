# frozen_string_literal: true

require_relative "../examples"

module Examples
  module Renderers
    # The knapsack picture: one square per item in a GRID x GRID grid, under the
    # legend strip and above the temperature bar. Used by knapsack.rb.
    #
    #   * Squares are ordered by value density (value per weight), lowest first,
    #     in reading order. This is display only; the problem never sees it.
    #   * A packed item is its density color from a ramp (light = low density,
    #     dark red = high). A left-out item keeps its density color, dimmed as if
    #     a semi-transparent dark-gray overlay (DIM_ALPHA) sat over it.
    #   * The legend rows are drawn by hand (a 1 px rectangle rule between the two
    #     sections), and the temperature bar's labels carry a 1 px black halo.
    #
    # The state must respond to #bits: true for each item that is in the knapsack.
    # `densities` is each item's value / weight.
    class Knapsack < Renderer
      RAMP_SIZE = 32
      HEAT_STOPS = [[190, 30, 60], [240, 100, 30], [255, 200, 40], [255, 250, 160]].freeze
      OUT_COLOR = [64, 64, 64].freeze
      BACKGROUND = [12, 12, 12].freeze
      TEMPERATURE_EMPTY = [0x2d, 0x2d, 0x2d].freeze
      RULE_GAP = 4 # px of black above and below the legend rule
      BOTTOM = 3 # px under the temperature bar, inside the border

      def initialize(size:, scale:, densities:)
        super()
        @size = size
        @scale = scale
        @dim_alpha = Env.float("DIM_ALPHA", 0.65)
        low, high = densities.minmax
        @buckets = densities.map { |d| ((d - low) / (high - low) * (RAMP_SIZE - 1)).round }.freeze
        @display_order = densities.each_index.sort_by { |i| [densities[i], i] }.freeze
        @ramp = build_ramp
        @dimmed = @ramp.map { |color| color.zip(OUT_COLOR).map { |c, o| dim(c, o) } }.freeze
      end

      # The key image in the header needs the colors, so they go in the meta file
      def prepare
        recorder.settings[:ramp] = @ramp
        recorder.settings[:dimmed] = @dimmed
        colors = @ramp + @dimmed + [OUT_COLOR, BACKGROUND, rgb(Overlay::TEMPERATURE_FILL_COLOR), TEMPERATURE_EMPTY,
                                    rgb(Overlay::FRAME_COLOR), rgb(Overlay::RULE_COLOR)]
        File.binwrite(File.join(recorder.frame_dir, "palette.ppm"),
                      "P6\n#{colors.size} 1\n255\n#{colors.flatten.pack("C*")}")
      end

      # Raw frame: the header's rows of background, the grid, then the temperature bar
      def capture(frame, state)
        file = format("%05d.ppm", recorder.frames.size)
        rows = [bg * width] * header_height(recorder.legend(frame))
        @size.times { |gy| rows.concat(grid_rows(state, gy)) }
        rows.concat([bg * width] * Overlay::TEMPERATURE_BAR_GAP)
        rows.concat([temperature_bar(frame[:temperature] / recorder.settings[:start_temp])] * Overlay::TEMPERATURE_BAR_HEIGHT)
        rows.concat([bg * width] * BOTTOM)
        Animation.write_ppm(File.join(recorder.frame_dir, file), width, rows.size, rows.join)
        { file: file }
      end

      def render(frame)
        source = File.join(recorder.frame_dir, frame[:file])
        image = source.sub(/\.ppm\z/, ".png")
        command = ["magick", source, "-font", Overlay::FONT, "-pointsize", "11", "-fill", "white", "-stroke", "none"]
        if recorder.overlay?
          sections = recorder.legend(frame)
          command += legend_args(sections)
          command += bar_labels(sections)
        end
        system(*command, *Overlay.border, image, exception: true)
        File.basename(image)
      end

      def palette_args(_frames) = self.class.palette_from(recorder.frame_dir)

      class << self
        def composite_palette_args(composite) = palette_from(composite.variants.first[:dir])

        # Every color a tile can use (the ramp, its dimmed copy and the fixed colors), plus grays for text
        def palette_from(dir) = [File.join(dir, "palette.ppm"), *Animation::GRAY_RAMP]

        def header_note
          "The key above the tiles: each square is an item, colored by its value per weight from pale yellow " \
            "(low) to dark red (high), and dimmed when it is left out of the knapsack. Squares are ordered from " \
            "the least value per weight (top left) to the most (bottom right)."
        end

        # The density gradient, then the two example squares, on one black strip
        def header_key(composite, width, path)
          wide = width >= 640
          bar_width = wide ? 360 : width
          text_x = wide ? bar_width + 24 : 0
          text_y = wide ? 0 : 22
          bar_top = wide ? 5 : 0
          height = wide ? 2 * Overlay::LINE_HEIGHT : 22 + (2 * Overlay::LINE_HEIGHT)
          ramp = composite.settings[:ramp]
          dimmed = composite.settings[:dimmed]
          cmd = ["magick", "-size", "#{width}x#{height}", "xc:black", "-font", Overlay::FONT, "-pointsize", "11",
                 "-stroke", "none", *gradient_args(ramp, bar_width, bar_top)]
          [["low", 8], ["Item Density", ((bar_width - ("Item Density".size * 6.6)) / 2).round],
           ["high", (bar_width - 8 - ("high".size * 6.6)).round]].each do |text, x|
            cmd += halo_text("NorthWest", "+#{x}+#{bar_top + 3}", text)
          end
          cmd += ["-fill", "white", "-annotate", "+#{text_x}+#{text_y}", "Grid order: least value per weight first"]
          cmd += example_squares(ramp[ramp.size / 2], dimmed[ramp.size / 2], text_x, text_y + Overlay::LINE_HEIGHT)
          system(*cmd, path, exception: true)
          path
        end

        # White text with a 1 px black halo (a black stroke drawn first)
        def halo_text(gravity, offset, text)
          ["-gravity", gravity, "-stroke", "black", "-strokewidth", "2", "-fill", "black", "-annotate", offset, text,
           "-stroke", "none", "-fill", "white", "-annotate", offset, text]
        end

        private

        def gradient_args(ramp, bar_width, bar_top)
          ramp.each_with_index.flat_map do |color, k|
            x0 = (k * bar_width / ramp.size.to_f).round
            x1 = ((k + 1) * bar_width / ramp.size.to_f).round - 1
            ["-fill", "rgb(#{color.join(",")})", "-draw", "rectangle #{x0},#{bar_top} #{x1},#{bar_top + 17}"]
          end
        end

        # A packed (full brightness) square next to the same color dimmed (left out), then the explanation
        def example_squares(packed, dimmed, x, y)
          ["-fill", "rgb(#{packed.join(",")})", "-draw", "rectangle #{x},#{y + 1} #{x + 9},#{y + 10}",
           "-fill", "rgb(#{dimmed.join(",")})", "-draw", "rectangle #{x + 10},#{y + 1} #{x + 19},#{y + 10}",
           "-fill", "white", "-annotate", "+#{x + 26}+#{y}", "Dimmed square: left out of the knapsack"]
        end
      end

      private

      def width = @size * @scale
      def bg = BACKGROUND.pack("C*")

      # `color` blended toward `over` as if `over` sat on top at DIM_ALPHA
      def dim(color, over) = ((color * (1 - @dim_alpha)) + (over * @dim_alpha)).round

      def rgb(hex) = hex.delete("#").scan(/\h\h/).map { |pair| pair.to_i(16) }

      # Lightest (pale yellow) is the lowest density, darkest red the highest
      def build_ramp
        Array.new(RAMP_SIZE) do |k|
          pos = k.fdiv(RAMP_SIZE - 1) * (HEAT_STOPS.size - 1)
          lo = [pos.floor, HEAT_STOPS.size - 2].min
          frac = pos - lo
          HEAT_STOPS[lo].zip(HEAT_STOPS[lo + 1]).map { |a, b| (a + ((b - a) * frac)).round }
        end.reverse.freeze
      end

      # Padding, the legend's lines, a rule with its gaps between sections, then a little room above the grid
      def header_height(sections)
        Overlay::PAD + (sections.sum(&:size) * Overlay::LINE_HEIGHT) +
          ((sections.size - 1) * ((2 * RULE_GAP) + 1)) + 5
      end

      def item_color(state, item)
        state.bits[item] ? @ramp[@buckets[item]] : @dimmed[@buckets[item]]
      end

      # The pixel rows of one grid row of squares, with a 1 px background gap around each
      def grid_rows(state, gy)
        cell_row = Array.new(@size) do |gx|
          cell = item_color(state, @display_order[(gy * @size) + gx]).pack("C*")
          bg + (cell * (@scale - 2)) + bg
        end.join
        edge = bg * width
        [edge, *([cell_row] * (@scale - 2)), edge]
      end

      # Violet for the current / initial temperature of the width (less 2 px margins), dark gray for the rest
      def temperature_bar(fraction)
        inner = width - 4
        filled = (fraction.clamp(0.0, 1.0) * inner).round
        (bg * 2) + (rgb(Overlay::TEMPERATURE_FILL_COLOR).pack("C*") * filled) +
          (TEMPERATURE_EMPTY.pack("C*") * (inner - filled)) + (bg * 2)
      end

      # Label left, value right, for each legend row, with a 1 px rule between sections
      def legend_args(sections)
        args = []
        y = Overlay::PAD
        sections.each_with_index do |rows, index|
          if index.positive?
            rule_y = y + RULE_GAP
            rule = "rectangle #{Overlay::PAD},#{rule_y} #{width - Overlay::PAD - 1},#{rule_y}"
            args += ["-fill", Overlay::RULE_COLOR, "-draw", rule, "-fill", "white"]
            y = rule_y + 1 + RULE_GAP
          end
          rows.each do |label, value|
            args += Overlay.row(label, value, y)
            y += Overlay::LINE_HEIGHT
          end
        end
        args
      end

      def bar_labels(sections)
        y = header_height(sections) + (@size * @scale) + Overlay::TEMPERATURE_BAR_GAP + 3
        pad = "+#{Overlay::PAD}+#{y}"
        [["NorthWest", pad, "0"], ["North", "+0+#{y}", "Temperature"],
         ["NorthEast", pad, Overlay.initial_temperature(sections)]].flat_map do |gravity, offset, text|
          self.class.halo_text(gravity, offset, text)
        end
      end
    end
  end
end
