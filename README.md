# ConvexHull test
Plugin to find convex hull

gem 'convex_hull', git: 'https://github.com/nnikolov/ConvexHull.git'

## Usage

```ruby
Shape.create([[0, 0], [10, 0], [10, 10], [0, 10]]).hull_points
```

Arcs can be included. Each one runs counterclockwise around its centre, with angles in degrees.
`hull_segments` returns the edges of the hull as `ConvexHull::LineSegment` and
`ConvexHull::ArcSegment`, so a curve which is on the hull stays a curve. A curve which
bends inwards is bridged by a straight line.

```ruby
shape = Shape.create([[0, 0], [10, 0], [10, 8], [0, 8]],
                     arcs: [{ x: 2, y: 8, radius: 2, start_angle: 90, end_angle: 180 }])
shape.hull_segments
```

An arc which is only partly on the hull is trimmed to within a degree or less of where
the hull leaves it. With arcs, `hull_points` includes points sampled along them.
