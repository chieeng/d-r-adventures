extends Node3D
## The learner's child character (REQ-102, GDD 6.2). Walks with the virtual joystick
## (arrow keys also work when testing on a computer), faces the way it moves and plays
## its walk animation (idle when it stands). A full push of the joystick runs (Shift with
## the arrow keys). It speeds up and slows down smoothly instead of starting and stopping
## at once. It jumps with the TALON button (Space on a computer). It stays on dry ground,
## does not climb or step off cliffs, and walks around anything with "block_radius".
## A jump can land on a ledge up to the jump's height, but never off a cliff.

signal jumped
signal landed

@export var speed := 3.6  ## walking, at a full walk push
@export var run_speed := 6.0  ## running, at a full push of the joystick
@export var body_radius := 0.35
@export var min_ground_height := 0.7  ## lower ground is sea or wet sand: not walkable

## Ground steeper than this (rise per metre walked) stops the child, up or down: cliffs
## and steep banks. MAX_STEP lets it over small edges (the dock's boards, a kerb of sand).
const MAX_SLOPE := 1.5
const MAX_STEP := 0.15

## A joystick pushed further than this (0..1) runs.
const RUN_PUSH := 0.85
## How quickly the child reaches its speed, and how quickly it stops (higher = sooner).
const ACCELERATION := 9.0
const BRAKING := 14.0
const TURN_RATE := 12.0
## A jump about 0.8 m high that lasts about 0.7 s: easy to see and to time for a child.
const JUMP_SPEED := 4.6
const GRAVITY := 13.0
const JUMP_ANIMATION_LENGTH := 0.625  ## "jump" is 15 frames at 24 fps (make_characters.py)
## Footsteps per second at animation speed 1: "walk" is 1 s for two steps, "run" 0.67 s
## for two (make_characters.py), so the sound lands with the feet.
const WALK_STEPS := 2.0
const RUN_STEPS := 3.0
const STEP_START := 0.7  ## the first step comes soon after the child starts moving
## TALON pressed this long before landing still jumps on landing, so a child who taps a
## little early (or taps twice) is not ignored.
const JUMP_BUFFER := 0.18
## When the way is blocked (the shore, a cliff, a steep bank) the child slides along it:
## the step is tried turned by these angles, slower the more it is turned.
const SLIDE_ANGLES: Array[float] = [0.6, -0.6, 1.15, -1.15]
## The body stretches a little as it leaves the ground and squashes as it lands.
const JUMP_STRETCH := Vector3(0.9, 1.14, 0.9)
const LAND_SQUASH := Vector3(1.14, 0.84, 1.14)
const RUN_LEAN := 0.1    ## radians the body leans forward at a full run
const TURN_LEAN := 0.014  ## radians it banks for each radian a second it turns
const MAX_BANK := 0.16

var joystick_direction := Vector2.ZERO  ## set by the joystick; y points down the screen
var camera: Camera3D
var obstacles: Array[Node3D] = []  ## nodes with metadata "block_radius"

var _velocity := Vector3.ZERO  ## flat (x, z) speed the child is trying to go, metres per second
var _actual := Vector3.ZERO    ## flat speed it really moved at this frame (less while sliding)
var _airborne := false
var _vertical_speed := 0.0
var _jump_queued := false
var _step_phase := STEP_START  ## 0..1 to the next footstep
var _steps := 0  ## footsteps taken, so left and right sound a little different
var _jump_buffer := 0.0  ## seconds left in which a jump asked for in the air still counts
var _ground_at := Vector3.INF  ## where _ground_here was measured
var _ground_here := NAN        ## ground height under the child at _ground_at
var _body_scale := Vector3.ONE  ## the body's own size, before any squash
var _squash: Tween
var _shadow: Node3D
var _dust: CPUParticles3D
var _puff: CPUParticles3D
var _on_wood := false  ## the last footstep was on the dock (no dust there)

@onready var _body: Node3D = $Body


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key and key.pressed and not key.echo and key.physical_keycode == KEY_SPACE:
		jump()
		get_viewport().set_input_as_handled()


## Starts a jump (the TALON button, Space). Ignored while already in the air or when the
## child cannot move (a station is opening).
func jump() -> void:
	if not is_processing():
		return
	if _airborne:
		_jump_buffer = JUMP_BUFFER  # asked a little early: jump as soon as it lands
	else:
		_jump_queued = true


