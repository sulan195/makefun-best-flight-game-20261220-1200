extends Node3D
## NIGHTFREIGHT: Monsoon Ledger — Godot edition.
## Twin-prop mail plane through blue-hour fjords: thread lit sky-gates for
## combo stamps, ride thermals, drop the rescue pod over the buoy, land on
## the lit strip. 12 sorties x 2 stages, 4 storm fronts, 18 refits, 24 feats.
## Everything is procedural: terrain, plane, aurora, rain, towns. No assets.

const Gauges := preload("res://gauges.gd")
const ChartMap := preload("res://chartmap.gd")

# ---------- campaign data ----------
const FRONTS := ["Lantern Squall", "Glass Monsoon", "Aurora Squall", "Last Post"]
const REFIT_FX := [
	"+12% thrust, faster gate runs", "rain-shed glass, gauges stay clear",
	"softer water landings, less belly damage", "gates glow brighter through rain",
	"+40 stamp capacity in the racks", "crosswind stability in gust fronts",
	"stronger thermal lift", "pod winch: steadier drop release",
	"wing takes half scrape damage", "engine sips 15% less fuel",
	"belly plate shrugs off scrapes", "compass pings the next gate",
	"canopy sheds rain streaks", "+25% fuel in bladders",
	"nav lanterns mark the strip sooner", "cargo nets: combo decays slower",
	"rudder authority in crosswind", "postmaster seal: +10% stamps",
]
const REFIT_TIER := ["T1", "T1", "T1", "T2", "T1", "T2", "T2", "T2", "T2",
	"T3", "T2", "T3", "T1", "T3", "T2", "T1", "T3", "T3"]
const REFITS := [
	["Brass props", 40], ["Storm glass", 55], ["Float skirts", 45],
	["Aurora lamps", 60], ["Ledger racks", 35], ["Monsoon seals", 70],
	["Thermal vanes", 65], ["Pod winch", 50], ["Wing ribs", 75],
	["Engine cowls", 80], ["Belly plate", 60], ["Gate compass", 90],
	["Rain gutters", 30], ["Fuel bladders", 85], ["Nav lanterns", 45],
	["Cargo nets", 40], ["Storm rudder", 95], ["Postmaster seal", 120],
]
const FEATS := [
	"First stamp", "Combo x3", "Combo x5", "Clean gates", "Pod on the buoy",
	"Splash under 10 m", "Thermal rider", "No damage", "Full tanks home",
	"Night owl", "Storm runner", "Ledger balanced", "Six gauges lit",
	"Low pass", "High road", "Rain dancer", "Aurora witness", "Strip kiss",
	"Heavy post", "Light post", "Front cleared", "Half the ledger",
	"Postmaster", "Monsoon Ledger closed",
]

# ---------- flight state ----------
var mode := "cover"          # cover | cockpit | chart | manifest | fly
var shot_path := ""
var frames := 0
var pos := Vector3(0, 46, 60)
var yaw := 0.0
var pitch := 0.03
var roll := 0.0
var speed := 62.0            # m/s-ish, shown as knots
var throttle := 0.72
var fuel := 84.0
var stamps := 60
var combo := 3
var gate_idx := 3            # next gate (0-based), 8 per stage
var gates_hit := 0
var sortie := 4
var stage := 1
var damage := {"wing": 100.0, "engine": 100.0, "belly": 100.0}
var pod_state := "aboard"    # aboard | falling | splashed
var pod_pos := Vector3.ZERO
var pod_vel := Vector3.ZERO
var pod_score := -1.0
var message := ""
var message_t := 0.0
var time := 0.0
var owned: Array = [true, true, false, true, false, false]
var feats_done := 11
var landed := false
var rng := RandomNumberGenerator.new()

var plane: Node3D
var camera: Camera3D
var props: Array = []
var gate_nodes: Array = []
var pod_node: MeshInstance3D
var hud_labels := {}
var hud_panels := {}
var splash_rings: Array = []
var lightning_light: OmniLight3D
var storm_glow_mats: Array = []
var gauges: Control
var canopy_node: Node3D
var ui_root: CanvasLayer

func gate_pos(i: int) -> Vector3:
	# Gates march down the fjord, alternating offsets, climbing gently.
	var x: float = [0.0, -26.0, 22.0, -14.0, 30.0, -30.0, 12.0, 0.0][i % 8]
	var y: float = [52.0, 58.0, 50.0, 64.0, 56.0, 68.0, 60.0, 54.0][i % 8]
	return Vector3(x, y, -160.0 - float(i) * 230.0)

func buoy_pos() -> Vector3:
	return Vector3(18, 1.5, -1980)

func strip_pos() -> Vector3:
	return Vector3(0, 2, -2320)

func terrain_h(x: float, z: float) -> float:
	# Fjord: water channel in the middle, steep ridged walls either side.
	var ax := absf(x)
	var wall := smoothstep(70.0, 340.0, ax)
	var ridge := sin(z * 0.011 + ax * 0.02) * 14.0 + sin(z * 0.004 - ax * 0.008) * 22.0
	var h := -6.0 + wall * (95.0 + ridge + ax * 0.22)
	h += smoothstep(500.0, 900.0, ax) * 160.0
	return h

# ---------- material / mesh helpers ----------
func mat(color: Color, rough := 0.85, metal := 0.0, emission := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	m.metallic = metal
	if emission > 0.0:
		m.emission_enabled = true
		m.emission = color
		m.emission_energy_multiplier = emission
	return m

func add_mesh(parent: Node, mesh: Mesh, material: Material, at: Vector3,
		rot := Vector3.ZERO, scl := Vector3.ONE) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	if material:
		mi.material_override = material
	mi.position = at
	mi.rotation = rot
	mi.scale = scl
	parent.add_child(mi)
	return mi

func box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b

func sphere(r: float) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = r
	s.height = r * 2.0
	s.radial_segments = 20
	s.rings = 12
	return s

func cyl(rt: float, rb: float, h: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = rt
	c.bottom_radius = rb
	c.height = h
	c.radial_segments = 20
	return c

func _ready() -> void:
	rng.seed = 20261220
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--mode="):
			mode = arg.trim_prefix("--mode=")
		elif arg.begins_with("--shot="):
			shot_path = arg.trim_prefix("--shot=")
		elif arg == "--simtest":
			mode = "simtest"
	build_world()
	build_plane()
	build_ui()
	if mode == "simtest":
		run_simtest()
		return
	apply_mode_pose()

# ---------- world ----------
func build_world() -> void:
	# Sky: blue-hour gradient, warm horizon band, teal zenith.
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.010, 0.035, 0.14)
	sky_mat.sky_horizon_color = Color(0.17, 0.35, 0.47)
	sky_mat.sky_curve = 0.14
	sky_mat.sky_energy_multiplier = 0.95
	sky_mat.ground_bottom_color = Color(0.03, 0.07, 0.13)
	sky_mat.ground_horizon_color = Color(0.30, 0.42, 0.48)
	sky_mat.sun_angle_max = 18.0
	sky_mat.sun_curve = 0.08
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.98
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.fog_enabled = true
	env.fog_light_color = Color(0.22, 0.38, 0.50)
	env.fog_light_energy = 0.9
	env.fog_density = 0.00105
	env.fog_height = 26.0
	env.fog_height_density = 0.012
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.glow_enabled = true
	env.glow_intensity = 0.38
	env.glow_strength = 0.75
	env.adjustment_enabled = true
	env.adjustment_brightness = 0.99
	env.adjustment_contrast = 1.05
	env.adjustment_saturation = 1.07
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	# Moonlight key + warm fill from the horizon.
	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.82, 0.88, 1.0)
	moon.light_energy = 1.02
	moon.shadow_enabled = true
	moon.shadow_blur = 7.0
	moon.shadow_opacity = 0.22
	moon.directional_shadow_max_distance = 900.0
	moon.rotation_degrees = Vector3(-38, -32, 0)
	add_child(moon)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(1.0, 0.72, 0.45)
	fill.light_energy = 0.44
	fill.rotation_degrees = Vector3(-8, 155, 0)
	add_child(fill)
	var wall_fill := DirectionalLight3D.new()
	wall_fill.light_color = Color(0.66, 0.78, 0.96)
	wall_fill.light_energy = 0.52
	wall_fill.rotation_degrees = Vector3(-24, 118, 0)
	add_child(wall_fill)

	camera = Camera3D.new()
	camera.fov = 62.0
	camera.far = 4000.0
	add_child(camera)

	build_terrain()
	build_water()
	build_aurora()
	build_stars_moon()
	build_towns()
	build_warm_reflections()
	build_gates()
	build_strip_buoy()
	build_rain()
	build_atmosphere()

func build_terrain() -> void:
	var nx := 144
	var nz := 184
	var x0 := -780.0
	var x1 := 780.0
	var z0 := 420.0
	var z1 := -2700.0
	var verts := PackedVector3Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	var heights: Array = []
	for j in nz + 1:
		var row: Array = []
		for i in nx + 1:
			var x := lerpf(x0, x1, float(i) / nx)
			var z := lerpf(z0, z1, float(j) / nz)
			row.append(terrain_h(x, z))
		heights.append(row)
	for j in nz + 1:
		for i in nx + 1:
			var x := lerpf(x0, x1, float(i) / nx)
			var z := lerpf(z0, z1, float(j) / nz)
			var h: float = heights[j][i]
			verts.append(Vector3(x, h, z))
			var hx: float = heights[j][mini(i + 1, nx)] - heights[j][maxi(i - 1, 0)]
			var hz: float = heights[mini(j + 1, nz)][i] - heights[maxi(j - 1, 0)][i]
			normals.append(Vector3(-hx * 2.2, 20.0, hz * 2.2).normalized())
			colors.append(terrain_color(h, x, z))
	for j in nz:
		for i in nx:
			var a := j * (nx + 1) + i
			var b := a + 1
			var c := a + nx + 1
			var d := c + 1
			idx.append_array([a, c, b, b, c, d])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var m := StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.roughness = 0.95
	add_mesh(self, mesh, m, Vector3.ZERO)

