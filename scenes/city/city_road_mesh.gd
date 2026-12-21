class_name CityRoadMesh
extends Node3D
## Draws CityRoads as ribbons draped on the terrain: the graph is cut into
## chains between junctions, smoothed (Chaikin) and swept with a 6-vertex
## cross-section whose outer vertices fade to transparent, so lanes have soft,
## ragged edges and blend into the grass. Wear rides in vertex colour (see
## road.gdshader). The market square is one cobbled patch. A second, tinted
## ribbon previews the lane a building in build mode would get.

const TEX: String = "res://assets/textures/terrain/"
const FEATHER: float = 0.7
const STEP: float = 0.9

var roads: CityRoads
var terrain: CityTerrain

var _mi: MeshInstance3D
var _plaza: MeshInstance3D
var _preview: MeshInstance3D
var _mat: ShaderMaterial
var _preview_mat: ShaderMaterial
var _built_version: int = -1

func setup(r: CityRoads, t: CityTerrain) -> void:
	roads = r
	terrain = t
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://scenes/city/road.gdshader") as Shader
	for pair: Array in [["dirt_alb", "dirt_albedo"], ["dirt_nrm", "dirt_normal"], ["rock_alb", "rock_albedo"], ["rock_nrm", "rock_normal"], ["cobble_alb", "cobble_albedo"], ["cobble_nrm", "cobble_normal"], ["cobble_rgh", "cobble_rough"]]:
		var p: String = TEX + String(pair[1]) + ".jpg"
		if ResourceLoader.exists(p):
			_mat.set_shader_parameter(StringName(String(pair[0])), load(p) as Texture2D)
	_mat.render_priority = 1
	_preview_mat = _mat.duplicate() as ShaderMaterial
	_preview_mat.set_shader_parameter(&"preview_tint", Color(0.95, 0.85, 0.5, 0.35))
	_preview_mat.set_shader_parameter(&"lift", 0.09)
	_preview_mat.render_priority = 2
	_mi = MeshInstance3D.new()
	_mi.name = "Streets"
	_mi.material_override = _mat
	_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mi)
	_plaza = MeshInstance3D.new()
	_plaza.name = "MarketSquare"
	_plaza.material_override = _mat
	_plaza.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_plaza)
	_preview = MeshInstance3D.new()
	_preview.name = "RoadPreview"
	_preview.material_override = _preview_mat
	_preview.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_preview.visible = false
	add_child(_preview)
	_build_plaza()

## Rebuilds the street mesh if the network or a wear band changed.
func refresh(force: bool = false) -> void:
	if roads == null or (roads.version == _built_version and not force):
		return
	_built_version = roads.version
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var any: bool = false
	# Narrow / less worn chains first: triangles draw in order within the
	# surface, so a high street's cobbles cover the end of a dirt door path.
	var jobs: Array[Dictionary] = []
	for chain: Array in _chains():
		var pts: Array[Vector2] = []
		var wears: Array[float] = []
		var ids: Array[int] = []
		ids.assign(chain)
		for k: int in ids.size():
			pts.append(roads.nodes[ids[k]])
		for k: int in ids.size():
			var w: float = 0.0
			var c: int = 0
			if k > 0:
				w += roads.edge_wear(ids[k - 1], ids[k])
				c += 1
			if k < ids.size() - 1:
				w += roads.edge_wear(ids[k], ids[k + 1])
				c += 1
			wears.append(w / float(maxi(c, 1)))
		var width: float = 0.0
		for k: int in range(1, ids.size()):
			width = maxf(width, roads.edge_width(ids[k - 1], ids[k]))
		var head_open: bool = roads.adj[ids[0]].size() == 1
		var tail_open: bool = roads.adj[ids[ids.size() - 1]].size() == 1
		var avg: float = 0.0
		for wv: float in wears:
			avg += wv
		avg /= float(maxi(wears.size(), 1))
		jobs.append({"pts": pts, "wears": wears, "width": width, "head": head_open, "tail": tail_open, "order": width * 1000.0 + avg})
	jobs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["order"]) < float(b["order"]))
	for j: Dictionary in jobs:
		var jp: Array[Vector2] = j["pts"]
		var jw: Array[float] = j["wears"]
		_sweep(st, jp, jw, float(j["width"]), bool(j["head"]), bool(j["tail"]))
		any = true
	_mi.mesh = st.commit() if any else null

