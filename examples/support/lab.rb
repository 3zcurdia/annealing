# frozen_string_literal: true

module Examples
  # sRGB to CIELAB, so color distances follow what the eye sees
  module Lab
    EPSILON = 216 / 24_389.0
    KAPPA = 24_389 / 27.0

    module_function

    # sRGB (0..255) -> CIELAB (D65)
    def from_rgb(red, green, blue)
      r, g, b = [red, green, blue].map do |channel|
        c = channel / 255.0
        c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055)**2.4
      end
      x = ((0.4124564 * r) + (0.3575761 * g) + (0.1804375 * b)) / 0.95047
      y = (0.2126729 * r) + (0.7151522 * g) + (0.0721750 * b)
      z = ((0.0193339 * r) + (0.1191920 * g) + (0.9503041 * b)) / 1.08883
      fx, fy, fz = [x, y, z].map { |t| t > EPSILON ? Math.cbrt(t) : ((KAPPA * t) + 16) / 116 }
      [(116 * fy) - 16, 500 * (fx - fy), 200 * (fy - fz)]
    end
  end
end
