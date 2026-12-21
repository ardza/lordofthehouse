class_name RealmHex
extends RefCounted
## Pointy-top axial hex math matching the KayKit hex tiles
## (inradius 1.0 -> 2.0 wide on X, 2.3094 tall on Z, top surface at y = 0).
##
## Direction k (0..5) points at angle 60*k degrees in the XZ plane, where the
## angle is measured from +X toward +Z. Rotating a tile by +60*r degrees about
## Y moves its edge k onto edge (k - r).

const WIDTH: float = 2.0
const ROW_STEP: float = 1.7320508
const CIRCUM: float = 1.1547005

const DIRS: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 1),
	Vector2i(-1, 0), Vector2i(0, -1), Vector2i(1, -1),
]

static func to_world(c: Vector2i) -> Vector2:
	return Vector2(WIDTH * (float(c.x) + float(c.y) * 0.5), ROW_STEP * float(c.y))

static func from_world(p: Vector2) -> Vector2i:
	var r: float = p.y / ROW_STEP
	var q: float = p.x / WIDTH - r * 0.5
	return _round_axial(q, r)

static func _round_axial(q: float, r: float) -> Vector2i:
	var s: float = -q - r
	var rq: float = roundf(q)
	var rr: float = roundf(r)
	var rs: float = roundf(s)
	var dq: float = absf(rq - q)
	var dr: float = absf(rr - r)
	var ds: float = absf(rs - s)
	if dq > dr and dq > ds:
		rq = -rr - rs
	elif dr > ds:
		rr = -rq - rs
	return Vector2i(int(rq), int(rr))

static func neighbor(c: Vector2i, k: int) -> Vector2i:
	return c + DIRS[posmod(k, 6)]

static func distance(a: Vector2i, b: Vector2i) -> int:
	var d: Vector2i = a - b
	return (absi(d.x) + absi(d.y) + absi(d.x + d.y)) / 2

## Direction index from a to its neighbour b, or -1.
static func dir_to(a: Vector2i, b: Vector2i) -> int:
	return DIRS.find(b - a)

static func rotate_mask(mask: int, r: int) -> int:
	## Mask after rotating the tile by +60*r degrees (edge k -> k - r).
	var out: int = 0
	for k: int in 6:
		if mask & (1 << k):
			out |= 1 << posmod(k - r, 6)
	return out

static func mask_count(mask: int) -> int:
	var n: int = 0
	for k: int in 6:
		if mask & (1 << k):
			n += 1
	return n

## Length of the single contiguous run of set bits (cyclic), or -1 if the set
## bits form more than one run (or none).
static func contiguous_run(mask: int) -> int:
	var n: int = mask_count(mask)
	if n == 0:
		return -1
	if n == 6:
		return 6
	var starts: int = 0
	for k: int in 6:
		var on: bool = (mask & (1 << k)) != 0
		var prev_on: bool = (mask & (1 << posmod(k - 1, 6))) != 0
		if on and not prev_on:
			starts += 1
	return n if starts == 1 else -1

## World-space corner i (0..5) of a cell's top hexagon, relative to its centre.
static func corner(i: int, scale: float = 1.0) -> Vector2:
	var a: float = deg_to_rad(60.0 * float(i) - 30.0)
	return Vector2(cos(a), sin(a)) * CIRCUM * scale
