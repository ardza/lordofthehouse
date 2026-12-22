extends SceneTree
## DEV ONLY: renders UI screenshots with sample data.
##   xvfb-run -a -s "-screen 0 1920x1080x24" godot --path . --rendering-driver opengl3 \
##     --resolution 1920x1080 -s res://ui/dev/render_ui.gd -- OUT_DIR [shot ...]
## Shots: main_menu campaign_0..3 council council_dungeon throne throne_result edicts
##        province pause settings save_load game_over confirm hud hint toasts

var out_dir: String = "/tmp"

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var a: PackedStringArray = OS.get_cmdline_user_args()
	if a.size() > 0:
		out_dir = a[0]
	var shots: PackedStringArray = a.slice(1) if a.size() > 1 else PackedStringArray(["main_menu"])
	var game: Node = root.get_node("Game")
	if OS.get_environment("FAKE") == "1":
		game.set_script(load("res://ui/dev/fake_game.gd"))
		root.get_node("SaveSystem").set_script(load("res://ui/dev/fake_save.gd"))
	else:
		game.set("battle_requests_enabled", false)
		game.call("new_campaign", "House Varn", {"emblem": "stag", "primary": Color(0.64, 0.09, 0.11), "secondary": Color(0.88, 0.68, 0.20)}, "coin_charter", 7)
		for i: int in 40:
			if bool(game.call("has_pending_petition")):
				break
			game.call("advance_days", 3)
	var st: Node = root.get_node("Settings")
	var ui_scale: String = OS.get_environment("UI_SCALE")
	if ui_scale != "":
		st.set("ui_scale", float(ui_scale))
		st.call("apply")
	st.set("tutorials_enabled", true)
	st.set("seen_hints", {})
	for s: String in shots:
		await _shot(s)
	quit()

func _ov() -> Node:
	return root.get_node("Overlays")

func _bg() -> Node:
	var c := Control.new()
	c.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	c.add_child(MenuBackdrop.new())
	var bar: Control = (load("res://ui/widgets/resource_bar.tscn") as PackedScene).instantiate()
	c.add_child(bar)
	return c

func _set_scene(n: Node) -> void:
	_ov().call("close_all")
	var toasts: Node = _ov().get("_toasts")
	for t: Node in toasts.get_children():
		t.queue_free()
	var hp: Node = _ov().get("_hint")
	if bool(hp.call("is_showing")):
		hp.call("dismiss")
	root.get_node("Settings").set("tutorials_enabled", false)
	for ch: Node in root.get_children():
		if ch.has_meta(&"shot_scene"):
			ch.queue_free()
	n.set_meta(&"shot_scene", true)
	root.add_child(n)

## Pick up to 3 free crown parcels that touch each other.
func _contiguous(gm: Node, free: Array) -> Array:
	if free.is_empty():
		return []
	var by_id: Dictionary = {}
	for p: Variant in gm.call("get_parcels", ""):
		by_id[str((p as Dictionary)["id"])] = p
	var out: Array = [free[0]]
	for pid: Variant in free:
		if out.size() >= 3:
			break
		if out.has(pid):
			continue
		for o: Variant in out:
			var nb: Array = (by_id.get(str(o), {}) as Dictionary).get("neighbors", [])
			if nb.has(pid):
				out.append(pid)
				break
	return out

## A granted fief to look at (creates one in real mode).
func _ensure_fief(gm: Node) -> String:
	var fs: Array = gm.call("get_fiefs")
	for f: Variant in fs:
		if str((f as Dictionary).get("lord_id", "")) != "":
			return str((f as Dictionary)["id"])
	var free: Array = []
	for p: Variant in gm.call("get_parcels", ""):
		var pd: Dictionary = p
		if bool(pd.get("crown", false)) and str(pd.get("fief_id", "")) == "" and not bool(pd.get("seat", false)):
			free.append(str(pd["id"]))
	var r: Dictionary = gm.call("create_fief", _contiguous(gm, free))
	var fid: String = str(r.get("fief_id", ""))
	var cands: Array = gm.call("get_lord_candidates", fid)
	if fid != "" and not cands.is_empty():
		gm.call("grant_fief", fid, str((cands[0] as Dictionary)["char_id"]), {"tax_share": 0.25, "levy_share": 0.25})
	return fid

func _wait(t: float = 0.6) -> void:
	await create_timer(t).timeout
	await process_frame
	await process_frame