func terrain_color(h: float, x: float, z: float) -> Color:
	# Continuous ramp: deep shore -> pine green -> slate rock -> snow cream.
	var n := 0.5 + 0.5 * sin(x * 0.05 + z * 0.037) * sin(z * 0.021 - x * 0.013)
	var grain := 0.5 + 0.5 * sin(x * 0.55 + sin(z * 0.31) * 3.0) * sin(z * 0.47 - x * 0.19)
	n = clampf(n * 0.72 + grain * 0.38, 0.0, 1.0)
	# Stepped sedimentary bands (panel rev4: strata invisible). Band edges are
	# warped by z so they follow the wall instead of ruling straight lines.
	# Irregular sedimentary bands (rev5 panel: snow bands read as map contours).
	# Thickness breathes along the wall, edges warp hard, amplitude fades in
	# and out in patches, and alternate beds shift warm/cool like real rock.
	var band_freq := 0.105 + 0.055 * (0.5 + 0.5 * sin(z * 0.0041 + x * 0.0019))
	var band_phase := h * band_freq + sin(z * 0.016 + x * 0.008) * 1.7 \
		+ sin(z * 0.0037 - x * 0.0026) * 2.3
	var band_f := band_phase - floorf(band_phase)
	var band_step := smoothstep(0.02, 0.20, band_f) * (1.0 - smoothstep(0.80, 0.98, band_f))
	var patch := smoothstep(0.30, 0.78,
		0.5 + 0.5 * sin(z * 0.0063 + sin(x * 0.004) * 2.0) * sin(x * 0.0051 - z * 0.0022))
	var strata := 1.0 + (band_step - 0.46) * 0.36 * patch
	var bed_tint := Color(0.30, 0.34, 0.42).lerp(Color(0.42, 0.36, 0.30),
		smoothstep(0.25, 0.75, 0.5 + 0.5 * sin(band_phase * PI)))
	# Dark gully streaks running down the wall.
	var gully := smoothstep(0.68, 0.95, 0.5 + 0.5 * sin(x * 0.85 + sin(z * 0.20) * 5.0 + h * 0.04))
	var scree := 0.5 + 0.5 * sin(x * 1.7 + sin(z * 1.3) * 4.0) * sin(z * 1.9 - x * 0.8)
	if h < 1.4:
		# Foam-laced shoreline where the fjord wall meets the water.
		# Low-frequency wash only: grain here speckled at close range (rev5).
		var ns := 0.5 + 0.5 * sin(x * 0.021 + z * 0.017) * sin(z * 0.013 - x * 0.009)
		var foam := clampf(ns * 1.15 - absf(h - 0.2) * 0.42, 0.0, 1.0)
		return Color(0.12, 0.25, 0.26).lerp(Color(0.60, 0.68, 0.68), foam * 0.30)
	if h < 4.0:
		return Color(0.13, 0.27, 0.25).lerp(Color(0.30, 0.38, 0.34), scree)
	var side_lift := 1.13 if x < 0.0 else 1.0
	if h < 26.0:
		return Color(0.09, 0.30, 0.22).lerp(Color(0.17, 0.42, 0.27), n) * lerpf(1.0, strata, 0.35) * side_lift
	if h < 62.0:
		var slope := Color(0.22, 0.44, 0.34).lerp(Color(0.40, 0.52, 0.44), n)
		slope = slope.lerp(bed_tint, patch * 0.30)
		return slope.lerp(Color(0.25, 0.31, 0.38), gully * 0.30) * lerpf(1.0, strata, 0.7) * side_lift
	if h < 105.0:
		var rock := Color(0.30, 0.37, 0.48).lerp(Color(0.52, 0.56, 0.60), n)
		rock = rock.lerp(bed_tint, patch * 0.45)
		return rock.lerp(Color(0.28, 0.34, 0.43), maxf(scree * 0.35, gully * 0.5)) * strata * side_lift
	# Snowfield broken by dark rock outcrops and gullies, never a smooth blob.
	var snow := Color(0.46, 0.56, 0.72).lerp(Color(0.70, 0.77, 0.85), n)
	snow = snow.lerp(Color(0.20, 0.25, 0.33), smoothstep(0.60, 0.88, grain) * 0.46)
	return snow.lerp(Color(0.27, 0.34, 0.43), gully * 0.34) * lerpf(1.0, strata, 0.32) * side_lift

