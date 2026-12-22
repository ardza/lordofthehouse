extends SceneTree
## Dev tool: art review of the realm / battle trees
## (assets/nature/trees/, approved; LOD build scripts in assets/candidates/trees/_build).
##   MODE=lineup|small|lods|realm|closeup OUT=/abs/out.png \
##   xvfb-run ... godot --path . --rendering-driver vulkan --resolution 1600x900 \
##     -s res://tools/render_trees.gd
## lineup : the trees at real-world height beside an MRPG soldier
## small  : saplings, bushes and undergrowth beside the soldier
## lods   : LOD0 / LOD1 / LOD2 of each family at the same scale
## realm  : realm-map camera over a forest edge; current trees | candidates
## closeup: zoomed-in realm camera like the user's screenshot; current | candidates

const DIR: String = "res://assets/nature/trees/"

## file, label, real height (m), realm height (map units), role
const TREES: Array = [
	["CommonTree_1", "Oak", 13.0, 2.9, "broad"],
	["CommonTree_2", "Beech", 14.0, 3.0, "broad"],
	["CommonTree_4", "Beech (young)", 10.5, 2.6, "broad"],
	["Birch_1", "Birch", 12.0, 2.8, "birch"],
	["Birch_2", "Birch (young)", 9.0, 2.3, "birch"],
	["Pine_1", "Scots pine", 16.0, 3.4, "conifer"],
	["Pine_3", "Pine (old)", 17.0, 3.6, "conifer"],
	["Pine_4", "Spruce / fir", 14.0, 3.2, "conifer"],
	["Pine_2", "Pine (young)", 12.0, 3.0, "conifer"],
	["DeadTree_1", "Dead oak", 10.0, 2.6, "dead"],
	["DeadTree_3", "Dead snag", 9.0, 2.4, "dead"],
]
const SMALL: Array = [
	["Pine_5", "Conifer sapling", 2.6, 1.1, "sapling"],
	["CommonTree_5", "Broadleaf sapling", 3.2, 1.2, "sapling"],
	["Bush_Common", "Bush", 1.5, 0.7, "bush"],
	["Bush_Common_Flowers", "Flowering bush", 1.2, 0.6, "bush"],
	["Fern_1", "Fern", 0.8, 0.35, "bush"],
]

var world: Node3D
var cam: Camera3D
var caption: Label

func _initialize() -> void:
	_run.call_deferred()

func _env(key: String, def: String) -> String:
	var v: String = OS.get_environment(key)
	return def if v == "" else v

## [LOD0, LOD1, LOD2] meshes of a candidate (single-mesh models repeat).
func _lods(file: String) -> Array[Mesh]:
	var n: Node = (load(DIR + file + ".gltf") as PackedScene).instantiate()
	var out: Array[Mesh] = []
	var any: Mesh = null
	for nm: String in ["LOD0", "LOD1", "LOD2"]:
		var mi: MeshInstance3D = n.find_child(nm, true, false) as MeshInstance3D
		out.append(mi.mesh if mi != null else null)
	for m: Node in n.find_children("*", "MeshInstance3D", true, false):
		any = (m as MeshInstance3D).mesh
		break
	for i: int in 3:
		if out[i] == null:
			out[i] = any
	n.free()
	return out

