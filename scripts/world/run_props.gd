class_name RunProps
extends RefCounted
## The pieces of Isla Loro's running path (GDD §7.2, §12), built in code from flat-shaded
## low-poly shapes with plain colours, like the bangka (BoatModel): no textures and no
## Blender export. The path runs toward -z; every piece has its origin on the ground at
## the middle of the path.
##   gate     two bamboo posts and a crossbar with a sign board (the word is drawn in 2D)
##   stream   water across the whole path, with stones on its banks -> RAGASA (leap)
##   log      a log at head height on two forked posts               -> DAPA (duck)
##   coin     a gold coin on a lane (adds to the learner's coins, never scored)
##   parrot   the loro that flies ahead of the messenger

const BAMBOO := Color(0.8, 0.66, 0.36)
const BAMBOO_DARK := Color(0.6, 0.47, 0.24)
const BOARD := Color(0.79, 0.55, 0.29)
const WATER := Color(0.25, 0.6, 0.85)
const WATER_LIGHT := Color(0.6, 0.86, 0.95)
const STONE := Color(0.6, 0.6, 0.58)
const BARK := Color(0.45, 0.3, 0.17)
const BARK_END := Color(0.78, 0.62, 0.4)
const GOLD := Color(1.0, 0.78, 0.16)
const GOLD_DARK := Color(0.86, 0.58, 0.08)
const GOLD_LIGHT := Color(1.0, 0.93, 0.55)
const PARROT_GREEN := Color(0.2, 0.68, 0.3)
const PARROT_RED := Color(0.86, 0.22, 0.2)
const PARROT_BLUE := Color(0.2, 0.42, 0.85)
const BEAK := Color(0.98, 0.8, 0.25)

const PATH_HALF := 3.0      ## half the path's width
const GATE_HEIGHT := 3.3
const SIGN_AT := Vector3(0, 2.75, 0)  ## the middle of the gate's board, where the word sign hangs
const LOG_HEIGHT := 1.35    ## the log's middle: a standing child hits it, a ducking child passes
const STREAM_DEPTH := 1.8   ## along the path
const OBSTACLE_GAP := 2.0   ## the stream or log lies this far past the gate
const COIN_HEIGHT := 0.8    ## the coin's middle above the path (a running child runs through it)


