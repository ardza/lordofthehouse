class_name RealmFx
extends Node3D
## Living things on the realm map: chimney smoke, circling birds, armies
## (banner-led columns sized by troop count, dotted route + ETA, rumoured
## smudges) and travelers (caravans, travelers, stone convoys, envoys, spies).
## Armies / travelers are synced from data each refresh and glide between
## daily positions so nothing pops.

var _birds: Array[Node3D] = []
var _bird_phase: Array[float] = []
var _bird_center: Array[Vector3] = []
var _t: float = 0.0
var _armies: Array[Dictionary] = []

var terrain: RealmTerrain
var colors_fn: Callable                     # owner String -> {primary, secondary}
var label_scale: float = 1.0
var labels_visible: bool = true
var hosts: Dictionary = {}                  # army id -> {node, figures, target, heading, ...}
var tokens: Dictionary = {}                 # traveler id -> {node, path, length, shown, target, kind}
var _mats: Dictionary = {}

func add_smoke(pos: Vector3) -> void:
	var p: CPUParticles3D = CPUParticles3D.new()
	p.position = pos
	p.amount = 14
	p.lifetime = 5.0
	p.preprocess = 5.0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 0.12
	p.direction = Vector3(0.25, 1, 0)
	p.spread = 12.0
	p.gravity = Vector3(0.12, 0.10, 0.0)
	p.initial_velocity_min = 0.25
	p.initial_velocity_max = 0.4
	p.scale_amount_min = 0.5
	p.scale_amount_max = 0.9
	var curve: Curve = Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 1.6))
	p.scale_amount_curve = curve
	var ramp: Gradient = Gradient.new()
	ramp.set_color(0, Color(0.55, 0.52, 0.48, 0.0))
	ramp.set_color(1, Color(0.4, 0.38, 0.36, 0.0))
	ramp.add_point(0.15, Color(0.55, 0.52, 0.48, 0.42))
	p.color_ramp = ramp
	var qm: QuadMesh = QuadMesh.new()
	qm.size = Vector2(0.6, 0.6)
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	m.albedo_texture = _soft_dot()
	qm.material = m
	p.mesh = qm
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)

var _dot_tex: Texture2D
func _soft_dot() -> Texture2D:
	if _dot_tex != null:
		return _dot_tex
	var g: Gradient = Gradient.new()
	g.set_color(0, Color(1, 1, 1, 1))
	g.set_color(1, Color(1, 1, 1, 0))
	var gt: GradientTexture2D = GradientTexture2D.new()
	gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 64
	gt.height = 64
	_dot_tex = gt
	return _dot_tex

func add_birds(center: Vector3, count: int, seed_value: int) -> void:
	var mesh: ArrayMesh = _bird_mesh()
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = Color(0.10, 0.09, 0.08)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.roughness = 1.0
	for i: int in count:
		var b: MeshInstance3D = MeshInstance3D.new()
		b.mesh = mesh
		b.material_override = m
		b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		add_child(b)
		_birds.append(b)
		_bird_phase.append(float(seed_value * 13 + i * 71 % 360) * 0.0174533 + float(i) * 0.9)
		_bird_center.append(center + Vector3(sin(float(i) * 2.1) * 1.5, float(i % 3) * 0.6, cos(float(i) * 1.7) * 1.5))

func _bird_mesh() -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts: Array[Vector3] = [
		Vector3(0, 0, -0.08), Vector3(-0.38, 0.06, 0.04), Vector3(0, 0, 0.06),
		Vector3(0, 0, -0.08), Vector3(0, 0, 0.06), Vector3(0.38, 0.06, 0.04),
	]
	for p: Vector3 in pts:
		st.set_normal(Vector3.UP)
		st.add_vertex(p)
	return st.commit()

