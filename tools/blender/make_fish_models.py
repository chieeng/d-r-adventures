"""Builds the Pampang fishing models in Blender and exports them as .glb files
into assets/models/: the four fish (fish_open, fish_shut, fish_plain,
fish_spiny), Mang Tibo and the fishing rod.

These are the team's models from the earlier build (chieeng/d-r-adventures-old,
tools/blender/make_models.py, commit ce7679d), copied unchanged except that only
these models are made. They use one flat-colour material per part (no
textures) instead of the vertex colours of make_models.py, so they are kept in
their own script rather than mixed into it.

Run from the project folder with Blender 5.3 (Blender does not need to be open):

    blender --background --factory-startup --python tools/blender/make_fish_models.py

Then open the project in Godot once so it imports the new files.

Directions: Blender uses Z as "up". Characters are built facing -Y, which
becomes "toward the camera" in the game. Fish are built with the head at +X.
The exporter turns everything to Godot's Y-up.
"""
import math
import os
import random

import bpy
from mathutils import Vector

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "assets", "models")
random.seed(7)
_materials = {}

SKIN = "d99a6c"
HAIR = "2b1d14"
INK = "3b2412"
BAMBOO = "d9b85a"
WOOD = "b9783f"
WOOD_DARK = "8a5a2b"


# ------------------------------------------------------------- helpers

def hex_rgb(code):
    """'c98b4b' -> linear RGB tuple (Blender colours are linear)."""
    def lin(c):
        c = c / 255.0
        return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
    return tuple(lin(int(code[i:i + 2], 16)) for i in (0, 2, 4))


def mat(name, code, glow=0.0):
    """A flat-colour material (made once, then reused)."""
    if name in _materials:
        return _materials[name]
    rgb = hex_rgb(code)
    m = bpy.data.materials.new(name)
    m.diffuse_color = (*rgb, 1.0)
    try:
        m.use_nodes = True
        bsdf = m.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Base Color"].default_value = (*rgb, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.85
        if glow > 0.0:
            bsdf.inputs["Emission Color"].default_value = (*rgb, 1.0)
            bsdf.inputs["Emission Strength"].default_value = glow
    except Exception as error:  # keep going with the plain colour
        print("material nodes not set:", error)
    _materials[name] = m
    return m


def paint(obj, name, code, glow=0.0):
    obj.data.materials.clear()
    obj.data.materials.append(mat(name, code, glow))
    return obj


def smooth(obj):
    for p in obj.data.polygons:
        p.use_smooth = True
    return obj


def clear_scene():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete()
    for mesh in list(bpy.data.meshes):
        bpy.data.meshes.remove(mesh)


def box(size, loc, name, code, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.object
    o.scale = size
    return paint(o, name, code)


def cyl(radius, depth, loc, name, code, verts=8, rot=(0, 0, 0), top=None, round_look=False):
    if top is None:
        bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth, location=loc, rotation=rot)
    else:
        bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=radius, radius2=top, depth=depth, location=loc, rotation=rot)
    o = paint(bpy.context.object, name, code)
    if round_look:
        smooth(o)
    return o


def ball(radius, loc, name, code, scale=(1, 1, 1), segments=12, rings=8):
    """A smooth round shape (used for characters and fish)."""
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=rings, radius=radius, location=loc)
    o = bpy.context.object
    o.scale = scale
    return smooth(paint(o, name, code))


def chunk(radius, loc, name, code, scale=(1, 1, 1), subdiv=1, wobble=0.0):
    """A chunky shape with flat faces (used for scenery)."""
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=subdiv, radius=radius, location=loc)
    o = bpy.context.object
    o.scale = scale
    if wobble > 0.0:
        for v in o.data.vertices:
            v.co += Vector((random.uniform(-1, 1), random.uniform(-1, 1), random.uniform(-1, 1))) * wobble
    return paint(o, name, code)


