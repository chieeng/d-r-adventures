class_name Toon
extends RefCounted
## The game's soft cartoon shading for materials made in code, the same as the models'
## assets/materials/vertex_colour.tres: two soft light bands (lit and shade, the shade takes
## the sky's cool ambient colour), no shine, and a thin bright edge on the lit side.

const ROUGHNESS := 0.3  ## the width of the soft step between light and shade
const RIM := 0.25
const RIM_TINT := 0.6


static func shade(mat: BaseMaterial3D) -> BaseMaterial3D:
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	mat.roughness = ROUGHNESS
	mat.rim_enabled = true
	mat.rim = RIM
	mat.rim_tint = RIM_TINT
	return mat