## Lane preview for build mode (points from CityRoads.plan_route), or hide.
func show_preview(points: PackedVector2Array, ok: bool) -> void:
	if points.size() < 2:
		_preview.visible = false
		return
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts: Array[Vector2] = []
	var wears: Array[float] = []
	for p: Vector2 in points:
		pts.append(p)
		wears.append(0.0)
	_sweep(st, pts, wears, CityRoads.LANE_W, true, false)
	_preview.mesh = st.commit()
	_preview_mat.set_shader_parameter(&"preview_tint", Color(1.0, 0.84, 0.42, 0.5) if ok else Color(1.0, 0.3, 0.2, 0.6))
	_preview.visible = true

func hide_preview() -> void:
	_preview.visible = false

# ------------------------------------------------------------------ chains
## Node-id chains between junctions / dead ends (plaza edges skipped).
func _chains() -> Array[Array]:
	var out: Array[Array] = []
	var seen: Dictionary = {}
	var n: int = roads.nodes.size()
	for s: int in n:
		if roads.adj[s].is_empty() or roads.adj[s].size() == 2:
			continue
		for nb: int in roads.adj[s]:
			if seen.has(CityRoads.ekey(s, nb)):
				continue
			out.append(_walk(s, nb, seen))
	# Closed loops with no junction.
	for s: int in n:
		for nb: int in roads.adj[s]:
			if not seen.has(CityRoads.ekey(s, nb)):
				out.append(_walk(s, nb, seen))
	var filtered: Array[Array] = []
	for c: Array in out:
		var plaza_only: bool = true
		for id: Variant in c:
			if not roads.plaza_nodes.has(int(id)):
				plaza_only = false
				break
		if not plaza_only and c.size() >= 2:
			filtered.append(c)
	return filtered

func _walk(start: int, next: int, seen: Dictionary) -> Array:
	var chain: Array = [start]
	var prev: int = start
	var cur: int = next
	while true:
		seen[CityRoads.ekey(prev, cur)] = true
		chain.append(cur)
		if roads.adj[cur].size() != 2:
			break
		var a: int = roads.adj[cur][0]
		var b: int = roads.adj[cur][1]
		var nx: int = b if a == prev else a
		if seen.has(CityRoads.ekey(cur, nx)):
			break
		# Don't let a lane merge visually into a road of another width.
		if absf(roads.edge_width(cur, nx) - roads.edge_width(prev, cur)) > 0.3:
			break
		prev = cur
		cur = nx
	return chain

# ------------------------------------------------------------------ geometry
static func _chaikin(pts: Array[Vector2], vals: Array[float], iters: int) -> Array:
	var p: Array[Vector2] = pts
	var v: Array[float] = vals
	for it: int in iters:
		if p.size() < 3:
			break
		var np: Array[Vector2] = [p[0]]
		var nv: Array[float] = [v[0]]
		for i: int in p.size() - 1:
			np.append(p[i].lerp(p[i + 1], 0.25))
			np.append(p[i].lerp(p[i + 1], 0.75))
			nv.append(lerpf(v[i], v[i + 1], 0.25))
			nv.append(lerpf(v[i], v[i + 1], 0.75))
		np.append(p[p.size() - 1])
		nv.append(v[v.size() - 1])
		p = np
		v = nv
	return [p, v]

