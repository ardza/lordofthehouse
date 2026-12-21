extends SceneTree
## Dev tool: assembles the capital's building prefabs from the Quaternius
## Medieval Village MegaKit (CC0) modular pieces and saves them as
## res://scenes/shared/buildings/<id>.tscn (instancing the piece scenes, so the
## prefabs stay tiny and re-running this tool rebuilds them).
##
##   godot --headless --path . -s res://tools/render_build_buildings.gd
##
## Conventions: 1 unit = 1 m, the MegaKit grid is 2 m, a storey is 3 m. Every
## prefab is centred on its footprint with the main door facing +Z, and
## carries metadata "footprint" (Vector2, metres) and "height" (metres).

const MK: String = "res://assets/buildings/megakit/"
const VL: String = "res://assets/buildings/village/"
const OUT: String = "res://scenes/shared/buildings/"
const STOREY: float = 3.0

const BRICK: Dictionary = {"W": "Wall_UnevenBrick_Straight", "D": "Wall_UnevenBrick_Door_Round",
	"N": "Wall_UnevenBrick_Window_Wide_Round", "T": "Wall_UnevenBrick_Window_Thin_Round",
	"G": "Wall_UnevenBrick_Straight", "A": "Wall_Arch", "corner": "Corner_Exterior_Brick"}
const PLASTER: Dictionary = {"W": "Wall_Plaster_Straight", "D": "Wall_Plaster_Door_Round",
	"N": "Wall_Plaster_Window_Wide_Round", "T": "Wall_Plaster_Window_Thin_Round",
	"G": "Wall_Plaster_WoodGrid", "A": "Wall_Arch", "corner": "Corner_Exterior_Wood"}
const GEN: String = "res://assets/buildings/generated/"
const CONE: String = "res://assets/buildings/materials/MI_RoofCone.tres"
const SLATE: String = "res://assets/buildings/materials/MI_RoofSlate.tres"
## Village Pack models are authored at roughly 1/3 scale.
const VS: float = 2.5
const INSERTS: Dictionary = {"N": "Window_Wide_Round1", "T": "Window_Thin_Round1", "D": "Door_1_Round"}

var _root: Node3D
var _count: Dictionary = {}

func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	var only: String = OS.get_environment("ONLY")
	var recipes: Dictionary = {
		&"house_a": _house_a, &"house_b": _house_b, &"house_c": _house_c,
		&"tavern": _tavern, &"smithy": _smithy, &"barracks": _barracks,
		&"chapel": _chapel, &"tower": _tower, &"keep": _keep,
		&"wall_segment": _wall_segment, &"gate": _gate,
		&"windmill": _windmill, &"sawmill": _sawmill, &"farm": _farm,
		&"market": _market, &"mine": _mine, &"well": _well,
	}
	for id: StringName in recipes:
		if only != "" and not only.split(",").has(String(id)):
			continue
		_root = Node3D.new()
		_root.name = String(id).to_pascal_case()
		_count.clear()
		var info: Array = (recipes[id] as Callable).call()
		_root.set_meta(&"footprint", info[0])
		_root.set_meta(&"height", info[1])
		var ps := PackedScene.new()
		ps.pack(_root)
		var err: Error = ResourceSaver.save(ps, OUT + String(id) + ".tscn")
		print("built ", id, " footprint=", info[0], " err=", err)
		_root.free()
	quit()

# ---------------------------------------------------------------- helpers

func _piece(name: String, pos: Vector3, yaw_deg: float = 0.0, scl: Vector3 = Vector3.ONE, parent: Node3D = null) -> Node3D:
	var path: String = (MK if not name.begins_with("village/") else VL) + name.trim_prefix("village/") + (".gltf" if not name.begins_with("village/") else ".glb")
	var ps: PackedScene = load(path) as PackedScene
	if ps == null:
		push_error("missing piece " + path)
		return null
	var n: Node3D = ps.instantiate() as Node3D
	var base: String = name.get_file()
	_count[base] = int(_count.get(base, 0)) + 1
	n.name = "%s_%d" % [base, _count[base]]
	(parent if parent != null else _root).add_child(n)
	n.owner = _root
	n.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)).scaled(scl), pos)
	return n

