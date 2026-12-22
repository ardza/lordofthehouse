class_name CityBuilder
extends Node3D
## Build mode: translucent ghost of the real prefab at the screen-centre
## cursor, Grid Snap (1 m grid, 90° steps, flush to the nearest street or
## neighbour with a narrow gap, front door to the street) or Free-form (smooth
## position, smooth or 15° rotation), validity (overlap, streets, buildable
## radius, slope/water, a lane to the street, affordability, uniqueness), the
## preview of the lane that will be built from the door, and wall
## drag-laying. Placement itself goes through `city.request_place()`.

signal state_changed

const GRID: float = 1.0
const SNAP_REACH: float = 3.0
const SIDE_GAP: float = 0.8      ## metres between snapped neighbours
const ROAD_GAP: float = 0.5      ## metres between a snapped front and the street edge
const MAX_RISE: float = 1.6
const HOLD_DELAY: float = 0.28
const FREE_ROT_SPEED: float = 1.8   ## rad/s while L1/R1 held

var city: Node   ## the City root (city.gd); typed loosely to avoid a cycle
var terrain: CityTerrain
var roads: CityRoads
var road_mesh: CityRoadMesh
var cam: CityCamera

var active: bool = false
var def_id: String = ""
var snap: bool = true
var valid: bool = false
var reason: String = ""
var place_pos: Vector3 = Vector3.ZERO
var place_rot: float = 0.0

var _def: Dictionary = {}
var _fp: Vector2 = Vector2(4, 4)
var _ghost: Node3D
var _ghost_ok: bool = true
var _fp_mesh: MeshInstance3D
var _fp_mat: ShaderMaterial
var _rot_steps: int = 0          ## snap: quarter turns added by the player
var _free_rot: float = 0.0
var _hold_dir: int = 0
var _hold_t: float = 0.0
var _drag_active: bool = false
var _drag_anchor: Vector2 = Vector2.ZERO
var _drag_count: int = 0
var _last_key: String = ""
var route: Dictionary = {}       ## planned lane from the ghost's door
var _route_dirty: bool = false
var _route_t: float = 0.0

func _ready() -> void:
	_fp_mat = ShaderMaterial.new()
	_fp_mat.shader = load("res://scenes/city/footprint.gdshader") as Shader
	_fp_mesh = MeshInstance3D.new()
	_fp_mesh.name = "Footprint"
	_fp_mesh.material_override = _fp_mat
	_fp_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fp_mesh.visible = false
	add_child(_fp_mesh)

func enter(id: String) -> void:
	active = true
	set_def(id)
	_fp_mesh.visible = true

func exit() -> void:
	active = false
	_drag_active = false
	if _ghost != null:
		_ghost.queue_free()
		_ghost = null
	_fp_mesh.visible = false
	if road_mesh != null:
		road_mesh.hide_preview()
	state_changed.emit()

func set_def(id: String) -> void:
	def_id = id
	_def = city.call(&"get_def", id) as Dictionary
	_fp = CityBuildings.footprint_of(_def)
	if _ghost != null:
		_ghost.queue_free()
	_ghost = CityBuildings.make_ghost(_def)
	add_child(_ghost)
	_ghost_ok = true
	_last_key = ""
	_compute(true)
	state_changed.emit()

func toggle_snap() -> void:
	snap = not snap
	if not snap:
		_free_rot = place_rot
	else:
		_rot_steps = 0
	_compute(true)
	state_changed.emit()

## dir: -1 = L1, +1 = R1. Tap: 90° (snap) or 15° (free).
func rotate_tap(dir: int) -> void:
	if snap:
		_rot_steps = posmod(_rot_steps + dir, 4)
	else:
		_free_rot = wrapf(_free_rot - float(dir) * deg_to_rad(15.0), -PI, PI)
	_hold_dir = dir
	_hold_t = 0.0
	_compute(true)

func rotate_release(dir: int) -> void:
	if _hold_dir == dir:
		_hold_dir = 0

func is_wall() -> bool:
	return def_id == "wall"

func is_dragging() -> bool:
	return _drag_active

# ------------------------------------------------------------------ frame
func _process(delta: float) -> void:
	Trace.tick("builder proc")
	if not active:
		return
	if _hold_dir != 0 and not snap:
		_hold_t += delta
		if _hold_t > HOLD_DELAY and (Input.is_action_pressed(&"tab_prev") or Input.is_action_pressed(&"tab_next")):
			_free_rot = wrapf(_free_rot - float(_hold_dir) * FREE_ROT_SPEED * delta, -PI, PI)
	_compute(false)
	_route_t -= delta
	if _route_dirty and _route_t <= 0.0:
		_route_t = 0.12
		_validate(true)
		state_changed.emit()
	if _drag_active:
		_drag_step()
	_update_visuals(delta)