func build_water() -> void:
	var pm := PlaneMesh.new()
	pm.size = Vector2(340, 3300)
	pm.subdivide_width = 24
	pm.subdivide_depth = 96
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
varying vec3 wp;
varying float vdist;
void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vdist = length((MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz);
	VERTEX.y += sin(wp.z * 0.09 + wp.x * 0.31 + TIME * 1.1) * 0.10
		+ sin(wp.z * 0.027 - wp.x * 0.05 - TIME * 0.6) * 0.14
		+ sin((wp.x + wp.z) * 0.043 + TIME * 0.8) * 0.08;
}
float hash(vec2 q) { return fract(sin(dot(q, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 q) {
	vec2 i = floor(q);
	vec2 f = fract(q);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}
float fbm(vec2 q) {
	return vnoise(q) * 0.55 + vnoise(q * 2.13 + 7.3) * 0.30
		+ vnoise(q * 4.71 + 3.1) * 0.15;
}
void fragment() {
	// Domain-warped value noise: no sine stripes, no hash stipple (rev4 panel).
	// Dark desaturated monsoon slate (rev5 panel: bright saturated blotches).
	// Large-scale variation is kept faint; the readable structure is small
	// wind-driven wave crests stretched across the channel, travelling -z.
	float n1 = fbm(wp.xz * vec2(0.016, 0.011) + vec2(TIME * 0.012, TIME * 0.020));
	float n2 = fbm(wp.xz * vec2(0.09, 0.06) + vec2(n1 * 2.4 - TIME * 0.030, n1 * 1.7));
	vec3 deep = vec3(0.011, 0.070, 0.100);
	vec3 lift = vec3(0.032, 0.140, 0.180);
	vec3 col = mix(deep, lift, clamp(n1 * 0.42 + n2 * 0.30 - 0.04, 0.0, 1.0));
	float chop = fbm(vec2(wp.x * 0.13 + n2 * 1.6, wp.z * 0.42 - TIME * 0.55));
	float crest = smoothstep(0.60, 0.86, chop);
	col += vec3(0.13, 0.19, 0.21) * crest * 0.70;
	float trough = smoothstep(0.42, 0.16, chop);
	col *= 1.0 - trough * 0.22;
	float spark = smoothstep(0.80, 0.96, fbm(wp.xz * vec2(0.85, 1.5) + vec2(TIME * 0.30, 0.0)))
		* smoothstep(80.0, 0.0, abs(wp.x - 26.0))
		* smoothstep(45.0, 170.0, vdist) * smoothstep(1100.0, 420.0, vdist);
	col += vec3(0.38, 0.47, 0.55) * spark * 0.20;
	// Aurora sheen breathing on the channel centre, broken by the same noise.
	float sheen = smoothstep(95.0, 0.0, abs(wp.x + (n1 - 0.5) * 46.0));
	col += vec3(0.04, 0.24, 0.16) * sheen * (0.12 + 0.34 * n2);
	// Continuous foam wash along both shorelines, feathered by noise.
	float shore = smoothstep(124.0, 108.0, abs(wp.x)) * smoothstep(86.0, 101.0, abs(wp.x));
	float wash = smoothstep(0.26, 0.88, fbm(wp.xz * vec2(0.10, 0.055) + vec2(0.0, TIME * 0.035)));
	col = mix(col, vec3(0.62, 0.71, 0.73), shore * wash * 0.48);
	ALBEDO = col;
	ROUGHNESS = 0.58;
	SPECULAR = 0.08;
	EMISSION = col * 0.22;
}
"""
	var sm := ShaderMaterial.new()
	sm.shader = shader
	add_mesh(self, pm, sm, Vector3(0, 0.0, -1150))
	# Sparse moon-glitter dashes, short and dim so they never read as rules.
	var lm := StandardMaterial3D.new()
	lm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	lm.albedo_color = Color(0.70, 0.82, 0.90, 0.055)
	lm.emission_enabled = true
	lm.emission = Color(0.7, 0.85, 0.95)
	lm.emission_energy_multiplier = 0.4
	lm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var wrng := RandomNumberGenerator.new()
	wrng.seed = 20261221
	for k in 70:
		var dash := PlaneMesh.new()
		dash.size = Vector2(wrng.randf_range(3.0, 9.0), wrng.randf_range(0.8, 1.8))
		var dx := wrng.randf_range(-110.0, 110.0)
		var dz := wrng.randf_range(-2600.0, 300.0)
		var dm2 := add_mesh(self, dash, lm, Vector3(dx, 0.3, dz),
			Vector3(0, wrng.randf_range(-0.5, 0.5), 0))
		dm2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func build_aurora() -> void:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float phase = 0.0;
void vertex() {
	VERTEX.y += sin(UV.x * 9.0 + phase + TIME * 0.35) * 26.0;
	VERTEX.z += cos(UV.x * 6.0 + phase) * 40.0;
}
void fragment() {
	float band = sin(UV.x * 22.0 + phase * 2.0 + TIME * 0.22) * 0.5 + 0.5;
	float vert = smoothstep(0.0, 0.35, UV.y) * smoothstep(1.0, 0.45, UV.y);
	vec3 col = mix(vec3(0.10, 0.95, 0.62), vec3(0.35, 0.55, 1.0), UV.y);
	ALBEDO = col;
	ALPHA = vert * (0.28 + 0.44 * band) * smoothstep(0.0, 0.28, UV.x) * smoothstep(1.0, 0.72, UV.x);
	EMISSION = col * 1.6;
}
"""
	for k in 3:
		var quad := QuadMesh.new()
		quad.size = Vector2(2600, 300 + k * 90)
		var sm := ShaderMaterial.new()
		sm.shader = shader
		sm.set_shader_parameter("phase", float(k) * 2.1)
		var mi := add_mesh(self, quad, sm,
			Vector3(-150 + k * 160, 410 + k * 70, -1550 - k * 240),
			Vector3(deg_to_rad(-16), deg_to_rad(4 - k * 5), deg_to_rad(-7 + k * 4)))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func build_stars_moon() -> void:
	var star_mat := mat(Color(0.95, 0.97, 1.0), 1, 0, 2.2)
	var star_mesh := sphere(1.6)
	for i in 260:
		var a := rng.randf_range(-1.15, 1.15)
		var e := rng.randf_range(0.18, 1.25)
		var d := 2600.0
		var p := Vector3(sin(a) * cos(e), sin(e), -cos(a) * cos(e)) * d + Vector3(0, 0, -500)
		var s := rng.randf_range(0.5, 1.6)
		var mi := add_mesh(self, star_mesh, star_mat, p, Vector3.ZERO, Vector3.ONE * s)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Moon: soft-gradient disc (limb fade + mottled maria) inside a halo.
	var moon_shader := Shader.new()
	moon_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
void fragment() {
	float limb = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float maria = sin(UV.x * 21.0 + sin(UV.y * 17.0) * 2.0) * 0.5 + 0.5;
	maria *= sin(UV.y * 13.0 - UV.x * 7.0) * 0.5 + 0.5;
	vec3 col = mix(vec3(0.82, 0.84, 0.88), vec3(0.99, 0.97, 0.90), UV.y);
	col = mix(col, vec3(0.62, 0.68, 0.78), maria * 0.45);
	ALBEDO = col;
	ALPHA = smoothstep(0.02, 0.42, limb);
	EMISSION = col * 0.85;
}
"""
	var moon_mat := ShaderMaterial.new()
	moon_mat.shader = moon_shader
	var moon := add_mesh(self, sphere(42), moon_mat, Vector3(900, 760, -2300))
	moon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var halo_mat := StandardMaterial3D.new()
	halo_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	halo_mat.albedo_color = Color(0.82, 0.88, 0.98, 0.05)
	halo_mat.emission_enabled = true
	halo_mat.emission = Color(0.75, 0.84, 0.98)
	halo_mat.emission_energy_multiplier = 0.5
	halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var halo := add_mesh(self, sphere(68), halo_mat, Vector3(900, 760, -2320))
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func build_towns() -> void:
	# Pine forest on the lower slopes (instanced cones, two greens).
	var trunk_mat := mat(Color(0.23, 0.15, 0.10))
	var pine_mats := [mat(Color(0.07, 0.28, 0.18)), mat(Color(0.10, 0.36, 0.22)),
		mat(Color(0.05, 0.22, 0.20)), mat(Color(0.13, 0.32, 0.16)),
		mat(Color(0.06, 0.26, 0.26))]
	var cone := cyl(0.2, 3.4, 11.0)
	var cone2 := cyl(0.15, 2.4, 8.0)
	for i in 650:
		var side := 1.0 if rng.randf() < 0.5 else -1.0
		var x := side * rng.randf_range(85.0, 330.0)
		var z := rng.randf_range(320.0, -2550.0)
		var h := terrain_h(x, z)
		if h < 1.0 or h > 46.0:
			continue
		var s := rng.randf_range(0.7, 1.9)
		var pm: Material = pine_mats[i % 5]
		var lean := Vector3(rng.randf_range(-0.05, 0.05), rng.randf_range(0, TAU),
			rng.randf_range(-0.05, 0.05))
		var wide := rng.randf_range(0.75, 1.25)
		if s > 1.25:
			add_mesh(self, cyl(0.32, 0.45, 3.4), trunk_mat,
				Vector3(x, h + 1.4 * s, z), lean, Vector3.ONE * s)
		add_mesh(self, cone, pm, Vector3(x, h + 5.0 * s, z), lean,
			Vector3(s * wide, s, s * wide))
		add_mesh(self, cone2, pm, Vector3(x, h + 10.5 * s, z), lean,
			Vector3(s * wide, s * rng.randf_range(0.85, 1.2), s * wide))
		if s > 1.15:
			add_mesh(self, cyl(0.08, 1.5, 5.5), pm, Vector3(x, h + 14.6 * s, z),
				lean, Vector3(s * wide, s, s * wide))
	# Lantern shore houses: warm windows in clusters along both banks.
	var wall_mats := [mat(Color(0.55, 0.30, 0.22)), mat(Color(0.72, 0.62, 0.48)),
		mat(Color(0.35, 0.42, 0.50)), mat(Color(0.62, 0.42, 0.28))]
	var roof_mat := mat(Color(0.16, 0.14, 0.18))
	var win_mat := mat(Color(1.0, 0.70, 0.30), 1, 0, 3.4)
	for cluster in 14:
		var side := 1.0 if cluster % 2 == 0 else -1.0
		var cz := -120.0 - cluster * 175.0 + rng.randf_range(-40, 40)
		for k in rng.randi_range(3, 6):
			var x := side * rng.randf_range(96.0, 150.0)
			var z := cz + rng.randf_range(-46, 46)
			var h := maxf(terrain_h(x, z), 1.5)
			var w := rng.randf_range(7, 11)
			var hh := rng.randf_range(5, 8)
			add_mesh(self, box(Vector3(w, hh, w * 0.85)), wall_mats[(cluster + k) % 4],
				Vector3(x, h + hh * 0.5, z), Vector3(0, rng.randf_range(-0.4, 0.4), 0))
			add_mesh(self, cyl(0.1, w * 0.72, 3.2), roof_mat,
				Vector3(x, h + hh + 1.4, z), Vector3(0, PI / 4, 0))
			for wn in 3:
				add_mesh(self, box(Vector3(0.25, 2.1, 1.7)), win_mat,
					Vector3(x - side * (w * 0.5 + 0.12), h + 2.0 + wn * 1.9,
						z + rng.randf_range(-w * 0.3, w * 0.3)))
			add_mesh(self, sphere(0.42), win_mat,
				Vector3(x - side * (w * 0.5 + 0.7), h + 3.1, z))
	# Fishing boats with lanterns on the water.
	var hull_mat := mat(Color(0.45, 0.22, 0.16))
	var lamp_mat := mat(Color(1.0, 0.66, 0.28), 1, 0, 3.0)
	var wake_mat := StandardMaterial3D.new()
	wake_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wake_mat.albedo_color = Color(0.80, 0.90, 0.94, 0.16)
	wake_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in 16:
		var x := rng.randf_range(-58, 58)
		var z := rng.randf_range(-60, -2350)
		var heading := rng.randf_range(0, TAU)
		add_mesh(self, box(Vector3(3.2, 1.6, 9)), hull_mat, Vector3(x, 0.8, z),
			Vector3(0, heading, 0))
		add_mesh(self, box(Vector3(2.4, 1.0, 3.4)), mat(Color(0.72, 0.62, 0.48)),
			Vector3(x, 2.0, z), Vector3(0, heading, 0))
		add_mesh(self, cyl(0.09, 0.12, 5.6), mat(Color(0.30, 0.22, 0.16)),
			Vector3(x, 4.4, z))
		add_mesh(self, sphere(0.55), lamp_mat, Vector3(x, 7.2, z))
		var wake := PlaneMesh.new()
		wake.size = Vector2(4.5, 17.0)
		var wk := add_mesh(self, wake, wake_mat,
			Vector3(x + sin(heading) * 10.0, 0.35, z + cos(heading) * 10.0),
			Vector3(0, heading, 0))
		wk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Rock skerries with foam collars scattered off both shores.
	var rock_mat := mat(Color(0.20, 0.24, 0.30), 0.95)
	for i in 26:
		var side := 1.0 if i % 2 == 0 else -1.0
		var rx := side * rng.randf_range(72.0, 104.0)
		var rz := rng.randf_range(240.0, -2450.0)
		var rs := rng.randf_range(2.2, 5.5)
		add_mesh(self, sphere(rs), rock_mat, Vector3(rx, rs * 0.18, rz),
			Vector3(0, rng.randf_range(0, TAU), 0), Vector3(1.25, 0.55, 1.0))
		var collar := TorusMesh.new()
		collar.inner_radius = rs * 1.25
		collar.outer_radius = rs * 1.55
		collar.rings = 26
		collar.ring_segments = 6
		var cm2 := add_mesh(self, collar, wake_mat, Vector3(rx, 0.4, rz))
		cm2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Lighthouse on the point, sweeping beam.
	var lx := 118.0
	var lz := -760.0
	var lh := terrain_h(lx, lz)
	add_mesh(self, cyl(3.2, 4.6, 30), mat(Color(0.92, 0.90, 0.86)), Vector3(lx, lh + 15, lz))
	add_mesh(self, cyl(3.9, 4.2, 6), mat(Color(0.78, 0.24, 0.18)), Vector3(lx, lh + 19, lz))
	add_mesh(self, sphere(2.6), mat(Color(1.0, 0.85, 0.5), 1, 0, 3.2), Vector3(lx, lh + 32, lz))
	var beam := cyl(0.6, 13.0, 150.0)
	var bm := StandardMaterial3D.new()
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.albedo_color = Color(1.0, 0.88, 0.55, 0.04)
	bm.emission_enabled = true
	bm.emission = Color(1.0, 0.85, 0.5)
	bm.emission_energy_multiplier = 0.8
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var beam_mi := add_mesh(self, beam, bm, Vector3(lx - 66, lh + 30, lz - 24),
		Vector3(deg_to_rad(90), 0, deg_to_rad(78)))
	beam_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var core := cyl(0.3, 5.0, 150.0)
	var cm := bm.duplicate() as StandardMaterial3D
	cm.albedo_color = Color(1.0, 0.92, 0.65, 0.05)
	var core_mi := add_mesh(self, core, cm, Vector3(lx - 66, lh + 30, lz - 24),
		Vector3(deg_to_rad(90), 0, deg_to_rad(78)))
	core_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func build_warm_reflections() -> void:
	# Elongated amber light streaks under lanterns/strip/lighthouse so the
	# water carries warm reflections, not only aurora sheen (panel rev8).
	var rm := StandardMaterial3D.new()
	rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	rm.albedo_color = Color(1.0, 0.62, 0.26, 0.16)
	rm.emission_enabled = true
	rm.emission = Color(1.0, 0.58, 0.22)
	rm.emission_energy_multiplier = 0.9
	rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var rrng := RandomNumberGenerator.new()
	rrng.seed = 20261225
	var spots: Array = []
	for k in 11:
		spots.append(Vector3(-16.5, 0.36, -2220.0 - k * 20.0))
		spots.append(Vector3(16.5, 0.36, -2220.0 - k * 20.0))
	spots.append(Vector3(96, 0.36, -760))
	for cluster in 14:
		var side := 1.0 if cluster % 2 == 0 else -1.0
		spots.append(Vector3(side * 88.0, 0.36, -120.0 - cluster * 175.0))
	for sp in spots:
		var streak := PlaneMesh.new()
		streak.size = Vector2(rrng.randf_range(2.4, 4.2), rrng.randf_range(26.0, 48.0))
		var mi := add_mesh(self, streak, rm,
			sp + Vector3(rrng.randf_range(-3, 3), 0, rrng.randf_range(-8, 8)),
			Vector3(0, rrng.randf_range(-0.06, 0.06), 0))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func build_gates() -> void:
	for i in 8:
		var p := gate_pos(i)
		var is_next := i == gate_idx
		var col := Color(1.0, 0.52, 0.10) if is_next else Color(0.05, 0.80, 0.70)
		var torus := TorusMesh.new()
		torus.inner_radius = 15.0
		torus.outer_radius = 16.6
		torus.rings = 48
		torus.ring_segments = 12
		var mi := add_mesh(self, torus, mat(col, 0.4, 0.2, 0.85 if is_next else 0.62), p, Vector3(PI / 2, 0, 0))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gate_nodes.append(mi)
		mi.set_meta("gate_i", i)
		# Beacon pips around the ring.
		var pip_mat := mat(Color(1.0, 0.82, 0.42), 1, 0, 1.15)
		for k in 8:
			var a := TAU * float(k) / 8.0
			add_mesh(self, sphere(0.85), pip_mat,
				p + Vector3(cos(a) * 15.8, sin(a) * 15.8, 0))
		# Light pillar so the gate reads from far off.
		var pillar := cyl(1.1, 2.6, p.y)
		var pm := StandardMaterial3D.new()
		pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		pm.albedo_color = Color(col.r, col.g, col.b, 0.055)
		pm.emission_enabled = true
		pm.emission = col
		pm.emission_energy_multiplier = 0.35
		pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var pil := add_mesh(self, pillar, pm, Vector3(p.x, p.y * 0.5, p.z))
		pil.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func build_strip_buoy() -> void:
	# Lit landing strip on the water: deck + edge lanterns + threshold bar.
	var sp := strip_pos()
	# Floating deck: skirted slab on twin pontoons, lamp posts, painted
	# centreline dashes and light streaks reflected on the water.
	add_mesh(self, box(Vector3(26, 1.6, 210)), mat(Color(0.16, 0.20, 0.26), 0.6, 0.3),
		Vector3(sp.x, 0.9, sp.z))
	add_mesh(self, box(Vector3(27.5, 0.5, 212)), mat(Color(0.10, 0.13, 0.19), 0.7, 0.2),
		Vector3(sp.x, 0.15, sp.z))
	# Twin pontoons riding proud of the skirt so the deck reads as floating
	# (rev4 panel: pontoons unreadable, buried under the slab).
	var pontoon_mat := mat(Color(0.84, 0.42, 0.17), 0.5, 0.25, 0.16)
	var collar_mat := mat(Color(0.16, 0.19, 0.25), 0.45, 0.55)
	var pontoon_foam := StandardMaterial3D.new()
	pontoon_foam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pontoon_foam.albedo_color = Color(0.80, 0.88, 0.90, 0.42)
	pontoon_foam.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for px in [-15.4, 15.4]:
		# Fat tube (r 3.0) riding high beside the skirt with dark steel
		# collars every ~33 m so it reads as a segmented pontoon, not a line
		# (rev5 panel: orange line only).
		add_mesh(self, cyl(3.0, 3.0, 198), pontoon_mat,
			Vector3(sp.x + px, 0.25, sp.z), Vector3(PI / 2, 0, 0))
		for ez in [-99.0, 99.0]:
			add_mesh(self, sphere(3.0), pontoon_mat,
				Vector3(sp.x + px, 0.25, sp.z + ez))
		for k in 6:
			add_mesh(self, cyl(3.22, 3.22, 2.2), collar_mat,
				Vector3(sp.x + px, 0.25, sp.z - 82.5 + k * 33.0), Vector3(PI / 2, 0, 0))
			add_mesh(self, box(Vector3(4.6, 0.7, 1.0)), mat(Color(0.14, 0.17, 0.22), 0.5, 0.5),
				Vector3(sp.x + px * 0.84, 1.15, sp.z - 85.0 + k * 34.0))
		var wash := PlaneMesh.new()
		wash.size = Vector2(9.0, 206.0)
		var wash_mi := add_mesh(self, wash, pontoon_foam,
			Vector3(sp.x + px, 0.30, sp.z))
		wash_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dash_mat := mat(Color(0.95, 0.90, 0.78), 0.7, 0, 0.5)
	for k in 10:
		add_mesh(self, box(Vector3(1.1, 0.14, 7.0)), dash_mat,
			Vector3(sp.x, 1.78, sp.z + 92.0 - k * 20.0))
	var streak_mat := StandardMaterial3D.new()
	streak_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	streak_mat.albedo_color = Color(0.45, 1.0, 0.85, 0.14)
	streak_mat.emission_enabled = true
	streak_mat.emission = Color(0.4, 0.95, 0.8)
	streak_mat.emission_energy_multiplier = 0.7
	streak_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for sx in [-16.5, 16.5]:
		var streak := PlaneMesh.new()
		streak.size = Vector2(5.0, 205.0)
		var st := add_mesh(self, streak, streak_mat, Vector3(sp.x + sx, 0.32, sp.z))
		st.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var edge := mat(Color(0.45, 1.0, 0.85), 1, 0, 2.8)
	var amber := mat(Color(1.0, 0.70, 0.30), 1, 0, 2.8)
	var post_mat := mat(Color(0.12, 0.14, 0.18), 0.5, 0.5)
	for k in 11:
		var z := sp.z + 100.0 - k * 20.0
		for ex in [-13.0, 13.0]:
			add_mesh(self, cyl(0.14, 0.14, 3.4), post_mat, Vector3(sp.x + ex, 3.2, z))
			add_mesh(self, sphere(0.8), edge, Vector3(sp.x + ex, 5.1, z))
	for k in 5:
		add_mesh(self, sphere(0.9), amber, Vector3(sp.x - 10 + k * 5, 1.8, sp.z + 104))
	# Rescue buoy: red-white float with a pulsing ring.
	var bp := buoy_pos()
	add_mesh(self, cyl(2.2, 2.8, 4.5), mat(Color(0.85, 0.25, 0.18)), Vector3(bp.x, 2.2, bp.z))
	add_mesh(self, cyl(2.35, 2.35, 1.4), mat(Color(0.95, 0.93, 0.88)), Vector3(bp.x, 3.4, bp.z))
	add_mesh(self, sphere(0.9), amber, Vector3(bp.x, 5.6, bp.z))
	var ring := TorusMesh.new()
	ring.inner_radius = 9.0
	ring.outer_radius = 9.7
	ring.rings = 40
	ring.ring_segments = 8
	add_mesh(self, ring, mat(Color(1.0, 0.72, 0.30), 0.5, 0, 1.4),
		Vector3(bp.x, 0.7, bp.z))

func build_rain() -> void:
	var rain := CPUParticles3D.new()
	rain.amount = 900
	rain.lifetime = 0.9
	rain.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	rain.emission_box_extents = Vector3(90, 45, 90)
	# Whole emitter raked by the crosswind so drops fall slanted, not vertical.
	rain.direction = Vector3(0.08, -1, 0.05)
	rain.spread = 3.0
	rain.rotation.z = -0.60
	rain.initial_velocity_min = 62.0
	rain.initial_velocity_max = 88.0
	rain.gravity = Vector3.ZERO
	rain.scale_amount_min = 0.6
	rain.scale_amount_max = 1.1
	var drop := box(Vector3(0.045, 2.1, 0.045))
	var dm := StandardMaterial3D.new()
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.albedo_color = Color(0.75, 0.88, 1.0, 0.32)
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	drop.material = dm
	rain.mesh = drop
	rain.position = Vector3(0, 70, -120)
	rain.name = "Rain"
	add_child(rain)


func build_atmosphere() -> void:
	# Monsoon storm banks: dark flattened cloud masses shouldering the fjord,
	# kept off the centre so the aurora still reads through the gap.
	var cloud_shader := Shader.new()
	cloud_shader.code = """
shader_type spatial;
render_mode unshaded, depth_draw_never;
uniform vec4 tint : source_color = vec4(0.06, 0.09, 0.17, 0.7);
void fragment() {
	float soft = pow(clamp(dot(NORMAL, VIEW), 0.0, 1.0), 1.5);
	ALBEDO = tint.rgb;
	ALPHA = tint.a * soft;
	EMISSION = tint.rgb * 0.4;
}
"""
	var cloud_mats: Array = []
	for cc in [Color(0.045, 0.07, 0.14, 0.30), Color(0.07, 0.10, 0.19, 0.26),
			Color(0.11, 0.15, 0.25, 0.22)]:
		var cm := ShaderMaterial.new()
		cm.shader = cloud_shader
		cm.set_shader_parameter("tint", cc)
		cloud_mats.append(cm)
	var crng := RandomNumberGenerator.new()
	crng.seed = 20261222
	for bank in 26:
		var side := 1.0 if bank % 2 == 0 else -1.0
		var bx := side * crng.randf_range(460.0, 760.0)
		var by := crng.randf_range(285.0, 385.0)
		var bz := crng.randf_range(150.0, -2350.0)
		for puff in 3:
			var sc := Vector3(crng.randf_range(65.0, 115.0),
				crng.randf_range(20.0, 34.0), crng.randf_range(36.0, 62.0))
			var mi := add_mesh(self, sphere(1.0), cloud_mats[(bank + puff) % 3],
				Vector3(bx + crng.randf_range(-60, 60), by + puff * 9.0,
					bz + crng.randf_range(-50, 50)), Vector3.ZERO, sc)
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Far cloud wall closing the head of the fjord.
	for puff in 5:
		var mi2 := add_mesh(self, sphere(1.0), cloud_mats[puff % 3],
			Vector3(-360.0 + puff * 180.0, 300.0 + (puff % 2) * 36.0, -2520.0),
			Vector3.ZERO, Vector3(150.0, 42.0, 60.0))
		mi2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Low mist sheets hugging the water, edges faded by shader.
	var mist_shader := Shader.new()
	mist_shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float strength = 0.16;
void fragment() {
	float fx = 1.0 - abs(UV.x - 0.5) * 2.0;
	float fy = sin(UV.y * 3.14159);
	ALBEDO = vec3(0.72, 0.83, 0.92);
	ALPHA = pow(fx, 1.6) * fy * strength;
	EMISSION = vec3(0.16, 0.24, 0.34);
}
"""
	for sheet in [[-1450.0, 12.0, 0.045], [-1950.0, 11.0, 0.04],
			[-2350.0, 14.0, 0.05]]:
		var quad := QuadMesh.new()
		quad.size = Vector2(270.0, float(sheet[1]) * 1.7)
		var sm := ShaderMaterial.new()
		sm.shader = mist_shader
		sm.set_shader_parameter("strength", float(sheet[2]))
		var mi3 := add_mesh(self, quad, sm, Vector3(0, float(sheet[1]) * 0.55, float(sheet[0])))
		mi3.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Distant storm glow over the left ridge: a cluster of fresnel-soft cloud
	# masses lit from inside (rev4 panel: single sphere read as a flat oval).
	# Alpha pulses in _process via the "pulse" uniform. No frozen bolt.
	var glow_shader := Shader.new()
	glow_shader.code = """
shader_type spatial;
render_mode unshaded, depth_draw_never;
uniform float pulse = 0.1;
uniform float gain = 1.0;
void fragment() {
	float soft = pow(clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.2);
	ALBEDO = vec3(0.70, 0.76, 1.0);
	ALPHA = pulse * gain * soft;
	EMISSION = vec3(0.62, 0.68, 1.0) * pulse * gain * soft;
}
"""
	# Storm-glow cluster removed rev7: panel read it as a flat oval disc.
	lightning_light = OmniLight3D.new()
	lightning_light.light_color = Color(0.78, 0.82, 1.0)
	lightning_light.light_energy = 0.22
	lightning_light.omni_range = 1100.0
	lightning_light.position = Vector3(-215, 190, -1380)
	add_child(lightning_light)

# ---------- the plane ----------
func build_plane() -> void:
	plane = Node3D.new()
	add_child(plane)
	var cream := mat(Color(0.90, 0.81, 0.66), 0.5, 0.12)
	var navy := mat(Color(0.10, 0.18, 0.34), 0.4, 0.25)
	var red := mat(Color(0.80, 0.26, 0.18), 0.5, 0.1)
	var brass := mat(Color(0.85, 0.62, 0.28), 0.35, 0.7)
	var glass := mat(Color(0.35, 0.62, 0.78), 0.15, 0.4, 0.35)
	# Fuselage: capsule along -Z (nose forward), navy belly band, brass spine.
	var fus := CapsuleMesh.new()
	fus.radius = 1.55
	fus.height = 11.5
	fus.radial_segments = 20
	add_mesh(plane, fus, cream, Vector3(0, 0, 0), Vector3(PI / 2, 0, 0))
	add_mesh(plane, box(Vector3(2.2, 0.5, 8.5)), navy, Vector3(0, -1.15, 0.4))
	# Navy cheatline + red pinstripe so the fuselage reads against sky and water.
	for side in [-1.0, 1.0]:
		add_mesh(plane, box(Vector3(0.16, 0.85, 7.6)), navy, Vector3(side * 1.42, -0.18, 0.3))
		add_mesh(plane, box(Vector3(0.16, 0.28, 7.6)), red, Vector3(side * 1.44, 0.42, 0.3))
	add_mesh(plane, box(Vector3(0.5, 0.35, 7.5)), brass, Vector3(0, 1.45, 0.6))
	# Cockpit canopy + lit cabin windows.
	canopy_node = add_mesh(plane, sphere(1.25), glass, Vector3(0, 1.05, -3.1),
		Vector3.ZERO, Vector3(1.0, 0.72, 1.5))
	var win := mat(Color(1.0, 0.76, 0.40), 1, 0, 2.0)
	for k in 4:
		add_mesh(plane, sphere(0.30), win, Vector3(-1.48, 0.45, -1.4 + k * 1.5))
		add_mesh(plane, sphere(0.30), win, Vector3(1.48, 0.45, -1.4 + k * 1.5))
	# High wing with red tips, slight dihedral via two panels.
	for side in [-1.0, 1.0]:
		var wing := add_mesh(plane, box(Vector3(8.6, 0.32, 2.6)), cream,
			Vector3(side * 4.6, 1.55, -0.7), Vector3(0, 0, side * deg_to_rad(4)))
		add_mesh(plane, box(Vector3(1.7, 0.36, 2.6)), red,
			Vector3(side * 8.6, 1.86, -0.7), Vector3(0, 0, side * deg_to_rad(4)))
		add_mesh(plane, box(Vector3(8.6, 0.14, 0.5)), navy,
			Vector3(side * 4.6, 1.36, 0.45), Vector3(0, 0, side * deg_to_rad(4)))
		# Engine nacelle + spinning prop + translucent blur disc.
		add_mesh(plane, cyl(0.85, 0.95, 3.6), navy, Vector3(side * 3.4, 1.05, -1.5),
			Vector3(PI / 2, 0, 0))
		add_mesh(plane, sphere(0.55), brass, Vector3(side * 3.4, 1.05, -3.45))
		var prop := Node3D.new()
		prop.position = Vector3(side * 3.4, 1.05, -3.55)
		plane.add_child(prop)
		for b in 3:
			add_mesh(prop, box(Vector3(0.22, 3.1, 0.10)), mat(Color(0.20, 0.14, 0.10), 0.5),
				Vector3.ZERO, Vector3(0, 0, TAU * float(b) / 3.0))
		props.append(prop)
		var disc := cyl(1.75, 1.75, 0.06)
		var dm := StandardMaterial3D.new()
		dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		dm.albedo_color = Color(0.85, 0.90, 0.95, 0.13)
		dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		dm.albedo_color = Color(0.85, 0.90, 0.95, 0.07)
		var disc_mi := add_mesh(plane, disc, dm, Vector3(side * 3.4, 1.05, -3.6),
			Vector3(PI / 2, 0, 0))
		disc_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Wing roundel + translucent vortex trail streaming off the tip.
		add_mesh(plane, cyl(1.05, 1.05, 0.10), navy, Vector3(side * 6.4, 1.86, -0.7))
		add_mesh(plane, cyl(0.55, 0.55, 0.12), red, Vector3(side * 6.4, 1.87, -0.7))
		var trail_mat := StandardMaterial3D.new()
		trail_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		trail_mat.albedo_color = Color(0.88, 0.94, 1.0, 0.07)
		trail_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var trail := add_mesh(plane, box(Vector3(0.22, 0.08, 8.0)), trail_mat,
			Vector3(side * 9.3, 1.95, 3.4), Vector3(deg_to_rad(2.5), 0, 0))
		trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Floats on struts (red, with brass caps).
		add_mesh(plane, cyl(0.55, 0.35, 6.4), red, Vector3(side * 2.3, -2.9, -0.5),
			Vector3(PI / 2, 0, 0))
		add_mesh(plane, sphere(0.5), brass, Vector3(side * 2.3, -2.9, -3.7))
		add_mesh(plane, box(Vector3(0.18, 1.9, 0.18)), navy, Vector3(side * 2.0, -1.9, -2.2),
			Vector3(0, 0, side * deg_to_rad(18)))
		add_mesh(plane, box(Vector3(0.18, 1.9, 0.18)), navy, Vector3(side * 2.0, -1.9, 1.2),
			Vector3(0, 0, side * deg_to_rad(18)))
	# Tail: fin + stabilisers, red with brass ledger stripe.
	add_mesh(plane, box(Vector3(0.28, 3.0, 2.2)), red, Vector3(0, 1.9, 5.0),
		Vector3(deg_to_rad(-12), 0, 0))
	add_mesh(plane, box(Vector3(5.6, 0.26, 1.7)), cream, Vector3(0, 0.75, 5.3))
	add_mesh(plane, box(Vector3(0.34, 0.5, 2.0)), brass, Vector3(0, 2.6, 5.05),
		Vector3(deg_to_rad(-12), 0, 0))
	# Rescue pod slung under the belly, white cross on red.
	pod_node = add_mesh(plane, box(Vector3(1.5, 1.5, 2.4)), red, Vector3(0, -2.2, 0.2))
	add_mesh(plane, box(Vector3(0.9, 0.3, 0.1)), mat(Color(0.97, 0.95, 0.9), 1, 0, 0.6),
		Vector3(0, -2.2, 1.45))
	add_mesh(plane, box(Vector3(0.3, 0.9, 0.1)), mat(Color(0.97, 0.95, 0.9), 1, 0, 0.6),
		Vector3(0, -2.2, 1.45))
	# Nav beacons: red port, green starboard, white tail, each with a halo
	# shell so the lights read at duel-thumbnail size.
	for beacon in [[Color(1, 0.22, 0.16), Vector3(-9.5, 1.9, -0.7)],
			[Color(0.25, 1, 0.5), Vector3(9.5, 1.9, -0.7)],
			[Color(1, 0.96, 0.88), Vector3(0, 0.9, 6.2)]]:
		var bc: Color = beacon[0]
		add_mesh(plane, sphere(0.17), mat(bc, 1, 0, 2.0), beacon[1])
		var halo_m := StandardMaterial3D.new()
		halo_m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		halo_m.albedo_color = Color(bc.r, bc.g, bc.b, 0.07)
		halo_m.emission_enabled = true
		halo_m.emission = bc
		halo_m.emission_energy_multiplier = 1.4
		halo_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var halo_mi := add_mesh(plane, sphere(0.32), halo_m, beacon[1])
		halo_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var glow := OmniLight3D.new()
	glow.light_color = Color(1.0, 0.78, 0.5)
	glow.light_energy = 0.12
	glow.omni_range = 17.0
	glow.position = Vector3(0, 3.5, -0.5)
	plane.add_child(glow)
	var head := SpotLight3D.new()
	head.light_color = Color(1.0, 0.9, 0.7)
	head.light_energy = 0.55
	head.spot_range = 260.0
	head.spot_angle = 9.0
	head.position = Vector3(0, 0.4, -4)
	head.rotation_degrees = Vector3(-4, 180, 0)
	plane.add_child(head)

# ---------- UI ----------
func panel_style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.03, 0.06, 0.13, 0.97)
	s.border_color = Color(0.85, 0.62, 0.28)
	s.set_border_width_all(2)
	s.set_corner_radius_all(10)
	s.set_content_margin_all(14)
	return s

func make_label(parent: Node, text: String, size_px: int, color: Color,
		at: Vector2, align := HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size_px)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.75))
	l.add_theme_constant_override("shadow_offset_x", 2)
	l.add_theme_constant_override("shadow_offset_y", 2)
	l.position = at
	l.horizontal_alignment = align
	parent.add_child(l)
	return l