## A piece rebuilt as plain MeshInstance3D nodes whose round-tile surfaces get
## another material (the keep's slate, the towers' darker cone tiles), so the
## override is saved in the prefab.
func _piece_mat(name: String, pos: Vector3, yaw_deg: float, scl: Vector3, parent: Node3D, mat: String) -> Node3D:
	var src: Node3D = (load(MK + name + ".gltf") as PackedScene).instantiate() as Node3D
	var g := Node3D.new()
	_count[name] = int(_count.get(name, 0)) + 1
	g.name = "%s_%d" % [name, _count[name]]
	(parent if parent != null else _root).add_child(g)
	g.owner = _root
	g.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw_deg)).scaled(scl), pos)
	var m: Material = load(mat) as Material
	for n: Node in src.find_children("*", "MeshInstance3D", true, false):
		var src_mi := n as MeshInstance3D
		var mi := MeshInstance3D.new()
		mi.name = src_mi.name
		mi.mesh = src_mi.mesh
		for si: int in src_mi.mesh.get_surface_count():
			var sm: Material = src_mi.mesh.surface_get_material(si)
			if sm != null and sm.resource_path.ends_with("MI_RoundTiles.tres"):
				mi.set_surface_override_material(si, m)
		var xf := Transform3D.IDENTITY
		var k: Node = src_mi
		while k != null and k != src:
			xf = (k as Node3D).transform * xf
			k = k.get_parent()
		mi.transform = xf
		g.add_child(mi)
		mi.owner = _root
	src.free()
	return g

func _group(name: String, pos: Vector3 = Vector3.ZERO, yaw_deg: float = 0.0) -> Node3D:
	var g := Node3D.new()
	g.name = name
	_root.add_child(g)
	g.owner = _root
	g.position = pos
	g.rotation.y = deg_to_rad(yaw_deg)
	return g

## One storey of a w x d (metres, multiples of 2) box. Each side string lists
## its 2 m cells left-to-right as seen from outside: W wall, D door, N wide
## window, T thin window, G timber grid, A open arch, "-" nothing.
func _storey(g: Node3D, w: float, d: float, y: float, style: Dictionary,
		front: String, back: String, left: String, right: String, corners: bool = true) -> void:
	_side(g, style, front, Vector3(0, y, d * 0.5), 0.0, w)
	_side(g, style, back, Vector3(0, y, -d * 0.5), 180.0, w)
	_side(g, style, right, Vector3(w * 0.5, y, 0), 90.0, d)
	_side(g, style, left, Vector3(-w * 0.5, y, 0), -90.0, d)
	if corners:
		for c: Array in [[1, 1, 0.0], [1, -1, 90.0], [-1, -1, 180.0], [-1, 1, 270.0]]:
			_piece(String(style["corner"]), Vector3(w * 0.5 * float(c[0]), y, d * 0.5 * float(c[1])), float(c[2]), Vector3.ONE, g)

func _side(g: Node3D, style: Dictionary, cells: String, center: Vector3, yaw: float, length: float) -> void:
	var n: int = int(round(length / 2.0))
	var along := Basis(Vector3.UP, deg_to_rad(yaw)) * Vector3.RIGHT
	for i: int in n:
		var ch: String = cells[i] if i < cells.length() else "W"
		if ch == "-":
			continue
		var p: Vector3 = center + along * (-length * 0.5 + 1.0 + 2.0 * float(i))
		_piece(String(style.get(ch, style["W"])), p, yaw, Vector3.ONE, g)
		if INSERTS.has(ch):
			var off: Vector3 = Vector3.ZERO
			if ch == "D":
				off = along * -0.52
			_piece(String(INSERTS[ch]), p + off, yaw, Vector3.ONE, g)

## Gabled tile roof over a w x d box whose walls top out at y; ridge along Z.
func _roof(g: Node3D, w: int, d: int, y: float) -> void:
	_piece("Roof_RoundTiles_%dx%d" % [w, d], Vector3(0, y, 0), 0.0, Vector3.ONE, g)
	_piece("Roof_Front_Brick%d" % w, Vector3(0, y, d * 0.5), 0.0, Vector3.ONE, g)
	_piece("Roof_Front_Brick%d" % w, Vector3(0, y, -d * 0.5), 180.0, Vector3.ONE, g)