func _ready() -> void:
	_body_scale = _body.scale
	_shadow = _body.find_child("BlobShadow", true, false) as Node3D
	_add_dust()


## True while the child is in the air (for the tests and the HUD).
func is_airborne() -> bool:
	return _airborne


## Flat speed now, in metres per second (for the tests).
func current_speed() -> float:
	return _actual.length()


func _process(delta: float) -> void:  # every drawn frame, so the camera follows smoothly
	var direction := joystick_direction
	var running := direction.length() >= RUN_PUSH
	var keys := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	if keys != Vector2.ZERO:
		running = Input.is_key_pressed(KEY_SHIFT)
		direction = keys.normalized() * (1.0 if running else 0.8)
	direction = direction.limit_length(1.0)

	_jump_buffer = maxf(_jump_buffer - delta, 0.0)
	if _jump_queued:
		_jump_queued = false
		_start_jump()

	# Ease towards the wanted speed: a quick start, a short slide when the stick is let go.
	var wanted := Vector3.ZERO
	if direction != Vector2.ZERO:
		var top := run_speed if running else speed * minf(direction.length() / RUN_PUSH, 1.0)
		wanted = _screen_to_world(direction.normalized()) * top
	var rate := ACCELERATION if wanted.length() >= _velocity.length() else BRAKING
	_velocity = _velocity.lerp(wanted, 1.0 - exp(-rate * delta))
	if wanted == Vector3.ZERO and _velocity.length() < 0.05:
		_velocity = Vector3.ZERO

	if _velocity == Vector3.ZERO and not _airborne:
		_animate("idle", 1.0)
		_step_phase = STEP_START
		_actual = Vector3.ZERO
		_pose(delta, 0.0)
		_dust.emitting = false
		return

	var start := global_position
	# Measure rises from the ground under the child, not from its own height: if it was put
	# down a little above or below the ground (after a station, a scene change), every step
	# looked like a cliff and the child could never move again.
	var here := _ground_here if start == _ground_at else _ground_height(start)
	var base_y := start.y if is_nan(here) else here
	var feet_y := start.y
	if _airborne:
		_vertical_speed -= GRAVITY * delta
		feet_y = start.y + _vertical_speed * delta

	var moved := false
	var slid := false
	var step := _velocity * delta
	if step != Vector3.ZERO:
		# Try the full step, then slide along whatever is in the way (the shore, a bank):
		# the step turned a little either way, then along x or z alone.
		var candidates: Array[Vector3] = [start + step]
		for angle in SLIDE_ANGLES:
			candidates.append(start + step.rotated(Vector3.UP, angle) * cos(angle))
		candidates.append(start + Vector3(step.x, 0, 0))
		candidates.append(start + Vector3(0, 0, step.z))
		for index in candidates.size():
			var candidate := candidates[index]
			var target := _push_out_of_obstacles(candidate)
			var ground := _ground_height(target)
			if _can_stand(ground, base_y, feet_y, Vector2(target.x - start.x, target.z - start.z).length()):
				global_position = Vector3(target.x, ground, target.z)
				_ground_at = global_position
				_ground_here = ground
				moved = true
				slid = index > 0
				break
	if moved:
		_actual = Vector3(global_position.x - start.x, 0, global_position.z - start.z) / delta
		if not slid:
			_velocity = _actual
		# While sliding the push is kept as it is: taking the slower slide as the new
		# speed every frame would grind the child to a crawl along a long bank.
	else:
		_velocity = Vector3.ZERO  # a wall or a cliff: stop, do not keep pushing
		_actual = Vector3.ZERO

	if _airborne:
		var ground_now := _ground_height(global_position)
		if is_nan(ground_now):
			ground_now = base_y
		if feet_y <= ground_now and _vertical_speed <= 0.0:
			_land(ground_now)
		else:
			global_position.y = maxf(feet_y, ground_now)

	var turned := 0.0
	if _actual.length() > 0.05:
		var facing := atan2(_actual.x, _actual.z)  # the model faces +Z (the way it really moves)
		var before := rotation.y
		rotation.y = lerp_angle(rotation.y, facing, 1.0 - exp(-TURN_RATE * delta))
		turned = angle_difference(before, rotation.y) / maxf(delta, 0.001)
	_pose(delta, turned)
	_place_shadow()
	_dust.emitting = not _airborne and not _on_wood and _actual.length() > speed + 0.3
	if not _airborne:
		var flat := _actual.length()
		if flat > speed + 0.3:
			var run_pace := lerpf(0.8, 1.15, inverse_lerp(speed, run_speed, flat))
			_animate("run", run_pace)
			_footsteps(delta, RUN_STEPS * run_pace)
		elif flat > 0.0:
			var walk_pace := lerpf(0.6, 1.3, clampf(flat / speed, 0.0, 1.0))  # a light push walks slowly
			_animate("walk", walk_pace)
			_footsteps(delta, WALK_STEPS * walk_pace)
		else:
			_animate("idle", 1.0)
			_step_phase = STEP_START
	else:
		_step_phase = STEP_START  # no steps in the air; the landing has its own thump


