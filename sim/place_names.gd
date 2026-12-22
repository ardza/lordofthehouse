class_name PlaceNames
extends RefCounted
## Grounded English-style place names for the player's land and seat:
## Wexbury, Mereford, Thornwick, Ashcombe, Kingsbridge. Old English roots
## (bury = fort, ford, wick = farmstead, combe = valley, ley = clearing ...)
## so names read like real shire towns, never "<House> + hold".

const PREFIX: Array[String] = [
	"Wex", "Mere", "Thorn", "Ash", "Kings", "Ald", "Bram", "Brad", "Chil", "Cran",
	"Dun", "Elm", "Farn", "Fen", "Gras", "Hal", "Hart", "Lang", "Lox", "Marl",
	"Nor", "Oak", "Pen", "Rad", "Salt", "Stan", "Stow", "Sut", "Tam", "Wal",
	"Whit", "Wyn", "Ather", "Bex", "Cal", "Hol", "Kel", "Ock", "Stour", "Bur",
	"Wolver", "Thack", "Ravens", "Mill", "Abbots", "Bishops", "Shep", "Lam", "Glas", "Ten",
]
const SUFFIX: Array[String] = [
	"bury", "ford", "wick", "combe", "bridge", "ham", "ton", "ley", "by", "thorpe",
	"stow", "worth", "field", "minster", "mouth", "wold", "stead", "mere", "dale", "cester",
	"borough", "well", "burn", "hurst", "den", "brook", "marsh", "cott", "wood",
]
## Hand-picked names that a prefix + suffix roll would never produce.
const WHOLE: Array[String] = [
	"Wexbury", "Mereford", "Thornwick", "Ashcombe", "Kingsbridge", "Aldermoor", "Bramley",
	"Harrowden", "Coldharbour", "Ravensworth", "Saltash", "Kettlewell", "Hexley", "Marlowe",
	"Sevenoaks", "Winterbourne", "Haverhill", "Fallowfield", "Ludlow", "Pendle",
]
## Occasional qualifier, "Long Mereford", "Market Wexbury".
const QUALIFIER: Array[String] = ["Long", "Market", "Great", "Nether", "Kings", "Little"]
const MAX_LEN: int = 20

## A fresh name from rng. Never ends in "hold" and never equals `avoid`.
static func generate(rng: RandomNumberGenerator, avoid: String = "") -> String:
	for _i: int in 12:
		var n: String = _roll(rng)
		if is_fine(n) and n.to_lower() != avoid.strip_edges().to_lower():
			return n
	return "Wexbury" if avoid.to_lower() != "wexbury" else "Mereford"

## Stable name for a seed: old saves without a stored land name use this.
static func for_seed(seed_value: int) -> String:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value ^ 0x5eed1a4d
	return generate(rng)

## A pool for the letter wheel's Randomize: every combination plus WHOLE.
static func pool() -> Array[String]:
	var out: Array[String] = WHOLE.duplicate()
	for p: String in PREFIX:
		for s: String in SUFFIX:
			var n: String = combine(p, s)
			if is_fine(n):
				out.append(n)
	return out

## Prefix + suffix, or "" when they repeat each other (Meremere, Stowstow).
static func combine(p: String, s: String) -> String:
	var pl: String = p.to_lower()
	if pl == s or pl.ends_with(s) or s.begins_with(pl):
		return ""
	return p + s

static func is_fine(n: String) -> bool:
	var l: String = n.to_lower()
	if n.length() < 4 or n.length() > MAX_LEN or l.ends_with("hold"):
		return false
	# No tripled letters (Wexxx) and no awkward doubled vowels at the join.
	for i: int in range(2, l.length()):
		if l[i] == l[i - 1] and l[i] == l[i - 2]:
			return false
	return not (l.contains("aa") or l.contains("ii") or l.contains("uu"))

static func _roll(rng: RandomNumberGenerator) -> String:
	var n: String
	if rng.randf() < 0.18:
		n = WHOLE[rng.randi_range(0, WHOLE.size() - 1)]
	else:
		n = combine(PREFIX[rng.randi_range(0, PREFIX.size() - 1)], SUFFIX[rng.randi_range(0, SUFFIX.size() - 1)])
	if n != "" and rng.randf() < 0.08:
		var q: String = QUALIFIER[rng.randi_range(0, QUALIFIER.size() - 1)]
		if not n.begins_with(q) and (q + " " + n).length() <= MAX_LEN:
			n = q + " " + n
	return n