func _compute(force: bool) -> void:
	if cam == null:
		return
	var c3: Vector3 = cam.cursor()
	var cursor: Vector2 = Vector2(c3.x, c3.z)
	var p: Vector2 = cursor
	var rot: float = 0.0
	if snap:
		var res: Dictionary = _snap_placement(cursor)
		p = res["pos"]
		rot = res["rot"]
	else:
		rot = _free_rot
	place_rot = rot
	place_pos = Vector3(p.x, _base_height(p, rot), p.y)
	var key: String = "%.2f|%.2f|%.3f|%s|%s" % [p.x, p.y, rot, def_id, str(snap)]
	if key != _last_key or force:
		_last_key = key
		_validate(force)
		state_changed.emit()

## Height the pad will be levelled to (see CityTerrain.flatten_rect).
func _base_height(p: Vector2, rot: float) -> float:
	return terrain.pad_height(p, _fp, rot)

# ------------------------------------------------------------------ snapping
func _snap_placement(cursor: Vector2) -> Dictionary:
	var quarter: float = PI * 0.5 * float(_rot_steps)
	var best: Dictionary = {"pos": cursor.snapped(Vector2(GRID, GRID)), "rot": quarter, "d": INF}
	# 1) Flush to the nearest road edge, facing the road.
	var e: Dictionary = roads.nearest_edge(cursor, CityRoads.LANE_W - 0.1)
	if not e.is_empty() and not is_wall():
		var half_w: float = float(e["width"]) * 0.5
		var d_road: float = float(e["dist"])
		var depth: float = (_fp.y if _rot_steps % 2 == 0 else _fp.x) * 0.5
		if d_road < half_w + depth * 2.0 + SNAP_REACH:
			var dir: Vector2 = e["dir"]
			var nrm: Vector2 = dir.orthogonal()
			var pt: Vector2 = e["point"]
			var side: float = signf((cursor - pt).dot(nrm))
			if side == 0.0:
				side = 1.0
			var front: Vector2 = -nrm * side   # building front (+Z) faces the road
			var base_rot: float = atan2(front.x, front.y)
			var a: Vector2 = roads.nodes[int(e["a"])]
			var along: float = snappedf((cursor - a).dot(dir), GRID)
			var p: Vector2 = a + dir * along + nrm * side * (half_w + depth + ROAD_GAP)
			best = {"pos": p, "rot": wrapf(base_rot + quarter, -PI, PI), "d": d_road - half_w - depth}
	# 2) Flush to the nearest building edge, matching its orientation.
	var nb: Dictionary = _nearest_building(cursor)
	if not nb.is_empty():
		var bc: Vector2 = nb["c"]
		var brot: float = nb["rot"]
		var bfp: Vector2 = nb["fp"]
		var ax: Vector2 = Vector2(cos(brot), -sin(brot))
		var az: Vector2 = Vector2(sin(brot), cos(brot))
		var local: Vector2 = Vector2((cursor - bc).dot(ax), (cursor - bc).dot(az))
		var my_half: Vector2 = (_fp if _rot_steps % 2 == 0 else Vector2(_fp.y, _fp.x)) * 0.5
		var gap: float = SIDE_GAP if not is_wall() else 0.0
		var lx: float = snappedf(local.x, GRID)
		var lz: float = snappedf(local.y, GRID)
		var edge_d: float = INF
		# Push flush to whichever side of the neighbour the cursor is on.
		if absf(local.x) - bfp.x * 0.5 > absf(local.y) - bfp.y * 0.5:
			lx = signf(local.x) * (bfp.x * 0.5 + my_half.x + gap)
			edge_d = absf(local.x) - bfp.x * 0.5 - my_half.x
		else:
			lz = signf(local.y) * (bfp.y * 0.5 + my_half.y + gap)
			edge_d = absf(local.y) - bfp.y * 0.5 - my_half.y
		if edge_d < SNAP_REACH and edge_d < float(best["d"]):
			best = {"pos": bc + ax * lx + az * lz, "rot": wrapf(brot + quarter, -PI, PI), "d": edge_d}
	return best

func _nearest_building(p: Vector2) -> Dictionary:
	var best: Dictionary = {}
	var bd: float = INF
	var list: Array[Dictionary] = city.call(&"footprints") as Array[Dictionary]
	for f: Dictionary in list:
		var c: Vector2 = f["c"]
		var fp: Vector2 = f["fp"]
		var d: float = c.distance_to(p) - fp.length() * 0.5
		if d < bd:
			bd = d
			best = f
	if bd > SNAP_REACH + 6.0:
		return {}
	return best