## Whether the child may stand on `ground` (NAN = sea) after moving `flat` metres from a
## spot whose ground is at `base_y`. In the air it may also land on a ledge no higher than
## its feet; it never goes over a cliff edge, in the air or not.
func _can_stand(ground: float, base_y: float, feet_y: float, flat: float) -> bool:
	if is_nan(ground):
		return false
	if absf(ground - base_y) <= MAX_STEP + flat * MAX_SLOPE:
		return true
	return _airborne and ground > base_y and ground <= feet_y + MAX_STEP


## Leans the body forward with its speed and banks it into a turn (`turned`, radians a
## second), easing so it never snaps. For the eye only: the child's place does not change.
func _pose(delta: float, turned: float) -> void:
	var pace := clampf(inverse_lerp(speed, run_speed, _actual.length()), 0.0, 1.0)
	var lean := 0.0 if _airborne else RUN_LEAN * pace
	var bank := clampf(-turned * TURN_LEAN * pace, -MAX_BANK, MAX_BANK)
	var weight := 1.0 - exp(-8.0 * delta)
	_body.rotation.x = lerpf(_body.rotation.x, lean, weight)
	_body.rotation.z = lerpf(_body.rotation.z, bank, weight)


## The blob shadow stays on the ground and shrinks while the child is in the air.
func _place_shadow() -> void:
	if _shadow == null:
		return
	var up := 0.0
	if _airborne and not is_nan(_ground_here):
		up = maxf(global_position.y - _ground_here, 0.0)
	_shadow.position.y = (0.03 - up) / maxf(_body.scale.y, 0.01)
	var size := 1.0 / (1.0 + up * 0.5)
	_shadow.scale = Vector3(size, 1.0, size)


## Squashes or stretches the body to `shape` (times its own size), then springs back.
func _squash_to(shape: Vector3, back := 0.22) -> void:
	if _squash:
		_squash.kill()
	_body.scale = _body_scale * shape
	_squash = create_tween()
	_squash.tween_property(_body, "scale", _body_scale, back).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Small puffs of sand: a trail while running and a ring on landing. Two tiny emitters,
## drawn only while they have something to show.
func _add_dust() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.22, 0.22)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.96, 0.9, 0.76)
	quad.material = mat
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.55))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	var grow := Curve.new()
	grow.add_point(Vector2(0, 0.5))
	grow.add_point(Vector2(1, 1.0))
	for one_shot in [false, true]:
		var p := CPUParticles3D.new()
		p.name = "Puff" if one_shot else "Dust"
		p.mesh = quad
		p.local_coords = false
		p.emitting = false
		p.one_shot = one_shot
		p.amount = 8 if one_shot else 5
		p.lifetime = 0.45 if one_shot else 0.5
		p.explosiveness = 1.0 if one_shot else 0.0
		p.direction = Vector3.UP
		p.spread = 80.0 if one_shot else 35.0
		p.flatness = 0.7 if one_shot else 0.0
		p.initial_velocity_min = 0.8 if one_shot else 0.3
		p.initial_velocity_max = 1.5 if one_shot else 0.7
		p.gravity = Vector3(0, -1.2, 0)
		p.scale_amount_curve = grow
		p.color_ramp = fade
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		p.position.y = 0.08
		add_child(p)
		if one_shot:
			_puff = p
		else:
			_dust = p


## Stops or starts the child from outside (a talk or a station opens): a stopped child
## raises no more dust and stands straight.
func set_moving(moving: bool) -> void:
	set_process(moving)
	if not moving and _dust:
		_dust.emitting = false
		_body.rotation.x = 0.0
		_body.rotation.z = 0.0