func march(points: PackedVector3Array, color: Color, secondary: Color, height_fn: Callable) -> void:
	if points.size() < 2:
		return
	var token: Node3D = Node3D.new()
	token.name = "ArmyToken"
	add_child(token)
	var banner: RealmBanner = RealmBanner.new()
	banner.scale = Vector3.ONE * 0.55
	token.add_child(banner)
	banner.set_colors(color, secondary)
	var sm: StandardMaterial3D = StandardMaterial3D.new()
	sm.albedo_color = color.darkened(0.35)
	sm.roughness = 0.7
	for i: int in 5:
		var s: MeshInstance3D = MeshInstance3D.new()
		var cm: CylinderMesh = CylinderMesh.new()
		cm.top_radius = 0.05
		cm.bottom_radius = 0.11
		cm.height = 0.42
		cm.radial_segments = 6
		s.mesh = cm
		s.material_override = sm
		s.position = Vector3(-0.3 + float(i % 3) * 0.3, 0.21, 0.25 + float(i / 3) * 0.3)
		token.add_child(s)
	var length: float = 0.0
	for i: int in range(1, points.size()):
		length += points[i].distance_to(points[i - 1])
	_armies.append({"node": token, "points": points, "length": length, "d": 0.0, "height": height_fn})

func army_count() -> int:
	return _armies.size()

# ======================================================================= hosts

func _mat(c: Color, unshaded: bool = false) -> StandardMaterial3D:
	var key: String = "%s%s" % [c.to_html(), unshaded]
	if _mats.has(key):
		return _mats[key]
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.85
	if unshaded:
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	if c.a < 1.0:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mats[key] = m
	return m

func _box(size: Vector3, c: Color, pos: Vector3) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var bm: BoxMesh = BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = _mat(c)
	mi.position = pos
	return mi

func _figure(c: Color, pos: Vector3, h: float = 0.55) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cm: CapsuleMesh = CapsuleMesh.new()
	cm.radius = h * 0.2
	cm.height = h
	cm.radial_segments = 6
	cm.rings = 2
	mi.mesh = cm
	mi.material_override = _mat(c)
	mi.position = pos + Vector3(0, h * 0.5, 0)
	return mi

func _label(text: String, size: int, col: Color) -> Label3D:
	var l: Label3D = Label3D.new()
	l.font = preload("res://assets/fonts/AlegreyaSans_800ExtraBold.ttf")
	l.font_size = size
	l.outline_size = 14
	l.outline_modulate = Color(0.05, 0.04, 0.03, 0.95)
	l.modulate = col
	l.pixel_size = 0.0105
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.render_priority = 2
	l.outline_render_priority = 1
	return l

## armies: [{id, name, owner, pos: Vector2 (map), path: PackedVector2Array,
##           eta_days, state, size, visibility visible|rumoured|hidden}]
func sync_armies(list: Array[Dictionary], snap: bool) -> void:
	var seen: Dictionary = {}
	for a: Dictionary in list:
		var id: String = String(a.get("id", a.get("name", "")))
		var vis: String = String(a.get("visibility", "visible"))
		if id == "" or vis == "hidden" or (String(a.get("state", "")) == "garrison" and int(a.get("size", 0)) <= 0):
			continue
		seen[id] = true
		var h: Dictionary = hosts.get(id, {})
		var sig: String = "%s|%s|%d" % [vis, String(a.get("owner", "")), _troop_figures(int(a.get("size", 100)))]
		if h.is_empty() or String(h["sig"]) != sig:
			if not h.is_empty():
				(h["node"] as Node).queue_free()
			h = _build_host(a, vis)
			h["sig"] = sig
			hosts[id] = h
			snap = true
		var w2: Vector2 = terrain.map_to_world(a.get("pos", Vector2.ZERO) as Vector2)
		h["target"] = Vector3(w2.x, terrain.surface_at(w2), w2.y)
		h["data"] = a
		var path: PackedVector2Array = a.get("path", PackedVector2Array())
		var marching: bool = String(a.get("state", "")) == "marching" and path.size() >= 2
		h["marching"] = marching
		var route: PackedVector3Array = PackedVector3Array()
		if marching:
			var mp: PackedVector2Array = path.duplicate()
			mp[0] = a.get("pos", mp[0]) as Vector2
			route = terrain.world_path(mp)
			if route.size() >= 2:
				var d: Vector3 = route[mini(3, route.size() - 1)] - route[0]
				if Vector2(d.x, d.z).length() > 0.01:
					h["heading"] = atan2(d.x, d.z)
		_set_route(h, route, vis == "rumoured")
		var eta: Label3D = h["eta"]
		var days: int = int(a.get("eta_days", 0))
		eta.visible = marching and route.size() >= 2 and vis != "rumoured"
		if eta.visible:
			eta.text = "%d day%s" % [days, "" if days == 1 else "s"]
			eta.position = route[int(float(route.size() - 1) * 0.8)] + Vector3(0, 1.2, 0)
		var name_l: Label3D = h["name"]
		if vis == "rumoured":
			name_l.text = "?"
			(h["sub"] as Label3D).text = "Rumoured host"
		else:
			name_l.text = String(a.get("name", "Host"))
			(h["sub"] as Label3D).text = "%d men · %s" % [int(a.get("size", 0)), String(a.get("state", "camped")).capitalize()]
		if snap:
			(h["node"] as Node3D).position = h["target"]
			(h["node"] as Node3D).rotation.y = float(h["heading"])
	for id: Variant in hosts.keys():
		if not seen.has(id):
			var h: Dictionary = hosts[id]
			(h["node"] as Node).queue_free()
			(h["route"] as Node).queue_free()
			(h["eta"] as Node).queue_free()
			hosts.erase(id)

