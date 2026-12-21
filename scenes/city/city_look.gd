class_name CityLook
extends RefCounted
## Loads KayKit models once and tones their bright toy palette down to the
## grounded look of the capital (less saturation, a touch darker/warmer,
## matte). Every toned material/texture is cached, so instancing a model a
## hundred times still shares ONE material per source material.

static var _scenes: Dictionary = {}      # path -> PackedScene
static var _materials: Dictionary = {}   # source Material -> toned Material
static var _textures: Dictionary = {}    # source Texture2D -> toned Texture2D
static var _meshes: Dictionary = {}      # path -> Array[Dictionary] {mesh, xform}

## Saturation multiplier, brightness multiplier for toned textures.
const SATURATION: float = 0.55
const BRIGHTNESS: float = 0.82
const CONTRAST: float = 1.04

static func scene(path: String) -> PackedScene:
	if _scenes.has(path):
		return _scenes[path] as PackedScene
	var ps: PackedScene = null
	if ResourceLoader.exists(path):
		ps = load(path) as PackedScene
	if ps == null:
		push_warning("CityLook: missing model " + path)
	_scenes[path] = ps
	return ps

## Instances a model, toned. Returns null if the path is missing.
static func instance(path: String, tint: Color = Color.WHITE) -> Node3D:
	var ps: PackedScene = scene(path)
	if ps == null:
		return null
	var n: Node3D = ps.instantiate() as Node3D
	tone_tree(n, SATURATION, tint)
	return n

## Applies toned materials to every MeshInstance3D below `n` (surface overrides).
static func tone_tree(n: Node, saturation: float = SATURATION, tint: Color = Color.WHITE) -> void:
	for c: Node in n.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = c as MeshInstance3D
		if mi.mesh == null:
			continue
		for s: int in mi.mesh.get_surface_count():
			var src: Material = mi.get_surface_override_material(s)
			if src == null:
				src = mi.mesh.surface_get_material(s)
			if src == null:
				continue
			mi.set_surface_override_material(s, toned(src, saturation, tint))
	if n is MeshInstance3D:
		var root_mi: MeshInstance3D = n as MeshInstance3D
		if root_mi.mesh != null:
			for s: int in root_mi.mesh.get_surface_count():
				var m: Material = root_mi.mesh.surface_get_material(s)
				if m != null:
					root_mi.set_surface_override_material(s, toned(m, saturation, tint))

static func toned(src: Material, saturation: float = SATURATION, tint: Color = Color.WHITE) -> Material:
	var key: String = "%d:%.2f:%s" % [src.get_instance_id(), saturation, tint.to_html()]
	if _materials.has(key):
		return _materials[key] as Material
	var out: Material = src
	if src is BaseMaterial3D:
		var m: BaseMaterial3D = (src as BaseMaterial3D).duplicate() as BaseMaterial3D
		if m.albedo_texture != null:
			m.albedo_texture = toned_texture(m.albedo_texture, saturation)
		var c: Color = m.albedo_color
		var l: float = c.get_luminance()
		m.albedo_color = Color(lerpf(l, c.r, saturation), lerpf(l, c.g, saturation), lerpf(l, c.b, saturation), c.a) * Color(0.97, 0.95, 0.92) * tint
		m.roughness = maxf(m.roughness, 0.88)
		m.metallic = minf(m.metallic, 0.1)
		m.metallic_specular = 0.25
		out = m
	_materials[key] = out
	return out

static func toned_texture(src: Texture2D, saturation: float = SATURATION) -> Texture2D:
	var key: String = "%d:%.2f" % [src.get_instance_id(), saturation]
	if _textures.has(key):
		return _textures[key] as Texture2D
	var img: Image = src.get_image()
	if img == null:
		_textures[key] = src
		return src
	img = img.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	var had_mips: bool = img.has_mipmaps()
	if had_mips:
		img.clear_mipmaps()
	img.convert(Image.FORMAT_RGBA8)
	img.adjust_bcs(BRIGHTNESS, CONTRAST, saturation)
	if had_mips:
		img.generate_mipmaps()
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_textures[key] = tex
	return tex