def limb(p1, p2, r1, r2, name, code, verts=8):
    """A rounded stick from point p1 to point p2 (arms, legs, trunks, poles)."""
    p1, p2 = Vector(p1), Vector(p2)
    d = p2 - p1
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2, depth=d.length, location=(p1 + p2) / 2)
    o = bpy.context.object
    o.rotation_euler = d.to_track_quat("Z", "Y").to_euler()
    return smooth(paint(o, name, code))


def sheet(points, name, code):
    """A flat shape through the given points, visible from both sides
    (fins, tails, sails, leaves)."""
    mesh = bpy.data.meshes.new(name)
    n = len(points)
    mesh.from_pydata([Vector(p) for p in points], [], [list(range(n)), list(range(n - 1, -1, -1))])
    mesh.update()
    o = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(o)
    return paint(o, name, code)


def taper(obj, fn):
    """Squeezes a shape along its X axis: fn(x) gives the width at x,
    where x runs from -1 (back) to 1 (front)."""
    for v in obj.data.vertices:
        k = fn(v.co.x)
        v.co.y *= k
        v.co.z *= k


def export(name):
    """Exports everything in the scene as one model and empties the scene."""
    os.makedirs(OUT, exist_ok=True)
    bpy.ops.object.select_all(action="SELECT")
    bpy.context.view_layer.objects.active = bpy.context.selected_objects[0]
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    path = os.path.join(OUT, name + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_apply=True)
    tris = sum(len(p.vertices) - 2 for o in bpy.context.scene.objects if o.type == "MESH" for p in o.data.polygons)
    print(f"MODEL {name}: {tris} triangles")
    clear_scene()


# ------------------------------------------------------------ characters

def face(z, y, spread=0.1, eye=0.042):
    """Eyes with a white glint, pink cheeks and a small smile on a head
    whose front is at -y."""
    for side in (-1, 1):
        ball(eye, (side * spread, -y, z + 0.02), "eye", "1c130d", scale=(1, 0.6, 1.25), segments=8, rings=6)
        ball(eye * 0.35, (side * spread + 0.012, -y - 0.022, z + 0.045), "glint", "ffffff", segments=6, rings=4)
        ball(0.05, (side * (spread + 0.075), -y + 0.03, z - 0.07), "cheek", "f08a7a", scale=(1, 0.35, 0.7), segments=8, rings=6)
    ball(0.045, (0, -y - 0.012, z - 0.095), "mouth", "8a2f2a", scale=(1.0, 0.35, 0.55), segments=8, rings=6)


def rod():
    """The fishing rod. Its origin is at the hands so it can swing."""
    limb((0, 0, 0), (0, -0.25, 0.2), 0.05, 0.045, "cork", "c9a06a")
    limb((0, -0.25, 0.2), (0, -1.4, 1.2), 0.04, 0.018, "rod", "5a3a1e")
    cyl(0.07, 0.05, (0.05, -0.22, 0.14), "reel", "9aa7b0", verts=10, rot=(0, math.pi / 2, 0), round_look=True)
    ball(0.04, (0, -1.4, 1.2), "rod_tip", "e8443a", segments=6, rings=4)
    export("rod")


