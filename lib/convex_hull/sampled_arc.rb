module ConvexHull
  # An input arc. Positions along it are measured as offsets: degrees
  # counterclockwise from start_angle.
  class SampledArc
    # The points handed to the Graham scan are at most MAX_STEP degrees apart, and
    # closer on a large radius, so that the arc stays within MAX_BULGE of the straight
    # line between two of them. This also limits the error where the hull leaves an arc.
    MAX_STEP = 1.0
    MIN_STEP = 0.1
    MAX_BULGE = 0.0005

    attr_reader :x, :y, :radius, :start_angle, :end_angle, :sweep

    def initialize(x:, y:, radius:, start_angle:, end_angle:)
      @x = x
      @y = y
      @radius = radius
      @start_angle = start_angle
      @end_angle = end_angle
      @sweep = (end_angle - start_angle) % 360.0
      # Equal start and end angles describe a full circle
      @sweep = 360.0 if @sweep < 1e-9
    end

    def full_circle?
      @sweep >= 360.0 - 1e-9
    end

    # Offsets of the sample points, including both ends
    def offsets
      count = (sweep / step).ceil
      (0..count).map { |i| i == count ? sweep : sweep * i / count }
    end

    def step
      return MAX_STEP if radius <= MAX_BULGE

      degrees = 2 * Math.acos(1 - MAX_BULGE / radius) * 180 / Math::PI
      degrees.clamp(MIN_STEP, MAX_STEP)
    end

    def coordinates(offset)
      radians = (start_angle + offset) * Math::PI / 180
      [x + radius * Math.cos(radians), y + radius * Math.sin(radians)]
    end

    def angle_at(offset)
      return start_angle if offset == 0
      return end_angle if offset == sweep
      (start_angle + offset) % 360.0
    end
  end
end
