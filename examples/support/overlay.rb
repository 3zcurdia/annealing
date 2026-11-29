# frozen_string_literal: true

module Examples
  # The look every tile shares: font, colors, the slate border, the legend
  # header strip and the temperature bar. Each helper returns ImageMagick
  # arguments to splice into a renderer's `magick` command.
  #
  # ImageMagick 7 does not scope settings such as -fill, -stroke or -gravity to
  # parentheses, so a fragment's pixels can depend on what ran before it. The
  # strip helpers below set everything they draw with; keep that in mind when
  # mixing them with your own arguments.
  module Overlay
    FONT = "/System/Library/Fonts/Menlo.ttc"
    FRAME_COLOR = "#64748b" # slate border around every tile and the header key
    TILE_BORDER = 3 # px, added around each finished tile (so seams are 6 px)
    RULE_COLOR = "#475569" # rule between the legend's two sections
    TEMPERATURE_FILL_COLOR = "#8b5cf6"
    TEMPERATURE_EMPTY_COLOR = "#2d2d2d"
    DESCRIPTION_COLOR = "#c8c8c8" # no longer drawn, but kept in the GIF palettes so they stay the same
    PAD = 8 # px between legend text and the tile edges
    LINE_HEIGHT = 14 # px per legend line (Menlo 11)
    TEMPERATURE_BAR_HEIGHT = 18
    TEMPERATURE_BAR_GAP = 4 # px of black between the picture and the bar
    # The legend row whose value is also the bar's right-hand label
    INITIAL_TEMPERATURE = "Initial temperature"

    module_function

    def border = ["-bordercolor", FRAME_COLOR, "-border", TILE_BORDER.to_s]

    # One legend row: label flush left and value flush right, `pad` px from the edges
    def row(label, value, y, pad: PAD)
      ["-gravity", "NorthWest", "-annotate", "+#{pad}+#{y}", label,
       "-gravity", "NorthEast", "-annotate", "+#{pad}+#{y}", value]
    end

    # The value of the "Initial temperature" row of a legend
    def initial_temperature(sections)
      sections.flatten(1).find { |label, _| label == INITIAL_TEMPERATURE }&.last or
        raise ArgumentError, "the legend needs an #{INITIAL_TEMPERATURE.inspect} row"
    end

    # A black strip `width` px wide holding the legend sections (arrays of
    # [label, value] rows), with an antialiased 1 px rule between sections.
    # Returns [arguments in parentheses, strip height].
    def legend_strip(width, sections)
      args = ["(", "-size", "#{width}x#{legend_height(sections)}", "xc:black", "-font", FONT, "-pointsize", "11",
              "-fill", "white"]
      rules = []
      y = PAD
      sections.each_with_index do |rows, index|
        if index.positive?
          rules << (y + 4) # 4 px of black, the rule, then 4 more
          y += SECTION_GAP
        end
        rows.each do |label, value|
          args += row(label, value, y)
          y += LINE_HEIGHT
        end
      end
      args += ["-stroke", RULE_COLOR, "-strokewidth", "1"]
      rules.each { |rule_y| args += ["-draw", "line #{PAD},#{rule_y} #{width - PAD - 1},#{rule_y}"] }
      [args + [")"], legend_height(sections)]
    end

    SECTION_GAP = 9 # px between two legend sections, rule included

    def legend_height(sections)
      (2 * PAD) + (sections.sum(&:size) * LINE_HEIGHT) + ((sections.size - 1) * SECTION_GAP)
    end

    # A bar draining toward 0 as the annealer cools: violet for `fraction` of
    # the width (current / initial temperature), "0" at the left, "Temperature"
    # centered and `max_label` at the right, white with a 1 px black stroke halo.
    def temperature_strip(width, fraction, max_label)
      height = TEMPERATURE_BAR_HEIGHT
      filled = (width * fraction).round.clamp(0, width)
      args = ["(", "-size", "#{width}x#{height}", "xc:#{TEMPERATURE_EMPTY_COLOR}"]
      if filled.positive?
        args += ["-fill", TEMPERATURE_FILL_COLOR, "-draw", "rectangle 0,0 #{filled - 1},#{height - 1}"]
      end
      args += ["-font", FONT, "-pointsize", "11", "-strokewidth", "1"]
      [%w[NorthWest 0], %w[North Temperature], ["NorthEast", max_label]].each do |gravity, text|
        inset = gravity == "North" ? 0 : PAD
        args += ["-gravity", gravity, "-stroke", "black", "-fill", "black", "-annotate", "+#{inset}+2", text,
                 "-stroke", "none", "-fill", "white", "-annotate", "+#{inset}+2", text]
      end
      args << ")"
    end

    # A black spacer strip
    def gap(width, height) = ["(", "-size", "#{width}x#{height}", "xc:black", ")"]
  end
end