# ------------------------------------------------------------------ validity
static func corners(c: Vector2, fp: Vector2, rot: float) -> Array[Vector2]:
	var ax: Vector2 = Vector2(cos(rot), -sin(rot)) * fp.x * 0.5
	var az: Vector2 = Vector2(sin(rot), cos(rot)) * fp.y * 0.5
	return [c + ax + az, c + ax - az, c - ax - az, c - ax + az]

## Separating-axis test between two oriented rectangles.
static func rects_overlap(c1: Vector2, fp1: Vector2, r1: float, c2: Vector2, fp2: Vector2, r2: float) -> bool:
	var a: Array[Vector2] = corners(c1, fp1, r1)
	var b: Array[Vector2] = corners(c2, fp2, r2)
	var axes: Array[Vector2] = [Vector2(cos(r1), -sin(r1)), Vector2(sin(r1), cos(r1)), Vector2(cos(r2), -sin(r2)), Vector2(sin(r2), cos(r2))]
	for ax: Vector2 in axes:
		var amin: float = INF
		var amax: float = -INF
		var bmin: float = INF
		var bmax: float = -INF
		for p: Vector2 in a:
			var d: float = p.dot(ax)
			amin = minf(amin, d)
			amax = maxf(amax, d)
		for p: Vector2 in b:
			var d: float = p.dot(ax)
			bmin = minf(bmin, d)
			bmax = maxf(bmax, d)
		if amax <= bmin or bmax <= amin:
			return false
	return true

## Returns "" when the placement is allowed, else a short player-facing reason.
func check_at(c: Vector2, rot: float) -> String:
	var radius: float = float(city.call(&"buildable_radius"))
	var hs: Array[float] = []
	for k: Vector2 in corners(c, _fp, rot):
		if k.length() > radius:
			return "Outside your lands"
		if terrain.is_water(k.x, k.y):
			return "Cannot build on water"
		hs.append(terrain.height_at(k.x, k.y))
	hs.append(terrain.height_at(c.x, c.y))
	if float(hs.max()) - float(hs.min()) > MAX_RISE or terrain.slope_at(c.x, c.y) > 0.45:
		return "Ground too steep"
	var shrink: Vector2 = Vector2(0.2, 0.2)
	for f: Dictionary in city.call(&"footprints") as Array[Dictionary]:
		if is_wall() and String(f["def_id"]) == "wall":
			continue
		if rects_overlap(c, _fp - shrink, rot, f["c"] as Vector2, (f["fp"] as Vector2) - shrink, float(f["rot"])):
			return "Overlaps %s" % String(f["name"])
	if roads.rect_hits_road(c, _fp, rot):
		return "Would block a street"
	if bool(_def.get("unique", false)) and int(city.call(&"count_of", def_id)) > 0:
		return "Only one %s allowed" % String(_def.get("name", def_id))
	var cost: Dictionary = _def.get("cost", {}) as Dictionary
	if not bool(city.call(&"can_afford", cost)):
		return "Not enough " + String(city.call(&"missing_resource", cost))
	return String(city.call(&"sim_check", def_id, Vector3(c.x, terrain.height_at(c.x, c.y), c.y), rot))

## check_at() for an arbitrary def (used to lay out the sandbox town).
func check_def(id: String, c: Vector2, rot: float) -> String:
	var saved: Array = [def_id, _def, _fp]
	def_id = id
	_def = city.call(&"get_def", id) as Dictionary
	_fp = CityBuildings.footprint_of(_def)
	var r: String = check_at(c, rot)
	def_id = saved[0]
	_def = saved[1]
	_fp = saved[2]
	return r

## plan: route the door lane now (A* is throttled while the ghost moves).
func _validate(plan: bool = true) -> void:
	var c: Vector2 = Vector2(place_pos.x, place_pos.z)
	reason = check_at(c, place_rot)
	if is_wall():
		route = {}
	elif plan or route.is_empty():
		route = plan_lane(c, place_rot) if reason == "" else {}
		_route_dirty = false
	else:
		_route_dirty = true
	if reason == "" and not is_wall() and not route.is_empty() and not bool(route.get("ok", false)):
		reason = String(route.get("reason", "No way to a street"))
	valid = reason == "" and (is_wall() or not _route_dirty)
	if road_mesh != null and active:
		if is_wall() or route.is_empty():
			road_mesh.hide_preview()
		else:
			road_mesh.show_preview(route.get("points", PackedVector2Array()) as PackedVector2Array, valid)

## plan_lane() for an arbitrary def (sandbox town layout).
func plan_def(id: String, c: Vector2, rot: float) -> Dictionary:
	var saved: Vector2 = _fp
	_fp = CityBuildings.footprint_of(city.call(&"get_def", id) as Dictionary)
	var r: Dictionary = plan_lane(c, rot)
	_fp = saved
	return r

