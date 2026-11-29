# frozen_string_literal: true

require_relative "../examples"

module Examples
  module Renderers
    # A closed tour over a set of cities in the unit square: an antialiased
    # polyline plus a dot per city, with the legend in a black strip above the
    # map and the temperature bar below it. Used by traveling_salesman.rb.
    #
    # The state must respond to #order: the city indices in tour order.
    # `points` are the cities' [x, y] positions in 0..1.
    class TravelingSalesman < Renderer
      MARGIN = 14 # px between the map's edge and the cities
      BACKGROUND = "#0b0f1a"
      LINE_COLOR = "#38bdf8"
      DOT_COLOR = "#fbbf24"
      DOT_RADIUS = 2.2
      RULE_GAP = 4 # px of black above and below the rule between legend sections

      def initialize(points:, scale:)
        super()
        @points = points
        @scale = scale
      end

      # The tour is small, so it is kept as JSON
      def capture(_frame, state)
        file = format("%05d.json", recorder.frames.size)
        File.write(File.join(recorder.frame_dir, file), JSON.generate(state.order))
        { file: file }
      end

      # One canvas: the legend header, the map, then the temperature bar. The
      # tile border is extra pixels around the finished tile.
      def render(frame)
        order = JSON.parse(File.read(File.join(recorder.frame_dir, frame[:file])))
        sections = recorder.overlay? ? recorder.legend(frame) : []
        header = header_height(sections)
        bar = recorder.overlay? ? Overlay::TEMPERATURE_BAR_GAP + Overlay::TEMPERATURE_BAR_HEIGHT : 0
        height = header + @scale + bar
        image = File.join(recorder.frame_dir, frame[:file].sub(/\.json\z/, ".png"))
        command = ["magick", "-size", "#{@scale}x#{height}", "xc:#{BACKGROUND}", *tour_args(order, header)]
        command += legend_args(sections, header) + temperature_args(frame, sections, header) if recorder.overlay?
        system(*command, *Overlay.border, image, exception: true)
        File.basename(image)
      end

      # One shared palette from the first frame (a tangle, so rich in antialiasing shades)
      def palette_args(frames)
        [File.join(recorder.frame_dir, frames.first[:image]), "+dither", "-colors", "224", *Animation::GRAY_RAMP]
      end

      class << self
        def composite_palette_args(composite)
          [composite.mosaics.first, "+dither", "-colors", "212", *Animation::GRAY_RAMP,
           "(", *[Overlay::FRAME_COLOR, Overlay::RULE_COLOR, Overlay::DESCRIPTION_COLOR, BACKGROUND,
                  Overlay::TEMPERATURE_FILL_COLOR, Overlay::TEMPERATURE_EMPTY_COLOR].map { |c| "xc:#{c}" },
           "+append", ")"]
        end
      end

      private

      def header_height(sections)
        return 0 if sections.empty?

        lines = sections.sum(&:size)
        (2 * Overlay::PAD) + (lines * Overlay::LINE_HEIGHT) + ((sections.size - 1) * ((2 * RULE_GAP) + 1))
      end

      # The closed route and the cities, below the header
      def tour_args(order, header)
        span = @scale - (2 * MARGIN)
        screen = @points.map { |x, y| [MARGIN + (x * span), header + MARGIN + (y * span)] }
        route = (order + [order.first]).map { |city| format("%.2f,%.2f", *screen[city]) }.join(" ")
        args = ["-fill", "none", "-stroke", LINE_COLOR, "-strokewidth", "1.2", "-draw", "polyline #{route}",
                "-stroke", "none", "-fill", DOT_COLOR]
        screen.each { |x, y| args += ["-draw", format("circle %.2f,%.2f %.2f,%.2f", x, y, x + DOT_RADIUS, y)] }
        args
      end

      # A black header, labels flush left and values flush right, and a 1 px
      # rule drawn as a rectangle between the sections
      def legend_args(sections, header)
        pad = Overlay::PAD
        args = ["-fill", "black", "-stroke", "none", "-draw", "rectangle 0,0 #{@scale - 1},#{header - 1}",
                "-font", Overlay::FONT, "-pointsize", "11", "-fill", "white", "-stroke", "none"]
        y = pad
        sections.each_with_index do |rows, index|
          if index.positive?
            rule_y = y + RULE_GAP
            args += ["-fill", Overlay::RULE_COLOR, "-draw", "rectangle #{pad},#{rule_y} #{@scale - pad - 1},#{rule_y}",
                     "-fill", "white"]
            y = rule_y + 1 + RULE_GAP
          end
          rows.each do |label, value|
            args += Overlay.row(label, value, y)
            y += Overlay::LINE_HEIGHT
          end
        end
        args
      end

      # Violet fill = current / initial temperature (linear), with 0, a title
      # and the initial temperature as labels, each with a 1 px black halo
      # made of eight offset copies
      def temperature_args(frame, sections, header)
        top = header + @scale + Overlay::TEMPERATURE_BAR_GAP
        bottom = top + Overlay::TEMPERATURE_BAR_HEIGHT - 1
        start_temp = recorder.settings[:start_temp]
        filled = start_temp.zero? ? 0 : (@scale * frame[:temperature] / start_temp).round.clamp(0, @scale)
        args = ["-stroke", "none", "-fill", Overlay::TEMPERATURE_EMPTY_COLOR,
                "-draw", "rectangle 0,#{top} #{@scale - 1},#{bottom}"]
        if filled.positive?
          args += ["-fill", Overlay::TEMPERATURE_FILL_COLOR, "-draw", "rectangle 0,#{top} #{filled - 1},#{bottom}"]
        end
        args += ["-font", Overlay::FONT, "-pointsize", "11"]
        labels = [["NorthWest", Overlay::PAD, "0"], ["North", 0, "Temperature"],
                  ["NorthEast", Overlay::PAD, Overlay.initial_temperature(sections)]]
        labels.each { |gravity, x, label| args += halo_label(gravity, x, top + 2, label) }
        args
      end

      def halo_label(gravity, x, y, label)
        args = ["-gravity", gravity, "-fill", "black"]
        [-1, 0, 1].product([-1, 0, 1]).each do |dx, dy|
          args += ["-annotate", format("%+d%+d", x + dx, y + dy), label] unless dx.zero? && dy.zero?
        end
        args + ["-fill", "white", "-annotate", format("%+d%+d", x, y), label]
      end
    end
  end
end