func _shot(s: String) -> void:
	match s:
		"main_menu":
			_set_scene((load("res://scenes/main_menu/main_menu.tscn") as PackedScene).instantiate())
			await _wait(1.0)
		"campaign_0", "campaign_1", "campaign_2", "campaign_3", "campaign_4":
			var cs: Node = (load("res://scenes/campaign_start/campaign_start.tscn") as PackedScene).instantiate()
			_set_scene(cs)
			await _wait(0.3)
			cs.set("house_name", "Varn")
			cs.set("land_name", "Wexbury")
			var target: int = int(s.substr(9))
			if target == 0:
				cs.get("_wheel").call("set_text", "Ashfo")
			else:
				cs.call("_go", target)
			await _wait(0.5)
		"sigils":
			var g := GridContainer.new()
			g.columns = 5
			g.position = Vector2(60, 60)
			var bg := ColorRect.new()
			bg.color = Color(0.1, 0.09, 0.09)
			bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			var holder := Control.new()
			holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			holder.add_child(bg)
			holder.add_child(g)
			var cols: Array[Color] = [Color(0.64, 0.09, 0.11), Color(0.11, 0.27, 0.62), Color(0.10, 0.38, 0.19), Color(0.09, 0.09, 0.10), Color(0.40, 0.16, 0.46)]
			var i: int = 0
			for e: String in SigilBadge.EMBLEMS:
				var b := SigilBadge.new()
				b.custom_minimum_size = Vector2(340, 440)
				b.emblem = e
				b.primary = cols[i % 5]
				b.secondary = Color(0.88, 0.68, 0.20) if i % 2 == 0 else Color(0.90, 0.90, 0.86)
				g.add_child(b)
				i += 1
			_set_scene(holder)
			await _wait(0.3)
		"hud", "hint", "toasts":
			_set_scene(_bg())
			if s == "hint":
				root.get_node("Settings").set("tutorials_enabled", true)
				root.get_node("Settings").set("seen_hints", {})
				_ov().call("hint", "council")
			if s == "toasts":
				_ov().call("toast", "The harvest is in. Food +120.", &"good")
				_ov().call("toast", "Lord Dunmore was seen leaving the rival's camp.", &"omen")
				_ov().call("toast", "Not enough gold.", &"bad")
				_ov().call("toast", "Autosaved.", &"info")
			await _wait(0.6)
		_:
			_set_scene(_bg())
			await _wait(0.2)
			match s:
				"council":
					_ov().call("open", &"council")
				"council_dungeon":
					_ov().call("open", &"council", {"tab": 3})
				"council_factions":
					_ov().call("open", &"council", {"tab": 4})
				"docket":
					_ov().call("open", &"docket")
				"hall_speak", "hall_whisper", "hall_decide", "hall_result", "hall_duel", "hall_wide":
					var gm: Node = root.get_node("Game")
					var lid: String = ""
					if gm.has_method("get_docket"):
						var letters: Array = gm.call("get_docket")
						lid = str((letters[0] as Dictionary).get("id", "")) if not letters.is_empty() else ""
					elif bool(gm.call("has_pending_petition")):
						lid = str((gm.call("get_pending_petition") as Dictionary).get("id", ""))
					var h: Node = _ov().call("open", &"hall", {"letter_id": lid})
					await _wait(2.0)
					if s == "hall_wide":
						(h.get("_stage") as Node).call("set_establishing", true)
						for hc: Node in h.get_children():
							if hc is CanvasItem and not (hc is SubViewportContainer):
								(hc as CanvasItem).visible = false
					elif s != "hall_speak":
						h.call("_after_speak")
						h.call("_after_speak")
						await _wait(1.2)
					if s == "hall_whisper":
						h.call("_on_whisper_next")
						await _wait(1.2)
					if s in ["hall_decide", "hall_result", "hall_duel"]:
						h.call("on_triangle")
						await _wait(0.4)
						if s == "hall_duel":
							h.call("_gambit", {"id": "trial_by_combat"})
							await _wait(2.4)
						elif s == "hall_result":
							h.call("_choose", 0)
							await _wait(1.0)
					await _wait(0.8)
				"grant_fief", "grant_fief_ceremony":
					var gm2: Node = root.get_node("Game")
					var free: Array = []
					for p: Variant in gm2.call("get_parcels", ""):
						var pd: Dictionary = p
						if bool(pd.get("crown", false)) and str(pd.get("fief_id", "")) == "" and not bool(pd.get("seat", false)):
							free.append(str(pd["id"]))
					var g: Node = _ov().call("open", &"grant_fief", {"parcel_ids": _contiguous(gm2, free)})
					await _wait(0.4)
					var cands: Array = gm2.call("get_lord_candidates", "")
					if not cands.is_empty():
						g.call("_on_lord", cands[0])
					await _wait(0.4)
					if s == "grant_fief_ceremony":
						g.call("_seal")
						await _wait(1.6)
				"codex_vassal", "hall_castle":
					var gm3: Node = root.get_node("Game")
					var fid: String = _ensure_fief(gm3)
					if s == "codex_vassal":
						_ov().call("open", &"codex", {"tab": "houses", "house_id": "vassal:" + fid})
						await _wait(0.6)
					else:
						var sim_c: Object = gm3.call("sim")
						var sd: Dictionary = sim_c.get("s")
						var cs: Dictionary = (((sd["land"] as Dictionary)["fiefs"] as Dictionary)[fid] as Dictionary)["castle"]
						cs["stage"] = "palisade"
						(load("res://sim/sim_land.gd") as Script).call("_propose_name", sim_c, fid)
						var lid: String = ""
						for l: Variant in gm3.call("get_docket"):
							if str((l as Dictionary).get("petition_id", "")) == "castle_name":
								lid = str((l as Dictionary)["id"])
						var h2: Node = _ov().call("open", &"hall", {"letter_id": lid})
						await _wait(1.2)
						h2.call("on_triangle")
						await _wait(1.0)
				"army_orders":
					var gm4: Node = root.get_node("Game")
					var provs4: Array = gm4.call("get_provinces")
					if not provs4.is_empty():
						gm4.call("dispatch_army", "", {"levy_spear": 20}, str((provs4[0] as Dictionary)["id"]))
					_ov().call("open", &"army_orders")
					await _wait(0.5)
				"epithet", "epithet_shame":
					var info: Dictionary = {"name": "the Unbowed", "styled": "Lord Lambert Varn the Unbowed", "reason": "You held the Greywood against three-to-one odds.",
						"flavor": "Your walls held when all hope said otherwise.", "date_text": "Autumn, Year 2 — Day 14", "effects": ["Army morale +10%", "Nobles +5"], "tone": "glory"}
					if s == "epithet_shame":
						info = {"name": "the Craven", "styled": "Lord Lambert Varn the Craven", "reason": "You fled Blackmere while your men still held the walls.", "flavor": "Ran from the field. The songs remember.",
							"effects": ["Army morale -10%", "Rival aggression +10"], "tone": "shame", "forced": true}
					var eo: Node = _ov().call("open", &"epithet", {"epithet": info})
					await _wait(0.3)
					eo.call("_finish_reveal")
					await _wait(1.6)
				"codex_names":
					_ov().call("open", &"codex", {"tab": "names"})
				"codex_names_earned":
					root.get_node("Game").set("fake_epithet", true)
					_ov().call("open", &"codex", {"tab": "names"})
				"codex_chronicle":
					_ov().call("open", &"codex", {"tab": "chronicle"})
				"edicts":
					_ov().call("open", &"edicts")
				"province":
					var provs: Array = root.get_node("Game").call("get_provinces")
					var pid: String = str((provs[1] as Dictionary).get("id", "")) if provs.size() > 1 else "iron_highlands"
					_ov().call("open", &"province", {"province_id": pid})
				"army":
					_ov().call("open", &"army")
				"codex_houses":
					var rv: Dictionary = root.get_node("Game").call("get_rival")
					_ov().call("open", &"codex", {"house_id": str(rv.get("id", ""))})
				"codex_person", "codex_rival_person":
					var want_rival: bool = s == "codex_rival_person"
					var pick: String = ""
					var best: int = -1
					for ch: Variant in root.get_node("Game").call("get_characters", "all"):
						var cd: Dictionary = ch
						if (str(cd.get("side", "")) == "rival") != want_rival:
							continue
						var score: int = (cd.get("friends", []) as Array).size() + (cd.get("rivals", []) as Array).size() + (2 if bool(cd.get("secret_known", false)) else 0)
						if score > best:
							best = score
							pick = str(cd.get("id", ""))
					_ov().call("open", &"codex", {"person_id": pick})
				"codex_provinces":
					_ov().call("open", &"codex", {"tab": "provinces"})
				"codex_legends":
					_ov().call("open", &"codex", {"tab": "legends"})
				"crisis":
					_ov().call("open", &"crisis")
				"victory":
					_ov().call("open", &"victory", {"victory": true})
				"pause":
					_ov().call("open", &"pause")
				"settings":
					_ov().call("open", &"settings")
				"controls", "controls_1", "controls_2", "controls_3", "controls_4", "controls_5":
					_ov().call("open", &"controls", {"tab": int(s.substr(9)) if s.length() > 8 else 0})
				"save_load":
					_ov().call("open", &"save_load", {"mode": "save"})
				"game_over":
					_ov().call("open", &"game_over", {"reason": "usurped", "text": "Lord Corwyn sits your throne. Your banners burn in the yard of the keep."})
				"confirm":
					_ov().call("open", &"council")
					await _wait(0.3)
					_ov().call("open", &"confirm", {"text": "Execute Ser Aldric Thorne? The nobles will remember.", "confirm_label": "Execute", "danger": true})
				"picker":
					_ov().call("open", &"council")
					await _wait(0.3)
					_ov().call("open", &"picker", {"title": "Appoint to a seat", "subtitle": "Ser Bran Holloway", "options": [{"label": "Marshal", "value": "marshal"}, {"label": "Master of Coin", "value": "coin"}, {"label": "Spymaster", "value": "spymaster"}, {"label": "Steward", "value": "steward"}]})
			await _wait(0.6)
	var img: Image = root.get_texture().get_image()
	img.save_png(out_dir.path_join("ui_%s.png" % s))
	print("saved ", s, " focus=", root.gui_get_focus_owner())