func _troop_figures(size: int) -> int:
	return clampi(size / 50, 4, 27)

func _build_host(a: Dictionary, vis: String) -> Dictionary:
	var col: Dictionary = colors_fn.call(String(a.get("owner", "independent")))
	var prim: Color = col.get("primary", Color.GRAY)
	var sec: Color = col.get("secondary", Color.WHITE)
	var node: Node3D = Node3D.new()
	node.name = "Host"
	add_child(node)
	var figures: Array[Node3D] = []
	if vis == "rumoured":
		var smudge: MeshInstance3D = MeshInstance3D.new()
		var qm: PlaneMesh = PlaneMesh.new()
		qm.size = Vector2(7.0, 7.0)
		smudge.mesh = qm
		var sm: StandardMaterial3D = StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.albedo_texture = _soft_dot()
		sm.albedo_color = Color(0.12, 0.05, 0.04, 0.55)
		smudge.material_override = sm
		smudge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		smudge.position = Vector3(0, 0.25, 0)
		node.add_child(smudge)
	else:
		var n: int = _troop_figures(int(a.get("size", 100)))
		var body: Color = prim.darkened(0.25)
		var steel: Color = Color(0.42, 0.42, 0.44)
		for i: int in n:
			var row: int = i / 3
			var colm: int = i % 3
			var f: MeshInstance3D = _figure(steel if (i + row) % 4 == 0 else body, Vector3((float(colm) - 1.0) * 0.32, 0, -0.6 - float(row) * 0.34))
			node.add_child(f)
			figures.append(f)
		# Mounted captain + banner at the head of the column.
		node.add_child(_box(Vector3(0.22, 0.3, 0.6), Color(0.30, 0.22, 0.15), Vector3(0, 0.38, 0.05)))
		node.add_child(_figure(prim, Vector3(0, 0.45, 0.05), 0.45))
		var banner: RealmBanner = RealmBanner.new()
		banner.scale = Vector3.ONE * 0.8
		banner.position = Vector3(0.35, 0, 0.2)
		node.add_child(banner)
		banner.set_colors(prim, sec)
	var name_l: Label3D = _label("", 60, Color(0.97, 0.92, 0.80) if vis != "rumoured" else Color(0.95, 0.6, 0.5))
	name_l.position = Vector3(0, 2.6, 0)
	node.add_child(name_l)
	var sub: Label3D = _label("", 40, Color(0.85, 0.80, 0.68))
	sub.position = name_l.position
	sub.offset = Vector2(0, -64)
	node.add_child(sub)
	var route: MultiMeshInstance3D = MultiMeshInstance3D.new()
	route.name = "Route"
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var dot: CylinderMesh = CylinderMesh.new()
	dot.top_radius = 0.16
	dot.bottom_radius = 0.16
	dot.height = 0.04
	dot.radial_segments = 8
	mm.mesh = dot
	route.multimesh = mm
	route.material_override = _mat(Color(prim.lightened(0.45), 0.9) if vis != "rumoured" else Color(0.9, 0.5, 0.4, 0.5), true)
	route.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(route)
	var eta: Label3D = _label("", 52, Color(1.0, 0.86, 0.5))
	add_child(eta)
	return {"node": node, "figures": figures, "name": name_l, "sub": sub, "route": route, "eta": eta,
		"heading": 0.0, "target": Vector3.ZERO, "marching": false, "sig": ""}