## top: "roof" (conical tile roof) or "crenel" (flat fighting top with a
## crenellated parapet). Defensive towers get few, thin windows.
func _tower_block(name: String, pos: Vector3, floors: int, style_low: Dictionary, style_up: Dictionary,
		door_side: String = "front", top: String = "roof") -> Node3D:
	var g: Node3D = _group(name, pos)
	for f: int in floors:
		var st: Dictionary = style_low if f < 2 else style_up
		var fr: String = "DW" if (f == 0 and door_side == "front") else ("WT" if f > 0 else "WW")
		var sides: String = "TW" if f % 2 == 1 else "WW"
		_storey(g, 4, 4, f * STOREY, st, fr, sides, sides, "WT" if f > 1 else "WW")
	if top == "roof":
		_piece_mat("Roof_Tower_RoundTiles", Vector3(0, floors * STOREY, 0), 0.0, Vector3.ONE, g, CONE)
	else:
		_parapet(g, 4.0, 4.0, floors * STOREY)
	return g

## Crenellated parapet round a w x d top at height y, with a stone floor cap.
func _parapet(g: Node3D, w: float, d: float, y: float, cap: bool = true, sides: Array = [0, 1, 2, 3]) -> void:
	var defs: Array = [[Vector3(0, y, d * 0.5), 0.0, w], [Vector3(0, y, -d * 0.5), 180.0, w],
		[Vector3(w * 0.5, y, 0), 90.0, d], [Vector3(-w * 0.5, y, 0), -90.0, d]]
	for si: int in sides:
		var sd: Array = defs[si]
		var c: Vector3 = sd[0]
		var yaw: float = sd[1]
		var length: float = sd[2]
		var along := Basis(Vector3.UP, deg_to_rad(yaw)) * Vector3.RIGHT
		var n: int = int(round(length / 2.0))
		for i: int in n:
			_piece(String(BRICK["W"]), c + along * (-length * 0.5 + 1.0 + 2.0 * float(i)), yaw, Vector3(1.0, 0.32, 1.0), g)
		# Merlons: solid, gap, solid ... across the run, solid at both ends.
		var k: int = int(floor(length / 0.9))
		if k % 2 == 0:
			k += 1
		var cell: float = length / float(k)
		for j: int in range(0, k, 2):
			var x: float = -length * 0.5 + (float(j) + 0.5) * cell
			_piece(String(BRICK["W"]), c + along * x + Vector3(0, 1.0, 0), yaw, Vector3(cell * 0.5, 0.24, 1.0), g)
	if cap:
		var nx: int = int(round(w / 2.0))
		var nz: int = int(round(d / 2.0))
		for ix: int in nx:
			for iz: int in nz:
				_piece("Floor_UnevenBrick", Vector3(-w * 0.5 + 1.0 + 2.0 * ix, y + 0.02, -d * 0.5 + 1.0 + 2.0 * iz), 0.0, Vector3.ONE, g)

# ---------------------------------------------------------------- recipes
# Each returns [footprint Vector2, height].

func _house_a() -> Array:
	var g: Node3D = _group("Body")
	_storey(g, 6, 6, 0.0, BRICK, "TDT", "WNW", "WTW", "WNW")
	_storey(g, 6, 6, STOREY, PLASTER, "NGN", "GTG", "GNG", "GTG")
	_roof(g, 6, 6, STOREY * 2.0)
	_piece("Prop_Chimney", Vector3(-1.6, STOREY * 2.0, -1.2), 0.0, Vector3.ONE, g)
	return [Vector2(6, 6), STOREY * 2.0 + 4.0]

