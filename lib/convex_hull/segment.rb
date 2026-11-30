module ConvexHull
  # A straight edge of the hull, from one Point to the next.
  LineSegment = Struct.new(:from, :to, keyword_init: true)

  # A curved edge of the hull. It runs counterclockwise around the centre (x, y),
  # from start_angle to end_angle (degrees). from and to are its end Points.
  ArcSegment = Struct.new(:x, :y, :radius, :start_angle, :end_angle, :from, :to, keyword_init: true)
end
