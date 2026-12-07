class_name RunRoute
extends RefCounted
## The messenger's loop road round Isla Loro (Takbo and its Paligsahan, GDD §7.2), made
## with the island in tools/blender/make_models.py and saved to data/loro_route.json:
## a point every metre (x, height, z), each point's zone (village, coast, river, climb,
## peak, descent, falls) and the scenery spots (palms, villagers).
## The run screens keep their own straight "track" numbers (the child runs to -z from 0);
## this turns a track distance into a place on the road, round and round the loop.

const PATH := "res://data/loro_route.json"

var points: PackedVector3Array = PackedVector3Array()
var zones: PackedStringArray = PackedStringArray()
var spots: Array = []
var length := 0.0


static func load_default() -> RunRoute:
	var route := RunRoute.new()
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	if data is Dictionary:
		for p: Array in data.points:
			route.points.append(Vector3(p[0], p[1], p[2]))
		for z: String in data.zones:
			route.zones.append(z)
		route.spots = data.spots
	route.length = float(route.points.size())  # one point a metre, closed
	return route


## Track z (0 at the start, going negative ahead) to a distance along the loop.
func distance(track_z: float) -> float:
	return fposmod(-track_z, length) if length > 0.0 else 0.0


## The road's middle at a track z.
func point(track_z: float) -> Vector3:
	if points.is_empty():
		return Vector3(0, 0, track_z)
	var s := distance(track_z)
	var i := int(floor(s))
	var a := points[i % points.size()]
	var b := points[(i + 1) % points.size()]
	return a.lerp(b, s - i)


## Which way the road runs at a track z (flat, unit length), smoothed over a few metres.
func forward(track_z: float) -> Vector3:
	if points.is_empty():
		return Vector3.FORWARD
	var ahead := point(track_z - 3.0) - point(track_z + 3.0)
	ahead.y = 0.0
	return ahead.normalized() if ahead.length() > 0.01 else Vector3.FORWARD


## A place on the road: `side` metres to the right of the middle and `up` above it,
## facing along the road (the basis's -z is forward, as on the old straight track).
## `tilt`: lies along the slope (the stream), instead of standing upright.
func frame(track_z: float, side := 0.0, up := 0.0, tilt := false) -> Transform3D:
	var ahead := forward(track_z)
	var right := ahead.cross(Vector3.UP).normalized()
	var basis := Basis(right, Vector3.UP, -ahead)
	if tilt:
		var slope := (point(track_z - 1.0) - point(track_z + 1.0)).normalized()
		basis = Basis(right, (-slope).cross(right), -slope)
	return Transform3D(basis, point(track_z) + right * side + Vector3.UP * up)


func zone(track_z: float) -> String:
	if zones.is_empty():
		return ""
	return zones[int(distance(track_z)) % zones.size()]