func _house_b() -> Array:
	var g: Node3D = _group("Body")
	_storey(g, 4, 6, 0.0, PLASTER, "DT", "WN", "GNG", "TGW")
	_roof(g, 4, 6, STOREY)
	_piece("Prop_Chimney2", Vector3(1.0, STOREY, -1.8), 0.0, Vector3.ONE, g)
	_piece("Prop_WoodenFence_Single", Vector3(3.0, 0, 3.6), 90.0)
	_piece("Prop_WoodenFence_Extension1", Vector3(3.0, 0, 1.6), 90.0)
	return [Vector2(6, 8), STOREY + 3.5]

func _house_c() -> Array:
	var g: Node3D = _group("Body")
	_storey(g, 6, 8, 0.0, BRICK, "NDN", "WTW", "WNTW", "WTNW")
	_storey(g, 6, 8, STOREY, PLASTER, "GNG", "NGN", "GNNG", "GNGN")
	_roof(g, 6, 8, STOREY * 2.0)
	_piece("Prop_Chimney", Vector3(1.8, STOREY * 2.0, 2.2), 0.0, Vector3.ONE, g)
	_piece("Balcony_Simple_Straight", Vector3(0, STOREY, 4.0), 0.0, Vector3.ONE, g)
	return [Vector2(6, 9), STOREY * 2.0 + 4.9]

func _tavern() -> Array:
	var g: Node3D = _group("Body")
	_storey(g, 8, 10, 0.0, BRICK, "NDNN", "WTTW", "NWNWN", "NTNTN")
	_storey(g, 8, 10, STOREY, PLASTER, "GNNG", "NGGN", "GNGNG", "GNGNG")
	_roof(g, 8, 10, STOREY * 2.0)
	_piece("Prop_Chimney", Vector3(-2.6, STOREY * 2.0, -3.0), 0.0, Vector3.ONE, g)
	_piece("Prop_Chimney2", Vector3(2.6, STOREY * 2.0, 2.4), 0.0, Vector3.ONE, g)
	_piece("Prop_Wagon", Vector3(5.6, 0, 3.0), 20.0)
	_piece("Prop_Crate", Vector3(-3.4, 0, 5.8), 15.0)
	_piece("Prop_Crate", Vector3(-2.6, 0, 6.0), -10.0)
	return [Vector2(10, 12), STOREY * 2.0 + 5.0]

func _smithy() -> Array:
	var g: Node3D = _group("Body")
	# Open forge front: arches onto the yard.
	_storey(g, 6, 6, 0.0, BRICK, "ADA", "WWW", "WTW", "WNW")
	_roof(g, 6, 6, STOREY)
	_piece("Prop_Chimney", Vector3(-1.8, STOREY, -1.6), 0.0, Vector3(1.2, 1.4, 1.2), g)
	_piece("Prop_Chimney2", Vector3(1.6, STOREY, -1.8), 0.0, Vector3.ONE, g)
	_piece("Prop_Crate", Vector3(3.8, 0, 3.6), 30.0)
	_piece("Prop_Support", Vector3(-2.0, 0, 3.0), 0.0)
	return [Vector2(8, 8), STOREY + 4.5]

func _barracks() -> Array:
	var g: Node3D = _group("Body")
	_storey(g, 8, 14, 0.0, BRICK, "WDDW", "WWWW", "TWTWTWT", "TWTWTWT")
	_storey(g, 8, 14, STOREY, PLASTER, "GNNG", "GTTG", "NGNGNGN", "NGNGNGN")
	_roof(g, 8, 14, STOREY * 2.0)
	_piece("Prop_Chimney2", Vector3(-2.0, STOREY * 2.0, -5.0), 0.0, Vector3.ONE, g)
	_piece("Prop_Chimney2", Vector3(2.0, STOREY * 2.0, 4.0), 0.0, Vector3.ONE, g)
	_piece("Prop_Wagon", Vector3(-5.6, 0, 4.0), -15.0)
	return [Vector2(10, 16), STOREY * 2.0 + 6.0]