## The lane this building would get from its door (see CityRoads.plan_route).
func plan_lane(c: Vector2, rot: float) -> Dictionary:
	var az: Vector2 = Vector2(sin(rot), cos(rot))
	var door: Vector2 = c + az * (_fp.y * 0.5 + 0.15)
	var porch: Vector2 = c + az * (_fp.y * 0.5 + 1.7)
	return roads.plan_route(door, porch, -1, c, _fp, rot)

# ------------------------------------------------------------------ visuals
func _update_visuals(delta: float) -> void:
	if _ghost == null:
		return
	var k: float = 1.0 - exp(-delta * (22.0 if snap else 14.0))
	var gp: Vector3 = _ghost.position.lerp(place_pos + Vector3(0, 0.05, 0), k)
	if _ghost.position.distance_to(place_pos) > 25.0:
		gp = place_pos
	_ghost.position = gp
	_ghost.rotation.y = lerp_angle(_ghost.rotation.y, place_rot, k)
	if _ghost_ok != valid:
		_ghost_ok = valid
		CityBuildings.set_ghost_state(_ghost, valid)
	_fp_mat.set_shader_parameter(&"color", Color(0.45, 0.95, 0.55) if valid else Color(1.0, 0.3, 0.22))
	_fp_mat.set_shader_parameter(&"size", _fp)
	_fp_mat.set_shader_parameter(&"show_grid", 1.0 if snap else 0.0)
	_fp_mesh.mesh = drape_rect(Vector2(gp.x, gp.z), _fp, _ghost.rotation.y)

## A small grid mesh following the terrain, UV 0..1 across the footprint.
func drape_rect(c: Vector2, fp: Vector2, rot: float) -> ArrayMesh:
	var n: int = 6
	var ax: Vector2 = Vector2(cos(rot), -sin(rot))
	var az: Vector2 = Vector2(sin(rot), cos(rot))
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pts: Array[Vector3] = []
	var uvs: Array[Vector2] = []
	for j: int in n + 1:
		for i: int in n + 1:
			var u: float = float(i) / float(n)
			var v: float = float(j) / float(n)
			var w: Vector2 = c + ax * (u - 0.5) * fp.x + az * (v - 0.5) * fp.y
			pts.append(Vector3(w.x, terrain.height_at(w.x, w.y) + 0.07, w.y))
			uvs.append(Vector2(u, v))
	for j: int in n:
		for i: int in n:
			var a: int = j * (n + 1) + i
			for idx: int in [a, a + 1, a + n + 2, a, a + n + 2, a + n + 1]:
				st.set_uv(uvs[idx])
				st.add_vertex(pts[idx])
	return st.commit()

# ------------------------------------------------------------------ placing
## Cross pressed.
func press_confirm() -> void:
	if not active:
		return
	if is_wall():
		_drag_active = true
		_drag_anchor = Vector2(place_pos.x, place_pos.z)
		_drag_count = 0
		return
	_place_current()

## Cross released.
func release_confirm() -> void:
	if not _drag_active:
		return
	_drag_active = false
	if _drag_count == 0:
		_place_current()

func _place_current() -> int:
	_validate()
	if not valid:
		city.call(&"placement_refused", reason)
		return -1
	var uid: int = int(city.call(&"request_place", def_id, place_pos, place_rot))
	_compute(true)
	return uid

func _drag_step() -> void:
	var seg: float = _fp.x
	var c3: Vector3 = cam.cursor()
	var cur: Vector2 = Vector2(c3.x, c3.z)
	var v: Vector2 = cur - _drag_anchor
	var guard: int = 0
	while v.length() >= seg and guard < 4:
		guard += 1
		var dir: Vector2 = v.normalized()
		if snap:
			var ang: float = snappedf(atan2(dir.y, dir.x), PI * 0.25)
			dir = Vector2(cos(ang), sin(ang))
		var mid: Vector2 = _drag_anchor + dir * seg * 0.5
		var rot: float = atan2(-dir.y, dir.x)
		var why: String = check_at(mid, rot)
		if why != "":
			city.call(&"placement_refused", why)
			_drag_active = false
			return
		var pos: Vector3 = Vector3(mid.x, _base_height(mid, rot), mid.y)
		var uid: int = int(city.call(&"request_place", def_id, pos, rot))
		if uid < 0:
			_drag_active = false
			return
		_drag_count += 1
		_drag_anchor += dir * seg
		v = cur - _drag_anchor

## For tests / automation: place directly at a world xz with the current rotation.
func place_at(xz: Vector2) -> int:
	cam.frame(Vector3(xz.x, terrain.height_at(xz.x, xz.y), xz.y), cam.distance, cam.yaw, cam.pitch)
	_compute(true)
	return _place_current()