def adult(name, shirt, pants, sash, skin, hat, moustache=False, hair=None, wave=True, apron=None, bun=False):
    """A grown-up villager. `shirt`, `pants`, `sash`, `skin`, `hair` and
    `apron` are colour codes; `hat` is "salakot", "buntal" (flat straw hat),
    "bandana" or None."""
    for side in (-1, 1):
        ball(0.11, (side * 0.14, -0.05, 0.05), "slipper_" + name, "4a3a2a", scale=(1.0, 1.7, 0.5))
        limb((side * 0.14, 0, 0.06), (side * 0.14, 0, 0.8), 0.1, 0.12, "pants_" + name, pants)
    ball(0.33, (0, 0, 1.12), "shirt_" + name, shirt, scale=(1.0, 0.85, 1.15), segments=14, rings=10)
    cyl(0.33, 0.14, (0, 0, 0.84), "sash_" + name, sash, verts=14, round_look=True)
    if apron:
        ball(0.3, (0, -0.1, 1.0), "apron_" + name, apron, scale=(0.8, 0.75, 1.0), segments=12, rings=8)
    cyl(0.11, 0.1, (0, 0, 1.45), "skin_" + name, skin, verts=10, round_look=True)
    # Left arm down. Right arm raised to wave, or down too.
    ball(0.12, (-0.3, 0, 1.36), "shirt_" + name, shirt)
    limb((-0.31, 0, 1.34), (-0.4, -0.06, 0.9), 0.08, 0.07, "skin_" + name, skin)
    ball(0.08, (-0.4, -0.06, 0.88), "skin_" + name, skin, segments=8, rings=6)
    ball(0.12, (0.3, 0, 1.36), "shirt_" + name, shirt)
    if wave:
        limb((0.31, 0, 1.36), (0.56, -0.1, 1.74), 0.08, 0.07, "skin_" + name, skin)
        ball(0.085, (0.57, -0.1, 1.77), "skin_" + name, skin, segments=8, rings=6)
    else:
        limb((0.31, 0, 1.34), (0.4, -0.06, 0.9), 0.08, 0.07, "skin_" + name, skin)
        ball(0.08, (0.4, -0.06, 0.88), "skin_" + name, skin, segments=8, rings=6)
    # Head.
    ball(0.27, (0, 0, 1.72), "skin_" + name, skin, segments=16, rings=10)
    for side in (-1, 1):
        ball(0.06, (side * 0.265, 0.01, 1.7), "skin_" + name, skin, segments=8, rings=6)
    face(1.71, 0.25, spread=0.1, eye=0.036)
    if hair:
        ball(0.285, (0, 0.04, 1.77), "hair_" + name, hair, scale=(1.0, 1.0, 0.85), segments=16, rings=10)
    if bun:
        ball(0.13, (0, 0.2, 1.98), "hair_" + name, hair)
    if not hair:
        for side in (-1, 1):
            ball(0.11, (side * 0.2, 0.08, 1.74), "grey", "d8d4cc", scale=(0.7, 1.2, 1.1), segments=8, rings=6)
    if moustache:
        for side in (-1, 1):
            ball(0.08, (side * 0.075, -0.262, 1.62), "grey", "d8d4cc", scale=(1.15, 0.4, 0.5), segments=8, rings=6)
    if hat == "salakot":
        # Worn on the head, tipped back a little.
        cyl(0.56, 0.28, (0, 0.06, 2.02), "salakot", "e6bd5e", verts=16, top=0.04, rot=(math.radians(-14), 0, 0), round_look=True)
        cyl(0.575, 0.035, (0, 0.03, 1.9), "salakot_rim", "b98a3a", verts=16, rot=(math.radians(-14), 0, 0))
        ball(0.05, (0, 0.1, 2.17), "salakot_rim", "b98a3a", segments=6, rings=4)
    elif hat == "bandana":
        cyl(0.285, 0.09, (0, 0.02, 1.86), "bandana", "c8442f", verts=14, rot=(math.radians(-8), 0, 0), round_look=True)
        ball(0.07, (0.2, 0.2, 1.84), "bandana", "c8442f", scale=(1.2, 0.7, 0.9), segments=6, rings=4)
    elif hat == "buntal":
        cyl(0.48, 0.04, (0, 0.04, 1.93), "buntal", "f1e4c0", verts=16, rot=(math.radians(-10), 0, 0))
        cyl(0.26, 0.17, (0, 0.06, 2.02), "buntal", "f1e4c0", verts=14, top=0.24, rot=(math.radians(-10), 0, 0), round_look=True)
        cyl(0.265, 0.05, (0, 0.05, 1.97), "buntal_band", "c8442f", verts=14, rot=(math.radians(-10), 0, 0))
    export(name)


def mang_tibo():
    """Mang Tibo, the old fisherman at the dock (the shore station)."""
    adult("mang_tibo", "f6f1e1", "6b5338", "c8442f", "c98a5e", "salakot", moustache=True)


