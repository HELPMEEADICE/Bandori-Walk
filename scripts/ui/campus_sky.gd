extends Control
## Vector plate for the loading page, menu backdrop and lightweight HUD marks.
## Architectural motifs are illustrative, never substituted for the playable view.

const Ink = preload("res://scripts/ui/ink.gd")
var kind := ""
var school := ""
var progress := 0.0
var active := false
var pulse := 0.0
var factor := 1.0


func _init(id: String, ui_scale := 1.0) -> void:
	kind = id
	factor = ui_scale
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(kind == "load" and not OS.has_feature("web"))


func _process(delta: float) -> void:
	if OS.has_feature("web"):return
	pulse = fmod(pulse + delta, 25.0)
	queue_redraw()


func _draw() -> void:
	var w := size.x
	var h := size.y
	if w <= 0.0 or h <= 0.0:
		return
	match kind:
		"grid":
			for r in [1.0 / 3.0, 2.0 / 3.0]:
				draw_line(Vector2(w * r, 0), Vector2(w * r, h), Color(0, 0, 0, 0.23), 3.0)
				draw_line(Vector2(0, h * r), Vector2(w, h * r), Color(0, 0, 0, 0.23), 3.0)
				draw_line(Vector2(w * r, 0), Vector2(w * r, h), Color(1, 1, 1, 0.48), 1.0)
				draw_line(Vector2(0, h * r), Vector2(w, h * r), Color(1, 1, 1, 0.48), 1.0)
		"reticle":
			var center := size * 0.5
			var r := (3.0 if active else 2.25) * factor
			draw_circle(center, r + factor, Color(0.04, 0.05, 0.1, 0.74), true, -1, true)
			draw_circle(center, r, Ink.MINT if active else Ink.TEXT, true, -1, true)
			if active:
				draw_circle(center, 8.0 * factor, Color(0, 0, 0, 0.48), false, 2.5 * factor, true)
				draw_circle(center, 8.0 * factor, Color(1, 1, 1, 0.84), false, 1.2 * factor, true)
		"shade":
			_gradient(Rect2(Vector2.ZERO, size), Color("081124b8"), Color("0811241f"), true)
		"ribbon":
			var accent := Ink.accent(school)
			var center := Vector2(w * 0.62, h * 0.54)
			for n in 3:
				draw_arc(center, h * (0.25 + n * 0.16), -2.7, -0.26, 65, Color(accent, 0.19), factor, true)
			_star(Vector2(w * 0.78, h * 0.26), 6.5 * factor, Ink.GOLD, 0.23)
			_star(Vector2(w * 0.64, h * 0.61), 12 * factor, accent, 0.16)
			_star(Vector2(w * 0.47, h * 0.8), 4 * factor, Ink.ROSE, -0.08)
		"load":
			_load_scene(w, h)


func _gradient(rect: Rect2, a: Color, b: Color, horizontal := false) -> void:
	var tl := rect.position
	var br := rect.end
	var colors := PackedColorArray([a, b, b, a] if horizontal else [a, a, b, b])
	draw_polygon(PackedVector2Array([tl, Vector2(br.x, tl.y), br, Vector2(tl.x, br.y)]), colors)


func _star(center: Vector2, radius: float, color: Color, tilt := 0.16) -> void:
	var star := PackedVector2Array()
	for n in 8:
		var r := radius if n % 2 == 0 else radius * 0.31
		star.append(center + Vector2.UP.rotated(n * PI / 4 + tilt) * r)
	draw_colored_polygon(star, color)
	star.append(star[0])
	draw_polyline(star, color, 0.7, true)


