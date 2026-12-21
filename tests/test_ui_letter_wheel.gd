extends RefCounted
## LetterWheel builds a properly capitalised name, caps it at 20 chars,
## randomises, and confirms.

func run(tree: SceneTree) -> Array[String]:
	var f: Array[String] = []
	var wheel: LetterWheel = (load("res://ui/widgets/letter_wheel.tscn") as PackedScene).instantiate() as LetterWheel
	tree.root.add_child(wheel)
	await tree.process_frame
	var got: Array[String] = []
	wheel.name_confirmed.connect(func(t: String) -> void: got.append(t))
	for ch: String in ["A", "S", "H", "F", "O", "R", "D", " ", "V", "A", "L", "E", "-", "D", "U", "N"]:
		wheel.add_char(ch)
	if wheel.text != "Ashford Vale-Dun":
		f.append("expected 'Ashford Vale-Dun', got '%s'" % wheel.text)
	wheel.backspace()
	if wheel.text != "Ashford Vale-Du":
		f.append("backspace failed: '%s'" % wheel.text)
	for i: int in 30:
		wheel.add_char("x")
	if wheel.text.length() != LetterWheel.MAX_LEN:
		f.append("name should cap at %d chars, got %d" % [LetterWheel.MAX_LEN, wheel.text.length()])
	wheel.set_text("")
	wheel.add_char(" ")
	if wheel.text != "":
		f.append("leading space should be refused")
	wheel.randomize_name()
	if wheel.text == "" or wheel.text.length() > LetterWheel.MAX_LEN or wheel.text.begins_with("House "):
		f.append("randomize produced a bad name: '%s'" % wheel.text)
	wheel.set_text("varn")
	wheel.confirm_name()
	if got.is_empty() or got[-1] != "Varn":
		f.append("name_confirmed should emit 'Varn', got %s" % str(got))
	# every key is reachable and the grid wraps
	var first: Control = wheel._keys[0]
	if first.find_valid_focus_neighbor(SIDE_LEFT) != wheel._keys[8]:
		f.append("left from A should wrap to I")
	if first.find_valid_focus_neighbor(SIDE_TOP) == null:
		f.append("up from A should wrap to the bottom row")
	wheel.queue_free()
	await tree.process_frame
	return f
