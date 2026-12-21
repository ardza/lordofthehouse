class_name CrowdMeter
extends Control
## "Which way is the crowd leaning?" A track from Against (left, red) to For
## (right, green) with one token per faction; tokens glide to their lean for
## the verdict the King is looking at. Silent factions sit dimmed in the middle.

const FACTION_COLORS: Dictionary = {
	"nobles": Color(0.55, 0.45, 0.85), "commoners": Color(0.55, 0.75, 0.35), "merchants": Color(0.90, 0.72, 0.28),
	"clergy": Color(0.88, 0.86, 0.78), "army": Color(0.85, 0.38, 0.30),
}

var _entries: Array[Dictionary] = []   # {faction, name, color, pos, target, leans, silent}
var _caption: String = ""

func _init() -> void:
	custom_minimum_size = Vector2(1000, 196)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS

static func faction_color(fid: String) -> Color:
	return FACTION_COLORS.get(fid, Color(0.65, 0.62, 0.58))

## crowd: [{faction, name, leans:[..], silent}]
func set_crowd(crowd: Array) -> void:
	_entries.clear()
	for c: Variant in crowd:
		if not (c is Dictionary):
			continue
		var cd: Dictionary = c
		var fid: String = UiStyle.s(cd, "faction")
		_entries.append({"faction": fid, "name": UiStyle.s(cd, "name", UiStyle.humanize(fid)),
			"color": UiStyle.col(cd, "color", faction_color(fid)), "pos": 0.0, "target": 0.0,
			"leans": UiStyle.arr(cd, "leans"), "silent": bool(cd.get("silent", false))})
	queue_redraw()

func has_entries() -> bool:
	return not _entries.is_empty()

## Point every token at its lean for verdict `index` (-1 = everyone neutral).
func show_verdict(index: int, caption: String = "") -> void:
	_caption = caption
	for e: Dictionary in _entries:
		var leans: Array = e["leans"]
		var t: float = 0.0
		if index >= 0 and index < leans.size():
			t = clampf(float(leans[index]), -1.0, 1.0)
		e["target"] = t
	queue_redraw()

func lean_of(faction: String) -> float:
	for e: Dictionary in _entries:
		if str(e["faction"]) == faction:
			return float(e["target"])
	return 0.0

func _process(delta: float) -> void:
	var moving: bool = false
	for e: Dictionary in _entries:
		var p: float = float(e["pos"])
		var t: float = float(e["target"])
		if absf(p - t) > 0.002:
			e["pos"] = lerpf(p, t, 1.0 - exp(-delta * 7.0))
			moving = true
	if moving:
		queue_redraw()

func _draw() -> void:
	var w: float = size.x
	var font: Font = UiStyle.FONT_BOLD
	var track_y: float = 80.0
	var left: float = 150.0
	var right: float = w - 150.0
	var mid: float = (left + right) * 0.5
	draw_style_box(UiStyle.box(Color(0.05, 0.04, 0.03, 0.72), Color(UiStyle.GOLD, 0.35), 1, 12, 0), Rect2(Vector2.ZERO, size))
	draw_rect(Rect2(left, track_y - 4, mid - left, 8), Color(UiStyle.BAD, 0.6))
	draw_rect(Rect2(mid, track_y - 4, right - mid, 8), Color(UiStyle.GOOD, 0.6))
	draw_line(Vector2(mid, track_y - 18), Vector2(mid, track_y + 18), UiStyle.INK_DIM, 3.0)
	draw_string(font, Vector2(0, track_y + 10), "Against", HORIZONTAL_ALIGNMENT_RIGHT, left - 20, 28, Color(1.0, 0.62, 0.56))
	draw_string(font, Vector2(right + 20, track_y + 10), "For", HORIZONTAL_ALIGNMENT_LEFT, 130, 28, Color(0.72, 0.95, 0.62))
	if _caption != "":
		draw_string(font, Vector2(left, 36), _caption, HORIZONTAL_ALIGNMENT_CENTER, right - left, 28, UiStyle.GOLD_BRIGHT)
	var placed: Array[float] = []
	var spans: Array[Vector2] = []   # (x, row) of each name label
	var span_w: Array[float] = []
	for e: Dictionary in _entries:
		var x: float = lerpf(left + 30.0, right - 30.0, (float(e["pos"]) + 1.0) * 0.5)
		var dir: float = 1.0 if x < right - 60.0 else -1.0
		for _t: int in 10:
			var clash: bool = false
			for px: float in placed:
				if absf(px - x) < 56.0:
					clash = true
			if not clash:
				break
			x += 56.0 * dir
		placed.append(x)
		# Name labels: first of three rows where this one doesn't touch another.
		var nw: float = font.get_string_size(str(e["name"]), HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x + 16.0
		var row: int = 0
		for rr: int in 3:
			var free: bool = true
			for si: int in spans.size():
				if int(spans[si].y) == rr and absf(spans[si].x - x) < (nw + span_w[si]) * 0.5:
					free = false
			if free:
				row = rr
				break
			row = rr
		spans.append(Vector2(x, row))
		span_w.append(nw)
		var y: float = track_y
		var c: Color = e["color"]
		var alpha: float = 0.45 if bool(e["silent"]) else 1.0
		var r: float = 24.0
		draw_circle(Vector2(x, y), r + 3.0, Color(0, 0, 0, 0.75 * alpha))
		draw_circle(Vector2(x, y), r, Color(c.darkened(0.4), alpha))
		draw_arc(Vector2(x, y), r, 0.0, TAU, 32, Color(c, alpha), 3.0, true)
		var ini: String = str(e["name"]).substr(0, 1).to_upper()
		var tw: float = UiStyle.FONT_HEAD.get_string_size(ini, HORIZONTAL_ALIGNMENT_LEFT, -1, 28).x
		draw_string(UiStyle.FONT_HEAD, Vector2(x - tw * 0.5, y + 10), ini, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color(1, 1, 1, alpha))
		var ny: float = y + r + 30.0 + float(row) * 26.0
		draw_string(font, Vector2(x - 100, ny), str(e["name"]), HORIZONTAL_ALIGNMENT_CENTER, 200, 26, Color(c.lerp(Color.WHITE, 0.35), alpha))
