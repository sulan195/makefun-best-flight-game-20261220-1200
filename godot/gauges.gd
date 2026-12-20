extends Control
## Cockpit overlay: canopy frame struts + six lit brass gauges on a dashboard strip.
## Full-screen control; dashboard occupies the bottom 170 px.

var values: Array = [0.62, 0.45, 0.01, 0.58, 0.84, 0.65]  # 0..1 needle positions
var labels: Array = ["AIRSPEED", "ALTITUDE", "HEADING", "VERT SPEED", "FUEL", "RPM x100"]
var readouts: Array = ["138 kt", "837 ft", "004°", "+0.4", "84%", "26"]

func _draw() -> void:
	var w := size.x
	var h := size.y
	var dash_top := h - 170.0
	# Canopy frame: two raked struts with brass edges.
	var frame := Color(0.04, 0.07, 0.13, 0.96)
	var edge := Color(0.85, 0.62, 0.28)
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, dash_top + 6), Vector2(84, dash_top + 6),
		Vector2(238, 210), Vector2(214, 196), Vector2(52, dash_top - 170),
		Vector2(0, dash_top - 140)]), frame)
	draw_colored_polygon(PackedVector2Array([
		Vector2(w, dash_top + 6), Vector2(w - 84, dash_top + 6),
		Vector2(w - 238, 210), Vector2(w - 214, 196), Vector2(w - 52, dash_top - 170),
		Vector2(w, dash_top - 140)]), frame)
	draw_line(Vector2(214, 196), Vector2(84, dash_top + 6), edge, 3.0)
	draw_line(Vector2(w - 214, 196), Vector2(w - 84, dash_top + 6), edge, 3.0)
	# Dashboard body: deep navy slab with a brass top rail.
	draw_rect(Rect2(0, dash_top, w, h - dash_top), Color(0.035, 0.06, 0.13, 0.98))
	draw_line(Vector2(0, dash_top), Vector2(w, dash_top), edge, 4.0)
	draw_line(Vector2(0, dash_top + 7), Vector2(w, dash_top + 7),
		Color(0.45, 0.32, 0.16), 2.0)
	var font := get_theme_default_font()
	var n := 6
	var slot := w / float(n)
	var r := 48.0
	var cy := dash_top + 62.0
	for i in n:
		var c := Vector2(slot * (float(i) + 0.5), cy)
		draw_circle(c, r + 5.0, Color(0.72, 0.5, 0.22))
		draw_circle(c, r + 2.0, Color(0.25, 0.17, 0.08))
		draw_circle(c, r, Color(0.05, 0.08, 0.16))
		draw_arc(c, r * 0.86, 0, TAU, 48, Color(0.98, 0.72, 0.34, 0.35), 2.0)
		var v := clampf(float(values[i]), 0.0, 1.0)
		var na: float
		if i == 2:
			# HEADING: full compass rose, 000 at top, clockwise; no red arc.
			for t in 12:
				var a := -PI / 2.0 + TAU * float(t) / 12.0
				var dir := Vector2(cos(a), sin(a))
				var major := t % 3 == 0
				draw_line(c + dir * r * 0.76, c + dir * r * (0.92 if major else 0.85),
					Color(0.95, 0.85, 0.62), 3.0 if major else 1.5)
			var ns := font.get_string_size("N", HORIZONTAL_ALIGNMENT_LEFT, -1, 17)
			draw_string(font, c + Vector2(-ns.x * 0.5, -r * 0.52), "N",
				HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(0.45, 1.0, 0.88))
			na = -PI / 2.0 + v * TAU
		else:
			for t in 11:
				var a := lerpf(PI * 0.75, PI * 2.25, float(t) / 10.0)
				var dir := Vector2(cos(a), sin(a))
				var major := t % 5 == 0
				draw_line(c + dir * r * 0.78, c + dir * r * (0.92 if major else 0.86),
					Color(0.95, 0.85, 0.62), 3.0 if major else 1.5)
			# Red arc: FUEL warns at the low end, VERT SPEED none, rest near max.
			if i == 4:
				draw_arc(c, r * 0.82, PI * 0.75, PI * 0.98, 12,
					Color(0.9, 0.3, 0.22), 4.0)
			elif i != 3:
				draw_arc(c, r * 0.82, PI * 2.02, PI * 2.25, 12,
					Color(0.9, 0.3, 0.22), 4.0)
			na = lerpf(PI * 0.75, PI * 2.25, v)
		var nd := Vector2(cos(na), sin(na))
		draw_line(c - nd * r * 0.18, c + nd * r * 0.72, Color(1.0, 0.76, 0.36), 5.0)
		draw_circle(c, 7.0, Color(0.85, 0.62, 0.28))
		draw_circle(c, 3.5, Color(0.2, 0.13, 0.06))
		# Label + readout BELOW the bezel, clear of ticks and red arc.
		var lab: String = labels[i]
		var ls := font.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 17)
		draw_string(font, Vector2(c.x - ls.x * 0.5, cy + r + 21.0), lab,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(0.96, 0.9, 0.76))
		var ro: String = readouts[i]
		var rs := font.get_string_size(ro, HORIZONTAL_ALIGNMENT_LEFT, -1, 23)
		draw_string(font, Vector2(c.x - rs.x * 0.5, cy + r + 45.0), ro,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 23, Color(1.0, 0.8, 0.45))
