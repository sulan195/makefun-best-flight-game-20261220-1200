extends Control
## Cockpit overlay: canopy frame (top rail + slim struts), glare shield,
## and six lit brass gauges with numbered scales on a dashboard strip.

var values: Array = [0.68, 0.94, 0.01, 0.60, 0.84, 0.65]  # 0..1 needle positions
var labels: Array = ["AIRSPEED", "ALTITUDE", "HEADING", "VERT SPEED", "FUEL", "RPM x100"]
var readouts: Array = ["136 kt", "972 ft", "002°", "+0.4 m/s", "84%", "26"]
# Numbered scale marks per dial: [text, fraction along the 270-degree sweep].
var scales: Array = [
	[["0", 0.0], ["50", 0.25], ["100", 0.5], ["150", 0.75], ["200", 1.0]],
	[["0", 0.0], ["1", 0.1], ["2", 0.2], ["3", 0.3], ["4", 0.4], ["5", 0.5],
		["6", 0.6], ["7", 0.7], ["8", 0.8], ["9", 0.9]],
	[],
	[["-2", 0.0], ["-1", 0.25], ["0", 0.5], ["+1", 0.75], ["+2", 1.0]],
	[["E", 0.0], ["1/2", 0.5], ["F", 1.0]],
	[["0", 0.0], ["10", 0.25], ["20", 0.5], ["30", 0.75], ["40", 1.0]],
]

