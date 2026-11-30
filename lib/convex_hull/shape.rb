# Find 2D convex hull using Graham scan.
# nrnickolov@yahoo.com
# https://en.wikipedia.org/wiki/Graham_scan

class Shape
  include ActiveModel::Model

  # An arc point this close to a given point, or to the end of an arc, is the same point
  JOIN_TOLERANCE = 0.001

  # A hull edge follows an arc only if its ends are this close together on it (degrees).
  # More than one sample step, because rounding can drop samples from very small arcs.
  MAX_ARC_GAP = 10.0

  # The scan works on coordinates rounded to 5 decimal places and held as whole
  # numbers, so that sorting and turn tests are exact and agree with each other
  SCAN_SCALE = 100_000


  # An array of points containing all given points
  attr_accessor :points
  attr_accessor :norm_points

  # An array of points containing the points being scanned
  # At the end of execution, it holds the final result
  attr_accessor :hull_points

  # The ConvexHull::SampledArc objects given to create
  attr_accessor :arcs

  # points - an array of [x, y]
  # arcs   - an array of {x:, y:, radius:, start_angle:, end_angle:}, where (x, y) is
  #          the centre and the arc runs counterclockwise between the angles, in degrees
  def self.create(points, arcs: [])
    #s = Shape.new(points: points.uniq.map { |p| Point.new(x: p[0].round(5), y: p[1].round(5)) })
    s = Shape.new(points: points.uniq.map { |p| Point.new(x: p[0], y: p[1]) })
    s.add_arcs(arcs)
    s.sort_points
    s
  end

  # Adds points along each arc, so the scan can see the curve.
  # Must be called before the points are sorted.
  def add_arcs(arcs)
    @arcs = arcs.map { |arc| ConvexHull::SampledArc.new(**arc) }
    return if @arcs.empty?

    anchors = @points.dup

    # The ends of the arcs first, so that the samples next to them can join them
    @arcs.each_with_index do |arc, index|
      [0, arc.sweep].each do |offset|
        x, y = arc.coordinates(offset)
        point = point_near(anchors, x, y)
        if point.nil?
          point = Point.new(x: x, y: y)
          anchors << point
          @points << point
        end
        point.add_arc_position(index, offset)
      end
    end

    @arcs.each_with_index do |arc, index|
      arc.offsets[1..-2].each do |offset|
        x, y = arc.coordinates(offset)
        point = point_near(anchors, x, y)
        if point.nil?
          point = Point.new(x: x, y: y)
          @points << point
        end
        point.add_arc_position(index, offset)
      end
    end
  end

  # The edges of the hull, counterclockwise, as ConvexHull::LineSegment
  # and ConvexHull::ArcSegment
  def hull_segments
    ring = hull_points
    pieces = ring.each_with_index.map do |from, i|
      to = ring[(i + 1) % ring.length]
      arc_piece(from, to) || { from: from, to: to }
    end

    join_arc_pieces(pieces).map { |piece| build_segment(piece) }
  end

  # Sort the points in increasing order of the angle they and lowest_yx_coordinate point make with the x-axis
  def sort_points
    @points = @points - [lowest_yx_coordinate]
    @points = @points.sort_by { |p| [p.angle(lowest_yx_coordinate), p.x, -p.y] }
    @points.unshift lowest_yx_coordinate
  end

  def hull_points
    convex_hull if !defined?(@hull_points) or @hull_points.nil?
    @hull_points[0..-2]
  end

  # The algorithm starts scanning with the point with the lowest y-coordinate
  # If more than one point has the lowest y-coordinate, the one with the lowest x-coordinate is selected 
  def lowest_yx_coordinate
    calc_lowest_yx_coordinate if !defined?(@lowest_yx_coordinate) or @lowest_yx_coordinate.nil?
    @lowest_yx_coordinate
  end

  def right_turn?(p1, p2, p3)
    !hull_point?(p1, p2, p3)
  end

  def left_turn?(p1, p2, p3)
    hull_point?(p1, p2, p3)
  end

  def furthest_colinear_x
    furthest_colinear_x = lowest_yx_coordinate
    @points.each do |point|
      if point.x == lowest_yx_coordinate.x
        if point.y > furthest_colinear_x.y
          furthest_colinear_x = point
        end
      end
    end
    furthest_colinear_x
  end

  private

  def point_near(points, x, y)
    points.find { |p| Math.hypot(p.x - x, p.y - y) <= JOIN_TOLERANCE }
  end

  # Describes the hull edge as part of an arc, or returns nil if it is a straight edge.
  # The hull runs counterclockwise, like the arcs, so an arc which bulges outwards is
  # followed forwards. One which curves inwards is not, and stays a straight edge.
  def arc_piece(from, to)
    (from.arc_positions.keys & to.arc_positions.keys).each do |index|
      arc = arcs[index]
      steps = from.arc_positions[index].product(to.arc_positions[index]).filter_map do |a, b|
        gap = b - a
        gap %= 360.0 if arc.full_circle?
        [a, b, gap] if gap > 0 && gap <= MAX_ARC_GAP
      end
      next if steps.empty?

      # A joined point can stand for several positions. Take the widest step.
      a, b, gap = steps.max_by { |step| step[2] }
      return { from: from, to: to, arc: index, start: a, finish: b, sweep: gap }
    end
    nil
  end

  # Joins consecutive pieces of the same arc, including across the start of the ring
  def join_arc_pieces(pieces)
    joined = []
    pieces.each do |piece|
      if same_arc?(joined.last, piece)
        joined[-1] = join_two(joined.last, piece)
      else
        joined << piece
      end
    end

    if joined.length > 1 && same_arc?(joined.last, joined.first)
      joined[0] = join_two(joined.pop, joined.first)
    end
    joined
  end

  # A whole circle is left in two parts, so that no arc starts where it ends
  def same_arc?(first, second)
    !first.nil? && !first[:arc].nil? && first[:arc] == second[:arc] &&
      first[:sweep] + second[:sweep] < 360.0 - 1e-6
  end

  def join_two(first, second)
    first.merge(to: second[:to], finish: second[:finish], sweep: first[:sweep] + second[:sweep])
  end

  def build_segment(piece)
    return ConvexHull::LineSegment.new(from: piece[:from], to: piece[:to]) if piece[:arc].nil?

    arc = arcs[piece[:arc]]
    ConvexHull::ArcSegment.new(x: arc.x, y: arc.y, radius: arc.radius,
                               start_angle: arc.angle_at(piece[:start]), end_angle: arc.angle_at(piece[:finish]),
                               from: piece[:from], to: piece[:to])
  end

  # Returns true if the points make a left turn
  # For more info: https://en.wikipedia.org/wiki/Graham_scan
  def hull_point?(p1, p2, p3)
    (p2.x.round(5) - p1.x.round(5))*(p3.y.round(5) - p1.y.round(5)) - (p2.y.round(5) - p1.y.round(5))*(p3.x.round(5) - p1.x.round(5)) > 0
  end

  # When called, starts the loop to check each point
  def convex_hull
    # Not used by the scan. Kept for readers of norm_points.
    @norm_points = normalized_points
    @norm_points << @norm_points[0]

    vertices = scan_vertices
    pivot = vertices.min_by { |x, y, _| [y, x] }
    others = vertices.reject { |vertex| vertex.equal?(pivot) }

    # Every point is level with the pivot or above it, so the sign of the cross
    # product orders them by angle. Points on the same ray go nearest first.
    others.sort! do |a, b|
      turn = cross(pivot, a, b)
      turn.zero? ? distance_squared(pivot, a) <=> distance_squared(pivot, b) : 0 <=> turn
    end

    stack = [pivot]
    others.each do |vertex|
      # Drop points which don't make a left turn, because they aren't corners of the hull
      stack.pop while stack.length > 1 && cross(stack[-2], stack[-1], vertex) <= 0
      stack << vertex
    end

    # Points which are all in one line have no hull
    stack = [pivot] if stack.length < 3

    # hull_points expects the first point to be repeated at the end
    @hull_points = (stack + [pivot]).map(&:last)
  end

  # [x, y, point] with whole number coordinates. Points which round to the same
  # place become one, which keeps all of their positions on the arcs.
  def scan_vertices
    vertices = {}
    @points.each do |point|
      key = [(point.x * SCAN_SCALE).round, (point.y * SCAN_SCALE).round]
      if vertices.key?(key)
        vertices[key].last.add_arc_positions(point)
      else
        vertices[key] = [*key, point]
      end
    end
    vertices.values
  end

  # Positive when o, a, b make a left turn
  def cross(o, a, b)
    (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])
  end

  def distance_squared(a, b)
    (b[0] - a[0])**2 + (b[1] - a[1])**2
  end

  # The points in angle order, keeping only the furthest of those directly above the
  # lowest_yx_coordinate
  def normalized_points
    points = []
    @points.each do |point|
      if point.x != lowest_yx_coordinate.x
        points << point 
      end
    end
    points << furthest_colinear_x 
    points = points.sort_by { |p| [p.angle(lowest_yx_coordinate), p.x, -p.y] }
    points.unshift lowest_yx_coordinate
  end

  def calc_lowest_yx_coordinate
    @points.each do |point|
      set_lowest_yx_coordinate(point)
    end
  end

  def set_lowest_yx_coordinate(point)
    @lowest_yx_coordinate = point if !defined?(@lowest_yx_coordinate) or @lowest_yx_coordinate.nil?
    @lowest_yx_coordinate = point if ([@lowest_yx_coordinate.y, @lowest_yx_coordinate.x] <=> [point.y, point.x]) == 1
  end

end