func _chapel() -> Array:
	# Long nave (6 x 16 m, two 8 m roof runs) with the bell tower at the west door.
	var nave: Node3D = _group("Nave", Vector3(0, 0, -2.0))
	_storey(nave, 6, 16, 0.0, BRICK, "WWW", "WTW", "WTWTWTWT", "TWTWTWTW")
	_storey(nave, 6, 16, STOREY, BRICK, "WWW", "WNW", "WNWNWNWN", "NWNWNWNW")
	for z: float in [-4.0, 4.0]:
		_piece("Roof_RoundTiles_6x8", Vector3(0, STOREY * 2.0, z), 0.0, Vector3.ONE, nave)
	_piece("Roof_Front_Brick6", Vector3(0, STOREY * 2.0, 8.0), 0.0, Vector3.ONE, nave)
	_piece("Roof_Front_Brick6", Vector3(0, STOREY * 2.0, -8.0), 180.0, Vector3.ONE, nave)
	var tower: Node3D = _tower_block("BellTower", Vector3(0, 0, 8.0), 4, BRICK, BRICK)
	tower.name = "BellTower"
	return [Vector2(8, 20), STOREY * 4.0 + 6.8]

func _tower() -> Array:
	_tower_block("Tower", Vector3.ZERO, 5, BRICK, BRICK)
	return [Vector2(4, 4), STOREY * 5.0 + 6.8]

func _keep() -> Array:
	# Square donjon on a walled 16 x 16 m court with four corner towers.
	# Heavy five-storey donjon: blind lower walls, arrow slits, a crenellated
	# wall-walk and a steep slate roof inside it.
	var d: Node3D = _group("Donjon")
	for f: int in 5:
		var fr: String = "WDDW" if f == 0 else ("WTTW" if f < 3 else "TNNT")
		var sd: String = "WWWW" if f == 0 else ("WTTW" if f < 4 else "TNNT")
		_storey(d, 8, 8, f * STOREY, BRICK, fr, sd, sd, sd)
	_parapet(d, 8.0, 8.0, 5 * STOREY)
	_piece_mat("Roof_Tower_RoundTiles", Vector3(0, 5 * STOREY, 0), 0.0, Vector3(1.75, 1.7, 1.75), d, SLATE)
	for c: Array in [[1, 1], [1, -1], [-1, -1], [-1, 1]]:
		_tower_block("CornerTower", Vector3(6.0 * float(c[0]), 0, 6.0 * float(c[1])), 4, BRICK, BRICK, "none", "crenel")
	# Curtain walls between towers (two-faced), gate arch in the front wall.
	for s: Array in [[0.0, 6.0, 0.0, "WAW"], [0.0, -6.0, 180.0, "WWW"], [6.0, 0.0, 90.0, "WWW"], [-6.0, 0.0, -90.0, "WWW"]]:
		var wg: Node3D = _group("Curtain", Vector3(float(s[0]), 0, float(s[1])), float(s[2]))
		for f: int in 2:
			_side(wg, BRICK, String(s[3]) if f == 0 else "WWW", Vector3(0, f * STOREY, 0.2), 0.0, 6.0)
			_side(wg, BRICK, "W-W" if (f == 0 and String(s[3]).contains("A")) else "WWW", Vector3(0, f * STOREY, -0.2), 180.0, 6.0)
		_parapet(wg, 6.0, 0.4, 2.0 * STOREY, false, [0])
	return [Vector2(16, 16), STOREY * 5.0 + 6.8 * 1.7]

func _wall_segment() -> Array:
	# 8 m run of town wall, 6 m high, faced both sides.
	for f: int in 2:
		_side(_root, BRICK, "WWWW", Vector3(0, f * STOREY, 0.2), 0.0, 8.0)
		_side(_root, BRICK, "WWWW", Vector3(0, f * STOREY, -0.2), 180.0, 8.0)
	_parapet(_root, 8.0, 0.4, 2.0 * STOREY, false, [0])
	for i: int in 4:
		_piece("Floor_UnevenBrick", Vector3(-3.0 + 2.0 * i, 2.0 * STOREY + 0.02, 0.0), 0.0, Vector3(1.0, 1.0, 0.3))
	return [Vector2(8, 1), STOREY * 2.0 + 1.6]

