class_name TalkPrompt
extends Control
## A speech bubble ("Usap" [Talk], "Buksan" at the chest in the hut, "Sakay" at the dock) floating over
## the nearest person or place the child can talk to, once the child comes within REACH
## metres of it. The talk still opens by itself when the child walks right up; the bubble
## shows that something is there, and a tap on it opens the talk from where the child
## stands. After "Mamaya na" the bubble stays, so the child can open the talk again
## without walking away and back. Hidden while a talk panel is open.
## The screen calls track() every frame (home_island.gd, island_screen.gd).

signal tapped(spot: TalkSpot)

const REACH := 3.0          ## metres past a spot's own radius where its bubble shows
const PAD := Vector2(26, 12)
const TAIL := 16.0
const FILL := Color(1, 1, 1, 0.96)
const INK := Color(0.1, 0.2, 0.3)
const DOT := Color(1.0, 0.62, 0.1)   ## IslandScreen.SIGN_NEXT: the same orange as the "!"

var spot: TalkSpot           ## the spot the bubble is over now, or null
var keep_clear: Control      ## the coins box (HudStats): the bubble never goes under it
var _time := 0.0
var _point := Vector2.ZERO   ## where the tail points, on the screen
var _bubble: Button


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # only the bubble takes taps
	_bubble = Button.new()
	_bubble.name = "Bubble"
	_bubble.flat = true
	_bubble.focus_mode = Control.FOCUS_NONE
	_bubble.draw.connect(_draw_bubble)
	_bubble.pressed.connect(press)
	_bubble.visible = false
	add_child(_bubble)


## Picks the nearest spot under `owner_node` within its radius + REACH of `child` and
## floats the bubble over it, as `camera` sees it. `talk_open`: a panel is showing, so
## no bubble.
func track(camera: Camera3D, child: Vector3, owner_node: Node, talk_open: bool) -> void:
	spot = null if talk_open else nearest(owner_node, child)
	if spot == null or camera == null:
		_bubble.visible = false
		return
	var world := spot.prompt_point()
	if camera.is_position_behind(world):
		_bubble.visible = false
		return
	_point = camera.unproject_position(world)
	_bubble.visible = true
	_bubble.text = ""
	var font := get_theme_default_font()
	var text := spot.prompt_text()
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, UiKit.TEXT_BIG).x
	var box := Vector2(width + 30 + PAD.x * 2.0, UiKit.TEXT_BIG + PAD.y * 2.0 + 6)
	_bubble.size = box + Vector2(0, TAIL)
	var view := get_viewport_rect().size
	var at := _point - Vector2(box.x / 2.0, box.y + TAIL)
	at.x = clampf(at.x, 8.0, view.x - box.x - 8.0)
	at.y = clampf(at.y, 8.0, view.y - box.y - TAIL - 8.0)
	if is_instance_valid(keep_clear) and keep_clear.is_visible_in_tree():
		# Never under the coins box in the top row: drop just below it instead.
		var clear: Rect2 = keep_clear.content_rect()
		if Rect2(at, _bubble.size).intersects(clear):
			at.y = clear.end.y + 6.0
	_bubble.position = at
	_bubble.queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	if _bubble.visible:
		_bubble.queue_redraw()


## The bubble is showing (for the tests).
func is_showing() -> bool:
	return _bubble.visible


## The bubble's rectangle on the screen (for the tests).
func bubble_rect() -> Rect2:
	return _bubble.get_global_rect()


## A tap on the bubble (or the tests): asks the screen to open this spot's talk.
func press() -> void:
	if spot == null:
		return
	Sfx.play(self, "tap")
	tapped.emit(spot)


## The nearest talk spot under `owner_node` within its radius + REACH, flat distance.
static func nearest(owner_node: Node, child: Vector3) -> TalkSpot:
	var best: TalkSpot
	var best_distance := INF
	for candidate: TalkSpot in owner_node.get_tree().get_nodes_in_group("talk_spot"):
		if not owner_node.is_ancestor_of(candidate) or not candidate.is_visible_in_tree():
			continue
		var distance := candidate.flat_distance(child)
		if distance < candidate.radius + REACH and distance < best_distance:
			best = candidate
			best_distance = distance
	return best


func _draw_bubble() -> void:
	var font := get_theme_default_font()
	var text := spot.prompt_text() if spot else ""
	var bob := sin(_time * 4.0) * 3.0
	var box := Rect2(Vector2(0, bob), _bubble.size - Vector2(0, TAIL))
	var tip := _point - _bubble.position + Vector2(0, bob)
	tip.x = clampf(tip.x, 24.0, box.size.x - 24.0)
	tip.y = box.end.y + TAIL
	var tail := PackedVector2Array([Vector2(tip.x - 14, box.end.y - 2), Vector2(tip.x + 14, box.end.y - 2), tip])
	var style := StyleBoxFlat.new()
	style.bg_color = FILL
	style.border_color = INK
	style.set_border_width_all(4)
	style.set_corner_radius_all(int(box.size.y / 2.0))
	_bubble.draw_style_box(style, box)
	_bubble.draw_colored_polygon(tail, INK)
	_bubble.draw_colored_polygon(PackedVector2Array([tail[0] + Vector2(5, -2), tail[1] + Vector2(-5, -2), tip + Vector2(0, -7)]), FILL)
	# Three dots, like someone talking, then the word.
	var x := PAD.x
	for i in 3:
		_bubble.draw_circle(Vector2(x + 4 + i * 10, box.position.y + box.size.y / 2.0), 3.5, DOT)
	x += 34
	var baseline := box.position.y + box.size.y / 2.0 + UiKit.TEXT_BIG * 0.36
	_bubble.draw_string(font, Vector2(x, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, UiKit.TEXT_BIG, INK)