func hud_panel(at: Vector2, w: float, key := "") -> VBoxContainer:
	var p := PanelContainer.new()
	if key != "":
		hud_panels[key] = p
	p.add_theme_stylebox_override("panel", panel_style())
	p.position = at
	p.custom_minimum_size = Vector2(w, 0)
	ui_root.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	p.add_child(v)
	return v

func build_ui() -> void:
	ui_root = CanvasLayer.new()
	add_child(ui_root)
	var cream := Color(0.97, 0.93, 0.84)
	var brass := Color(1.0, 0.78, 0.42)
	var teal := Color(0.45, 1.0, 0.88)
	# Left: flight data. Right: airframe. Centre top: objective.
	var left := hud_panel(Vector2(18, 16), 252, "left")
	hud_labels["ledger"] = make_label(left, "NIGHTFREIGHT LEDGER", 15, brass, Vector2.ZERO)
	hud_labels["alt"] = make_label(left, "ALT 0837 ft", 34, cream, Vector2.ZERO)
	hud_labels["spd"] = make_label(left, "SPD 138 kt   HDG 004°", 20, cream, Vector2.ZERO)
	hud_labels["vs"] = make_label(left, "V/S +23.0 m/s", 17, teal, Vector2.ZERO)
	var right := hud_panel(Vector2(1280 - 308 - 18, 16), 308, "right")
	hud_labels["airframe"] = make_label(right, "AIRFRAME", 15, brass, Vector2.ZERO)
	for key in ["fuel", "wing", "engine", "belly"]:
		hud_labels[key] = make_label(right, "", 18, cream, Vector2.ZERO)
	var centre := hud_panel(Vector2(440, 16), 400, "centre")
	hud_labels["objective"] = make_label(centre, "", 24, cream, Vector2.ZERO,
		HORIZONTAL_ALIGNMENT_CENTER)
	hud_labels["subobjective"] = make_label(centre, "", 17, brass, Vector2.ZERO,
		HORIZONTAL_ALIGNMENT_CENTER)
	hud_labels["message"] = make_label(ui_root, "", 40, brass, Vector2(240, 150),
		HORIZONTAL_ALIGNMENT_CENTER)
	hud_labels["message"].size = Vector2(800, 60)
	# Route strip along the bottom (gates -> drop -> strip).
	hud_labels["route"] = make_label(ui_root, "", 18, teal, Vector2(190, 688),
		HORIZONTAL_ALIGNMENT_CENTER)
	hud_labels["route"].size = Vector2(900, 26)
	# Gauges (cockpit only).
	gauges = Gauges.new()
	gauges.position = Vector2.ZERO
	gauges.size = Vector2(1280, 720)
	gauges.visible = false
	ui_root.add_child(gauges)
	if mode == "cover":
		build_cover_ui(cream, brass, teal)
	elif mode == "chart":
		build_chart_ui(cream, brass, teal)
	elif mode == "manifest":
		build_manifest_ui(cream, brass, teal)
	elif mode == "action":
		build_action_ui(cream, brass, teal)
	elif mode == "approach":
		build_approach_ui(cream, brass, teal)
	refresh_hud()

