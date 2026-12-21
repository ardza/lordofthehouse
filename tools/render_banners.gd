extends SceneTree
## Dev tool: renders every banner charge in a row (golden-hour preset).
##   OUT=/abs/out.png godot --path . -s res://tools/render_banners.gd

const COLORS: Array[Array] = [
	[Color(0.42, 0.07, 0.06), Color(0.78, 0.6, 0.24)], [Color(0.1, 0.16, 0.3), Color(0.82, 0.8, 0.72)],
	[Color(0.12, 0.24, 0.12), Color(0.85, 0.78, 0.55)], [Color(0.08, 0.08, 0.09), Color(0.75, 0.72, 0.66)],
	[Color(0.5, 0.36, 0.08), Color(0.12, 0.1, 0.08)], [Color(0.3, 0.1, 0.3), Color(0.82, 0.8, 0.72)],
]

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var we := WorldEnvironment.new()
	we.environment = Atmosphere.make_environment(&"menu")
	world.add_child(we)
	world.add_child(Atmosphere.make_sun(&"menu"))
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(200, 200)
	ground.mesh = pm
	ground.material_override = TerrainMaterial.make(&"grass")
	world.add_child(ground)
	var ids: PackedStringArray = Banner.emblem_ids()
	var spacing: float = 1.7
	for i: int in ids.size():
		var b := Banner.new()
		var c: Array = COLORS[i % COLORS.size()]
		world.add_child(b)
		b.set_sigil({"emblem": ids[i], "primary": c[0], "secondary": c[1]})
		b.position = Vector3((float(i) - float(ids.size() - 1) * 0.5) * spacing - 0.55, 0, 0)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.fov = 40.0
	cam.look_at_from_position(Vector3(0, 3.0, 19.5), Vector3(0, 2.9, 0))
	for f: int in 40:
		await process_frame
	var out: String = OS.get_environment("OUT") if OS.get_environment("OUT") != "" else "/tmp/banners.png"
	root.get_texture().get_image().save_png(out)
	print("saved ", out)
	quit()
