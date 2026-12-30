extends Control
## Original stroked UI glyphs. All points are given in a 24 × 24 square.
## Drawn at the target DPI, with no dependency on an operating system icon font.

var glyph := ""
var tint := Color.WHITE
var line_weight := 1.75

const STROKES := {
	"overview": [[3, 10, 3, 4, 10, 4, 10, 10, 3, 10], [14, 4, 21, 4, 21, 10, 14, 10, 14, 4], [3, 14, 10, 14, 10, 20, 3, 20, 3, 14], [14, 14, 21, 14, 21, 20, 14, 20, 14, 14]],
	"school": [[1, 10, 6, 10, 6, 21, 2, 21, 2, 10], [23, 10, 18, 10, 18, 21, 22, 21, 22, 10], [4, 8, 12, 2, 20, 8], [6, 7, 6, 21, 18, 21, 18, 7], [10, 21, 10, 15, 14, 15, 14, 21]],
	"player": [[7, 21, 7, 17], [17, 21, 17, 17], [4, 21, 4, 18, 5, 15, 8, 13, 16, 13, 19, 15, 20, 18, 20, 21]],
	"teleport": [[3, 6, 21, 3, 15, 21, 11, 12, 3, 6], [11, 12, 21, 3]],
	"time": [[12, 6, 12, 12, 16, 14]],
	"lighting": [[12, 1, 12, 4], [12, 20, 12, 23], [1, 12, 4, 12], [20, 12, 23, 12], [4, 4, 6, 6], [18, 18, 20, 20], [4, 20, 6, 18], [18, 6, 20, 4]],
	"interaction": [[8, 12, 8, 6, 9, 5, 11, 5, 12, 6, 12, 12], [12, 9, 15, 9, 16, 10, 16, 13], [16, 11, 19, 11, 20, 13, 20, 18, 18, 22, 10, 22, 3, 15, 3, 14, 5, 13, 8, 15, 8, 12], [5, 8, 5, 5, 7, 2, 10, 1, 13, 2, 15, 5, 15, 6]],
	"rendering": [[2, 4, 22, 4, 22, 17, 2, 17, 2, 4], [12, 17, 12, 21], [7, 21, 17, 21]],
	"inspector": [[12, 1, 22, 6, 22, 18, 12, 23, 2, 18, 2, 6, 12, 1], [2, 6, 12, 11, 22, 6], [12, 11, 12, 23], [7, 3.5, 17, 8.5]],
	"audio": [[2, 9, 6, 9, 12, 4, 12, 20, 6, 15, 2, 15, 2, 9], [16, 9, 17.5, 11, 17.5, 13, 16, 15], [19, 5, 21, 8, 22, 12, 21, 16, 19, 19]],
	"avatar": [[3,8,3,3,8,3],[16,3,21,3,21,8],[3,16,3,21,8,21],[16,21,21,21,21,16],[7,17,9,14,15,14,17,17]],
	"matching": [[3,18,8,9,13,15,21,5],[16,5,21,5,21,10]],
	"motion": [[2, 12, 6, 12, 9, 4, 14, 20, 17, 12, 22, 12]],
	"photo": [[2, 7, 7, 7, 9, 4, 15, 4, 17, 7, 22, 7, 22, 20, 2, 20, 2, 7]],
	"check": [[4, 13, 9, 18, 20, 6]],
	"left": [[15, 5, 8, 12, 15, 19]],
	"right": [[9, 5, 16, 12, 9, 19]],
	"down": [[5, 9, 12, 16, 19, 9]],
	"up": [[5, 15, 12, 8, 19, 15]],
	"go": [[3, 12, 21, 12], [14, 5, 21, 12, 14, 19]],
	"back": [[3, 12, 21, 12], [10, 5, 3, 12, 10, 19]],
	"close": [[6, 6, 18, 18], [6, 18, 18, 6]],
	"search": [[15, 15, 21, 21]],
	"plus": [[4, 12, 20, 12], [12, 4, 12, 20]],
	"minus": [[4, 12, 20, 12]],
	"about": [[12, 11, 12, 17]],
	"language": [[2, 12, 22, 12], [12, 2, 8.5, 7, 8, 12, 8.5, 17, 12, 22, 15.5, 17, 16, 12, 15.5, 7, 12, 2]],
	"quit": [[4, 4, 4, 21, 13, 21, 13, 18], [4, 4, 13, 4, 13, 7], [9, 12.5, 22, 12.5], [18, 8.5, 22, 12.5, 18, 16.5]],
	"reset": [[3, 3, 3, 9, 9, 9]],
	"resume": [[6, 3, 20, 12, 6, 21, 6, 3]],
	"controls": [[2, 7, 22, 7], [2, 17, 22, 17]],
	"gate": [[2, 21, 2, 7, 5, 7, 5, 21, 2, 21], [19, 21, 19, 7, 22, 7, 22, 21, 19, 21], [5, 10, 10, 8, 10, 20, 5, 20], [14, 8, 19, 10, 19, 20, 14, 20, 14, 8], [5, 6, 12, 2, 19, 6]],
	"bookmark": [[5, 3, 19, 3, 19, 22, 12, 17, 5, 22, 5, 3]],
	"edit": [[3, 21, 4, 15, 17, 2, 22, 7, 9, 20, 3, 21], [14, 5, 19, 10], [4, 15, 9, 20]],
	"delete": [[3, 6, 21, 6], [9, 6, 9, 3, 15, 3, 15, 6], [5, 6, 6, 21, 18, 21, 19, 6], [10, 10, 10, 17], [14, 10, 14, 17]],
	"copy": [[8, 8, 21, 8, 21, 21, 8, 21, 8, 8], [4, 16, 3, 16, 3, 3, 16, 3, 16, 4]],
	"pause": [[8, 5, 8, 19], [16, 5, 16, 19]],
	"pin": [[5, 9, 5.5, 13, 12, 22, 18.5, 13, 19, 9]],
	"fog": [[4, 6, 19, 6], [2, 10, 16, 10], [8, 14, 22, 14], [4, 18, 18, 18]],
	"night": [[17, 18, 13, 16, 9, 12, 8, 8, 9, 4]],
	"focus": [[3, 9, 3, 3, 9, 3], [15, 3, 21, 3, 21, 9], [3, 15, 3, 21, 9, 21], [21, 15, 21, 21, 15, 21]],
}