func _gate() -> Array:
	_tower_block("TowerL", Vector3(-3.0, 0, 0), 3, BRICK, BRICK, "none", "crenel")
	_tower_block("TowerR", Vector3(3.0, 0, 0), 3, BRICK, BRICK, "none", "crenel")
	var mid: Node3D = _group("Gatehouse")
	for f: int in 2:
		var cell: String = "A" if f == 0 else "T"
		_side(mid, BRICK, cell, Vector3(0, f * STOREY, 1.8), 0.0, 2.0)
		_side(mid, BRICK, cell, Vector3(0, f * STOREY, -1.8), 180.0, 2.0)
	_parapet(mid, 2.0, 3.6, 2.0 * STOREY, true, [0, 1])
	return [Vector2(10, 4), STOREY * 3.0 + 1.6]

# ---------------------------------------------------------------- village-pack recipes

func _v(name: String, pos: Vector3, yaw: float, s: float, parent: Node3D = null) -> Node3D:
	return _piece("village/" + name, pos, yaw, Vector3.ONE * s, parent)

func _windmill() -> Array:
	_v("Mill", Vector3(0, 0, 0), 0.0, VS)
	_v("Bags", Vector3(2.6, 0, 2.6), 20.0, 4.0)
	_v("Bags", Vector3(3.2, 0, 1.7), -35.0, 4.0)
	_v("Cart", Vector3(-3.2, 0, 2.4), 60.0, VS)
	return [Vector2(9, 8), 15.0]

func _sawmill() -> Array:
	var off := Vector3(-0.88 * VS, 0, 0)
	_v("Sawmill", off, 0.0, VS)
	_v("Sawmill_saw", off, 0.0, VS)
	var logs: Node3D = _group("Logs", Vector3(-1.0, 0, 6.2))
	var r: float = 0.6
	for i: int in 3:
		_piece("Roof_Log", Vector3(-0.7 + 0.7 * float(i), -3.85 * r, 0), 90.0, Vector3.ONE * r, logs)
	_piece("Roof_Log", Vector3(-0.35, -3.85 * r + 0.6, 0), 90.0, Vector3.ONE * r, logs)
	_v("Crate", Vector3(4.6, 0, 3.8), 15.0, 4.5)
	return [Vector2(12, 14), 7.5]

func _farm() -> Array:
	_v("Stable", Vector3(1.3 * VS, 0, -1.0), 0.0, VS)
	for i: int in 5:
		_v("Fence", Vector3(-4.0 + 2.0 * float(i), 0, 5.0), 0.0, VS)
	for i: int in 3:
		_v("Fence", Vector3(-6.0, 0, 4.0 - 2.0 * float(i)), 90.0, VS)
		_v("Fence", Vector3(6.0, 0, 4.0 - 2.0 * float(i)), 90.0, VS)
	_v("Hay", Vector3(-4.2, 0, 2.6), 10.0, 6.5)
	_v("Hay", Vector3(-3.2, 0, 3.2), -25.0, 6.5)
	_v("Hay", Vector3(-3.7, 1.1, 2.8), 40.0, 6.0)
	_v("Cart", Vector3(4.0, 0, 2.6), -70.0, VS)
	return [Vector2(13, 11), 6.5]

func _market() -> Array:
	var stalls: Array = [["MarketStand_1", Vector3(-2.6, 0, -2.4), 0.0], ["MarketStand_2", Vector3(2.4, 0, -2.6), 0.0],
		["MarketStand_2", Vector3(-2.8, 0, 2.6), 180.0], ["MarketStand_1", Vector3(2.6, 0, 2.4), 180.0]]
	for st: Array in stalls:
		_v(String(st[0]), st[1] as Vector3, float(st[2]), VS)
	_v("Barrel", Vector3(-0.6, 0, -0.4), 0.0, 4.5)
	_v("Barrel", Vector3(0.3, 0, -0.9), 30.0, 4.5)
	_v("Crate", Vector3(0.6, 0, 0.6), 20.0, 4.5)
	_v("Crate", Vector3(0.7, 0.72, 0.6), 45.0, 4.0)
	_v("Bags", Vector3(-0.8, 0, 0.9), 0.0, 4.0)
	_v("Cart", Vector3(4.8, 0, 0.0), 90.0, VS)
	return [Vector2(11, 10), 3.0]

