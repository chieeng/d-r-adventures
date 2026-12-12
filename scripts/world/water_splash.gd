class_name WaterSplash
extends Node3D
## A splash on the water, built in code (no textures, no particles shader, so it runs the
## same on the phone's Compatibility renderer): white drops leap up and fall back, two
## foam rings spread out and fade, and a foam spot flashes in the middle. It frees itself
## when done. Used by the fishing screens (FishingScreen.splash) where the hook drops in,
## where the fish is pulled, and where Aling Nena's fish lands.

const TIME := 0.9            ## the whole splash, in seconds
const DROP_TIME := 0.55      ## one drop's leap up and back down
const DROPS := 10
const DROP_COLOUR := Color(0.95, 0.99, 1.0)
const FOAM_COLOUR := Color(1.0, 1.0, 1.0, 0.8)
const SPOT_COLOUR := Color(1.0, 1.0, 1.0, 0.55)
const WATER_Y := 0.04        ## just over the sea (and over the fish shadow)

var size := 1.0  ## 1 = a fish's splash; smaller for the hook, bigger for a thrown fish


## Puts a splash on the water at `at` (a global point; its height is ignored) under `parent`.
static func make(parent: Node, at: Vector3, splash_size := 1.0) -> WaterSplash:
	var s := WaterSplash.new()
	s.name = "WaterSplash"
	s.size = splash_size
	parent.add_child(s)
	s.global_position = Vector3(at.x, WATER_Y, at.z)
	return s


func _ready() -> void:
	_foam_spot()
	_ring(0.0, 1.2)
	_ring(0.12, 1.8)
	var rng := RandomNumberGenerator.new()
	for i in roundi(DROPS * clampf(size, 0.6, 1.6)):
		_drop(rng, TAU * (i + rng.randf_range(-0.3, 0.3)) / roundi(DROPS * clampf(size, 0.6, 1.6)))
	get_tree().create_timer(TIME).timeout.connect(queue_free)


static func _foam(colour: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = colour
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	return mat


## A ring of foam that spreads from the middle to `reach` metres (times size) and fades.
func _ring(delay: float, reach: float) -> void:
	var torus := TorusMesh.new()
	torus.inner_radius = 0.82
	torus.outer_radius = 1.0
	torus.rings = 24
	torus.ring_segments = 4
	var ring := MeshInstance3D.new()
	ring.name = "Ring"
	ring.mesh = torus
	ring.material_override = _foam(FOAM_COLOUR)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.scale = Vector3(0.25, 0.04, 0.25) * size
	add_child(ring)
	var end := reach * size
	var tween := create_tween().set_parallel()
	tween.tween_property(ring, "scale", Vector3(end, 0.04, end), TIME - delay).set_delay(delay) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(ring.material_override, "albedo_color:a", 0.0, TIME - delay).set_delay(delay) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## A white flash of foam in the middle, where the thing hit the water.
func _foam_spot() -> void:
	var disc := CylinderMesh.new()
	disc.top_radius = 0.6
	disc.bottom_radius = 0.6
	disc.height = 0.02
	disc.radial_segments = 16
	disc.rings = 1
	var spot := MeshInstance3D.new()
	spot.name = "Foam"
	spot.mesh = disc
	spot.material_override = _foam(SPOT_COLOUR)
	spot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	spot.scale = Vector3.ONE * 0.4 * size
	add_child(spot)
	var tween := create_tween().set_parallel()
	tween.tween_property(spot, "scale", Vector3(1.0, 1.0, 1.0) * size, TIME * 0.6) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(spot.material_override, "albedo_color:a", 0.0, TIME * 0.6)


## One drop that leaps out along `angle` (around the middle) and falls back to the water.
func _drop(rng: RandomNumberGenerator, angle: float) -> void:
	var ball := SphereMesh.new()
	ball.radius = rng.randf_range(0.09, 0.15) * sqrt(size)
	ball.height = ball.radius * 2
	ball.radial_segments = 6
	ball.rings = 3
	var drop := MeshInstance3D.new()
	drop.name = "Drop"
	drop.mesh = ball
	drop.material_override = _foam(DROP_COLOUR)
	drop.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(drop)
	var out := Vector3(cos(angle), 0, sin(angle)) * rng.randf_range(0.7, 1.4) * size
	var up := rng.randf_range(1.0, 1.8) * size
	var time := DROP_TIME * rng.randf_range(0.85, 1.15)
	var tween := create_tween()
	tween.tween_method(func(t: float) -> void:
		drop.position = out * t + Vector3.UP * (4.0 * up * t * (1.0 - t))  # up and back down
		drop.scale = Vector3.ONE * (1.0 - 0.6 * t), 0.0, 1.0, time)
	tween.tween_callback(drop.hide)