func _load_scene(w: float, h: float) -> void:
	var accent := Ink.accent(school)
	var rng := RandomNumberGenerator.new()
	rng.seed = 307
	var u := minf(h / 760.0, w / 1260.0)
	var horizon := h * 0.80
	_gradient(Rect2(0, 0, w, horizon), Color("0b1328"), Color("26365b").lerp(accent, 0.24))
	if OS.has_feature("web"):
		draw_rect(Rect2(0,horizon,w,h-horizon),Ink.INK)
		draw_set_transform(Vector2(w*.5,horizon),0.,Vector2.ONE*u)
		var floors:=5 if school=="HANEOKA" else (3 if school=="TSUKINOMORI" else 4)
		draw_rect(Rect2(-252,-28*floors,504,28*floors),Ink.INK)
		for floor_id in floors:
			for col in 18:
				var lit:=rng.randf()<.2
				draw_rect(Rect2(-244+col*27,-24-28*floor_id,20,16),accent.lerp(Ink.GOLD,.5) if lit else Color("293e61"))
		draw_rect(Rect2(-42,-28*floors-14,84,28*floors+14),Ink.GLASS)
		draw_rect(Rect2(-17,-39,34,39),Ink.INK)
		return
	_gradient(Rect2(0, h * 0.48, w, h * 0.32), Color(1, 0.65, 0.58, 0), Color(accent.lerp(Ink.GOLD, 0.42), 0.7))
	draw_rect(Rect2(0, horizon - 1, w, h - horizon + 1), Ink.INK)
	for i in 120:
		var p := Vector2(rng.randf() * w, rng.randf_range(0.0, h * 0.62))
		if absf(p.x - w * 0.5) < u * 350 and p.y > h * 0.22 and p.y < h * 0.45:
			continue
		var shimmer := clampf(0.48 + 0.26 * sin(pulse * 1.1 + i), 0.08, 0.75)
		var radius := rng.randf_range(0.4, 1.25) * u
		if i % 19 == 0:
			_star(p, u * 3.4, Color(Ink.GOLD, shimmer))
		else:
			draw_circle(p, radius, Color(Ink.TEXT, shimmer), true, -1, true)
	for n in 3:
		var center := Vector2(w * (0.31 + n * 0.18), h * (1.55 + n * 0.12))
		var radius := h * (1.39 + n * 0.10)
		draw_arc(center, radius, -2.39, -0.66, 220, Color(Ink.TEXT, 0.12), u, true)
	var hub := Vector2(w * 0.5, h * 0.174)
	_star(hub, 17.0 * u, accent, 0.12 + 0.08 * sin(pulse))
	_star(hub + Vector2(19, -10) * u, 5.0 * u, Ink.GOLD)
	_star(hub + Vector2(-19, 11) * u, 3.8 * u, Ink.ROSE)
	for layer in 2:
		var y := h * (0.745 + 0.02 * layer)
		var x := -10.0
		var shade := Color("425577").lerp(Ink.INK, 0.3 + 0.3 * layer)
		var ridge := PackedVector2Array([Vector2(0, horizon)])
		while x < w + u * 140:
			var peak := y - u * rng.randf_range(0, 58)
			ridge.append(Vector2(x, peak))
			x += rng.randf_range(55, 140) * u
		ridge.append(Vector2(w, horizon))
		draw_colored_polygon(ridge, shade)
		for tree in range(44):
			var t := rng.randf() * w
			var r := rng.randf_range(12.0, 34.0) * u
			draw_circle(Vector2(t, y - r * 0.6), r, shade, true, -1, true)
	draw_set_transform(Vector2(w / 2, horizon), 0, Vector2.ONE * u)
	_school(school, accent, rng)
	draw_set_transform(Vector2.ZERO, 0, Vector2.ONE)
	var bar := Rect2(w * 0.5 - 242 * u, h * 0.891, 484 * u, 2.0 * u)
	draw_rect(bar, Color(Ink.TEXT, 0.19))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * progress, bar.size.y)), accent)
	var tip := bar.position + Vector2(bar.size.x * progress, 0.5 * bar.size.y)
	_star(tip, u * (5.5 + sin(4 * pulse) * 0.6), accent)