func _set_route(h: Dictionary, route: PackedVector3Array, faint: bool) -> void:
	var mmi: MultiMeshInstance3D = h["route"]
	var mm: MultiMesh = mmi.multimesh
	var pts: Array[Vector3] = []
	var spacing: float = 1.3 if not faint else 2.2
	var carry: float = 0.0
	for i: int in range(1, route.size()):
		var a: Vector3 = route[i - 1]
		var b: Vector3 = route[i]
		var seg: float = a.distance_to(b)
		var d: float = spacing - carry
		while d <= seg:
			pts.append(a.lerp(b, d / maxf(seg, 0.001)) + Vector3(0, 0.12, 0))
			d += spacing
		carry = seg - (d - spacing)
	mm.instance_count = pts.size()
	for i: int in pts.size():
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, pts[i]))

## Draws a preview route (March mode) with the same dotted style.
var _preview: Dictionary = {}
func show_preview(route: PackedVector3Array, color: Color, eta_text: String) -> void:
	if _preview.is_empty():
		var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
		mmi.name = "PreviewRoute"
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		var dot: CylinderMesh = CylinderMesh.new()
		dot.top_radius = 0.22
		dot.bottom_radius = 0.22
		dot.height = 0.05
		dot.radial_segments = 8
		mm.mesh = dot
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		var eta: Label3D = _label("", 64, Color(1.0, 0.86, 0.5))
		add_child(eta)
		_preview = {"route": mmi, "eta": eta}
	var mmi2: MultiMeshInstance3D = _preview["route"]
	mmi2.material_override = _mat(Color(color, 0.95), true)
	_set_route(_preview, route, false)
	mmi2.visible = route.size() >= 2
	var l: Label3D = _preview["eta"]
	l.visible = route.size() >= 2 and eta_text != ""
	l.text = eta_text
	if route.size() >= 2:
		l.position = route[int(float(route.size() - 1) * 0.8)] + Vector3(0, 1.6, 0)

func hide_preview() -> void:
	if not _preview.is_empty():
		(_preview["route"] as Node3D).visible = false
		(_preview["eta"] as Node3D).visible = false

func preview_visible() -> bool:
	return not _preview.is_empty() and (_preview["route"] as Node3D).visible

func host_position(id: String) -> Vector3:
	return (hosts[id]["node"] as Node3D).position if hosts.has(id) else Vector3.INF

func host_count() -> int:
	return hosts.size()

# ======================================================================= travelers

## travelers: [{id, kind, owner, path: PackedVector2Array (map), progress 0..1, size}]
func sync_travelers(list: Array[Dictionary], snap: bool) -> void:
	var seen: Dictionary = {}
	for t: Dictionary in list:
		var id: String = String(t.get("id", ""))
		var path: PackedVector2Array = t.get("path", PackedVector2Array())
		if id == "" or path.size() < 2:
			continue
		seen[id] = true
		var kind: String = String(t.get("kind", "travelers"))
		var tk: Dictionary = tokens.get(id, {})
		if tk.is_empty() or String(tk["kind"]) != kind:
			if not tk.is_empty():
				(tk["node"] as Node).queue_free()
			tk = {"node": _build_token(kind, String(t.get("owner", "independent")), int(t.get("size", 1))), "kind": kind,
				"sig": "", "shown": 0.0}
			tokens[id] = tk
			snap = true
		var sig: String = "%s>%s" % [path[0], path[path.size() - 1]]
		if String(tk["sig"]) != sig:
			tk["sig"] = sig
			var wp: PackedVector3Array = terrain.world_path(path)
			tk["path"] = wp
			tk["length"] = _length(wp)
			snap = true
		tk["target"] = clampf(float(t.get("progress", 0.0)), 0.0, 1.0)
		if snap:
			tk["shown"] = tk["target"]
		_place_token(tk)
	for id: Variant in tokens.keys():
		if not seen.has(id):
			(tokens[id]["node"] as Node).queue_free()
			tokens.erase(id)

