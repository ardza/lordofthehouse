class_name Atmosphere
extends RefCounted
## Shared look for every 3D scene: grounded, earthy, slightly desaturated,
## with aerial-perspective fog and a warm low sun.
##
##   var we := WorldEnvironment.new()
##   we.environment = Atmosphere.make_environment(&"battle")
##   add_child(we)
##   add_child(Atmosphere.make_sun(&"battle"))
##
## Presets: &"realm" (high strategic camera, long view distance),
##          &"city" (mid camera, lively but hazy), &"battle" (low camera, heavy
##          haze, moodier), &"menu" (golden hour, dramatic, close-up).
## HDRI skies come from assets/sky/ (Poly Haven, CC0); if missing, a procedural
## sky is used so scenes never break.

const SKY_DAY: String = "res://assets/sky/sky_day.hdr"
const SKY_DUSK: String = "res://assets/sky/sky_dusk.hdr"

const PRESETS: Dictionary = {
	&"realm": {
		"sky": SKY_DAY, "sky_energy": 0.9, "sky_rotation": 0.6,
		"fog_color": Color(0.62, 0.64, 0.66), "fog_density": 0.0018, "fog_sky_affect": 0.35,
		"fog_height": 18.0, "fog_height_density": 0.015, "aerial": 0.6,
		"volumetric": false, "vol_density": 0.0,
		"ambient": 0.55, "exposure": 1.0, "saturation": 0.86, "contrast": 1.06, "brightness": 1.0,
		"glow": 0.35, "ssao": 1.4,
		"sun_color": Color(1.0, 0.9, 0.76), "sun_energy": 1.6, "sun_pitch": -42.0, "sun_yaw": -35.0,
		"shadow_distance": 420.0, "splits": Vector3(0.06, 0.2, 0.5),
	},
	&"city": {
		"sky": SKY_DAY, "sky_energy": 0.95, "sky_rotation": 0.6,
		"fog_color": Color(0.66, 0.64, 0.6), "fog_density": 0.004, "fog_sky_affect": 0.3,
		"fog_height": 8.0, "fog_height_density": 0.03, "aerial": 0.5,
		"volumetric": true, "vol_density": 0.006,
		"ambient": 0.6, "exposure": 1.0, "saturation": 0.9, "contrast": 1.05, "brightness": 1.0,
		"glow": 0.4, "ssao": 1.6,
		"sun_color": Color(1.0, 0.88, 0.72), "sun_energy": 1.7, "sun_pitch": -38.0, "sun_yaw": -40.0,
		"shadow_distance": 140.0, "splits": Vector3(0.08, 0.22, 0.5),
	},
	&"battle": {
		"sky": SKY_DAY, "sky_energy": 0.8, "sky_rotation": 2.2,
		"fog_color": Color(0.58, 0.58, 0.58), "fog_density": 0.0035, "fog_sky_affect": 0.45,
		"fog_height": 4.0, "fog_height_density": 0.02, "aerial": 0.7,
		"volumetric": true, "vol_density": 0.01,
		"ambient": 0.5, "exposure": 0.95, "saturation": 0.78, "contrast": 1.1, "brightness": 0.98,
		"glow": 0.4, "ssao": 1.8,
		"sun_color": Color(1.0, 0.84, 0.66), "sun_energy": 1.5, "sun_pitch": -28.0, "sun_yaw": -55.0,
		"shadow_distance": 160.0, "splits": Vector3(0.07, 0.2, 0.45),
	},
	&"menu": {
		"sky": SKY_DUSK, "sky_energy": 0.85, "sky_rotation": 1.2,
		"fog_color": Color(0.7, 0.58, 0.46), "fog_density": 0.005, "fog_sky_affect": 0.4,
		"fog_height": 3.0, "fog_height_density": 0.04, "aerial": 0.5,
		"volumetric": true, "vol_density": 0.018,
		"ambient": 0.45, "exposure": 1.0, "saturation": 0.82, "contrast": 1.12, "brightness": 0.98,
		"glow": 0.55, "ssao": 1.8,
		"sun_color": Color(1.0, 0.72, 0.48), "sun_energy": 2.0, "sun_pitch": -16.0, "sun_yaw": -60.0,
		"shadow_distance": 50.0, "splits": Vector3(0.1, 0.25, 0.55),
	},
}

