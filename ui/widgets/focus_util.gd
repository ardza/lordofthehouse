class_name FocusUtil
extends RefCounted
## Explicit focus wiring for controller-only menus.
## Every list/grid gets explicit neighbours, and edges point back at the
## control itself (or a given exit) so the d-pad never wanders off-screen
## into whatever happens to be behind an overlay.

## Vertical list: up/down between items. left/right go to the given exits
## (or stay put when null).
static func wire_vertical(items: Array[Control], wrap: bool = false, left: Control = null, right: Control = null) -> void:
	var n: int = items.size()
	for i: int in n:
		var c: Control = items[i]
		var up: Control = items[i - 1] if i > 0 else (items[n - 1] if wrap else c)
		var down: Control = items[i + 1] if i < n - 1 else (items[0] if wrap else c)
		_link(c, SIDE_TOP, up)
		_link(c, SIDE_BOTTOM, down)
		_link(c, SIDE_LEFT, left if left != null else c)
		_link(c, SIDE_RIGHT, right if right != null else c)
		c.focus_previous = c.get_path_to(up)
		c.focus_next = c.get_path_to(down)

## Horizontal row: left/right between items, up/down to the given exits.
static func wire_horizontal(items: Array[Control], wrap: bool = false, up: Control = null, down: Control = null) -> void:
	var n: int = items.size()
	for i: int in n:
		var c: Control = items[i]
		var l: Control = items[i - 1] if i > 0 else (items[n - 1] if wrap else c)
		var r: Control = items[i + 1] if i < n - 1 else (items[0] if wrap else c)
		_link(c, SIDE_LEFT, l)
		_link(c, SIDE_RIGHT, r)
		_link(c, SIDE_TOP, up if up != null else c)
		_link(c, SIDE_BOTTOM, down if down != null else c)
		c.focus_previous = c.get_path_to(l)
		c.focus_next = c.get_path_to(r)

## Row-major grid. Rows wrap horizontally when wrap_h; short last rows are
## handled by clamping the column.
static func wire_grid(items: Array[Control], columns: int, wrap_h: bool = true, up_exit: Control = null, down_exit: Control = null) -> void:
	var n: int = items.size()
	if n == 0 or columns <= 0:
		return
	var rows: int = ceili(float(n) / float(columns))
	for i: int in n:
		var c: Control = items[i]
		@warning_ignore("integer_division")
		var r: int = i / columns
		var col: int = i % columns
		var row_start: int = r * columns
		var row_end: int = mini(row_start + columns, n) - 1
		var left: Control = items[i - 1] if i > row_start else (items[row_end] if wrap_h else c)
		var right: Control = items[i + 1] if i < row_end else (items[row_start] if wrap_h else c)
		var up: Control = c
		if r > 0:
			up = items[(r - 1) * columns + col]
		elif up_exit != null:
			up = up_exit
		var down: Control = c
		if r < rows - 1:
			down = items[mini((r + 1) * columns + col, n - 1)]
		elif down_exit != null:
			down = down_exit
		_link(c, SIDE_LEFT, left)
		_link(c, SIDE_RIGHT, right)
		_link(c, SIDE_TOP, up)
		_link(c, SIDE_BOTTOM, down)
		c.focus_next = c.get_path_to(items[(i + 1) % n])
		c.focus_previous = c.get_path_to(items[(i - 1 + n) % n])

static func link(from: Control, side: Side, to: Control) -> void:
	_link(from, side, to)

static func _link(from: Control, side: Side, to: Control) -> void:
	if to == null or not is_instance_valid(to):
		return
	from.set_focus_neighbor(side, from.get_path_to(to))

## Grab focus next idle frame (safe from _ready, after layout).
static func focus_deferred(c: Control) -> void:
	if c != null and is_instance_valid(c):
		_grab.call_deferred(c)

static func _grab(c: Control) -> void:
	if is_instance_valid(c) and c.is_inside_tree() and c.is_visible_in_tree():
		c.grab_focus()

## Current focus owner of the node's viewport (or null).
static func remember(any_node: Node) -> Control:
	if any_node == null or not any_node.is_inside_tree():
		return null
	return any_node.get_viewport().gui_get_focus_owner()

## Restore a remembered focus; returns false if it is gone or hidden.
static func restore(c: Control) -> bool:
	if c == null or not is_instance_valid(c) or not c.is_inside_tree() or not c.is_visible_in_tree():
		return false
	if c.focus_mode == Control.FOCUS_NONE:
		return false
	c.grab_focus()
	return true

static func is_inside(c: Control, root: Node) -> bool:
	return c != null and is_instance_valid(c) and root != null and (c == root or root.is_ancestor_of(c))

## First visible focusable control under root (depth-first), or null.
static func first_focusable(root: Node) -> Control:
	for child: Node in root.get_children():
		if child is Control:
			var c: Control = child
			if not c.visible:
				continue
			if c.focus_mode == Control.FOCUS_ALL:
				return c
		var deeper: Control = first_focusable(child)
		if deeper != null:
			return deeper
	return null
