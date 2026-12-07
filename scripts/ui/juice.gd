class_name Juice
extends RefCounted
## Feedback that makes an answer feel like something happened (game feel), shared by every
## station: one bundle per event, sized by how much it matters.
##   correct  -> chime, sparkle burst, coin and star fly to the HUD, which counts up
##   passed   -> fanfare and a bigger burst
##   miss     -> a kind low "boop", the word sign shakes once (a small, gentle tier: a child
##               misses often, so it never flashes red or shakes the screen)
## Nothing here changes the game's state; it only moves pictures and plays sounds.

const SPARKLE := [Color(1.0, 0.86, 0.25), Color(1.0, 1.0, 1.0), Color(0.55, 0.9, 1.0)]
const FLY_TIME := 0.45
const MAX_FLYING := 5  ## coins drawn per answer at most (one is the usual reward)


## The whole "right answer" bundle at a point on the screen.
static func correct(ui: Control, at: Vector2, stats: HudStats, result: Dictionary) -> void:
	Sfx.play(ui, "correct")
	burst(ui, at, 14)
	var rewards: Dictionary = result.get("rewards", {})
	fly_rewards(ui, at, stats, int(rewards.get("coins", 0)), int(rewards.get("bituin", 0)))
	if result.get("station_passed", false) or result.get("area_mastered", false):
		Sfx.play(ui, "fanfare", 0.0)
		burst(ui, ui.get_viewport_rect().size / 2.0, 40, 520.0)


## The "not this one" bundle: a soft sound and the sign shaking once.
static func miss(ui: Control, board: Control) -> void:
	Sfx.play(ui, "miss", 0.03)
	if board and board.visible:
		shake(board)


## Coins and stars fly from `from` to their pictures in the HUD.
static func fly_rewards(ui: Control, from: Vector2, stats: HudStats, coins: int, stars: int) -> void:
	if stats == null or not stats.visible:
		return
	var flying: Array[String] = []
	for i in mini(coins, MAX_FLYING):
		flying.append("coin")
	for i in mini(stars, MAX_FLYING):
		flying.append("star")
	for i in flying.size():
		var kind := flying[i]
		var icon := Control.new()
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.draw.connect(func() -> void: HudStats.draw_icon(icon, kind, Vector2.ZERO, 16.0))
		ui.add_child(icon)
		var start := from - ui.global_position
		icon.position = start
		var out := start + Vector2(randf_range(-70, 70), randf_range(-90, -40))
		var end := stats.icon_global(kind) - ui.global_position
		var tween := icon.create_tween()
		tween.tween_interval(i * 0.08)
		tween.tween_property(icon, "position", out, 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tween.tween_property(icon, "position", end, FLY_TIME - 0.18).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.tween_callback(func() -> void:
			icon.queue_free())


## A burst of little sparkles at a screen point.
static func burst(ui: Control, at: Vector2, amount := 14, speed := 320.0) -> void:
	var sparks := CPUParticles2D.new()
	sparks.position = at - ui.global_position
	sparks.one_shot = true
	sparks.explosiveness = 1.0
	sparks.amount = amount
	sparks.lifetime = 0.7
	sparks.spread = 180.0
	sparks.direction = Vector2.UP
	sparks.initial_velocity_min = speed * 0.5
	sparks.initial_velocity_max = speed
	sparks.gravity = Vector2(0, 600)
	sparks.scale_amount_min = 6.0
	sparks.scale_amount_max = 11.0
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 1))
	fade.set_color(1, Color(1, 1, 1, 0))
	sparks.color_ramp = fade
	var colours := Gradient.new()
	colours.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
	colours.colors = PackedColorArray(SPARKLE)
	sparks.color_initial_ramp = colours
	ui.add_child(sparks)
	sparks.emitting = true
	sparks.finished.connect(sparks.queue_free)


## Grows a control a little and springs it back (a button or a label that changed).
static func pop(control: Control, amount := 0.25) -> void:
	if control.has_meta("juice_tween"):
		var old: Tween = control.get_meta("juice_tween")
		if old and old.is_valid():
			old.kill()
	control.pivot_offset = control.size / 2.0
	control.scale = Vector2.ONE * (1.0 + amount)
	var tween := control.create_tween()
	tween.tween_property(control, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	control.set_meta("juice_tween", tween)


## Rocks a control side to side once, ending exactly level.
static func shake(control: Control) -> void:
	control.pivot_offset = control.size / 2.0
	var tween := control.create_tween()
	for angle in [0.09, -0.07, 0.05, -0.03]:
		tween.tween_property(control, "rotation", angle, 0.06)
	tween.tween_property(control, "rotation", 0.0, 0.06)