func _init(id := "", color := Color.WHITE, dimension := 20.0) -> void:
	glyph = id
	tint = color
	custom_minimum_size = Vector2.ONE * dimension
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER


func _draw() -> void:
	var d := minf(size.x, size.y)
	draw_set_transform((size - Vector2.ONE * d) * 0.5, 0, Vector2.ONE * (d / 24.0))
	for path in STROKES.get(glyph, []):
		var points := PackedVector2Array()
		for index in range(0, path.size(), 2):
			points.append(Vector2(path[index], path[index + 1]))
		draw_polyline(points, tint, line_weight, true)
		for point in points:
			draw_circle(point, line_weight * 0.5, tint, true, -1, true)
	match glyph:
		"overview":
			pass
		"school":
			_ring(12, 9, 1.7)
		"pin":
			draw_arc(Vector2(12, 9), 7, PI, 2 * PI, 24, tint, line_weight, true)
			_ring(12, 9, 2)
		"avatar":
			_ring(12,9,3)
		"player":
			_ring(12, 6, 4)
		"time", "language", "about":
			_ring(12, 12, 9.5)
			if glyph == "about":
				draw_circle(Vector2(12, 7.5), 1.25, tint, true, -1, true)
		"search":
			_ring(10, 10, 6.8)
		"lighting":
			_ring(12, 12, 5.3)
		"photo":
			_ring(12, 13, 4)
		"controls":
			for p in [Vector2(8, 7), Vector2(16, 17)]:
				draw_circle(p, 3, tint, true, -1, true)
		"reset":
			draw_arc(Vector2(12, 12), 9, PI * 1.13, PI * 2.84, 38, tint, line_weight, true)
		"focus":
			_ring(12, 12, 3)
		"weather", "drizzle", "rain", "shower", "cloudy", "after":
			if glyph in ["cloudy", "after"]:
				draw_arc(Vector2(7, 8), 4.5, PI * 0.81, PI * 1.95, 20, tint, line_weight, true)
			var y := 16.0 if glyph in ["drizzle", "rain", "shower"] else 19.0
			draw_line(Vector2(6, y), Vector2(18, y), tint, line_weight, true)
			draw_arc(Vector2(6, y - 4), 4, PI / 2, PI * 1.48, 20, tint, line_weight, true)
			draw_arc(Vector2(12, y - 8), 6.4, PI * 0.98, PI * 2.03, 24, tint, line_weight, true)
			draw_arc(Vector2(18, y - 4), 4, -PI / 2, PI / 2, 20, tint, line_weight, true)
			if y < 18.0:
				var count := 1 if glyph == "drizzle" else (2 if glyph == "rain" else 3)
				for i in count:
					var x := 12 + (i - (count - 1) * 0.5) * 5
					draw_line(Vector2(x, 18.5), Vector2(x - 1.5, 22), tint, line_weight, true)
		"night":
			draw_arc(Vector2(12, 12), 8.5, PI * 0.24, PI * 1.39, 30, tint, line_weight, true)
			_star(Vector2(16, 7), 4, tint, 0.1)
		"star":
			_star(Vector2(12, 12), 11, tint, 0.16)
		"mark":
			draw_arc(Vector2(12, 12), 9.0, 2.25, 4.88, 36, Color(tint, 0.64), 1.1, true)
			draw_arc(Vector2(12, 12), 9.0, -0.64, 1.75, 32, Color(tint, 0.64), 1.1, true)
			_star(Vector2(11, 11.5), 9.5, tint, 0.16)
			_star(Vector2(19, 4), 3.25, Color("ffd784"), 0.2)
			_star(Vector2(4, 20), 2.6, Color("ff86b4"), 0.2)


func _ring(x: float, y: float, radius: float) -> void:
	draw_circle(Vector2(x, y), radius, tint, false, line_weight, true)


func _star(center: Vector2, radius: float, color: Color, tilt: float) -> void:
	var star := PackedVector2Array()
	for n in 8:
		var r := radius if n % 2 == 0 else radius * 0.33
		star.append(center + Vector2.UP.rotated(n * PI / 4 + tilt) * r)
	draw_colored_polygon(star, color)
	star.append(star[0])
	draw_polyline(star, color, 0.65, true)