func token_count() -> int:
	return tokens.size()

func _length(pts: PackedVector3Array) -> float:
	var l: float = 0.0
	for i: int in range(1, pts.size()):
		l += pts[i].distance_to(pts[i - 1])
	return l

func _build_token(kind: String, owner: String, _size: int) -> Node3D:
	var n: Node3D = Node3D.new()
	n.name = "Token_" + kind
	add_child(n)
	var col: Dictionary = colors_fn.call(owner)
	var prim: Color = col.get("primary", Color.GRAY)
	var wood: Color = Color(0.36, 0.26, 0.16)
	var ox: Color = Color(0.42, 0.33, 0.25)
	var cloth: Color = Color(0.80, 0.74, 0.60)
	match kind:
		"caravan":
			n.add_child(_box(Vector3(0.6, 0.3, 1.0), wood, Vector3(0, 0.32, -0.2)))
			n.add_child(_box(Vector3(0.62, 0.32, 0.9), cloth, Vector3(0, 0.62, -0.2)))
			for sx: float in [-0.34, 0.34]:
				for sz: float in [-0.55, 0.15]:
					var wh: MeshInstance3D = MeshInstance3D.new()
					var cm: CylinderMesh = CylinderMesh.new()
					cm.top_radius = 0.16
					cm.bottom_radius = 0.16
					cm.height = 0.06
					wh.mesh = cm
					wh.material_override = _mat(wood.darkened(0.3))
					wh.rotation.z = PI * 0.5
					wh.position = Vector3(sx, 0.16, sz)
					n.add_child(wh)
			for sx: float in [-0.17, 0.17]:
				n.add_child(_box(Vector3(0.22, 0.26, 0.55), ox, Vector3(sx, 0.3, 0.75)))
			n.add_child(_figure(Color(0.45, 0.36, 0.26), Vector3(0.45, 0, 0.5), 0.5))
		"convoy":
			for i: int in 2:
				var z: float = -float(i) * 1.3
				n.add_child(_box(Vector3(0.55, 0.22, 0.9), wood, Vector3(0, 0.28, z)))
				n.add_child(_box(Vector3(0.42, 0.24, 0.32), Color(0.62, 0.60, 0.56), Vector3(0, 0.5, z - 0.18)))
				n.add_child(_box(Vector3(0.38, 0.2, 0.3), Color(0.55, 0.54, 0.50), Vector3(0.02, 0.48, z + 0.2)))
				n.add_child(_box(Vector3(0.2, 0.24, 0.5), ox, Vector3(0, 0.28, z + 0.75)))
		"envoy":
			n.add_child(_box(Vector3(0.22, 0.3, 0.6), Color(0.30, 0.22, 0.15), Vector3(0, 0.3, 0)))
			n.add_child(_figure(prim, Vector3(0, 0.38, 0), 0.45))
			var b: RealmBanner = RealmBanner.new()
			b.scale = Vector3.ONE * 0.45
			b.position = Vector3(0.2, 0.2, 0)
			n.add_child(b)
			b.set_colors(prim, col.get("secondary", Color.WHITE) as Color)
		"spy":
			n.add_child(_figure(Color(0.12, 0.11, 0.12), Vector3.ZERO, 0.5))
		"army":
			for i: int in 6:
				n.add_child(_figure(prim.darkened(0.25), Vector3((float(i % 2) - 0.5) * 0.3, 0, -float(i / 2) * 0.34)))
		_:
			for i: int in 3:
				n.add_child(_figure([Color(0.50, 0.40, 0.30), Color(0.36, 0.40, 0.34), Color(0.55, 0.50, 0.42)][i] as Color,
					Vector3((float(i) - 1.0) * 0.28, 0, -float(i % 2) * 0.3), 0.5))
	return n