func big_panel(at: Vector2, size_px: Vector2) -> VBoxContainer:
	var p := PanelContainer.new()
	var s := panel_style()
	s.bg_color = Color(0.03, 0.06, 0.13, 0.97)
	s.set_border_width_all(3)
	s.set_content_margin_all(26)
	p.add_theme_stylebox_override("panel", s)
	p.position = at
	p.size = size_px
	ui_root.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	p.add_child(v)
	return v

func build_cover_ui(cream: Color, brass: Color, teal: Color) -> void:
	for k in ["left", "right", "centre"]:
		hud_panels[k].visible = false
	hud_labels["route"].visible = false
	# Compact title plate high on the frame: the gate ring and moon stay clear
	# of it, and every line of type sits inside with padding to spare.
	var plate := PanelContainer.new()
	var ps := panel_style()
	ps.bg_color = Color(0.02, 0.05, 0.11, 0.62)
	ps.border_color = Color(0.85, 0.62, 0.28, 0.55)
	plate.add_theme_stylebox_override("panel", ps)
	plate.position = Vector2(322, 28)
	plate.size = Vector2(636, 160)
	ui_root.add_child(plate)
	var title := make_label(ui_root, "NIGHTFREIGHT", 62, cream, Vector2(352, 40),
		HORIZONTAL_ALIGNMENT_CENTER)
	title.size = Vector2(576, 78)
	var sub := make_label(ui_root, "M O N S O O N   L E D G E R", 27, brass,
		Vector2(352, 118), HORIZONTAL_ALIGNMENT_CENTER)
	sub.size = Vector2(576, 36)
	var tag := make_label(ui_root,
		"A blue-hour mail run under aurora, through four storm fronts", 17, teal,
		Vector2(362, 154), HORIZONTAL_ALIGNMENT_CENTER)
	tag.size = Vector2(556, 26)
	# Chase-view flight pill: altitude, speed, heading stay on screen.
	var pill := PanelContainer.new()
	var pill_style := panel_style()
	pill_style.bg_color = Color(0.02, 0.05, 0.11, 0.62)
	pill_style.border_color = Color(0.85, 0.62, 0.28, 0.45)
	pill_style.set_content_margin_all(10)
	pill.add_theme_stylebox_override("panel", pill_style)
	pill.position = Vector2(18, 16)
	pill.size = Vector2(298, 44)
	ui_root.add_child(pill)
	make_label(ui_root, "ALT 828 ft · SPD 136 kt · HDG 002°", 17, cream,
		Vector2(28, 26), HORIZONTAL_ALIGNMENT_CENTER).size = Vector2(278, 28)
	# Controls on their own slim plate so they never fight the water glitter.
	var foot_plate := PanelContainer.new()
	var fps := panel_style()
	fps.bg_color = Color(0.02, 0.05, 0.11, 0.55)
	fps.border_color = Color(0.85, 0.62, 0.28, 0.35)
	foot_plate.add_theme_stylebox_override("panel", fps)
	foot_plate.position = Vector2(282, 648)
	foot_plate.size = Vector2(716, 46)
	ui_root.add_child(foot_plate)
	var foot := make_label(ui_root,
		"WASD pitch & roll · Shift/Ctrl throttle · Space drop pod · C cockpit · Enter fly",
		18, cream, Vector2(302, 659), HORIZONTAL_ALIGNMENT_CENTER)
	foot.size = Vector2(676, 28)