## Flattened (mesh, local transform) list of a model, for MultiMesh use.
## Materials returned on the mesh are toned via `toned()` by the caller.
static func meshes_of(path: String) -> Array[Dictionary]:
	if _meshes.has(path):
		var cached: Array[Dictionary] = []
		cached.assign(_meshes[path] as Array)
		return cached
	var out: Array[Dictionary] = []
	var ps: PackedScene = scene(path)
	if ps != null:
		var n: Node = ps.instantiate()
		_collect_meshes(n, Transform3D.IDENTITY, out)
		n.free()
	_meshes[path] = out
	return out

static func _collect_meshes(n: Node, parent_xf: Transform3D, out: Array[Dictionary]) -> void:
	var xf: Transform3D = parent_xf
	if n is Node3D:
		xf = parent_xf * (n as Node3D).transform
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh != null:
			out.append({"mesh": mi.mesh, "xform": xf})
	for c: Node in n.get_children():
		_collect_meshes(c, xf, out)

## Local-space AABB of every mesh in a node tree (relative to `n`).
static func local_aabb(n: Node3D) -> AABB:
	var acc: Array[AABB] = []
	_aabb_rec(n, Transform3D.IDENTITY, acc, true)
	return acc[0] if not acc.is_empty() else AABB(Vector3(-1, 0, -1), Vector3(2, 2, 2))

static func _aabb_rec(n: Node, xf: Transform3D, acc: Array[AABB], is_root: bool) -> void:
	var t: Transform3D = xf
	if n is Node3D and not is_root:
		t = xf * (n as Node3D).transform
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.mesh != null:
			var a: AABB = t * mi.mesh.get_aabb()
			if acc.is_empty():
				acc.append(a)
			else:
				acc[0] = acc[0].merge(a)
	for c: Node in n.get_children():
		_aabb_rec(c, t, acc, false)

static var _plinths: Dictionary = {}   # path -> float (model units)

## Height (model units, unscaled) of a baked base plinth, e.g. the KayKit
## hexagon tile under many buildings: the lowest slab whose outline is wider
## than what sits on it. Buildings are sunk by this much so no hex edge shows.
static func plinth_height(path: String) -> float:
	if _plinths.has(path):
		return float(_plinths[path])
	var levels: Dictionary = {}   # y (cm) -> max xz radius
	for md: Dictionary in meshes_of(path):
		var mesh: Mesh = md["mesh"]
		var xf: Transform3D = md["xform"]
		for s: int in mesh.get_surface_count():
			var arr: Array = mesh.surface_get_arrays(s)
			var vs: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			for v: Vector3 in vs:
				var w: Vector3 = xf * v
				if w.y > 0.3:
					continue
				var k: int = int(roundf(w.y * 100.0))
				levels[k] = maxf(float(levels.get(k, 0.0)), Vector2(w.x, w.z).length())
	var ks: Array = levels.keys()
	ks.sort()
	var h: float = 0.0
	if ks.size() >= 2:
		var r0: float = float(levels[ks[0]])
		var prev: int = int(ks[0])
		for k: Variant in ks:
			var ki: int = int(k)
			if ki <= int(ks[0]):
				continue
			if float(levels[ki]) < r0 * 0.92:
				h = float(prev) / 100.0
				break
			prev = ki
			if ki > 15:
				break
	h = clampf(h, 0.0, 0.15)
	_plinths[path] = h
	return h

## Hue-nearest KayKit colour folder (blue/red/green/yellow) for a house colour.
static func nearest_kit_color(c: Color) -> String:
	if c.s < 0.12:
		return "blue"
	var opts: Dictionary = {"red": 0.0, "yellow": 0.14, "green": 0.33, "blue": 0.61}
	var best: String = "blue"
	var best_d: float = 9.0
	for k: String in opts:
		var h: float = float(opts[k])
		var d: float = absf(c.h - h)
		d = minf(d, 1.0 - d)
		if d < best_d:
			best_d = d
			best = k
	return best