func _place_token(tk: Dictionary) -> void:
	var pts: PackedVector3Array = tk.get("path", PackedVector3Array())
	if pts.size() < 2:
		return
	var d: float = float(tk["shown"]) * float(tk["length"])
	var acc: float = 0.0
	for j: int in range(1, pts.size()):
		var seg: float = pts[j].distance_to(pts[j - 1])
		if acc + seg >= d or j == pts.size() - 1:
			var p: Vector3 = pts[j - 1].lerp(pts[j], clampf((d - acc) / maxf(seg, 0.001), 0.0, 1.0))
			p.y = terrain.surface_at(Vector2(p.x, p.z))
			var node: Node3D = tk["node"]
			node.position = p
			var dir: Vector3 = pts[j] - pts[j - 1]
			node.rotation.y = atan2(dir.x, dir.z)
			return
		acc += seg

func _animate_hosts(delta: float) -> void:
	for id: Variant in hosts:
		var h: Dictionary = hosts[id]
		var node: Node3D = h["node"]
		var tgt: Vector3 = h["target"]
		var k: float = 1.0 - exp(-delta * 1.6)
		node.position = node.position.lerp(tgt, k)
		node.position.y = terrain.surface_at(Vector2(node.position.x, node.position.z))
		node.rotation.y = lerp_angle(node.rotation.y, float(h["heading"]), 1.0 - exp(-delta * 3.0))
		var marching: bool = h["marching"]
		var figs: Array[Node3D] = h["figures"]
		for i: int in figs.size():
			var f: Node3D = figs[i]
			f.position.y = 0.275 + (absf(sin(_t * 7.0 + float(i) * 1.3)) * 0.06 if marching else 0.0)
		var s: float = clampf(label_scale, 0.4, 4.0)
		(h["name"] as Label3D).visible = labels_visible or String(h["sig"]).begins_with("rumoured")
		(h["sub"] as Label3D).visible = labels_visible
		(h["name"] as Label3D).scale = Vector3.ONE * s
		(h["sub"] as Label3D).scale = Vector3.ONE * s
		(h["eta"] as Label3D).scale = Vector3.ONE * s
	if not _preview.is_empty():
		(_preview["eta"] as Label3D).scale = Vector3.ONE * clampf(label_scale, 0.4, 4.0)
	for id: Variant in tokens:
		var tk: Dictionary = tokens[id]
		var cur: float = tk["shown"]
		var tgt2: float = tk["target"]
		if not is_equal_approx(cur, tgt2):
			tk["shown"] = lerpf(cur, tgt2, 1.0 - exp(-delta * 1.2))
			_place_token(tk)

func _process(delta: float) -> void:
	_t += delta
	if terrain != null:
		_animate_hosts(delta)
	for i: int in _birds.size():
		var ph: float = _bird_phase[i] + _t * 0.35
		var c: Vector3 = _bird_center[i]
		var r: float = 3.0 + float(i % 2) * 1.2
		var b: Node3D = _birds[i]
		b.position = c + Vector3(cos(ph) * r, sin(_t * 0.7 + float(i)) * 0.3, sin(ph) * r)
		b.rotation.y = -ph
		b.scale = Vector3(1.0, 1.0 + sin(_t * 9.0 + float(i) * 2.0) * 0.9, 1.0)
	var done: Array[int] = []
	for i: int in _armies.size():
		var a: Dictionary = _armies[i]
		var d: float = float(a["d"]) + delta * 1.4
		a["d"] = d
		var node: Node3D = a["node"]
		var pts: PackedVector3Array = a["points"]
		var total: float = a["length"]
		if d >= total:
			node.queue_free()
			done.append(i)
			continue
		var acc: float = 0.0
		for j: int in range(1, pts.size()):
			var seg: float = pts[j].distance_to(pts[j - 1])
			if acc + seg >= d:
				var p: Vector3 = pts[j - 1].lerp(pts[j], (d - acc) / maxf(seg, 0.001))
				var hf: Callable = a["height"]
				p.y = float(hf.call(Vector2(p.x, p.z)))
				node.position = p
				var dir: Vector3 = pts[j] - pts[j - 1]
				node.rotation.y = atan2(dir.x, dir.z)
				break
			acc += seg
	done.reverse()
	for i: int in done:
		_armies.remove_at(i)