func grid_row(parent: Node, cells: Array, widths: Array, size_px: int,
		color: Color) -> void:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	parent.add_child(h)
	for i in cells.size():
		var l := make_label(h, String(cells[i]), size_px, color, Vector2.ZERO)
		l.custom_minimum_size = Vector2(float(widths[i]), 0)

func build_chart_ui(cream: Color, brass: Color, teal: Color) -> void:
	for k in ["left", "right", "centre"]:
		hud_panels[k].visible = false
	hud_labels["route"].visible = false
	var v := big_panel(Vector2(140, 32), Vector2(1000, 656))
	make_label(v, "CHART ROOM — THE MONSOON LEDGER", 34, brass, Vector2.ZERO,
		HORIZONTAL_ALIGNMENT_CENTER)
	make_label(v, "Sortie 4 of 12 · Front II — Glass Monsoon · stamps 60 · feats 11/24",
		21, teal, Vector2.ZERO, HORIZONTAL_ALIGNMENT_CENTER)
	# Campaign route: 12 sorties, each number bound to its own node cell.
	var nodes := HBoxContainer.new()
	nodes.add_theme_constant_override("separation", 0)
	nodes.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(nodes)
	for i in 12:
		var cell := VBoxContainer.new()
		cell.custom_minimum_size = Vector2(62, 0)
		cell.add_theme_constant_override("separation", 0)
		nodes.add_child(cell)
		var mark := "●" if i < 3 else ("◉" if i == 3 else "○")
		var nl := make_label(cell, mark, 30, teal if i == 3 else cream, Vector2.ZERO,
			HORIZONTAL_ALIGNMENT_CENTER)
		nl.custom_minimum_size = Vector2(62, 0)
		var num := make_label(cell, str(i + 1), 16, brass, Vector2.ZERO,
			HORIZONTAL_ALIGNMENT_CENTER)
		num.custom_minimum_size = Vector2(62, 0)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 34)
	v.add_child(cols)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 5)
	cols.add_child(left)
	make_label(left, "REFITS — press 1–6 to buy with stamps", 22, brass, Vector2.ZERO)
	for i in 6:
		var r: Array = REFITS[i]
		var afford: bool = owned[i] or stamps >= int(r[1])
		var state := "FITTED" if owned[i] else (
			"%d stamps" % int(r[1]) if afford
			else "%d stamps · need %d" % [int(r[1]), int(r[1]) - stamps])
		var col := teal if owned[i] else (
			cream if afford else Color(0.45, 0.48, 0.55))
		grid_row(left, [str(i + 1), "%s · %s" % [String(r[0]), REFIT_TIER[i]],
			state], [28, 228, 172], 21, col)
		var fx := make_label(left, "      " + String(REFIT_FX[i]), 14,
			Color(0.62, 0.78, 0.82) if afford else Color(0.40, 0.44, 0.52),
			Vector2.ZERO)
		fx.custom_minimum_size = Vector2(438, 0)
	make_label(left, "AIRFRAME — wing 100 · engine 100 · belly 100 · fuel 84%",
		19, teal, Vector2.ZERO)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 6)
	cols.add_child(side)
	make_label(side, "ROUTE — SORTIE 4, STAGE 1", 22, brass, Vector2.ZERO)
	var map := ChartMap.new()
	map.custom_minimum_size = Vector2(330, 252)
	side.add_child(map)
	make_label(side, "Front II rain · crosswind gusting", 18, teal, Vector2.ZERO)
	make_label(v, "18 refits across 6 airframe systems · Enter — fly sortie 4, stage 1",
		19, cream, Vector2.ZERO, HORIZONTAL_ALIGNMENT_CENTER)

func build_manifest_ui(cream: Color, brass: Color, teal: Color) -> void:
	for k in ["left", "right", "centre"]:
		hud_panels[k].visible = false
	hud_labels["route"].visible = false
	var v := big_panel(Vector2(240, 70), Vector2(800, 580))
	make_label(v, "MANIFEST — SORTIE 4, STAGE 1", 34, brass, Vector2.ZERO,
		HORIZONTAL_ALIGNMENT_CENTER)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 30)
	v.add_child(cols)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 10)
	cols.add_child(left)
	for row in manifest_rows():
		grid_row(left, [row[0], row[1]], [225, 290], 24, cream)
	var stamp := VBoxContainer.new()
	stamp.add_theme_constant_override("separation", 4)
	cols.add_child(stamp)
	make_label(stamp, "✦", 40, brass, Vector2.ZERO, HORIZONTAL_ALIGNMENT_CENTER)
	make_label(stamp, "GRADE", 22, brass, Vector2.ZERO, HORIZONTAL_ALIGNMENT_CENTER)
	make_label(stamp, "S", 92, teal, Vector2.ZERO, HORIZONTAL_ALIGNMENT_CENTER)
	make_label(stamp, "ledger balanced", 17, cream, Vector2.ZERO,
		HORIZONTAL_ALIGNMENT_CENTER)
	make_label(v, "Enter — fly sortie 4, stage 2", 20, brass, Vector2.ZERO,
		HORIZONTAL_ALIGNMENT_CENTER)

func manifest_rows() -> Array:
	# One ledger story across every screenshot: chart room holds 60 stamps and
	# 84% fuel before the stage; the manifest closes it at +85 stamps (145 in
	# hand) and 76% fuel, belly scraped to 96 on the way through.
	return [
		["Sky-gates threaded", "7 / 8"],
		["Best combo", "x4"],
		["Rescue pod splash", "6.2 m from buoy"],
		["Landing", "lit strip, centred"],
		["Airframe", "wing 100 · engine 100 · belly 96"],
		["Fuel remaining", "76%"],
		["Stamps earned", "+85  (145 in hand)"],
		["Feats unlocked", "11 / 24"],
	]

