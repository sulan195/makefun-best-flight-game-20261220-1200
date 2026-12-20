extends Control
## Route schematic for the chart room: the fjord run drawn as a ledger map —
## eight sky-gates down the channel, the rescue buoy, then the lit strip.

func _draw() -> void:
	var w := size.x
	var h := size.y
	var font := get_theme_default_font()
	# Chart paper: deep teal-navy with a brass border and faint grid.
	draw_rect(Rect2(0, 0, w, h), Color(0.04, 0.10, 0.17, 0.95))
	draw_rect(Rect2(0, 0, w, h), Color(0.85, 0.62, 0.28), false, 2.0)
	for gx in range(1, 6):
		draw_line(Vector2(w * gx / 6.0, 0), Vector2(w * gx / 6.0, h),
			Color(0.45, 0.75, 0.85, 0.10), 1.0)
	for gy in range(1, 5):
		draw_line(Vector2(0, h * gy / 5.0), Vector2(w, h * gy / 5.0),
			Color(0.45, 0.75, 0.85, 0.10), 1.0)
	# Fjord channel: a winding pale band from bottom (home) to top (strip).
	var channel := PackedVector2Array()
	var bank_l := PackedVector2Array()
	var bank_r := PackedVector2Array()
	for k in 25:
		var t := float(k) / 24.0
		var cx := w * (0.50 + 0.10 * sin(t * 3.6))
		var cy := h - 14.0 - t * (h - 40.0)
		channel.append(Vector2(cx, cy))
		bank_l.append(Vector2(cx - 34.0 - 8.0 * sin(t * 7.0), cy))
		bank_r.append(Vector2(cx + 34.0 + 8.0 * cos(t * 6.0), cy))
	draw_polyline(bank_l, Color(0.30, 0.48, 0.42, 0.8), 3.0)
	draw_polyline(bank_r, Color(0.30, 0.48, 0.42, 0.8), 3.0)
	draw_polyline(channel, Color(0.16, 0.42, 0.58, 0.9), 26.0)
	# Fjord-wall contour lines stepping out from both banks.
	for off in [16.0, 34.0, 54.0]:
		var cl := PackedVector2Array()
		var cr := PackedVector2Array()
		for k in 25:
			var t := float(k) / 24.0
			var cx := w * (0.50 + 0.10 * sin(t * 3.6))
			var cy := h - 14.0 - t * (h - 40.0)
			cl.append(Vector2(cx - 34.0 - off - 8.0 * sin(t * 7.0), cy))
			cr.append(Vector2(cx + 34.0 + off + 8.0 * cos(t * 6.0), cy))
		draw_polyline(cl, Color(0.45, 0.75, 0.85, 0.16), 1.0)
		draw_polyline(cr, Color(0.45, 0.75, 0.85, 0.16), 1.0)
	# Crosswind arrows raking across the channel.
	for ay in [0.30, 0.52, 0.74]:
		var ap := Vector2(w * 0.30, h * (1.0 - ay))
		draw_line(ap, ap + Vector2(52, 14), Color(0.45, 1.0, 0.88, 0.75), 2.5)
		draw_colored_polygon(PackedVector2Array([
			ap + Vector2(62, 17), ap + Vector2(48, 6), ap + Vector2(50, 20)]),
			Color(0.45, 1.0, 0.88, 0.75))
	draw_string(font, Vector2(10, h * 0.30), "crosswind",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.45, 1.0, 0.88, 0.85))
	# Exactly eight sky-gates, numbered; pre-flight, so gate 1 is ringed
	# as the first target and the rest wait hollow.
	var gate_t := [0.10, 0.20, 0.30, 0.40, 0.50, 0.60, 0.70, 0.79]
	for i in 8:
		var t: float = gate_t[i]
		var cx := w * (0.50 + 0.10 * sin(t * 3.6))
		var cy := h - 14.0 - t * (h - 40.0)
		var p := Vector2(cx, cy)
		if i == 0:
			draw_arc(p, 9.0, 0, TAU, 28, Color(1.0, 0.70, 0.30), 3.0)
			draw_circle(p, 3.5, Color(1.0, 0.85, 0.5))
		else:
			draw_arc(p, 6.5, 0, TAU, 24, Color(0.75, 0.92, 0.95), 2.0)
		draw_string(font, p + Vector2(11, 4), str(i + 1),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.85, 0.92, 0.95, 0.9))
	# Rescue buoy (amber ring) then the lit strip (green bars) at the head.
	var bt := 0.88
	var bp := Vector2(w * (0.50 + 0.10 * sin(bt * 3.6)) + 12.0,
		h - 14.0 - bt * (h - 40.0))
	draw_arc(bp, 8.0, 0, TAU, 28, Color(1.0, 0.70, 0.30), 3.0)
	draw_circle(bp, 3.0, Color(0.92, 0.32, 0.22))
	var st := 0.985
	var sp := Vector2(w * (0.50 + 0.10 * sin(st * 3.6)),
		h - 14.0 - st * (h - 40.0))
	draw_line(sp + Vector2(-7, 8), sp + Vector2(-7, -8), Color(0.45, 1.0, 0.85), 3.0)
	draw_line(sp + Vector2(7, 8), sp + Vector2(7, -8), Color(0.45, 1.0, 0.85), 3.0)
	# Plane marker parked at HOME, pointing up-channel: stage not yet flown.
	var pp := Vector2(w * (0.50 + 0.10 * sin(0.015 * 3.6)) - 30.0, h - 20.0)
	draw_colored_polygon(PackedVector2Array([
		pp + Vector2(0, -13), pp + Vector2(8, 8), pp + Vector2(0, 4),
		pp + Vector2(-8, 8)]), Color(0.97, 0.93, 0.84))
	# Labels.
	var cream := Color(0.97, 0.93, 0.84)
	var brass := Color(1.0, 0.78, 0.42)
	draw_string(font, Vector2(10, h - 12), "HOME", HORIZONTAL_ALIGNMENT_LEFT,
		-1, 14, cream)
	draw_string(font, Vector2(10, h * 0.52), "8 SKY-GATES",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, cream)
	draw_string(font, bp + Vector2(14, 4), "DROP", HORIZONTAL_ALIGNMENT_LEFT,
		-1, 14, brass)
	draw_string(font, sp + Vector2(14, 4), "STRIP", HORIZONTAL_ALIGNMENT_LEFT,
		-1, 14, Color(0.45, 1.0, 0.85))
	# North arrow.
	var np := Vector2(w - 22, 30)
	draw_line(np + Vector2(0, 12), np + Vector2(0, -10), brass, 2.0)
	draw_colored_polygon(PackedVector2Array([
		np + Vector2(0, -16), np + Vector2(5, -6), np + Vector2(-5, -6)]), brass)
	draw_string(font, np + Vector2(-5, 28), "N", HORIZONTAL_ALIGNMENT_LEFT,
		-1, 15, brass)
	# Scale bar.
	var sb := Vector2(w - 96, h - 16)
	draw_line(sb, sb + Vector2(72, 0), cream, 2.0)
	draw_line(sb, sb + Vector2(0, -5), cream, 2.0)
	draw_line(sb + Vector2(72, 0), sb + Vector2(72, -5), cream, 2.0)
	draw_string(font, sb + Vector2(8, -8), "0 — 500 m",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, cream)