static func flat(colour: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = colour
	return Toon.shade(mat)


static func _piece(mesh: Mesh, colour: Color, at: Vector3, parent: Node3D) -> MeshInstance3D:
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = flat(colour)
	m.position = at
	parent.add_child(m)
	return m


static func _pole(radius: float, height: float) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.top_radius = radius
	c.bottom_radius = radius * 1.1
	c.height = height
	c.radial_segments = 6
	c.rings = 1
	return c


static func _box(size: Vector3) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = size
	return b


static func _ball(radius: float, segments := 8) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = radius
	s.height = radius * 2
	s.radial_segments = segments
	s.rings = maxi(segments / 2, 3)
	return s


## The gate across the path: bamboo posts, a crossbar and the sign board with `word`
## painted on it (the screen draws the 2D sign with the glow over it while the gate waits).
static func gate(word: String = "") -> Node3D:
	var g := Node3D.new()
	g.name = "Gate"
	for side: float in [-1.0, 1.0]:
		var x := (PATH_HALF + 0.3) * side
		_piece(_pole(0.14, GATE_HEIGHT), BAMBOO, Vector3(x, GATE_HEIGHT / 2, 0), g)
		for ring_y: float in [0.8, 1.7, 2.6]:  # bamboo joints
			_piece(_pole(0.16, 0.06), BAMBOO_DARK, Vector3(x, ring_y, 0), g)
	var bar := _piece(_pole(0.11, PATH_HALF * 2 + 1.2), BAMBOO, Vector3(0, GATE_HEIGHT - 0.15, 0), g)
	bar.rotation_degrees.z = 90
	for side: float in [-0.7, 0.7]:  # ropes holding the board
		_piece(_box(Vector3(0.04, 0.4, 0.04)), BAMBOO_DARK, Vector3(side, GATE_HEIGHT - 0.4, 0), g)
	_piece(_box(Vector3(1.7, 0.7, 0.1)), BOARD, Vector3(0, SIGN_AT.y, 0), g)
	var painted := Label3D.new()
	painted.name = "Word"
	painted.text = word
	painted.font_size = 64
	painted.pixel_size = 0.005
	painted.modulate = Color("3b2412")
	painted.outline_size = 0
	painted.position = Vector3(0, SIGN_AT.y, 0.06)
	painted.double_sided = false
	g.add_child(painted)
	return g


## Water across the path just past the gate, a little sunk, with stones on its banks.
static func stream() -> Node3D:
	var s := Node3D.new()
	s.name = "Stream"
	_piece(_box(Vector3(PATH_HALF * 2 + 3.0, 0.06, STREAM_DEPTH)), WATER, Vector3(0, 0.02, 0), s)
	for i in 4:  # light ripples
		_piece(_box(Vector3(0.9, 0.07, 0.08)), WATER_LIGHT, Vector3(-2.4 + i * 1.6, 0.03, -0.3 + (i % 2) * 0.5), s)
	for side: float in [-1.0, 1.0]:
		for i in 5:
			var stone := _piece(_ball(0.22 + 0.05 * (i % 2), 6), STONE,
					Vector3(-3.4 + i * 1.7, 0.08, side * (STREAM_DEPTH / 2 + 0.12)), s)
			stone.scale = Vector3(1.3, 0.6, 1.0)
	return s


## A log at head height on two forked posts across the path, just past the gate.
static func fallen_log() -> Node3D:
	var l := Node3D.new()
	l.name = "Log"
	var trunk := _piece(_pole(0.28, PATH_HALF * 2 + 1.0), BARK, Vector3(0, LOG_HEIGHT, 0), l)
	trunk.rotation_degrees.z = 90
	for side: float in [-1.0, 1.0]:
		var end := _piece(_pole(0.24, 0.04), BARK_END, Vector3((PATH_HALF + 0.52) * side, LOG_HEIGHT, 0), l)
		end.rotation_degrees.z = 90
		var x := (PATH_HALF + 0.25) * side
		_piece(_pole(0.1, LOG_HEIGHT), BARK, Vector3(x, LOG_HEIGHT / 2 - 0.1, 0), l)
		for lean: float in [-1.0, 1.0]:  # the fork the log rests in
			var prong := _piece(_pole(0.06, 0.6), BARK, Vector3(x + 0.12 * lean, LOG_HEIGHT - 0.05, 0), l)
			prong.rotation_degrees.z = -25.0 * lean
	return l


## The stream (r form) or the log (d form) for RunLook.obstacle_for.
static func obstacle(kind: String) -> Node3D:
	return stream() if kind == RunLook.STREAM else fallen_log()


## A gold coin standing on its edge, floating over a lane (the screen spins it). Its
## "Coin" child turns; the root stays on the road.
static func coin() -> Node3D:
	var c := Node3D.new()
	c.name = "Coin"
	var spin := Node3D.new()
	spin.name = "Spin"
	spin.position = Vector3(0, COIN_HEIGHT, 0)
	c.add_child(spin)
	var disc := _piece(_pole(0.46, 0.12), GOLD_DARK, Vector3.ZERO, spin)  # the rim
	disc.rotation_degrees.x = 90
	(disc.mesh as CylinderMesh).bottom_radius = 0.46
	(disc.mesh as CylinderMesh).radial_segments = 16
	for side: float in [-1.0, 1.0]:  # the raised face on both sides, with a shiny bar
		var face := _piece(_pole(0.36, 0.02), GOLD, Vector3(0, 0, 0.06 * side), spin)
		face.rotation_degrees.x = 90
		(face.mesh as CylinderMesh).bottom_radius = 0.36
		(face.mesh as CylinderMesh).radial_segments = 16
		_piece(_box(Vector3(0.1, 0.4, 0.02)), GOLD_LIGHT, Vector3(0, 0, 0.075 * side), spin)
	return c


## The loro (assets/models/parrot.glb, made in Blender): flaps by its own "fly" animation.
## Faces +z.
static func parrot() -> Node3D:
	var p: Node3D = preload("res://scenes/world/props/parrot.tscn").instantiate()
	p.name = "Parrot"
	return p