func build_action_ui(cream: Color, brass: Color, teal: Color) -> void:
	# In-flight ledger card over the live drop moment. Every row is true of
	# THIS moment: pod splashed, strip still ahead, grade only projected
	# until touchdown seals it.
	for k in ["left", "right", "centre"]:
		hud_panels[k].visible = false
	hud_labels["route"].visible = false
	# Callout on its own dark pill, above the rain layer.
	var pill := PanelContainer.new()
	var pill_style := panel_style()
	pill_style.bg_color = Color(0.02, 0.05, 0.11, 0.78)
	pill_style.set_content_margin_all(10)
	pill.add_theme_stylebox_override("panel", pill_style)
	pill.position = Vector2(660, 44)
	pill.size = Vector2(560, 52)
	ui_root.add_child(pill)
	hud_labels["message"].position = Vector2(680, 54)
	hud_labels["message"].size = Vector2(525, 36)
	hud_labels["message"].add_theme_font_size_override("font_size", 27)
	hud_labels["message"].move_to_front()
	var v := big_panel(Vector2(26, 104), Vector2(392, 414))
	make_label(v, "MANIFEST", 28, brass, Vector2.ZERO, HORIZONTAL_ALIGNMENT_CENTER)
	make_label(v, "Sortie 4, stage 1 — pod away, strip ahead", 16, teal,
		Vector2.ZERO, HORIZONTAL_ALIGNMENT_CENTER)
	for row in [
			["Sky-gates threaded", "7 / 8"],
			["Best combo", "x4"],
			["Rescue pod splash", "6.2 m from buoy"],
			["Landing", "approach — strip lit ahead"],
			["Airframe", "wing 100 · engine 100 · belly 96"],
			["Fuel remaining", "76%"],
			["Stamps earned so far", "+45  (105 in hand)"],
			["Feats unlocked", "11 / 24"]]:
		grid_row(v, [row[0], row[1]], [172, 176], 18, cream)
	var seal := make_label(v, "Land centred to seal it", 16, brass,
		Vector2.ZERO, HORIZONTAL_ALIGNMENT_LEFT)
	seal.custom_minimum_size = Vector2(228, 0)
	# Tilted postmark stamp: projected grade, inked over the card corner.
	var stamp := PanelContainer.new()
	var ss := StyleBoxFlat.new()
	ss.bg_color = Color(0.85, 0.30, 0.16, 0.10)
	ss.border_color = Color(0.95, 0.42, 0.24, 0.92)
	ss.set_border_width_all(3)
	ss.set_corner_radius_all(8)
	ss.set_content_margin_all(8)
	stamp.add_theme_stylebox_override("panel", ss)
	stamp.position = Vector2(288, 456)
	stamp.size = Vector2(172, 74)
	stamp.rotation_degrees = -8.0
	stamp.pivot_offset = Vector2(86, 37)
	ui_root.add_child(stamp)
	var sv := VBoxContainer.new()
	sv.add_theme_constant_override("separation", 0)
	stamp.add_child(sv)
	make_label(sv, "✦ GRADE S ✦", 24, Color(1.0, 0.55, 0.36), Vector2.ZERO,
		HORIZONTAL_ALIGNMENT_CENTER)
	make_label(sv, "projected — land to seal", 12, Color(1.0, 0.72, 0.55),
		Vector2.ZERO, HORIZONTAL_ALIGNMENT_CENTER)

func build_approach_ui(cream: Color, brass: Color, teal: Color) -> void:
	# Cinematic final-approach frame: one callout pill, no text card, so
	# three of four gallery slots are live flight (panel rev8).
	for k in ["left", "right", "centre"]:
		hud_panels[k].visible = false
	hud_labels["route"].visible = false
	var pill := PanelContainer.new()
	var pill_style := panel_style()
	pill_style.bg_color = Color(0.02, 0.05, 0.11, 0.78)
	pill_style.set_content_margin_all(10)
	pill.add_theme_stylebox_override("panel", pill_style)
	pill.position = Vector2(352, 44)
	pill.size = Vector2(576, 52)
	ui_root.add_child(pill)
	hud_labels["message"].position = Vector2(372, 54)
	hud_labels["message"].size = Vector2(545, 36)
	hud_labels["message"].add_theme_font_size_override("font_size", 27)
	hud_labels["message"].horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud_labels["message"].move_to_front()

func bar_text(label: String, frac: float) -> String:
	var filled := int(round(clampf(frac, 0.0, 1.0) * 6.0))
	return "%-7s %s%s  %d%%" % [label, "●".repeat(filled), "○".repeat(6 - filled), int(frac * 100.0)]

func refresh_hud() -> void:
	if hud_labels.is_empty():
		return
	var alt_ft := int(pos.y * 18.0)
	var spd_kt := int(speed * 2.2)
	var hdg := int(fposmod(rad_to_deg(-yaw), 360.0))
	hud_labels["alt"].text = "ALT %04d ft" % alt_ft
	hud_labels["spd"].text = "SPD %d kt   HDG %03d°" % [spd_kt, hdg]
	hud_labels["vs"].text = "V/S %+.1f m/s" % (sin(pitch) * speed * 0.36)
	hud_labels["fuel"].text = bar_text("FUEL", fuel / 100.0)
	hud_labels["wing"].text = bar_text("WING", damage["wing"] / 100.0)
	hud_labels["engine"].text = bar_text("ENGINE", damage["engine"] / 100.0)
	hud_labels["belly"].text = bar_text("BELLY", damage["belly"] / 100.0)
	if gate_idx < 8:
		var d := int(pos.distance_to(gate_pos(gate_idx)))
		hud_labels["objective"].text = "Sky-gate %d/8 · %d m" % [gate_idx + 1, d]
	else:
		hud_labels["objective"].text = "Drop the pod · strip ahead"
	hud_labels["subobjective"].text = "combo x%d · stamps %d · Front %s — %s" % [
		combo, stamps, ["I", "II", "III", "IV"][(sortie - 1) / 3], FRONTS[(sortie - 1) / 3]]
	hud_labels["message"].text = message
	var route := ""
	for i in 8:
		route += ("● " if i < gates_hit else ("◉ " if i == gate_idx else "○ "))
	route += " DROP ○  STRIP ○"
	hud_labels["route"].text = route
	hud_labels["route"].visible = mode == "fly"
	if gauges and gauges.visible:
		var vs := sin(pitch) * speed * 0.36
		gauges.values = [spd_kt / 200.0, fposmod(float(alt_ft), 1000.0) / 1000.0,
			fposmod(-yaw, TAU) / TAU, clampf(0.5 + vs / 4.0, 0.0, 1.0),
			fuel / 100.0, throttle * 36.0 / 40.0]
		gauges.readouts = ["%d kt" % spd_kt, "%d ft" % alt_ft, "%03d°" % hdg,
			"%+.1f m/s" % vs, "%d%%" % int(fuel),
			"%d" % int(throttle * 36.0)]
		gauges.queue_redraw()

# ---------- flight ----------
func apply_mode_pose() -> void:
	# Deterministic hero poses for screenshots; fly mode starts the same way.
	match mode:
		"cover":
			pos = Vector3(10, 46, -432)
			yaw = deg_to_rad(2)
			pitch = 0.04
			roll = deg_to_rad(-9)
			gate_idx = 2
			gates_hit = 2
			message = ""
		"cockpit":
			pos = Vector3(2, 54, -672)
			yaw = deg_to_rad(-2)
			pitch = 0.02
			roll = deg_to_rad(4)
			gate_idx = 3
			gates_hit = 3
			gauges.visible = true
			message = ""
		"approach":
			pos = Vector3(-34, 17, -2148)
			yaw = deg_to_rad(-11)
			pitch = -0.03
			roll = deg_to_rad(-15)
			gate_idx = 8
			gates_hit = 8
			fuel = 74.0
			message = "Final approach — lit strip in the rain"
			message_t = 99.0
		"chart", "manifest":
			pos = Vector3(0, 58, -300)
			yaw = 0.0
			pitch = 0.0
			roll = deg_to_rad(-4)
		"action":
			# Real end-of-stage state: 7 gates threaded, pod splashed 6.2 m
			# from the buoy, strip lit ahead, manifest card over the moment.
			pos = Vector3(27, 23, -1932)
			yaw = deg_to_rad(-3)
			pitch = 0.05
			roll = deg_to_rad(-16)
			gate_idx = 8
			gates_hit = 7
			combo = 4
			fuel = 76.0
			stamps = 145
			damage["belly"] = 96.0
			pod_state = "splashed"
			pod_score = 6.2
			message = "Pod splash 6.2 m from buoy"
			message_t = 99.0
			place_splashed_pod()
		_:
			pos = Vector3(0, 46, 60)
	refresh_gate_colors()
	set_hud_for_mode()
	sync_plane_camera(0.0)
	refresh_hud()

func refresh_gate_colors() -> void:
	# The NEXT gate is always the orange one, whichever pose we are in.
	for mi in gate_nodes:
		var i: int = mi.get_meta("gate_i")
		var is_next := i == gate_idx
		var col := Color(1.0, 0.52, 0.10) if is_next else Color(0.05, 0.80, 0.70)
		mi.material_override = mat(col, 0.4, 0.2, 0.95 if is_next else 0.55)

func set_hud_for_mode() -> void:
	# Cockpit: the six gauges ARE the flight data — the boxed HUD duplicates
	# (ALT/SPD/HDG/V/S and AIRFRAME) stand down, objective stays under the rail.
	if hud_panels.is_empty():
		return
	var boxed := mode == "fly"
	hud_panels["left"].visible = boxed
	hud_panels["right"].visible = boxed
	hud_panels["centre"].visible = mode in ["fly", "cockpit"]
	hud_panels["centre"].position = Vector2(440, 62 if mode == "cockpit" else 16)

func place_splashed_pod() -> void:
	var bp := buoy_pos()
	var splash := Vector3(bp.x + 4.4, 0.9, bp.z - 4.4)  # 6.2 m from the buoy
	if pod_node.get_parent() == plane:
		plane.remove_child(pod_node)
		add_child(pod_node)
	pod_node.visible = true
	pod_node.position = splash + Vector3(0, 0.7, 0)
	pod_node.scale = Vector3.ONE * 1.55
	pod_node.material_override = mat(Color(0.96, 0.48, 0.10), 0.45, 0.1, 0.55)
	pod_node.rotation = Vector3(deg_to_rad(14), deg_to_rad(30), deg_to_rad(9))
	# Foam disc, expanding rings and a crown of droplets at the splash point.
	var foam_mat := StandardMaterial3D.new()
	foam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	foam_mat.albedo_color = Color(0.88, 0.95, 0.98, 0.26)
	foam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var foam := add_mesh(self, cyl(7.5, 7.5, 0.25), foam_mat,
		Vector3(splash.x, 0.45, splash.z))
	foam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ring_i in 3:
		var ring := TorusMesh.new()
		ring.inner_radius = 5.0 + ring_i * 3.6
		ring.outer_radius = 5.55 + ring_i * 3.6
		ring.rings = 44
		ring.ring_segments = 8
		var rm := StandardMaterial3D.new()
		rm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rm.albedo_color = Color(0.85, 0.95, 0.98, 0.55 - ring_i * 0.14)
		rm.emission_enabled = true
		rm.emission = Color(0.7, 0.88, 0.95)
		rm.emission_energy_multiplier = 0.5
		rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		var rmi := add_mesh(self, ring, rm, Vector3(splash.x, 0.6, splash.z))
		rmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		splash_rings.append(rmi)
	var drop_mat := StandardMaterial3D.new()
	drop_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	drop_mat.albedo_color = Color(0.88, 0.95, 1.0, 0.52)
	drop_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var drng := RandomNumberGenerator.new()
	drng.seed = 20261223
	for d in 30:
		var a := drng.randf_range(0, TAU)
		var rad := drng.randf_range(1.2, 5.6)
		var hgt := 4.6 * (1.0 - rad / 6.2) + drng.randf_range(0.2, 1.6)
		# Crown leans downwind (+x crosswind), never a symmetric ring.
		var spray := add_mesh(self, sphere(drng.randf_range(0.5, 0.95)), drop_mat,
			Vector3(splash.x + cos(a) * rad + hgt * 0.55, hgt * 1.05,
				splash.z + sin(a) * rad), Vector3(0, -a, 0),
			Vector3(1.1, 1.25, 0.7))
		spray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func forward_vec() -> Vector3:
	return Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))

