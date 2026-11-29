# frozen_string_literal: true

require_relative "../examples"

module Examples
  module Renderers
    # One tile per frame for group_pairing.rb: the legend at the top (drawn on
    # one canvas with a 1 px rule between its two sections), then one unfilled
    # box per group with its own outline color and a "Group N" label, every
    # member a white dot, every pair in a group joined by a line styled by how
    # recently the pair was last grouped (LINE_STYLES), and the temperature bar
    # at the very bottom. The line key is shared by every tile, so it is drawn
    # once, in the header above the mosaic (see header_key below).
    #
    # Shapes are drawn without antialiasing so every color is exact, and every
    # flat color goes into the GIF palette (see #finish and the palette methods).
    class GroupPairing < Renderer
      # Every pair in a group gets a line, styled by the most recent week the
      # pair shared a group (age 0 = last week; nil = never), which is also the
      # week that dominates the pair's cost: thin white = never grouped (free),
      # then green, yellow, orange, red and thick hot magenta = last week. The
      # old weeks get three steps of their own because the repeats a finished
      # run cannot avoid are old ones. Lines are drawn in this order, so the
      # most recent sit on top.
      LINE_STYLES = [
        { label: "No previous grouping", ages: nil, color: "#ffffff", width: 1 },
        { label: "10 or more weeks ago", ages: 9.., color: "#4ade80", width: 1.5 },
        { label: "7 to 9 weeks ago", ages: 6..8, color: "#facc15", width: 2 },
        { label: "4 to 6 weeks ago", ages: 3..5, color: "#fb923c", width: 2.5 },
        { label: "2 or 3 weeks ago", ages: 1..2, color: "#ef4444", width: 3 },
        { label: "Last week", ages: 0..0, color: "#ff2bd6", width: 3.5 }
      ].freeze
      KEY_HEADING = "Lines show when a pair was last grouped:"

      FONT = Overlay::FONT
      BORDER = Overlay::FRAME_COLOR
      TILE_BORDER = Overlay::TILE_BORDER
      BACKGROUND = "#141414"
      HEADER_FILL = "#000000"
      RULE_COLOR = Overlay::RULE_COLOR
      TEMP_FILL = Overlay::TEMPERATURE_FILL_COLOR
      TEMP_EMPTY = Overlay::TEMPERATURE_EMPTY_COLOR
      DESCRIPTION_GRAY = Overlay::DESCRIPTION_COLOR
      DOT_FILL = "#f2f2f2"
      DOT_STROKE = "#101010"

      PAD = 8
      LINE_H = 14
      RULE_GAP = 4 # space above and below the rule

      # Every group box is the same size in every tile (the box of a 320 px
      # tile holding 4 x 3 boxes), and every tile has BOX_ROWS rows of boxes,
      # so all tiles share one height; the columns (and so the tile width)
      # follow from the number of groups
      BOX_W = (320 - 4) / 4.0
      BOX_H = (320 - 8) / 3.0
      BOX_ROWS = 3
      LABEL_H = 15 # room at the top of each box for its "Group N" label
      DOT_RADIUS = 6
      TEMP_BAR_H = 18

      KEY_LINE_H = 14
      KEY_CHAR_W = 6.7 # Menlo 11 advance width, rounded up
      KEY_SWATCH_W = 22 # swatch plus the gap before its label

      # group_size, members, history: the problem's sizes. last[a][b] is the
      # history index of the most recent week a and b shared a group (nil if
      # never). legend_rows: rows in each legend section (the layout is fixed).
      def initialize(group_size:, members:, history:, last:, legend_rows: [4, 6])
        super()
        @group_size = group_size
        @history = history
        @last = last
        @groups = members / group_size
        @states = []
        layout(legend_rows)
      end

      # The groups are kept here (not in meta.json), by frame index
      def capture(_frame, state)
        @states[recorder.frames.size] = state.groups
        {}
      end

      def render(frame)
        index = recorder.frames.index { |other| other.equal?(frame) }
        image = File.join(recorder.frame_dir, format("%05d.png", index))
        mvg = "#{image}.mvg"
        File.write(mvg, "#{frame_mvg(@states[index])}\n#{temperature_bar_mvg(frame)}")
        sections = recorder.legend(frame)
        command = ["magick", "-size", "#{@tile_w}x#{@tile_h}", "xc:#{BACKGROUND}", "+antialias", "-draw", "@#{mvg}",
                   "-antialias", "-font", FONT, "-pointsize", "11", "-fill", "white"]
        command += header_annotations(sections) if recorder.overlay?
        command += ["-gravity", "NorthWest"]
        command += ["-pointsize", @label_pointsize.to_s, *group_label_annotations]
        command += temperature_bar_annotations(Overlay.initial_temperature(sections))
        # The slate border goes around the finished tile, as extra pixels
        command += ["-bordercolor", BORDER, "-border", TILE_BORDER.to_s, "+repage"]
        system(*command, image, exception: true)
        File.delete(mvg)
        File.basename(image)
      end

      # A swatch of every flat color a frame can use, for the GIF palettes
      def finish
        colors = flat_colors.uniq
        system("magick", *colors.flat_map { |color| ["-size", "1x1", "xc:#{color}"] }, "+append",
               File.join(recorder.frame_dir, "colors.png"), exception: true)
      end

      def palette_args(_frames) = [File.join(recorder.frame_dir, "colors.png"), *Animation::GRAY_RAMP]

      class << self
        # One render thread per worker: the driver already runs several workers
        def worker_env(_composite) = { "RENDER_WORKERS" => "1" }

        # Every variant's flat colors, the header's colors and grays for text (the description gray
        # is kept from the old title bar so the palette, and so every tile, stays the same)
        def composite_palette_args(composite)
          swatches = composite.variant_dirs.map { |dir| File.join(dir, "colors.png") }
          [*swatches, "-size", "1x1", "xc:#{BORDER}", "xc:#{DESCRIPTION_GRAY}", "xc:#{RULE_COLOR}",
           "xc:#{TEMP_FILL}", "xc:#{TEMP_EMPTY}", *LINE_STYLES.map { |style| "xc:#{style[:color]}" },
           "xc:black", "xc:white", *Animation::GRAY_RAMP]
        end

        # The line key is the same for every tile, so it is drawn once, above the mosaic
        def header_key(_composite, width, path) = line_key(width, path)

        def header_note
          "The key above the tiles gives the line styles: a thin white line joins two people who have never " \
            "been grouped together; a repeated pair is colored by the most recent week it was grouped, from thin " \
            "green (10 or more weeks ago) through yellow, orange and red to thick magenta (last week)."
        end

        # The line key, `inner` px wide: the heading, then one entry per line
        # style (a swatch in its real color and width, then its label) in as
        # many columns as fit, filled down each column from least to most recent
        def line_key(inner, path)
          columns, offsets = [3, 2, 1].lazy.map { |n| [n, key_column_offsets(inner, n)] }.find { |_, o| o }
          rows = (LINE_STYLES.size.to_f / columns).ceil
          height = KEY_LINE_H * (rows + 1)
          slots = LINE_STYLES.each_index.map { |i| [offsets[i / rows], KEY_LINE_H * ((i % rows) + 1)] }
          swatches = LINE_STYLES.zip(slots).map do |style, (x, y)|
            "fill none stroke '#{style[:color]}' stroke-width #{style[:width]} " \
              "line #{x + 2},#{y + 6} #{x + 16},#{y + 6}"
          end
          labels = LINE_STYLES.zip(slots).flat_map { |style, (x, y)| ["-annotate", "+#{x + 22}+#{y}", style[:label]] }
          system("magick", "-size", "#{inner}x#{height}", "xc:black", "+antialias", "-draw", swatches.join("\n"),
                 "-antialias", "-font", FONT, "-pointsize", "11", "-fill", "white", "-gravity", "NorthWest",
                 "-annotate", "+0+0", KEY_HEADING, *labels, path, exception: true)
          path
        end

        # Left edge of each key column, for `columns` columns `inner` px wide:
        # evenly spaced if every column fits that way, otherwise packed (each
        # column as wide as its longest entry plus a gap), or nil if they do not fit
        def key_column_offsets(inner, columns)
          rows = (LINE_STYLES.size.to_f / columns).ceil
          widths = LINE_STYLES.each_slice(rows).map do |column|
            KEY_SWATCH_W + (column.map { |style| style[:label].size }.max * KEY_CHAR_W)
          end
          return Array.new(columns) { |i| i * inner / columns } if widths.all? { |w| w + 12 <= inner / columns }

          offsets = widths.each_with_index.map { |_, i| widths.first(i).sum { |w| w + 12 } }
          offsets.last + widths.last <= inner ? offsets.map(&:round) : nil
        end

        def hsl_hex(hue, saturation, lightness)
          q = lightness < 0.5 ? lightness * (1 + saturation) : lightness + saturation - (lightness * saturation)
          p = (2 * lightness) - q
          channels = [hue + (1 / 3.0), hue, hue - (1 / 3.0)].map do |t|
            t += 1 if t.negative?
            t -= 1 if t > 1
            value = if t < 1 / 6.0 then p + ((q - p) * 6 * t)
                    elsif t < 1 / 2.0 then q
                    elsif t < 2 / 3.0 then p + ((q - p) * ((2 / 3.0) - t) * 6)
                    else p
                    end
            (value * 255).round
          end
          format("#%02x%02x%02x", *channels)
        end
      end

      private

      # Top to bottom: the legend's first section, a 1 px rule, the second
      # section, then BOX_ROWS rows of boxes, then the temperature bar. The tile
      # is as wide as its columns of boxes.
      def layout(legend_rows)
        settings_lines, measurement_lines = legend_rows
        @rule_y = PAD + (settings_lines * LINE_H) + RULE_GAP
        @measurements_top = @rule_y + 1 + RULE_GAP
        header_bottom = @measurements_top + (measurement_lines * LINE_H) + 2
        @band = header_bottom + 4
        @columns = (@groups.to_f / BOX_ROWS).ceil
        @cell_w = BOX_W
        @cell_h = BOX_H
        @tile_w = (4 + (@cell_w * @columns)).round
        grid_h = (@cell_h * BOX_ROWS).ceil
        @temp_bar_y = @band + grid_h + 8
        @tile_h = @temp_bar_y + TEMP_BAR_H + PAD
        # Menlo 11 if the longest label fits the box with room to spare, else 10
        @label_pointsize = ("Group #{@groups}".size * 0.602 * 11) + 10 <= @cell_w - 4 ? 11 : 10
        @slot_xy = Array.new(@groups) { |g| polygon(g) }.freeze
      end

      # Top-left corner of group g's box (boxes are cell_w - 4 by cell_h - 4)
      def box_origin(g)
        [2 + (@cell_w * (g % @columns)) + 2, @band + (@cell_h * (g / @columns)) + 2]
      end

      # Dot positions for group g: a regular polygon below the label
      def polygon(g)
        x0, y0 = box_origin(g)
        inner_w = @cell_w - 4
        inner_h = @cell_h - 4 - LABEL_H
        cx = x0 + (inner_w / 2)
        cy = y0 + LABEL_H + (inner_h / 2)
        radius = ([inner_w, inner_h].min / 2) - DOT_RADIUS - 4
        Array.new(@group_size) do |k|
          angle = (-Math::PI / 2) + (2 * Math::PI * k / @group_size)
          [cx + (radius * Math.cos(angle)), cy + (radius * Math.sin(angle))].map { |v| v.round(1) }
        end
      end

      def box_outline(g) = self.class.hsl_hex(g.to_f / @groups, 0.60, 0.50)

      def line_style(session_index)
        return LINE_STYLES.first if session_index.nil?

        age = @history - 1 - session_index
        LINE_STYLES.find { |style| style[:ages]&.cover?(age) }
      end

      def flat_colors
        [BACKGROUND, BORDER, RULE_COLOR, HEADER_FILL, DOT_FILL, DOT_STROKE, "#ffffff", TEMP_FILL, TEMP_EMPTY] +
          LINE_STYLES.map { |style| style[:color] } + Array.new(@groups) { |g| box_outline(g) }
      end

      def frame_mvg(groups)
        out = ["fill '#{HEADER_FILL}' stroke none rectangle 0,0 #{@tile_w - 1},#{@tile_h - 1}"]
        if recorder.overlay?
          rule_end = @tile_w - 1 - PAD
          out << "fill none stroke '#{RULE_COLOR}' stroke-width 1 line #{PAD},#{@rule_y} #{rule_end},#{@rule_y}"
        end
        groups.each_index do |g|
          x0, y0 = box_origin(g)
          out << "fill none stroke '#{box_outline(g)}' stroke-width 1 " \
                 "rectangle #{x0.round(1)},#{y0.round(1)} #{(x0 + @cell_w - 4).round(1)},#{(y0 + @cell_h - 4).round(1)}"
        end
        # A line for every pair: never-grouped first, then oldest to most recent on top
        lines = []
        groups.each_with_index do |group, g|
          group.each_index.to_a.combination(2) do |k1, k2|
            last = @last[group[k1]][group[k2]]
            lines << [last || -1, @slot_xy[g][k1], @slot_xy[g][k2]] # -1: never grouped, drawn first
          end
        end
        lines.sort_by(&:first).each do |last, (x1, y1), (x2, y2)|
          style = line_style(last.negative? ? nil : last)
          out << "fill none stroke '#{style[:color]}' stroke-width #{style[:width]} line #{x1},#{y1} #{x2},#{y2}"
        end
        groups.each_index do |g|
          @slot_xy[g].each do |x, y|
            out << "fill '#{DOT_FILL}' stroke '#{DOT_STROKE}' stroke-width 1 circle #{x},#{y} #{x + DOT_RADIUS},#{y}"
          end
        end
        out.join("\n")
      end

      # "Group N" labels, in reading order, at the top of each box
      def group_label_annotations
        Array.new(@groups) do |g|
          x0, y0 = box_origin(g)
          ["-annotate", "+#{(x0 + 3).round}+#{(y0 + 2).round}", "Group #{g + 1}"]
        end.flatten
      end

      # Labels PAD px from the left edge and values PAD px from the right edge,
      # one 14 px line apart: the first section from the top, the second below the rule
      def header_annotations(sections)
        first, second = sections
        rows = first.each_with_index.map { |row, i| [row, PAD + (i * LINE_H)] } +
               second.each_with_index.map { |row, i| [row, @measurements_top + (i * LINE_H)] }
        rows.flat_map { |(label, value), y| Overlay.row(label, value, y) }
      end

      # Violet for the current temperature as a share of the initial one
      # (linear), dark gray for the part that has drained away
      def temperature_bar_mvg(frame)
        x0 = PAD
        x1 = @tile_w - 1 - PAD
        fill_to = x0 + ((x1 - x0) * (frame[:temperature] / recorder.settings[:start_temp]).clamp(0.0, 1.0))
        y1 = @temp_bar_y + TEMP_BAR_H - 1
        out = ["fill '#{TEMP_EMPTY}' stroke none rectangle #{x0},#{@temp_bar_y} #{x1},#{y1}"]
        if fill_to > x0
          out << "fill '#{TEMP_FILL}' stroke none rectangle #{x0},#{@temp_bar_y} #{fill_to.round(1)},#{y1}"
        end
        out.join("\n")
      end

      # White labels with a 1 px black halo: "0" at the left, "Temperature"
      # centered, the initial temperature at the right
      def temperature_bar_annotations(initial)
        y = @temp_bar_y + 2
        labels = [["NorthWest", "+#{PAD * 2}+#{y}", "0"], ["North", "+0+#{y}", "Temperature"],
                  ["NorthEast", "+#{PAD * 2}+#{y}", initial]]
        halo = labels.flat_map { |gravity, at, text| ["-gravity", gravity, "-annotate", at, text] }
        ["-pointsize", "11", "-stroke", "black", "-strokewidth", "2", *halo, "+stroke", *halo]
      end
    end
  end
end