static var _sky_cache: Dictionary = {}

static func _preset(preset: StringName) -> Dictionary:
	return PRESETS.get(preset, PRESETS[&"realm"])

static func make_environment(preset: StringName) -> Environment:
	var p: Dictionary = _preset(preset)
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	e.sky = _make_sky(String(p["sky"]))
	e.sky_rotation = Vector3(0.0, float(p["sky_rotation"]), 0.0)
	e.background_energy_multiplier = float(p["sky_energy"])
	e.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	e.ambient_light_sky_contribution = 1.0
	e.ambient_light_energy = float(p["ambient"])
	e.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	# Tonemap: AgX keeps highlights filmic without the orange-shift of ACES.
	e.tonemap_mode = Environment.TONE_MAPPER_AGX
	e.tonemap_exposure = float(p["exposure"])
	e.tonemap_white = 6.0
	# Aerial-perspective depth fog + height fog in valleys.
	e.fog_enabled = true
	e.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	e.fog_light_color = p["fog_color"]
	e.fog_light_energy = 1.0
	e.fog_sun_scatter = 0.25
	e.fog_density = float(p["fog_density"])
	e.fog_sky_affect = float(p["fog_sky_affect"])
	e.fog_height = float(p["fog_height"])
	e.fog_height_density = float(p["fog_height_density"])
	e.fog_aerial_perspective = float(p["aerial"])
	if bool(p["volumetric"]):
		e.volumetric_fog_enabled = true
		e.volumetric_fog_density = float(p["vol_density"])
		e.volumetric_fog_albedo = (p["fog_color"] as Color).lightened(0.2)
		e.volumetric_fog_anisotropy = 0.55
		e.volumetric_fog_length = 96.0
		e.volumetric_fog_detail_spread = 2.0
		e.volumetric_fog_sky_affect = 0.0
		e.volumetric_fog_ambient_inject = 0.3
	e.ssao_enabled = true
	e.ssao_radius = 1.2
	e.ssao_intensity = float(p["ssao"])
	e.ssao_power = 1.6
	e.ssao_detail = 0.5
	e.ssao_light_affect = 0.1
	e.glow_enabled = true
	e.glow_intensity = float(p["glow"])
	e.glow_strength = 0.9
	e.glow_bloom = 0.04
	e.glow_hdr_threshold = 1.1
	e.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	# Colour grade toward earthy, slightly desaturated tones.
	e.adjustment_enabled = true
	e.adjustment_saturation = float(p["saturation"])
	e.adjustment_contrast = float(p["contrast"])
	e.adjustment_brightness = float(p["brightness"])
	return e

static func make_sun(preset: StringName) -> DirectionalLight3D:
	var p: Dictionary = _preset(preset)
	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(float(p["sun_pitch"]), float(p["sun_yaw"]), 0.0)
	sun.light_color = p["sun_color"]
	sun.light_energy = float(p["sun_energy"])
	sun.light_angular_distance = 0.6
	sun.shadow_enabled = true
	sun.shadow_bias = 0.04
	sun.shadow_normal_bias = 1.2
	sun.shadow_blur = 1.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = float(p["shadow_distance"])
	var s: Vector3 = p["splits"]
	sun.directional_shadow_split_1 = s.x
	sun.directional_shadow_split_2 = s.y
	sun.directional_shadow_split_3 = s.z
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_fade_start = 0.85
	sun.directional_shadow_pancake_size = 20.0
	return sun

static func _make_sky(path: String) -> Sky:
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	var tex: Texture2D = null
	if _sky_cache.has(path):
		tex = _sky_cache[path] as Texture2D
	elif ResourceLoader.exists(path):
		tex = load(path) as Texture2D
		_sky_cache[path] = tex
	if tex != null:
		var pm := PanoramaSkyMaterial.new()
		pm.panorama = tex
		pm.energy_multiplier = 1.0
		sky.sky_material = pm
	else:
		var sm := ProceduralSkyMaterial.new()
		sm.sky_top_color = Color(0.32, 0.4, 0.5)
		sm.sky_horizon_color = Color(0.72, 0.66, 0.58)
		sm.ground_horizon_color = Color(0.5, 0.46, 0.4)
		sm.ground_bottom_color = Color(0.18, 0.16, 0.14)
		sm.sun_angle_max = 20.0
		sky.sky_material = sm
	return sky