func _sweep(st: SurfaceTool, pts_in: Array[Vector2], wears_in: Array[float], width: float, head_open: bool, tail_open: bool) -> void:
	var sm: Array = _chaikin(pts_in, wears_in, 2)
	var src: Array[Vector2] = sm[0]
	var sw: Array[float] = sm[1]
	# Extend joined ends into the road they meet so the seam hides under it.
	if src.size() >= 2:
		if not head_open:
			src[0] = src[0] + (src[0] - src[1]).normalized() * width * 0.35
		if not tail_open:
			var l: int = src.size() - 1
			src[l] = src[l] + (src[l] - src[l - 1]).normalized() * width * 0.35
	# Resample at ~STEP metres.
	var pts: Array[Vector2] = []
	var wv: Array[float] = []
	var dist: Array[float] = []
	var total: float = 0.0
	for i: int in src.size() - 1:
		var a: Vector2 = src[i]
		var b: Vector2 = src[i + 1]
		var seg: float = a.distance_to(b)
		var n: int = maxi(1, int(ceil(seg / STEP)))
		for s: int in n:
			var t: float = float(s) / float(n)
			pts.append(a.lerp(b, t))
			wv.append(lerpf(sw[i], sw[i + 1], t))
			dist.append(total + seg * t)
		total += seg
	pts.append(src[src.size() - 1])
	wv.append(sw[sw.size() - 1])
	dist.append(total)
	if pts.size() < 2:
		return
	var half: float = width * 0.5
	var offs: Array[float] = [-half - FEATHER, -half + FEATHER * 0.4, -half * 0.3, half * 0.3, half - FEATHER * 0.4, half + FEATHER]
	var cover: Array[float] = [0.0, 1.0, 1.0, 1.0, 1.0, 0.0]
	var across: Array[float] = [0.0, 0.12, 0.35, 0.65, 0.88, 1.0]
	var rows: Array[PackedVector3Array] = []
	var cols: Array[PackedColorArray] = []
	for i: int in pts.size():
		var d: Vector2
		if i == 0:
			d = pts[1] - pts[0]
		elif i == pts.size() - 1:
			d = pts[i] - pts[i - 1]
		else:
			d = pts[i + 1] - pts[i - 1]
		d = d.normalized()
		var nrm: Vector2 = Vector2(-d.y, d.x)
		var end_fade: float = 1.0
		if head_open:
			end_fade = minf(end_fade, smoothstep(0.0, 1.2, dist[i]))
		if tail_open:
			end_fade = minf(end_fade, smoothstep(0.0, 1.2, total - dist[i]))
		var row: PackedVector3Array = PackedVector3Array()
		var crow: PackedColorArray = PackedColorArray()
		for k: int in offs.size():
			var q: Vector2 = pts[i] + nrm * offs[k]
			row.append(Vector3(q.x, terrain.height_at(q.x, q.y) + 0.02, q.y))
			crow.append(Color(clampf(wv[i] / 100.0, 0.0, 1.0), cover[k] * end_fade, across[k], 1.0))
		rows.append(row)
		cols.append(crow)
	for i: int in rows.size() - 1:
		for k: int in offs.size() - 1:
			var a: Vector3 = rows[i][k]
			var b: Vector3 = rows[i][k + 1]
			var c: Vector3 = rows[i + 1][k]
			var e: Vector3 = rows[i + 1][k + 1]
			var ca: Color = cols[i][k]
			var cb: Color = cols[i][k + 1]
			var cc: Color = cols[i + 1][k]
			var ce: Color = cols[i + 1][k + 1]
			_v(st, a, ca)
			_v(st, b, cb)
			_v(st, c, cc)
			_v(st, b, cb)
			_v(st, e, ce)
			_v(st, c, cc)

static func _v(st: SurfaceTool, p: Vector3, c: Color) -> void:
	st.set_color(c)
	st.set_normal(Vector3.UP)
	st.add_vertex(p)

## The market square: a cobbled patch with soft edges, draped on the ground.
func _build_plaza() -> void:
	var r: Rect2 = CityRoads.PLAZA
	var grow: float = 1.4
	var x0: float = r.position.x - grow
	var z0: float = r.position.y - grow
	var w: float = r.size.x + grow * 2.0
	var h: float = r.size.y + grow * 2.0
	var nx: int = int(w)
	var nz: int = int(h)
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts: Array[Vector3] = []
	var cs: Array[Color] = []
	for j: int in nz + 1:
		for i: int in nx + 1:
			var x: float = x0 + w * float(i) / float(nx)
			var z: float = z0 + h * float(j) / float(nz)
			var inside: float = minf(minf(x - x0, x0 + w - x), minf(z - z0, z0 + h - z))
			pts.append(Vector3(x, terrain.height_at(x, z) + 0.02, z))
			cs.append(Color(1.0, smoothstep(0.0, grow * 1.6, inside), 0.5, 1.0))
	for j: int in nz:
		for i: int in nx:
			var a: int = j * (nx + 1) + i
			for idx: int in [a, a + 1, a + nx + 1, a + 1, a + nx + 2, a + nx + 1]:
				_v(st, pts[idx], cs[idx])
	_plaza.mesh = st.commit()