# ------------------------------------------------------------------ fish

def fish(name, body, belly, tail_kind):
    """A fish, head at +X. The TAIL is the lesson: its shape stands for the
    ending of the word the fish carries. The tail lies flat on the water so
    the camera, which looks down, sees its whole shape.

      "open"  : wide soft fan   -> word ends in a vowel, w or y   (r form)
      "shut"  : stiff narrow spike -> word ends in a consonant    (d form)
      "spiny" : fan with hard spines -> -ra, -ri, -raw, -ray      (d form)
      "plain" : small plain tail, shown when the help has faded
    """
    b = ball(1.0, (0, 0, 0), "fish_" + body, body, scale=(0.52, 0.2, 0.25), segments=16, rings=10)
    taper(b, lambda x: 1.0 if x > 0 else 1.0 - 0.6 * (-x) ** 1.6)
    be = ball(1.0, (0.04, 0, -0.05), "fish_belly_" + belly, belly, scale=(0.44, 0.185, 0.2), segments=14, rings=8)
    taper(be, lambda x: 1.0 if x > 0 else 1.0 - 0.6 * (-x) ** 1.6)
    # Eyes, top fin and side fins.
    for side in (-1, 1):
        ball(0.062, (0.3, side * 0.13, 0.07), "eye_white", "ffffff", segments=8, rings=6)
        ball(0.034, (0.325, side * 0.17, 0.08), "eye", "1c130d", segments=6, rings=4)
        sheet([(0.1, side * 0.17, -0.02), (-0.14, side * 0.36, -0.04), (-0.1, side * 0.16, -0.02)], "fin_" + body, body)
    sheet([(0.16, 0, 0.2), (-0.26, 0, 0.19), (-0.14, 0, 0.42), (0.02, 0, 0.36)], "fin_" + body, body)

    if tail_kind == "open":
        sheet([(-0.44, 0.05, 0), (-0.72, 0.5, 0), (-0.98, 0.5, 0), (-0.84, 0.17, 0), (-0.92, 0, 0),
               (-0.84, -0.17, 0), (-0.98, -0.5, 0), (-0.72, -0.5, 0), (-0.44, -0.05, 0)], "tail_soft", "ffd23f")
    elif tail_kind == "shut":
        limb((-0.42, 0, 0), (-1.05, 0, 0), 0.085, 0.02, "tail_hard", "1c2f52", verts=6)
        sheet([(-0.82, 0.02, 0), (-1.02, 0.15, 0), (-0.98, 0, 0), (-1.02, -0.15, 0), (-0.82, -0.02, 0)], "tail_hard", "1c2f52")
    elif tail_kind == "spiny":
        sheet([(-0.44, 0.05, 0), (-0.72, 0.5, 0), (-0.94, 0.46, 0), (-0.84, 0.17, 0), (-0.9, 0, 0),
               (-0.84, -0.17, 0), (-0.94, -0.46, 0), (-0.72, -0.5, 0), (-0.44, -0.05, 0)], "tail_spiny", "f08ad0")
        for y in (-0.36, -0.12, 0.12, 0.36):
            limb((-0.7, y, 0.02), (-1.16, y * 1.25, 0.02), 0.035, 0.0, "spine", INK, verts=5)
    else:
        sheet([(-0.44, 0.05, 0), (-0.7, 0.2, 0), (-0.8, 0, 0), (-0.7, -0.2, 0), (-0.44, -0.05, 0)], "tail_plain", "8f9aa3")
    export(name)


clear_scene()
rod()
mang_tibo()
fish("fish_open", "f47c5a", "ffd9b8", "open")
fish("fish_shut", "4f9de0", "cfe6f7", "shut")
fish("fish_plain", "b8c2ca", "e6ebee", "plain")
fish("fish_spiny", "9a6fd6", "e2d2f5", "spiny")
print("models written to", os.path.abspath(OUT))