static func tris(m: Mesh) -> int:
	var t: int = 0
	for s: int in m.get_surface_count():
		var a: Array = m.surface_get_arrays(s)
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		t += (idx.size() if idx.size() > 0 else (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return t

## Transform that stands the mesh on the ground at `height`.
func _fit(m: Mesh, height: float) -> Transform3D:
	var b: AABB = m.get_aabb()
	var s: float = height / maxf(b.size.y, 0.001)
	var c: Vector3 = b.get_center()
	return Transform3D(Basis().scaled(Vector3(s, s, s)), Vector3(-c.x * s, -b.position.y * s, -c.z * s))

func _setup(preset: StringName) -> void:
	world = Node3D.new()
	root.add_child(world)
	var we := WorldEnvironment.new()
	we.environment = Atmosphere.make_environment(preset)
	world.add_child(we)
	world.add_child(Atmosphere.make_sun(preset))
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(1200, 1200)
	ground.mesh = pm
	ground.material_override = TerrainMaterial.make(&"grass")
	world.add_child(ground)
	cam = Camera3D.new()
	world.add_child(cam)
	cam.current = true
	cam.far = 2000.0
	var cl := CanvasLayer.new()
	root.add_child(cl)
	caption = Label.new()
	caption.position = Vector2(24, 18)
	caption.add_theme_font_size_override("font_size", 30)
	caption.add_theme_color_override("font_outline_color", Color.BLACK)
	caption.add_theme_constant_override("outline_size", 8)
	cl.add_child(caption)

var _pending: Array = []   # [text, world pos, font size]

func _label(text: String, pos: Vector3, size: int) -> void:
	_pending.append([text, pos, size])

## Screen-space captions (fog would wash out Label3D at these distances).
func _place_labels() -> void:
	var cl := CanvasLayer.new()
	root.add_child(cl)
	for e: Array in _pending:
		var l := Label.new()
		l.text = e[0]
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.add_theme_font_size_override("font_size", int(e[2]))
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
		l.add_theme_constant_override("outline_size", 6)
		cl.add_child(l)
		var sp: Vector2 = cam.unproject_position(e[1])
		l.size = Vector2(240, 60)
		l.position = sp - Vector2(120, 0)
	_pending.clear()

func _run() -> void:
	var mode: String = _env("MODE", "lineup")
	match mode:
		"lineup":
			await _lineup(TREES, 2.0, "Tree candidates at real height, LOD0 / LOD1 / LOD2 triangles")
		"small":
			await _lineup(SMALL, 0.6, "Saplings, bushes, undergrowth, LOD0 / LOD1 / LOD2 triangles")
		"lods":
			await _lod_row()
		"realm":
			await _split(70.0, 54.0, 0.0, "Realm map, default zoom")
		"closeup":
			await _split(14.0, 30.0, 1.0, "Realm map, zoomed in")
	quit()

func _save(img: Image) -> void:
	var out: String = _env("OUT", "/tmp/trees.png")
	img.save_png(out)
	print("saved ", out)

func _frames(n: int) -> void:
	for k: int in n:
		await process_frame

func _soldier(x: float) -> void:
	var cv := CharacterVisual.new()
	cv.model_id = &"mrpg_man_at_arms"
	world.add_child(cv)
	cv.position = Vector3(x, 0, 1.5)
	cv.rotation.y = PI + 0.4

func _lineup(set: Array, gap: float, title: String) -> void:
	_setup(StringName(_env("PRESET", "city")))
	caption.text = title
	var x: float = 0.0
	var widths: Array[float] = []
	var meshes: Array = []
	for e: Array in set:
		var l: Array[Mesh] = _lods(e[0])
		meshes.append(l)
		var b: AABB = l[0].get_aabb()
		widths.append(maxf(b.size.x, b.size.z) * float(e[2]) / b.size.y * 0.75)
	var total: float = 0.0
	for w: float in widths:
		total += w + gap
	x = -total * 0.5
	_soldier(x + widths[0] + gap + 0.9)
	var tallest: float = 0.0
	for i: int in set.size():
		var e: Array = set[i]
		var l: Array[Mesh] = meshes[i]
		x += widths[i] * 0.5 + gap * 0.5
		var mi := MeshInstance3D.new()
		mi.mesh = l[0]
		var xf: Transform3D = _fit(l[0], float(e[2]))
		xf.origin.x += x
		mi.transform = xf
		world.add_child(mi)
		tallest = maxf(tallest, float(e[2]))
		var txt: String = "%s\n%d / %d / %d" % [e[1], tris(l[0]), tris(l[1]), tris(l[2])]
		_label(txt, Vector3(x, 0, 0), 19)
		print("TREE ", e[0], " ", e[1], " tris ", tris(l[0]), " ", tris(l[1]), " ", tris(l[2]))
		x += widths[i] * 0.5 + gap * 0.5
	cam.fov = 38.0
	var dist: float = maxf(total * 0.5 / (tan(deg_to_rad(cam.fov * 0.5)) * 16.0 / 9.0) * 1.04, tallest * 1.6)
	cam.look_at_from_position(Vector3(0, tallest * 0.22, dist), Vector3(0, tallest * 0.36, 0))
	_place_labels()
	await _frames(6)
	await _frames(30)
	_save(root.get_texture().get_image())

func _lod_row() -> void:
	_setup(StringName(_env("PRESET", "city")))
	caption.text = "LOD0 | LOD1 | LOD2 of each family (same scale)"
	var pick: Array = [TREES[0], TREES[3], TREES[5], TREES[7], TREES[9]]
	var x: float = -44.0
	for e: Array in pick:
		var l: Array[Mesh] = _lods(e[0])
		for k: int in 3:
			var mi := MeshInstance3D.new()
			mi.mesh = l[k]
			var xf: Transform3D = _fit(l[0], 9.0)
			xf.origin.x += x
			mi.transform = xf
			world.add_child(mi)
			_label("%s LOD%d\n%d tris" % [e[1], k, tris(l[k])], Vector3(x, 0, 0), 18)
			x += 5.6
		x += 1.2
	cam.fov = 38.0
	cam.look_at_from_position(Vector3(-2.6, 3.0, 76.0), Vector3(-2.6, 6.0, 0))
	_place_labels()
	await _frames(36)
	_save(root.get_texture().get_image())

## One forest edge: dense wood behind, a ragged margin, scattered trees and
## scrub in the open. Same layout for both halves of the comparison.
func _layout(rng: RandomNumberGenerator) -> Array:
	var out: Array = []   # [pos2, role, scale, rot]
	for i: int in 1400:
		var p := Vector2(rng.randf_range(-45, 45), rng.randf_range(-80, 30))
		var edge: float = -8.0 + sin(p.x * 0.11) * 7.0 + sin(p.x * 0.37) * 3.0
		var inside: bool = p.y < edge
		var keep: float = 0.85 if inside else (0.05 if p.y < 18.0 else 0.0)
		if rng.randf() > keep:
			continue
		var role: String
		var r: float = rng.randf()
		if inside:
			role = "conifer" if (p.x < -10.0 and r < 0.75) or r < 0.3 else ("birch" if r < 0.42 else "broad")
			if r > 0.97:
				role = "dead"
		else:
			role = "broad" if r < 0.45 else ("bush" if r < 0.8 else ("birch" if r < 0.9 else "dead"))
		out.append([p, role, rng.randf_range(0.8, 1.25), rng.randf() * TAU])
	return out

func _current(items: Array, origin: Vector3, parent: Node3D) -> void:
	var batches: Dictionary = {}
	for it: Array in items:
		var role: String = it[1]
		var kind: int = Foliage.Kind.CONIFER if role == "conifer" else (Foliage.Kind.SCRUB if role == "bush" or role == "dead" else Foliage.Kind.BROADLEAF)
		var p: Vector2 = it[0]
		var key: int = kind * 3 + int(absf(p.x * 7.0 + p.y * 3.0)) % 3
		if not batches.has(key):
			batches[key] = []
		(batches[key] as Array).append(it)
	for key: int in batches:
		var kind: int = key / 3
		var list: Array = batches[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.mesh = Foliage.mesh(kind as Foliage.Kind, key % 3, 0)
		mm.instance_count = list.size()
		var rng := RandomNumberGenerator.new()
		rng.seed = key
		for i: int in list.size():
			var it: Array = list[i]
			var p: Vector2 = it[0]
			var sc: float = float(it[2])
			mm.set_instance_transform(i, Transform3D(Basis(Vector3.UP, float(it[3])).scaled(Vector3(sc, sc, sc)), origin + Vector3(p.x, 0, p.y)))
			var tint: Color
			if kind == Foliage.Kind.CONIFER:
				tint = Color(0.13, 0.20, 0.12).lerp(Color(0.18, 0.24, 0.13), rng.randf())
			elif kind == Foliage.Kind.BROADLEAF:
				tint = Color(0.22, 0.29, 0.12).lerp(Color(0.33, 0.33, 0.14), rng.randf())
			else:
				tint = Color(0.24, 0.26, 0.13).lerp(Color(0.30, 0.25, 0.16), rng.randf())
			mm.set_instance_color(i, tint)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = Foliage.material()
		parent.add_child(mmi)

func _candidates(items: Array, origin: Vector3, lod: int, parent: Node3D) -> void:
	var pools: Dictionary = {
		"broad": [TREES[0], TREES[1], TREES[2]],
		"birch": [TREES[3], TREES[4]],
		"conifer": [TREES[5], TREES[6], TREES[7], TREES[8]],
		"dead": [TREES[9], TREES[10]],
		"bush": [SMALL[2], SMALL[2], SMALL[3], SMALL[0], SMALL[1]],
	}
	var batches: Dictionary = {}
	for it: Array in items:
		var pool: Array = pools[it[1]]
		var p: Vector2 = it[0]
		var e: Array = pool[int(absf(p.x * 13.0 + p.y * 7.0)) % pool.size()]
		if not batches.has(e[0]):
			batches[e[0]] = [e, []]
		(batches[e[0]][1] as Array).append(it)
	for file: String in batches:
		var e: Array = batches[file][0]
		var list: Array = batches[file][1]
		var l: Array[Mesh] = _lods(file)
		var fit: Transform3D = _fit(l[0], float(e[3]) * float(_env("REALM_SCALE", "1.35")))
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = l[lod]
		mm.instance_count = list.size()
		for i: int in list.size():
			var it: Array = list[i]
			var p: Vector2 = it[0]
			var sc: float = float(it[2])
			var xf := Transform3D(Basis(Vector3.UP, float(it[3])).scaled(Vector3(sc, sc, sc)), origin + Vector3(p.x, 0, p.y))
			mm.set_instance_transform(i, xf * fit)
		var mmi := MultiMeshInstance3D.new()
		mmi.multimesh = mm
		parent.add_child(mmi)

## Two renders from the same realm camera, stitched: current | candidates.
func _split(zoom: float, pitch: float, lod_near: float, title: String) -> void:
	_setup(&"realm")
	caption.position = Vector2(500, 18)
	caption.add_theme_font_size_override("font_size", 22)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var items: Array = _layout(rng)
	# Both sets on the same patch of ground, shown one at a time.
	var cur := Node3D.new()
	var cand := Node3D.new()
	world.add_child(cur)
	world.add_child(cand)
	_current(items, Vector3.ZERO, cur)
	var lod: int = 0 if lod_near > 0.5 else int(_env("REALM_LOD", "1"))
	_candidates(items, Vector3.ZERO, lod, cand)
	cam.fov = 40.0
	var f := Vector3(0, 0, -16.0 if zoom > 30.0 else -13.0)
	var b: Basis = Basis(Vector3.RIGHT, -deg_to_rad(pitch))
	var look: Vector3 = f + Vector3(0, 0, zoom * 0.12)
	cam.position = look + b * Vector3(0, 0, zoom)
	cam.look_at(look, Vector3.UP)
	var shots: Array[Image] = []
	for show_current: bool in [true, false]:
		cur.visible = show_current
		cand.visible = not show_current
		caption.text = ("%s: CURRENT trees" if show_current else "%s: CANDIDATE (Stylized Nature MegaKit, LOD" + str(lod) + ")") % title
		await _frames(30)
		shots.append(root.get_texture().get_image())
	var w: int = shots[0].get_width()
	var h: int = shots[0].get_height()
	var out: Image = Image.create(w, h, false, shots[0].get_format())
	out.blit_rect(shots[0], Rect2i(w / 4, 0, w / 2, h), Vector2i(0, 0))
	out.blit_rect(shots[1], Rect2i(w / 4, 0, w / 2, h), Vector2i(w / 2, 0))
	out.fill_rect(Rect2i(w / 2 - 2, 0, 4, h), Color.BLACK)
	_save(out)