func _well() -> Array:
	_v("Well", Vector3(0, 0.25 * VS, 0), 0.0, VS)
	_v("Barrel", Vector3(1.4, 0, 0.6), 0.0, 4.5)
	return [Vector2(3, 3), 3.2]

func _mine() -> Array:
	var mound := MeshInstance3D.new()
	mound.name = "RockMound"
	mound.mesh = _rock_mound_mesh()
	mound.material_override = load("res://assets/buildings/materials/TP_Rock.tres") as Material
	_root.add_child(mound)
	mound.owner = _root
	mound.position = Vector3(0, 0, -3.5)
	# Hill face in front of the portal: furthest vertex near the centreline.
	var zf: float = -INF
	for v: Vector3 in (mound.mesh as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array:
		if absf(v.x) < 1.6 and v.y < 3.2:
			zf = maxf(zf, v.z)
	zf += mound.position.z
	# Timbered portal set into the hill face, a dark adit behind the arch.
	var portal: Node3D = _group("Portal", Vector3(0, 0, zf + 0.05))
	var mouth := MeshInstance3D.new()
	mouth.name = "AditMouth"
	var q := QuadMesh.new()
	q.size = Vector2(2.0, 3.0)
	q.center_offset = Vector3(0, 1.5, 0)
	mouth.mesh = q
	var dark := StandardMaterial3D.new()
	dark.albedo_color = Color(0.02, 0.018, 0.016)
	dark.roughness = 1.0
	mouth.material_override = dark
	portal.add_child(mouth)
	mouth.owner = _root
	mouth.position = Vector3(0, 0, -0.04)
	_piece("Wall_Arch", Vector3.ZERO, 0.0, Vector3.ONE, portal)
	_piece("Wall_UnevenBrick_Straight", Vector3(-2.0, 0, -0.25), 0.0, Vector3.ONE, portal)
	_piece("Wall_UnevenBrick_Straight", Vector3(2.0, 0, -0.25), 0.0, Vector3.ONE, portal)
	_piece("Roof_Wooden_2x1", Vector3(0, 3.0, 0.1), 0.0, Vector3(1.3, 1.0, 1.0), portal)
	_piece("Prop_Wagon", Vector3(3.8, 0, 5.4), -30.0)
	_v("Crate", Vector3(-3.2, 0, 3.4), 10.0, 4.5)
	_v("Crate", Vector3(-2.5, 0, 3.9), -20.0, 4.5)
	_v("Barrel", Vector3(-3.6, 0, 4.3), 0.0, 4.5)
	return [Vector2(14, 13), 6.0]

## A lumpy rock hill (noise-displaced half-ellipsoid), saved as a resource so
## the prefab references it instead of embedding the arrays.
func _rock_mound_mesh() -> Mesh:
	var path: String = GEN + "rock_mound.res"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(GEN))
	var noise := FastNoiseLite.new()
	noise.seed = 7
	noise.frequency = 0.22
	noise.fractal_octaves = 4
	var radii := Vector3(7.0, 5.0, 5.5)
	var rings: int = 24
	var segs: int = 64
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for r: int in rings + 1:
		var lat: float = lerpf(-0.12, PI * 0.5, float(r) / float(rings))
		for sgi: int in segs + 1:
			var lon: float = TAU * float(sgi % segs) / float(segs)
			var dir := Vector3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon))
			var p: Vector3 = dir * radii
			p += dir * radii * (noise.get_noise_3dv(p) * 0.28)
			# Flatten the crown so it reads as a hill, not a dome.
			p.y = minf(p.y, 4.2 + p.y * 0.15)
			st.set_uv(Vector2(float(sgi) / float(segs), float(r) / float(rings)))
			st.add_vertex(p)
	for r: int in rings:
		for sgi: int in segs:
			var a: int = r * (segs + 1) + sgi
			var b: int = a + segs + 1
			st.add_index(a)
			st.add_index(a + 1)
			st.add_index(b)
			st.add_index(a + 1)
			st.add_index(b + 1)
			st.add_index(b)
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	ResourceSaver.save(mesh, path)
	return load(path) as Mesh