func _draw() -> void:
	var w := size.x
	var h := size.y
	var dash_top := h - 176.0
	var frame := Color(0.035, 0.06, 0.115, 0.97)
	var edge := Color(0.85, 0.62, 0.28)
	# Canopy top rail: shallow curved band across the top of the windscreen.
	var rail := PackedVector2Array()
	rail.append(Vector2(0, 0))
	rail.append(Vector2(w, 0))
	for k in range(16, -1, -1):
		var fx := float(k) / 16.0
		rail.append(Vector2(w * fx, 30.0 + 26.0 * sin(fx * PI)))
	draw_colored_polygon(rail, frame)
	for k in 16:
		var fx0 := float(k) / 16.0
		var fx1 := float(k + 1) / 16.0
		draw_line(Vector2(w * fx0, 30.0 + 26.0 * sin(fx0 * PI)),
			Vector2(w * fx1, 30.0 + 26.0 * sin(fx1 * PI)), edge, 3.0)
	# Slim raked side struts from the dash corners up to the rail.
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, dash_top + 4), Vector2(46, dash_top + 4),
		Vector2(152, 38), Vector2(116, 26), Vector2(0, dash_top - 120)]), frame)
	draw_colored_polygon(PackedVector2Array([
		Vector2(w, dash_top + 4), Vector2(w - 46, dash_top + 4),
		Vector2(w - 152, 38), Vector2(w - 116, 26), Vector2(w, dash_top - 120)]), frame)
	draw_line(Vector2(116, 26), Vector2(46, dash_top + 4), edge, 3.0)
	draw_line(Vector2(w - 116, 26), Vector2(w - 46, dash_top + 4), edge, 3.0)
	# Rain on the storm glass: slanted droplet streaks sliding downwind,
	# kept off the centre sightline.
	var drng := RandomNumberGenerator.new()
	drng.seed = 20261224
	for d in 90:
		var dx := drng.randf_range(90.0, w - 90.0)
		if absf(dx - w * 0.5) < 190.0 and drng.randf() < 0.75:
			continue
		var dy := drng.randf_range(64.0, dash_top - 60.0)
		if dy < 165.0 and absf(dx - w * 0.5) < 245.0:
			continue
		var ln := drng.randf_range(5.0, 12.0)
		draw_line(Vector2(dx, dy), Vector2(dx + ln * 0.55, dy + ln),
			Color(0.82, 0.92, 1.0, drng.randf_range(0.14, 0.32)), 1.6)
		draw_circle(Vector2(dx + ln * 0.55, dy + ln), drng.randf_range(1.4, 2.6),
			Color(0.88, 0.95, 1.0, 0.5))
	# Cowling humps low in the windscreen corners (no prop ghost circles:
	# panel rev6/rev7 read the blur discs as artefacts on the glass).
	for px in [w * 0.255, w * 0.745]:
		var hump := PackedVector2Array()
		for k in 17:
			var fx := float(k) / 16.0
			hump.append(Vector2(px - 74.0 + fx * 148.0,
				dash_top + 6.0 - 34.0 * sin(fx * PI)))
		hump.append(Vector2(px + 74.0, dash_top + 6.0))
		hump.append(Vector2(px - 74.0, dash_top + 6.0))
		draw_colored_polygon(hump, Color(0.07, 0.12, 0.22, 0.98))
		for k in 16:
			var fx0 := float(k) / 16.0
			var fx1 := float(k + 1) / 16.0
			draw_line(Vector2(px - 74.0 + fx0 * 148.0, dash_top + 6.0 - 34.0 * sin(fx0 * PI)),
				Vector2(px - 74.0 + fx1 * 148.0, dash_top + 6.0 - 34.0 * sin(fx1 * PI)),
				Color(1.0, 0.82, 0.5, 0.55), 2.5)
	# Glare shield: sloped brow over the panel, catching a warm top edge.
	draw_colored_polygon(PackedVector2Array([
		Vector2(0, dash_top + 6), Vector2(190, dash_top - 26),
		Vector2(w - 190, dash_top - 26), Vector2(w, dash_top + 6)]),
		Color(0.055, 0.085, 0.15, 0.98))
	draw_line(Vector2(190, dash_top - 26), Vector2(w - 190, dash_top - 26),
		Color(1.0, 0.78, 0.42), 3.0)
	draw_line(Vector2(0, dash_top + 6), Vector2(190, dash_top - 26), edge, 2.0)
	draw_line(Vector2(w, dash_top + 6), Vector2(w - 190, dash_top - 26), edge, 2.0)
	# Dashboard body: deep navy slab with a brass top rail.
	draw_rect(Rect2(0, dash_top, w, h - dash_top), Color(0.035, 0.06, 0.13, 0.98))
	# Brushed-metal grain, panel seams and rivets under the instruments.
	for gy in range(int(dash_top) + 12, int(h) - 4, 5):
		draw_line(Vector2(0, gy), Vector2(w, gy),
			Color(0.65, 0.75, 0.90, 0.028), 1.0)
	for sx in range(1, 6):
		draw_line(Vector2(w * sx / 6.0, dash_top + 8),
			Vector2(w * sx / 6.0, h - 6), Color(0, 0, 0, 0.35), 2.0)
	for rx in range(24, int(w), 64):
		draw_circle(Vector2(rx, dash_top + 13), 2.4, Color(0.55, 0.42, 0.24))
		draw_circle(Vector2(rx, h - 9), 2.4, Color(0.55, 0.42, 0.24))
	draw_line(Vector2(0, dash_top), Vector2(w, dash_top), edge, 4.0)
	draw_line(Vector2(0, dash_top + 7), Vector2(w, dash_top + 7),
		Color(0.45, 0.32, 0.16), 2.0)
	var font := get_theme_default_font()
	var n := 6
	var slot := w / float(n)
	var r := 46.0
	var cy := dash_top + 60.0
	for i in n:
		var c := Vector2(slot * (float(i) + 0.5), cy)
		# Warm instrument glow spilling onto the panel, then brass bezel.
		draw_circle(c, r + 14.0, Color(1.0, 0.72, 0.34, 0.07))
		draw_circle(c, r + 9.0, Color(1.0, 0.72, 0.34, 0.10))
		draw_circle(c, r + 5.0, Color(0.78, 0.55, 0.24))
		draw_circle(c, r + 2.0, Color(0.25, 0.17, 0.08))
		draw_circle(c, r, Color(0.045, 0.075, 0.15))
		draw_circle(c + Vector2(-r * 0.18, -r * 0.22), r * 0.72,
			Color(0.10, 0.16, 0.26, 0.55))
		draw_arc(c, r * 0.88, 0, TAU, 48, Color(0.98, 0.72, 0.34, 0.40), 2.0)
		var v := clampf(float(values[i]), 0.0, 1.0)
		var na: float
		if i == 2:
			# HEADING: full compass rose, 000 at top, clockwise.
			for t in 12:
				var a := -PI / 2.0 + TAU * float(t) / 12.0
				var dir := Vector2(cos(a), sin(a))
				var major := t % 3 == 0
				draw_line(c + dir * r * 0.74, c + dir * r * (0.92 if major else 0.84),
					Color(0.95, 0.85, 0.62), 3.0 if major else 1.5)
			for card in [["N", 0.0], ["E", 0.25], ["S", 0.5], ["W", 0.75]]:
				var a := -PI / 2.0 + TAU * float(card[1])
				var p := c + Vector2(cos(a), sin(a)) * r * 0.62
				var txt: String = card[0]
				if txt == "N":
					p.x += 15.0
				var ts := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 17)
				draw_string(font, p + Vector2(-ts.x * 0.5, ts.y * 0.36), txt,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 17,
					Color(0.45, 1.0, 0.88) if txt == "N" else Color(0.96, 0.9, 0.76))
			na = -PI / 2.0 + v * TAU
		else:
			for t in 21:
				var a := lerpf(PI * 0.75, PI * 2.25, float(t) / 20.0)
				var dir := Vector2(cos(a), sin(a))
				var major := t % 5 == 0
				draw_line(c + dir * r * (0.76 if major else 0.83),
					c + dir * r * 0.92,
					Color(0.95, 0.85, 0.62), 3.0 if major else 1.5)
			# Red arcs only where they mean danger: overspeed, low fuel, over-rev.
			# ALTITUDE and VERT SPEED carry none.
			if i == 0:
				draw_arc(c, r * 0.84, lerpf(PI * 0.75, PI * 2.25, 0.85),
					PI * 2.25, 12, Color(0.92, 0.32, 0.22), 4.0)
			elif i == 4:
				draw_arc(c, r * 0.84, PI * 0.75,
					lerpf(PI * 0.75, PI * 2.25, 0.15), 12,
					Color(0.92, 0.32, 0.22), 4.0)
			elif i == 5:
				draw_arc(c, r * 0.84, lerpf(PI * 0.75, PI * 2.25, 0.90),
					PI * 2.25, 8, Color(0.92, 0.32, 0.22), 4.0)
			# Numbered scale inside the tick ring.
			for mark in scales[i]:
				var a := lerpf(PI * 0.75, PI * 2.25, float(mark[1]))
				var p := c + Vector2(cos(a), sin(a)) * r * 0.58
				var txt: String = mark[0]
				var fs := 13 if txt.length() > 2 else 15
				var ts := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
				draw_string_outline(font, p + Vector2(-ts.x * 0.5, ts.y * 0.36),
					txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0.02, 0.04, 0.09))
				draw_string(font, p + Vector2(-ts.x * 0.5, ts.y * 0.36), txt,
					HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.96, 0.9, 0.76))
			if i == 1:
				var unit := "x100 ft"
				var us := font.get_string_size(unit, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
				draw_string(font, c + Vector2(-us.x * 0.5, r * 0.34), unit,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.85, 0.72, 0.5))
			na = lerpf(PI * 0.75, PI * 2.25, v)
		var nd := Vector2(cos(na), sin(na))
		draw_line(c - nd * r * 0.18, c + nd * r * 0.66, Color(0.02, 0.04, 0.09), 8.0)
		draw_line(c - nd * r * 0.18, c + nd * r * 0.66, Color(1.0, 0.76, 0.36), 5.0)
		draw_circle(c, 7.0, Color(0.85, 0.62, 0.28))
		draw_circle(c, 3.5, Color(0.2, 0.13, 0.06))
		# Glass highlight sweeping the upper-left of the dial.
		draw_arc(c, r * 0.80, PI * 0.95, PI * 1.45, 20,
			Color(0.9, 0.96, 1.0, 0.20), 6.0)
		# Bezel screws at the four diagonals.
		for s in 4:
			var sa := PI * 0.25 + float(s) * PI * 0.5
			draw_circle(c + Vector2(cos(sa), sin(sa)) * (r + 3.5), 2.2,
				Color(0.35, 0.24, 0.12))
		# Label + readout BELOW the bezel, clear of ticks and red arc.
		var lab: String = labels[i]
		var ls := font.get_string_size(lab, HORIZONTAL_ALIGNMENT_LEFT, -1, 17)
		draw_string(font, Vector2(c.x - ls.x * 0.5, cy + r + 22.0), lab,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color(0.96, 0.9, 0.76))
		var ro: String = readouts[i]
		var rs := font.get_string_size(ro, HORIZONTAL_ALIGNMENT_LEFT, -1, 22)
		draw_string(font, Vector2(c.x - rs.x * 0.5, cy + r + 47.0), ro,
			HORIZONTAL_ALIGNMENT_LEFT, -1, 22, Color(1.0, 0.8, 0.45))