func _start_jump() -> void:
	_airborne = true
	_vertical_speed = JUMP_SPEED
	_squash_to(JUMP_STRETCH, 0.3)
	var air_time := 2.0 * JUMP_SPEED / GRAVITY
	var body := _body as AnimatedModel
	if body:
		body.play_once("jump", "idle", JUMP_ANIMATION_LENGTH / air_time)
	Sfx.play(self, "jump", 0.08)  # a light hop (a little different each time)
	jumped.emit()


func _land(ground: float) -> void:
	_airborne = false
	_vertical_speed = 0.0
	global_position.y = ground
	Sfx.play(self, "land", 0.08)  # a soft thump on the sand
	_squash_to(LAND_SQUASH)
	_place_shadow()
	_on_wood = ground_kind() == "wood"
	if not _on_wood:
		_puff.restart()
	landed.emit()
	if _jump_buffer > 0.0:  # TALON was tapped just before landing
		_jump_buffer = 0.0
		_jump_queued = true


## Counts toward the next footstep at `per_second` steps a second and plays it: a light
## knock on the wooden dock, a soft crunch on sand and grass.
func _footsteps(delta: float, per_second: float) -> void:
	_step_phase += delta * per_second
	if _step_phase < 1.0:
		return
	_step_phase = fmod(_step_phase, 1.0)
	_steps += 1
	var kind := ground_kind()
	_on_wood = kind == "wood"
	Sfx.play(self, "step_%s_%d" % [kind, 1 + _steps % 2], 0.1)


## "wood" on the dock, "sand" anywhere else (sand and grass), under the child now.
func ground_kind() -> String:
	if not is_inside_tree():
		return "sand"
	var from := global_position + Vector3(0, 2.0, 0)
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(from, global_position + Vector3(0, -1.0, 0), WalkInHouse.WALK_MASK))
	var node: Node = hit.get("collider")
	var body := node as CollisionObject3D
	if body and body.collision_layer & WalkInHouse.SOLID:
		return "wood"  # a house's floor or stairs
	while node:
		if node.name == &"Dock":
			return "wood"
		node = node.get_parent()
	return "sand"


func _animate(anim: String, anim_speed: float) -> void:
	var body := _body as AnimatedModel
	if body:
		body.play(anim, 0.2, anim_speed)


## Joystick up = away from the camera, right = camera right.
func _screen_to_world(direction: Vector2) -> Vector3:
	var forward := Vector3.FORWARD
	var right := Vector3.RIGHT
	if camera:
		forward = -camera.global_basis.z
		right = camera.global_basis.x
	forward = Vector3(forward.x, 0, forward.z).normalized()
	right = Vector3(right.x, 0, right.z).normalized()
	return right * direction.x - forward * direction.y


func _push_out_of_obstacles(point: Vector3) -> Vector3:
	for obstacle in obstacles:
		if not obstacle.is_visible_in_tree():
			continue  # decorations that are still locked do not block
		var centre := Vector2(obstacle.global_position.x, obstacle.global_position.z)
		var offset := Vector2(point.x, point.z) - centre
		var reach := float(obstacle.get_meta("block_radius")) + body_radius
		if offset.length() < reach:
			if offset == Vector2.ZERO:
				offset = Vector2.RIGHT
			var pushed := centre + offset.normalized() * reach
			point = Vector3(pushed.x, point.y, pushed.y)
	return point


## Height of walkable ground at the point, or NAN when it is sea or off the island.
## Five rays a little apart so the small gaps between dock planks do not count as sea.
## The ray under the child answers nearly every time, so the four side rays are cast only
## when it finds no walkable ground (1 ray a step instead of 5).
func _ground_height(point: Vector3) -> float:
	var space := get_world_3d().direct_space_state
	var best := NAN
	for offset in [Vector2.ZERO, Vector2(0.1, 0), Vector2(-0.1, 0), Vector2(0, 0.1), Vector2(0, -0.1)]:
		var x: float = point.x + offset.x
		var z: float = point.z + offset.y
		var hit := space.intersect_ray(  # the islands, and the floors and walls of houses (never a roof)
			PhysicsRayQueryParameters3D.create(Vector3(x, 20.0, z), Vector3(x, -5.0, z), WalkInHouse.WALK_MASK))
		if not hit.is_empty() and (is_nan(best) or hit.position.y > best):
			best = hit.position.y
		if offset == Vector2.ZERO and not is_nan(best) and best >= min_ground_height:
			return best
	if is_nan(best) or best < min_ground_height:
		return NAN
	return best