func _school(id: String, accent: Color, rng: RandomNumberGenerator) -> void:
	var body := Color("1b2945")
	var dark := Ink.INK
	var rear := Color("2b3d5f")
	var windows := Color(accent.lerp(Ink.GOLD, 0.5), 0.84)
	var floors := 5 if id == "HANEOKA" else (3 if id == "TSUKINOMORI" else 4)
	var top := -floors * 27.0
	draw_rect(Rect2(-233, top, 466, -top + 1), body)
	draw_rect(Rect2(-243, top - 4, 486, 4), dark)
	if id == "TSUKINOMORI":
		var roof := PackedVector2Array([Vector2(-245, top - 4), Vector2(-218, top - 29), Vector2(218, top - 29), Vector2(245, top - 4)])
		draw_colored_polygon(roof, rear)
	else:
		draw_rect(Rect2(-175, top - 16, 42, 12), rear)
		draw_line(Vector2(-150, top - 16), Vector2(-150, top - 27), rear, 2.0)
		draw_rect(Rect2(101, top - 14, 60, 10), rear)
	for level in floors:
		var base := -27.0 * level
		draw_rect(Rect2(-233, base - 3, 466, 3), dark)
		for col in 18:
			var x := -221.0 + col * 25.0
			var color := windows if rng.randf() < 0.18 else rear
			if id == "TSUKINOMORI":
				draw_circle(Vector2(x + 7.0, base - 16), 6.7, color)
				draw_rect(Rect2(x + 0.3, base - 16, 13.4, 11), color)
			else:
				draw_rect(Rect2(x, base - 22, 18, 15), color)
			draw_line(Vector2(x + 8, base - 22), Vector2(x + 8, base - 6), body, 1.4)
			draw_line(Vector2(x, base - 17), Vector2(x + 19, base - 17), body, 1.2)
	if id == "TSUKINOMORI":
		draw_colored_polygon(PackedVector2Array([Vector2(-63, top - 3), Vector2(0, top - 57), Vector2(63, top - 3)]), dark)
		draw_circle(Vector2(0, top - 24), 10, rear)
		draw_circle(Vector2(0, top - 24), 6, windows)
		for r in [54.0, 60.0]:
			draw_arc(Vector2(0, -36), r, PI, TAU, 64, dark, 4.0, true)
		for side in [-1, 1]:
			draw_rect(Rect2(side * 57 - 7, -36, 14, 37), dark)
		draw_line(Vector2(0, -95), Vector2(0, -77), dark, 3)
		draw_circle(Vector2(0, -79), 5, dark)
		draw_rect(Rect2(-7, -76, 14, 3), dark)
	elif id == "HANEOKA":
		for side in [-1, 1]:
			draw_rect(Rect2(side * 85 - 3, top - 5, 6, -top + 5), rear)
		draw_rect(Rect2(-75, -43, 150, 6), dark)
		for side in [-1, 1]:
			draw_rect(Rect2(side * 62 - 3, -37, 6, 38), dark)
	else:
		draw_rect(Rect2(-94, -36, 188, 7), dark)
		draw_rect(Rect2(-80, -29, 160, 30), body)
		for x in range(-69, 70, 21):
			draw_rect(Rect2(x, -24, 14, 25), rear)
		for x in [-48, 23]:
			draw_rect(Rect2(x, top + 3, 14, -top - 44), Color(accent, 0.22))
	for side in [-1, 1]:
		for i in 4:
			var x: int = side * (172 + i * 85)
			var r := rng.randf_range(30, 42)
			var y := -rng.randf_range(51, 79)
			draw_line(Vector2(x, y), Vector2(x, 0), dark, 6)
			for j in 8:
				var p := Vector2(x, y) + Vector2.UP.rotated(j * TAU / 8) * (r * 0.61)
				draw_circle(p, rng.randf_range(0.45, 0.7) * r, dark, true, -1, true)
		for i in 18:
			draw_circle(Vector2(side * (85 + i * 31), 0), rng.randf_range(14, 25), dark, true, -1, true)
		for x in [118, 290]:
			draw_line(Vector2(side * x, -42), Vector2(side * x, 0), dark, 3.2)
			draw_circle(Vector2(side * x, -44), 4, Ink.GOLD, true, -1, true)
			draw_circle(Vector2(side * x, -44), 9, Color(Ink.GOLD, 0.18), true, -1, true)
