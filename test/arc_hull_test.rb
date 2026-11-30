require 'test_helper'

class ArcHullTest < ActiveSupport::TestCase
  def arc(x, y, radius, start_angle, end_angle)
    { x: x, y: y, radius: radius, start_angle: start_angle, end_angle: end_angle }
  end

  def lines(shape)
    shape.hull_segments.grep(ConvexHull::LineSegment)
  end

  def curves(shape)
    shape.hull_segments.grep(ConvexHull::ArcSegment)
  end

  def description(segments)
    segments.map do |s|
      if s.is_a?(ConvexHull::ArcSegment)
        [:arc, s.x, s.y, s.radius, s.start_angle.round(2), s.end_angle.round(2)]
      else
        [:line, s.from.x.round(4), s.from.y.round(4), s.to.x.round(4), s.to.y.round(4)]
      end
    end
  end

  def assert_closed(segments)
    segments.each_with_index do |segment, i|
      assert_same segments[i - 1].to, segment.from, "gap before segment #{i}"
    end
  end

  # No part of any input arc may be cut off by the outline
  def assert_nothing_cut_off(shape, arcs, tolerance = 0.002)
    outline = shape.hull_segments.flat_map do |s|
      next [[s.from.x, s.from.y]] unless s.is_a?(ConvexHull::ArcSegment)

      sweep = (s.end_angle - s.start_angle) % 360
      (0...400).map do |i|
        a = (s.start_angle + sweep * i / 400.0) * Math::PI / 180
        [s.x + s.radius * Math.cos(a), s.y + s.radius * Math.sin(a)]
      end
    end

    arcs.each do |input|
      sampled = ConvexHull::SampledArc.new(**input)
      worst = (0..90).map do |i|
        px, py = sampled.coordinates(sampled.sweep * i / 90.0)
        [distance_outside(outline, px, py), px, py]
      end
      outside, px, py = worst.max
      assert outside <= tolerance, "(#{px}, #{py}) is #{outside} outside the outline"
    end
  end

  # Zero for a point inside the polygon, otherwise its distance from the nearest edge
  def distance_outside(polygon, px, py)
    inside = false
    nearest = Float::INFINITY
    polygon.each_with_index do |(bx, by), i|
      ax, ay = polygon[i - 1]
      inside = !inside if (ay > py) != (by > py) && px < ax + (py - ay) * (bx - ax) / (by - ay)

      length_squared = (bx - ax)**2 + (by - ay)**2
      along = length_squared.zero? ? 0 : (((px - ax) * (bx - ax) + (py - ay) * (by - ay)) / length_squared).clamp(0, 1)
      nearest = [nearest, Math.hypot(px - ax - along * (bx - ax), py - ay - along * (by - ay))].min
    end
    inside ? 0 : nearest
  end

  # Notched panel with a rounded top left and a small rounded top right corner
  NOTCHED_PANEL_POINTS = [
    [4.25, 60.4375], [15.875, 60.4375], [16.0625, 60.25], [16.0625, 48.1875],
    [9.625, 39.5], [1.125, 39.5], [1.125, 57.3125]
  ]

  test "rounded corners stay arcs" do
    arcs = [arc(15.875, 60.25, 0.1875, 0.0, 90.0), arc(4.25, 57.3125, 3.125, 90.0, 180.0)]
    s = Shape.create(NOTCHED_PANEL_POINTS, arcs: arcs)

    assert_equal [
      [:line, 1.125, 39.5, 9.625, 39.5],
      [:line, 9.625, 39.5, 16.0625, 48.1875],
      [:line, 16.0625, 48.1875, 16.0625, 60.25],
      [:arc, 15.875, 60.25, 0.1875, 0.0, 90.0],
      [:line, 15.875, 60.4375, 4.25, 60.4375],
      [:arc, 4.25, 57.3125, 3.125, 90.0, 180.0],
      [:line, 1.125, 57.3125, 1.125, 39.5]
    ], description(s.hull_segments)
    assert_closed s.hull_segments
    assert_nothing_cut_off s, arcs
  end

  test "without arcs the segments join the hull points" do
    s = Shape.create(NOTCHED_PANEL_POINTS)
    assert_equal s.hull_points, s.hull_segments.map(&:from)
    assert_empty curves(s)
    assert_closed s.hull_segments
  end

  test "an inward notch with rounded inside corners is bridged" do
    points = [[0, 0], [20, 0], [20, 10], [15.0625, 10], [15, 10.0625], [15, 19.9375], [14.9375, 20], [0, 20]]
    arcs = [arc(15.0625, 10.0625, 0.0625, 180, 270), arc(14.9375, 19.9375, 0.0625, 0, 90)]
    s = Shape.create(points, arcs: arcs)

    # The lower fillet curves inwards, so it goes with the notch. The upper one is an
    # outward corner: the diagonal leaves it where it is tangent to the curve.
    curve = curves(s).fetch(0)
    assert_equal 1, curves(s).length
    assert_equal [14.9375, 19.9375, 90], [curve.x, curve.y, curve.end_angle]
    diagonal = lines(s).find { |l| l.from.x == 20 && l.from.y == 10 }
    assert_same curve.from, diagonal.to
    assert_closed s.hull_segments
    assert_nothing_cut_off s, arcs
  end

  test "an inward scoop becomes a straight line" do
    s = Shape.create([[0, 0], [20, 0], [20, 10], [15, 10], [5, 10], [0, 10]],
                     arcs: [arc(10, 10, 5, 180, 360)])

    assert_empty curves(s)
    assert_equal 4, s.hull_segments.length
  end

  test "an inward curve with only its ends on the outline is not turned into a bulge" do
    s = Shape.create([[0, 0], [10, 0], [10, 10], [0, 10]],
                     arcs: [arc(5, 10 + 100, Math.hypot(5, 100), 270 - 2.8624, 270 + 2.8624)])

    assert_empty curves(s)
  end

  test "an arched top stays an arc" do
    arcs = [arc(12, 40, 12, 0, 180)]
    s = Shape.create([[0, 0], [24, 0], [24, 40], [0, 40]], arcs: arcs)

    assert_equal [[:arc, 12, 40, 12, 0, 180]], description(curves(s))
    assert_equal 3, lines(s).length
    assert_nothing_cut_off s, arcs
  end

  test "an arc which passes through zero degrees stays an arc" do
    x = 10 * Math.cos(Math::PI / 4)
    arcs = [arc(0, 0, 10, 315, 45)]
    s = Shape.create([[-5, -x], [x, -x], [x, x], [-5, x]], arcs: arcs)

    assert_equal [[:arc, 0, 0, 10, 315, 45]], description(curves(s))
    assert_closed s.hull_segments
    assert_nothing_cut_off s, arcs
  end

  test "an arc through the lowest point is one segment" do
    arcs = [arc(10, 10, 10, 180, 360)]
    s = Shape.create([[0, 10], [0, 30], [20, 30], [20, 10]], arcs: arcs)

    assert_equal [[:arc, 10, 10, 10, 180, 360]], description(curves(s))
    assert_closed s.hull_segments
  end

  test "an arc partly on the outline is trimmed where the outline leaves it" do
    # A diagonal from (30, 0) touches the circle part of the way round its top right quarter
    arcs = [arc(10, 10, 10, 0, 90)]
    s = Shape.create([[0, 0], [30, 0], [20, 10], [10, 20], [0, 20]], arcs: arcs)

    curve = curves(s).fetch(0)
    assert_equal 90, curve.end_angle
    # The tangent from (30, 0) meets the circle at 36.87 degrees
    assert_in_delta 36.87, curve.start_angle, 1.0
    assert_closed s.hull_segments
    assert_nothing_cut_off s, arcs
  end

  test "corners with every size of radius leave no stray segments" do
    [0.03125, 0.0625, 0.125, 0.5, 1, 6, 48, 200].each do |r|
      w, h = 500.123, 450.456
      points = [[r, 0], [w - r, 0], [w, r], [w, h - r], [w - r, h], [r, h], [0, h - r], [0, r]]
      arcs = [arc(r, r, r, 180, 270), arc(w - r, r, r, 270, 0),
              arc(w - r, h - r, r, 0, 90), arc(r, h - r, r, 90, 180)]
      s = Shape.create(points, arcs: arcs)

      assert_equal 4, curves(s).length, "radius #{r}"
      assert_equal 4, lines(s).length, "radius #{r}"
      curves(s).each { |c| assert_in_delta 90, (c.end_angle - c.start_angle) % 360, 1e-6, "radius #{r}" }
      assert_closed s.hull_segments
    end
  end

  test "line ends which are slightly off the arc are joined to it" do
    points = [[4.2503, 20.0], [20, 20], [20, 0], [0, 0], [0.0002, 15.7498]]
    s = Shape.create(points, arcs: [arc(4.25, 15.75, 4.25, 90, 180)])

    assert_equal 1, curves(s).length
    assert_equal 4, lines(s).length
    assert_closed s.hull_segments
  end

  test "a circle made of two arcs" do
    arcs = [arc(0, 0, 5, 0, 180), arc(0, 0, 5, 180, 0)]
    s = Shape.create([], arcs: arcs)

    assert_empty lines(s)
    assert_equal 2, curves(s).length
    assert_closed s.hull_segments
    assert_nothing_cut_off s, arcs
  end

  test "a whole circle given as one arc" do
    arcs = [arc(0, 0, 5, 0, 360)]
    s = Shape.create([], arcs: arcs)

    assert_empty lines(s)
    assert_in_delta 360, curves(s).sum { |c| (c.end_angle - c.start_angle) % 360 }, 1e-6
    assert_closed s.hull_segments
    assert_nothing_cut_off s, arcs
  end

  # Points which should be collinear often differ in the last few decimal places
  test "floating point noise along an edge doesn't upset the scan" do
    points = [[42.50000000000005, 70.5000000000003], [-0.2500000000000059, 70.49999999999991],
              [42.50000000000207, -0.2500000000023604], [-0.250000000000018, -0.2499999999995407],
              [42.50000000000024, 63.69167130661258], [42.50000000000188, 6.558328693385067],
              [6.558328693386963, -0.24999999999998956], [35.69167130661486, -0.25000000000190914]]
    corners = Shape.create(points).hull_points.map { |p| [p.x.round(2), p.y.round(2)] }

    assert_equal [[-0.25, -0.25], [42.5, -0.25], [42.5, 70.5], [-0.25, 70.5]], corners
  end

  # Compares the scan with the definition of a hull: no point is outside any edge
  test "no point is left outside the hull of random shapes" do
    random = Random.new(1)
    300.times do |run|
      arcs = Array.new(random.rand(1..5)) do
        arc(random.rand(-20.0..20.0), random.rand(-20.0..20.0), [0.0625, 0.5, 3, 25, 90].sample(random: random),
            random.rand(0.0..360.0), random.rand(0.0..360.0))
      end
      points = Array.new(random.rand(0..6)) { [random.rand(-30.0..30.0).round(4), random.rand(-30.0..30.0).round(4)] }
      s = Shape.create(points, arcs: arcs)
      ring = s.hull_points

      furthest = s.points.map do |point|
        ring.each_with_index.map do |to, i|
          from = ring[i - 1]
          length = Math.hypot(to.x - from.x, to.y - from.y)
          # The direction of a tiny edge is mostly rounding error
          next 0 if length < 0.01
          ((point.x - from.x) * (to.y - from.y) - (point.y - from.y) * (to.x - from.x)) / length
        end.max
      end.max
      assert furthest <= 0.0001, "run #{run}: a point is #{furthest} outside the hull"
      segments = s.hull_segments
      assert_closed segments
      assert_nothing_cut_off s, arcs, 0.005 if run % 10 == 0
    end
  end
end