func step_flight(dt: float, inp: Dictionary) -> void:
	# inp: pitch (-1..1), roll, throttle_delta, drop (bool)
	pitch = clampf(pitch + float(inp.get("pitch", 0.0)) * 0.55 * dt, -0.42, 0.42)
	var target_roll := float(inp.get("roll", 0.0)) * 0.85
	roll = lerpf(roll, target_roll, minf(1.0, dt * 3.2))
	yaw -= sin(roll) * 0.85 * dt * (62.0 / maxf(speed, 20.0))
	throttle = clampf(throttle + float(inp.get("throttle_delta", 0.0)) * dt, 0.15, 1.0)
	var target_speed := 34.0 + throttle * 58.0 - sin(pitch) * 26.0
	speed = lerpf(speed, target_speed, minf(1.0, dt * 0.7))
	# Thermal columns near gates 2 and 5 lift the plane and sip less fuel.
	var in_thermal := false
	for ti in [1, 4]:
		var gp := gate_pos(ti)
		if Vector2(pos.x - gp.x, pos.z - gp.z).length() < 55.0:
			in_thermal = true
	pos += forward_vec() * speed * dt
	if in_thermal:
		pos.y += 7.5 * dt
	fuel = maxf(0.0, fuel - dt * (0.30 + throttle * 0.45) * (0.4 if in_thermal else 1.0))
	if fuel <= 0.0:
		pitch = maxf(pitch - dt * 0.2, -0.3)
	# Terrain / water contact = damage, bounce back up.
	var ground := maxf(terrain_h(pos.x, pos.z), 0.0)
	if pos.y < ground + 4.0:
		pos.y = ground + 4.0
		pitch = absf(pitch) * 0.6 + 0.08
		damage["belly"] = maxf(0.0, damage["belly"] - 9.0)
		damage["wing"] = maxf(0.0, damage["wing"] - 4.0)
		combo = 1
		show_message("Scraped the fjord — belly damage")
	# Gate threading.
	if gate_idx < 8:
		var gp := gate_pos(gate_idx)
		if pos.distance_to(gp) < 15.5:
			gates_hit += 1
			combo = mini(combo + 1, 8)
			stamps += 10 * combo
			show_message("Gate threaded — combo x%d" % combo)
			gate_idx += 1
		elif pos.z < gp.z - 30.0:
			combo = 1
			show_message("Gate missed — combo lost")
			gate_idx += 1
	# Pod drop: ballistic fall with wind drift, splash scored by metres.
	if bool(inp.get("drop", false)) and pod_state == "aboard":
		pod_state = "falling"
		pod_pos = pos + Vector3(0, -3, 0)
		pod_vel = forward_vec() * speed * 0.92
		pod_node.visible = false
		show_message("Pod away")
	if pod_state == "falling":
		pod_vel.y -= 22.0 * dt
		pod_vel.x += 3.2 * dt  # monsoon crosswind
		pod_pos += pod_vel * dt
		if pod_pos.y <= 1.0:
			pod_state = "splashed"
			pod_score = Vector2(pod_pos.x - buoy_pos().x, pod_pos.z - buoy_pos().z).length()
			stamps += maxi(0, 60 - int(pod_score))
			show_message("Pod splash %.1f m from buoy" % pod_score)
	# Landing on the lit strip ends the stage.
	var sp := strip_pos()
	if not landed and absf(pos.x - sp.x) < 15.0 and absf(pos.z - sp.z) < 105.0 and pos.y < 9.0:
		landed = true
		stamps += 40
		show_message("Down on the lit strip — manifest graded")
		pos.y = 9.0
		speed = maxf(speed - dt * 30.0, 12.0)
	time += dt
	if message_t > 0.0:
		message_t -= dt
		if message_t <= 0.0:
			message = ""

func show_message(text: String) -> void:
	message = text
	message_t = 3.2

func sync_plane_camera(dt: float) -> void:
	plane.position = pos
	plane.rotation = Vector3(-pitch, yaw, roll)
	for p in props:
		p.rotate_z(dt * (14.0 + throttle * 46.0))
	var rain := get_node_or_null("Rain")
	if rain:
		rain.position = pos + Vector3(0, 42, -60)
	if mode == "cockpit":
		camera.position = pos + Vector3(0, 2.7, -0.6).rotated(Vector3.UP, yaw)
		camera.rotation = Vector3(-pitch * 0.8 - 0.04, yaw, roll * 0.55)
		plane.visible = false
	elif mode == "action":
		plane.visible = true
		if canopy_node:
			canopy_node.visible = true
		camera.position = pos + Vector3(21, 4.5, 29)
		camera.look_at(Vector3(-50, 1, -2036), Vector3.UP)
	elif mode == "approach":
		plane.visible = true
		if canopy_node:
			canopy_node.visible = true
		camera.position = pos + Vector3(-30, 6.0, 34)
		camera.look_at(Vector3(6, 3, -2330), Vector3.UP)
	else:
		plane.visible = true
		if canopy_node:
			canopy_node.visible = true
		var back := Vector3(sin(yaw), 0, cos(yaw))
		var cam_target := pos + back * 23.0 + Vector3(0, 6.5, 0)
		if dt <= 0.0:
			camera.position = cam_target
		else:
			camera.position = camera.position.lerp(cam_target, minf(1.0, dt * 4.5))
		camera.look_at(pos + forward_vec() * 90.0 + Vector3(0, 2, 0), Vector3.UP)
		camera.rotation.z += roll * 0.35

func _process(dt: float) -> void:
	frames += 1
	if lightning_light:
		var pulse := pow(maxf(sin(time * 1.9 + 1.2), 0.0), 6.0)
		lightning_light.light_energy = 0.10 + 0.55 * pulse
		for gm in storm_glow_mats:
			gm.set_shader_parameter("pulse", 0.17 + 0.30 * pulse)
	if mode in ["cover", "chart", "manifest", "action", "approach"]:
		# Gentle idle drift so the hero shot lives; props spin, rain falls.
		time += dt
		if mode == "cover":
			roll = -0.24 + sin(time * 0.5) * 0.05
		elif mode not in ["action", "approach"]:
			roll = sin(time * 0.5) * 0.10
		pos.y += sin(time * 0.8) * dt * 1.2
		for ri in splash_rings.size():
			var sc := 1.0 + 0.05 * sin(time * 2.2 - float(ri) * 0.9)
			splash_rings[ri].scale = Vector3(sc, 1.0, sc)
		sync_plane_camera(0.0)
	elif mode == "cockpit":
		time += dt
		sync_plane_camera(0.0)
		refresh_hud()
	else:
		var inp := {
			"pitch": (1.0 if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP) else 0.0)
				- (1.0 if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN) else 0.0),
			"roll": (1.0 if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT) else 0.0)
				- (1.0 if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT) else 0.0),
			"throttle_delta": (0.6 if Input.is_key_pressed(KEY_SHIFT) else 0.0)
				- (0.6 if Input.is_key_pressed(KEY_CTRL) else 0.0),
			"drop": Input.is_key_pressed(KEY_SPACE),
		}
		step_flight(dt, inp)
		sync_plane_camera(dt)
		refresh_hud()
	if shot_path != "" and frames == 28:
		await RenderingServer.frame_post_draw
		var img := get_viewport().get_texture().get_image()
		img.save_jpg(shot_path, 0.88)
		print("SHOT SAVED ", shot_path, " ", img.get_width(), "x", img.get_height())
		get_tree().quit()

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_C:
				mode = "cockpit" if mode != "cockpit" else "fly"
				gauges.visible = mode == "cockpit"
				set_hud_for_mode()
			KEY_ENTER, KEY_KP_ENTER:
				if mode in ["cover", "chart", "manifest", "action"]:
					mode = "fly"
					pos = Vector3(0, 46, 60)
					gate_idx = 0
					gates_hit = 0
			KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6:
				var i: int = event.keycode - KEY_1
				if mode == "chart" and not owned[i] and stamps >= int(REFITS[i][1]):
					stamps -= int(REFITS[i][1])
					owned[i] = true
					show_message("Fitted: " + String(REFITS[i][0]))
					refresh_hud()

# ---------- deterministic autopilot proof ----------
func run_simtest() -> void:
	mode = "fly"
	pos = Vector3(0, 50, 80)
	gate_idx = 0
	gates_hit = 0
	combo = 1
	fuel = 100.0
	var dt := 1.0 / 60.0
	var dropped := false
	for step in 60 * 150:
		var target: Vector3
		if gate_idx < 8:
			target = gate_pos(gate_idx)
		elif pod_state == "aboard":
			target = buoy_pos() + Vector3(-8, 42, 260)
		else:
			target = strip_pos() + Vector3(0, 7, 40)
		var to := target - pos
		var want_yaw := atan2(-to.x, -to.z)
		var yaw_err := wrapf(want_yaw - yaw, -PI, PI)
		var want_pitch := clampf(asin(clampf(to.normalized().y, -1, 1)), -0.35, 0.35)
		var inp := {
			"pitch": clampf((want_pitch - pitch) * 4.5, -1, 1),
			"roll": clampf(-yaw_err * 3.6, -1, 1),
			"throttle_delta": 0.0,
			"drop": false,
		}
		throttle = 0.78
		if gate_idx >= 8 and pod_state == "aboard" and not dropped:
			# Release when the ballistic arc lands near the buoy.
			var fall_t := sqrt(2.0 * maxf(pos.y - 1.0, 1.0) / 22.0)
			var land := pos + forward_vec() * speed * 0.92 * fall_t
			land.x += 1.6 * fall_t * fall_t
			if Vector2(land.x - buoy_pos().x, land.z - buoy_pos().z).length() < 14.0:
				inp["drop"] = true
				dropped = true
		step_flight(dt, inp)
		if step % 600 == 0:
			print("  t=", step/60, " pos=", pos, " gate=", gate_idx, " yaw=", snappedf(rad_to_deg(yaw),1), " pitch=", snappedf(rad_to_deg(pitch),1), " spd=", snappedf(speed,1))
		if pos.z < strip_pos().z - 60.0:
			break
	print("SIMTEST gates=", gates_hit, "/8 combo=", combo, " stamps=", stamps,
		" fuel=", snappedf(fuel, 0.1), " pod=", pod_state,
		" pod_m=", snappedf(pod_score, 0.1),
		" damage=", damage, " end_pos=", pos)
	if gates_hit >= 6 and pod_state == "splashed" and fuel > 0.0:
		print("SIMTEST PASS")
	else:
		print("SIMTEST FAIL")
	get_tree().quit()
