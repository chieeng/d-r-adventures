"""Generate the low-poly models for D-R Adventure (Proposal: tech stack; SDD 2: tools/blender).

Rules from the documents: low-poly, NO textures, one light in the game, soft discs instead of
real-time shadows (the discs are made in Godot, not here).

Colour comes from per-corner vertex colours (not textures): a model can shade from dark to
light, vary plank by plank, and so on, while using a single flat material. This also keeps each
model to one or two draw calls.

Run from the project folder (a-igame-dev):
    blender --background --factory-startup --python tools/blender/make_models.py -- assets/models

Blender is Z-up and faces -Y; the glTF exporter turns this into Godot's Y-up, facing +Z.
Every model is rebuilt from code with fixed random seeds, so re-running gives the same files.
"""

import math
import os
import random
import sys

import bmesh
import bpy
from mathutils import Euler, Matrix, Vector

# ---------------------------------------------------------------- palette (sRGB)
SAND = (0.95, 0.87, 0.66)
SAND_WET = (0.80, 0.69, 0.49)
SAND_DEEP = (0.55, 0.62, 0.55)
GRASS = (0.47, 0.73, 0.36)
GRASS_DARK = (0.36, 0.62, 0.29)
GRASS_LIGHT = (0.58, 0.80, 0.41)
GRASS_DRY = (0.66, 0.74, 0.40)
SOIL = (0.48, 0.38, 0.24)
SHALLOW_LIGHT = (0.62, 0.91, 0.87)
SHALLOW_MID = (0.33, 0.77, 0.81)
SEA = (0.13, 0.50, 0.72)  # same as assets/materials/sea.tres so the edge blends in
WOOD = (0.58, 0.41, 0.24)
WOOD_DARK = (0.36, 0.24, 0.14)
WOOD_WET = (0.27, 0.29, 0.21)
BAMBOO_A = (0.85, 0.72, 0.46)
BAMBOO_B = (0.74, 0.60, 0.36)
BAMBOO_GREEN = (0.74, 0.70, 0.38)
BAMBOO_NODE = (0.55, 0.49, 0.25)
NIPA_A = (0.83, 0.69, 0.41)
NIPA_B = (0.70, 0.55, 0.30)
NIPA_EDGE = (0.55, 0.42, 0.22)
ROCK_LOW = (0.42, 0.42, 0.45)
ROCK_HIGH = (0.68, 0.67, 0.66)
MOSS = (0.45, 0.56, 0.34)
TRUNK_LOW = (0.50, 0.37, 0.24)
TRUNK_HIGH = (0.68, 0.53, 0.35)
FROND_BASE = (0.17, 0.47, 0.22)
FROND_TIP = (0.47, 0.73, 0.31)
COCONUT = (0.42, 0.28, 0.14)
COCONUT_GREEN = (0.45, 0.55, 0.20)
SKIN = (0.78, 0.56, 0.41)
SKIN_SHADE = (0.66, 0.46, 0.33)
HAIR = (0.13, 0.09, 0.07)
EYE = (0.08, 0.06, 0.05)
MOUTH = (0.48, 0.22, 0.19)
SHORTS = (0.27, 0.28, 0.34)
SLIPPER = (0.20, 0.20, 0.22)
STRAW = (0.86, 0.74, 0.47)
STRAW_DARK = (0.66, 0.53, 0.30)


def mix(a, b, t):
    t = max(0.0, min(1.0, t))
    return tuple(a[i] + (b[i] - a[i]) * t for i in range(3))


def tint(c, k):
    return tuple(max(0.0, min(1.0, x * k)) for x in c)


def shade_z(low, high, z0, z1):
    """Colour that goes from `low` at height z0 to `high` at z1."""
    return lambda co, n: mix(low, high, (co.z - z0) / (z1 - z0))


# ---------------------------------------------------------------- materials
# One flat material whose base colour is the vertex colour. "two" is double-sided (leaves,
# water); "shirt" is recoloured per person in Godot.
KINDS = {"flat": False, "two": True, "shirt": False}


def material(kind):
    name = "VertexColour_" + kind
    mat = bpy.data.materials.get(name)
    if mat:
        return mat
    mat = bpy.data.materials.new(name)
    mat.use_backface_culling = not KINDS[kind]
    if mat.node_tree is None:
        mat.use_nodes = True
    nodes, links = mat.node_tree.nodes, mat.node_tree.links
    bsdf = next(n for n in nodes if n.type == "BSDF_PRINCIPLED")
    vc = nodes.new("ShaderNodeVertexColor")
    vc.layer_name = "Color"
    links.new(vc.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = 1.0
    bsdf.inputs["Metallic"].default_value = 0.0
    return mat


def clear_scene():
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for mesh in list(bpy.data.meshes):
        bpy.data.meshes.remove(mesh)


class Part:
    """Collects many primitives into one mesh with per-corner colours (few draw calls).

    `color` is an sRGB tuple or a function (position, face_normal) -> sRGB tuple.
    `jitter` varies the brightness of each face a little, for a hand-made look."""

    def __init__(self, name, seed=1):
        self.name = name
        self.bm = bmesh.new()
        self.col = self.bm.loops.layers.float_color.new("Color")
        self.kinds = []
        self.rng = random.Random(seed)

    def _place(self, verts, color, loc, rot, scale, jitter, kind):
        m = (Matrix.Translation(loc) @ Euler(rot).to_matrix().to_4x4()
             @ Matrix.Diagonal((scale[0], scale[1], scale[2], 1.0)))
        bmesh.ops.transform(self.bm, matrix=m, verts=verts)
        self.paint(verts, color, jitter, kind)
        return verts

    def paint(self, verts, color, jitter=0.0, kind="flat"):
        if kind not in self.kinds:
            self.kinds.append(kind)
        slot = self.kinds.index(kind)
        for f in {f for v in verts for f in v.link_faces}:
            f.material_index = slot
            f.smooth = False
            f.normal_update()
            k = 1.0 + self.rng.uniform(-jitter, jitter)
            for loop in f.loops:
                rgb = color(loop.vert.co, f.normal) if callable(color) else color
                # Stored as sRGB on purpose: the exporter copies the numbers as they are and
                # Godot reads glTF vertex colours as sRGB, so the game shows the palette exactly.
                loop[self.col] = tint(rgb, k) + (1.0,)

    def cone(self, color, segments, r1, r2, depth, loc=(0, 0, 0), rot=(0, 0, 0),
             scale=(1, 1, 1), jitter=0.0, kind="flat"):
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, cap_tris=False, segments=segments,
                                    radius1=r1, radius2=r2, depth=depth)
        return self._place(res["verts"], color, loc, rot, scale, jitter, kind)

    def box(self, color, size, loc=(0, 0, 0), rot=(0, 0, 0), jitter=0.0, kind="flat"):
        res = bmesh.ops.create_cube(self.bm, size=1.0)
        return self._place(res["verts"], color, loc, rot, size, jitter, kind)

    def ico(self, color, radius, loc=(0, 0, 0), scale=(1, 1, 1), sub=1, jitter=0.0, kind="flat"):
        res = bmesh.ops.create_icosphere(self.bm, subdivisions=sub, radius=radius)
        return self._place(res["verts"], color, loc, (0, 0, 0), scale, jitter, kind)

    def sphere(self, color, radius, u=8, v=6, loc=(0, 0, 0), scale=(1, 1, 1), jitter=0.0,
               kind="flat"):
        res = bmesh.ops.create_uvsphere(self.bm, u_segments=u, v_segments=v, radius=radius)
        return self._place(res["verts"], color, loc, (0, 0, 0), scale, jitter, kind)

    def rod(self, color, a, b, r, segments=6, jitter=0.0, kind="flat"):
        """A thin cylinder from point a to point b (poles, ropes, pipes)."""
        a, b = Vector(a), Vector(b)
        d = b - a
        res = bmesh.ops.create_cone(self.bm, cap_ends=True, cap_tris=False, segments=segments,
                                    radius1=r, radius2=r, depth=d.length)
        rot = Vector((0, 0, 1)).rotation_difference(d).to_euler()
        return self._place(res["verts"], color, (a + b) / 2, rot, (1, 1, 1), jitter, kind)

    def poly(self, color, points, faces, loc=(0, 0, 0), rot=(0, 0, 0), jitter=0.0, kind="flat"):
        verts = [self.bm.verts.new(p) for p in points]
        for f in faces:
            self.bm.faces.new([verts[i] for i in f])
        return self._place(verts, color, loc, rot, (1, 1, 1), jitter, kind)

    def finish(self):
        mesh = bpy.data.meshes.new(self.name)
        self.bm.normal_update()
        self.bm.to_mesh(mesh)
        self.bm.free()
        attr = mesh.color_attributes.get("Color")
        if attr is not None:
            mesh.color_attributes.active_color = attr
            mesh.color_attributes.render_color_index = mesh.color_attributes.active_color_index
        for kind in self.kinds:
            mesh.materials.append(material(kind))
        obj = bpy.data.objects.new(self.name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        return obj


def export(out_dir, file_name):
    path = os.path.join(out_dir, file_name + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB",
                              export_vertex_color="NAME", export_vertex_color_name="Color")
    print("wrote", path)


# ---------------------------------------------------------------- island

def polar(r, a, z):
    return (r * math.cos(a), r * math.sin(a), z)


def disc(p, color, n, radius_fn, z, fracs=(1.0, 0.82, 0.6, 0.35), kind="flat", jitter=0.0):
    """Flat wavy-edged disc made of rings (so colours can change from edge to centre)."""
    pts, faces = [], []
    for fr in fracs:
        for i in range(n):
            a = i * 2 * math.pi / n
            pts.append(polar(radius_fn(a) * fr, a, z))
    pts.append((0.0, 0.0, z))
    centre = len(pts) - 1
    for ring in range(len(fracs) - 1):
        o, q = ring * n, (ring + 1) * n
        for i in range(n):
            j = (i + 1) % n
            faces.append([o + i, o + j, q + j, q + i])
    o = (len(fracs) - 1) * n
    for i in range(n):
        faces.append([o + i, o + (i + 1) % n, centre])
    p.poly(color, pts, faces, kind=kind, jitter=jitter)


def skirt(p, color, n, r_top, r_bottom, z_top, z_bottom, jitter=0.0):
    """Sloped sides between a top edge and a wider bottom edge."""
    pts = [polar(r_top(i * 2 * math.pi / n), i * 2 * math.pi / n, z_top) for i in range(n)]
    pts += [polar(r_bottom(i * 2 * math.pi / n), i * 2 * math.pi / n, z_bottom) for i in range(n)]
    faces = [[n + i, n + (i + 1) % n, (i + 1) % n, i] for i in range(n)]
    p.poly(color, pts, faces, jitter=jitter)


def build_island():
    """Isla Tahanan ground: shallows, sand ring and grass top (heights match the scene layout)."""
    n = 32
    sand_r = lambda a: 13.0 + 0.7 * math.sin(3 * a + 1.0) + 0.4 * math.sin(5 * a)
    grass_r = lambda a: 10.0 + 0.6 * math.sin(2 * a + 2.0) + 0.3 * math.sin(7 * a)
    shallow_r = lambda a: 19.0 + 0.8 * math.sin(4 * a + 0.5)

    def radial(co):
        a = math.atan2(co.y, co.x)
        return math.hypot(co.x, co.y), a

    def shallow_col(co, nrm):
        d, a = radial(co)
        t = (d - sand_r(a)) / (shallow_r(a) - sand_r(a))
        return mix(SHALLOW_LIGHT, SHALLOW_MID, t * 1.6) if t < 0.6 else mix(SHALLOW_MID, SEA, (t - 0.6) / 0.4)

    def sand_top(co, nrm):
        d, a = radial(co)
        return mix(SAND, SAND_WET, (d / sand_r(a) - 0.8) / 0.2)

    def grass_top(co, nrm):
        d, a = radial(co)
        noise = math.sin(co.x * 0.45) + math.sin(co.y * 0.37 + 1.3) + math.sin((co.x + co.y) * 0.21)
        base = mix(GRASS_DARK, GRASS_LIGHT, (noise + 3.0) / 6.0)
        return mix(base, GRASS_DRY, (d / grass_r(a) - 0.85) / 0.15)

    p = Part("Island", seed=3)
    disc(p, shallow_col, n, shallow_r, -0.05, fracs=(1.0, 0.9, 0.8, 0.7), kind="two")
    disc(p, sand_top, n, sand_r, 1.0, jitter=0.02)
    skirt(p, shade_z(SAND_DEEP, SAND_WET, -0.6, 1.0), n, sand_r, lambda a: sand_r(a) + 2.0, 1.0, -0.6)
    disc(p, grass_top, n, grass_r, 1.25, jitter=0.03)
    skirt(p, shade_z(SOIL, GRASS_DARK, 0.95, 1.25), n, grass_r, lambda a: grass_r(a) + 0.6, 1.25, 0.95)
    p.finish()


# ---------------------------------------------------------------- buildings and vessels

def build_hut():
    """Bahay kubo on stilts: slatted bamboo walls, layered nipa roof. Origin at the ground,
    door facing the camera (-Y in Blender)."""
    p = Part("Hut", seed=5)
    for x in (-1.1, 1.1):
        for y in (-1.1, 1.1):
            p.cone(shade_z(WOOD_WET, WOOD_DARK, 0.0, 0.6), 6, 0.1, 0.1, 1.0, loc=(x, y, 0.5))
            p.box(WOOD_DARK, (0.14, 0.14, 1.5), loc=(x * 1.09, y * 1.09, 1.9), jitter=0.04)
    p.box(WOOD_DARK, (2.7, 2.7, 0.2), loc=(0, 0, 1.1), jitter=0.05)
    # Walls of vertical bamboo slats, alternating two shades.
    for i in range(10):
        c = BAMBOO_A if i % 2 == 0 else BAMBOO_B
        o = -1.08 + i * 0.24
        p.box(c, (0.24, 0.08, 1.4), loc=(o, -1.16, 1.9), jitter=0.04)
        p.box(c, (0.24, 0.08, 1.4), loc=(o, 1.16, 1.9), jitter=0.04)
        p.box(c, (0.08, 0.24, 1.4), loc=(-1.16, o, 1.9), jitter=0.04)
        p.box(c, (0.08, 0.24, 1.4), loc=(1.16, o, 1.9), jitter=0.04)
    for z in (1.25, 2.55):  # sill and top plate
        for y in (-1.22, 1.22):
            p.box(WOOD_DARK, (2.5, 0.06, 0.1), loc=(0, y, z))
        for x in (-1.22, 1.22):
            p.box(WOOD_DARK, (0.06, 2.5, 0.1), loc=(x, 0, z))
    # Layered nipa roof: three tiers, each darker at its lower edge.
    tiers = ((2.45, 1.55, 0.6, 2.95, NIPA_A), (1.7, 0.85, 0.55, 3.45, NIPA_B), (1.0, 0.0, 0.8, 3.95, NIPA_A))
    for r1, r2, depth, z, c in tiers:
        p.cone(shade_z(NIPA_EDGE, c, z - depth / 2, z), 4, r1, r2, depth, loc=(0, 0, z),
               rot=(0, 0, math.pi / 4), jitter=0.03)
    p.cone(WOOD_DARK, 4, 0.14, 0.0, 0.3, loc=(0, 0, 4.45), rot=(0, 0, math.pi / 4))
    # Door, windows with sills, steps.
    p.box(WOOD_DARK, (0.7, 0.06, 1.1), loc=(0, -1.23, 1.75))
    p.box(WOOD, (0.82, 0.08, 0.08), loc=(0, -1.24, 2.33))
    p.box(WOOD_DARK, (0.5, 0.06, 0.45), loc=(-0.75, -1.23, 2.1))
    p.box(WOOD, (0.6, 0.12, 0.06), loc=(-0.75, -1.26, 1.85))
    p.box(WOOD_DARK, (0.06, 0.6, 0.5), loc=(1.23, 0, 2.0))
    p.box(WOOD, (0.12, 0.7, 0.06), loc=(1.26, 0, 1.73))
    p.box(WOOD, (0.8, 0.5, 0.15), loc=(0, -1.75, 0.35), jitter=0.05)
    p.box(WOOD, (0.8, 0.5, 0.15), loc=(0, -1.5, 0.75), jitter=0.05)
    p.finish()


def build_dock():
    """Plank dock from the shore (x = 0) out to sea (x = 8); top of the boards at 1.04.
    Each plank has its own shade; posts are dark and wet below the water line."""
    p = Part("Dock", seed=7)
    rng = random.Random(8)
    for i in range(9):
        p.box(tint(WOOD, rng.uniform(0.85, 1.12)), (0.85, 2.2, 0.12), loc=(0.45 + i * 0.89, 0, 0.98),
              jitter=0.02)
    for y in (-0.9, 0.9):
        p.box(WOOD_DARK, (8.0, 0.15, 0.15), loc=(4.0, y, 0.85))
    for x in (2.5, 5.2, 7.85):
        for y in (-1.05, 1.05):
            p.cone(shade_z(WOOD_WET, WOOD_DARK, -0.1, 0.4), 6, 0.12, 0.12, 1.9, loc=(x, y, 0.1))
            p.cone(WOOD_DARK, 6, 0.14, 0.13, 0.08, loc=(x, y, 0.75))  # rope band
    p.finish()


def build_raft():
    """Five-log bamboo raft with nodes on each pole, lashed cross-poles and a paddle.
    Origin at the water line."""
    p = Part("Raft", seed=9)
    rng = random.Random(10)
    along_x = (0, math.pi / 2, 0)
    for i in range(5):
        y = -0.9 + i * 0.45
        c = tint(BAMBOO_GREEN, rng.uniform(0.9, 1.08))
        for s in range(3):
            p.cone(c, 7, 0.24, 0.24, 0.94, loc=(-1.0 + s * 1.0, y, 0.1), rot=along_x, jitter=0.03)
        for s in range(2):
            p.cone(BAMBOO_NODE, 7, 0.255, 0.255, 0.06, loc=(-0.5 + s * 1.0, y, 0.1), rot=along_x)
    for x in (-1.0, 1.0):
        p.cone(WOOD_DARK, 6, 0.1, 0.1, 2.3, loc=(x, 0, 0.38), rot=(math.pi / 2, 0, 0))
    # Paddle lying across the raft.
    p.box(WOOD, (1.4, 0.06, 0.05), loc=(0.1, 0.25, 0.4), rot=(0, 0, 0.5))
    p.box(WOOD, (0.4, 0.2, 0.03), loc=(0.82, 0.63, 0.4), rot=(0, 0, 0.5))
    p.finish()


# ---------------------------------------------------------------- plants, rocks

def build_palm():
    """Leaning coconut palm with a ringed trunk and serrated fronds. Origin at the ground."""
    p = Part("Palm", seed=12)
    seg = 0.6
    for i in range(6):
        r = 0.22 - i * 0.016
        x = 0.02 * i * i
        z = seg / 2 + i * seg
        p.cone(shade_z(TRUNK_LOW, TRUNK_HIGH, z - seg / 2, z + seg / 2), 6, r, r - 0.016, seg,
               loc=(x, 0, z))
    top = (0.5, 0.0, 3.6)
    p.ico(FROND_BASE, 0.28, loc=top, jitter=0.05)
    length = 2.4
    steps = 8
    for k in range(8):
        pts, faces = [], []
        for s in range(steps + 1):
            t = s / steps
            x, z = t * length, 0.35 * t - 1.15 * t * t
            w = 0.42 * math.sin(math.pi * min(t * 1.1, 1.0)) ** 0.7 * (1.0 if s % 2 else 0.62) + 0.02
            pts += [(x, w, z), (x, 0.0, z + 0.07 * (1 - t)), (x, -w, z)]
        for s in range(steps):
            a = s * 3
            faces.append([a, a + 3, a + 4, a + 1])
            faces.append([a + 1, a + 4, a + 5, a + 2])
        ang = k * 2 * math.pi / 8 + 0.3
        tilt = 0.15 if k % 2 else -0.1
        p.poly(lambda co, n: mix(FROND_BASE, FROND_TIP,
                                 math.dist((co.x, co.y, co.z), top) / length),
               pts, faces, loc=top, rot=(tilt, 0, ang), jitter=0.05, kind="two")
    for (dx, dy), c in zip(((0.18, 0.1), (-0.12, 0.16), (0.02, -0.18)), (COCONUT, COCONUT_GREEN, COCONUT)):
        p.ico(c, 0.15, loc=(top[0] + dx, dy, top[2] - 0.3), jitter=0.06)
    p.finish()


def build_rock():
    """Rounded, uneven shore rock: dark at the base, lighter on top with a little moss."""
    random.seed(11)
    p = Part("Rock", seed=13)

    def rock_col(co, n):
        c = mix(ROCK_LOW, ROCK_HIGH, (co.z + 0.25) / 0.75)
        return mix(c, MOSS, 0.35) if n.z > 0.75 else c

    verts = p.ico(ROCK_HIGH, 0.8, sub=1)
    for v in verts:
        v.co *= random.uniform(0.82, 1.12)
    bmesh.ops.transform(p.bm, matrix=Matrix.Diagonal((1.0, 1.0, 0.62, 1.0)) @ Matrix.Translation((0, 0, 0.25)),
                        verts=verts)
    p.paint(verts, rock_col, jitter=0.06)
    p.finish()


# ---------------------------------------------------------------- people

def build_person():
    """One body for every person (child, Mang Ambo, villagers). Origin at the feet, facing -Y.
    The shirt is its own object ("Shirt"), shaded white-to-grey, so Godot can give each person a
    shirt colour that keeps the shading."""
    body = Part("Body", seed=21)
    skin = shade_z(SKIN_SHADE, SKIN, 0.0, 1.0)
    for x in (-0.11, 0.11):
        body.cone(skin, 6, 0.09, 0.08, 0.55, loc=(x, 0, 0.3))
        body.box(SLIPPER, (0.14, 0.24, 0.08), loc=(x, -0.04, 0.04))
        body.cone(skin, 6, 0.065, 0.06, 0.42, loc=(x * 3.0, 0, 0.9))
        body.ico(SKIN, 0.07, loc=(x * 3.0, 0, 0.66))
    body.cone(shade_z(tint(SHORTS, 0.8), SHORTS, 0.55, 0.8), 8, 0.24, 0.22, 0.25, loc=(0, 0, 0.68))
    body.sphere(shade_z(SKIN_SHADE, SKIN, 1.2, 1.55), 0.25, loc=(0, 0, 1.45))
    body.sphere(HAIR, 0.265, loc=(0, 0.05, 1.53), scale=(1, 1, 0.8))
    for x in (-0.09, 0.09):
        body.ico(EYE, 0.035, loc=(x, -0.235, 1.46))
    body.box(MOUTH, (0.08, 0.02, 0.025), loc=(0, -0.245, 1.36))
    body.finish()

    shirt = Part("Shirt", seed=22)
    white = shade_z((0.80, 0.80, 0.80), (1.0, 1.0, 1.0), 0.8, 1.3)
    shirt.cone(white, 8, 0.27, 0.23, 0.5, loc=(0, 0, 1.05), kind="shirt")
    for x in (-0.33, 0.33):
        shirt.cone(white, 6, 0.085, 0.08, 0.22, loc=(x, 0, 1.18), kind="shirt")
    shirt.finish()


def build_salakot():
    """Woven salakot hat for Mang Ambo. Origin where the brim sits on the head."""
    p = Part("Salakot", seed=31)
    p.cone(lambda co, n: STRAW_DARK if n.z < 0 else mix(STRAW_DARK, STRAW, co.z / 0.2), 12, 0.46, 0.04,
           0.26, loc=(0, 0, 0.13), jitter=0.05)
    p.cone(STRAW_DARK, 12, 0.47, 0.47, 0.03, loc=(0, 0, 0.0))
    p.ico(WOOD_DARK, 0.05, loc=(0, 0, 0.27))
    p.finish()


# ---------------------------------------------------------------- home-island decorations
# GDD 9.1 / SRS REQ-103: eight decorations, unlocked at 5, 12, 22, 35, 50, 70, 95 and 125 bituin.
# They are only shown: nothing to plant, water, feed or tend.

TERRACOTTA = (0.74, 0.40, 0.26)
FLOWERS = ((0.95, 0.45, 0.60), (0.98, 0.85, 0.25), (0.92, 0.30, 0.25))
SOIL_DARK = (0.30, 0.21, 0.13)
PECHAY = (0.56, 0.81, 0.38)
TOMATO = (0.88, 0.22, 0.15)
EGGPLANT = (0.40, 0.20, 0.45)
CONCRETE = (0.62, 0.62, 0.60)
METAL = (0.28, 0.40, 0.36)
WATER = (0.38, 0.72, 0.86)
BANANA_TRUNK = (0.50, 0.56, 0.30)
BANANA_LEAF = (0.30, 0.62, 0.24)
BANANA_LEAF_TIP = (0.55, 0.80, 0.32)
BANANA_FRUIT = (0.72, 0.78, 0.26)
BANANA_HEART = (0.45, 0.15, 0.25)
ROPE = (0.76, 0.66, 0.46)
STRIPES = ((0.85, 0.25, 0.25), (0.95, 0.90, 0.80), (0.25, 0.45, 0.75))
NET = (0.32, 0.40, 0.32)
FLOAT_ORANGE = (0.95, 0.55, 0.15)
FLOAT_WHITE = (0.95, 0.95, 0.92)
HEN_COLOURS = ((0.95, 0.93, 0.88), (0.62, 0.36, 0.18), (0.32, 0.23, 0.17))
COMB = (0.85, 0.15, 0.15)
BEAK = (0.95, 0.72, 0.20)
BANDERITAS = ((0.90, 0.20, 0.20), (0.98, 0.85, 0.20), (0.20, 0.45, 0.85), (0.25, 0.70, 0.35),
              (0.97, 0.97, 0.95))


def build_flower_pots():
    """5 bituin: three clay pots of flowers in a row. Origin at the ground."""
    p = Part("FlowerPots", seed=41)
    for i, x in enumerate((-0.4, 0.0, 0.4)):
        p.cone(shade_z(tint(TERRACOTTA, 0.8), TERRACOTTA, 0.0, 0.26), 8, 0.13, 0.17, 0.26, loc=(x, 0, 0.13))
        p.cone(TERRACOTTA, 8, 0.19, 0.19, 0.05, loc=(x, 0, 0.25))
        p.ico(GRASS_DARK, 0.16, loc=(x, 0, 0.38), jitter=0.08)
        for k in range(3):
            a = k * 2.1 + i
            p.ico(FLOWERS[i], 0.05, loc=(x + 0.09 * math.cos(a), 0.09 * math.sin(a), 0.48 + 0.02 * k))
    p.finish()


def build_vegetable_garden():
    """12 bituin: fenced raised bed with rows of pechay, kamatis and talong (3.0 x 2.4 m)."""
    p = Part("VegetableGarden", seed=42)
    p.box(shade_z(SOIL_DARK, SOIL, 0.0, 0.18), (3.0, 2.4, 0.18), loc=(0, 0, 0.09))
    for y in (-1.2, 1.2):
        p.box(WOOD, (3.1, 0.08, 0.24), loc=(0, y, 0.12), jitter=0.05)
    for x in (-1.5, 1.5):
        p.box(WOOD, (0.08, 2.4, 0.24), loc=(x, 0, 0.12), jitter=0.05)
    for y in (-0.75, 0.0, 0.75):
        p.box(SOIL_DARK, (2.7, 0.42, 0.08), loc=(0, y, 0.2), jitter=0.03)
    for i in range(6):  # pechay
        x = -1.1 + i * 0.44
        p.ico(PECHAY, 0.15, loc=(x, -0.75, 0.3), scale=(1, 1, 0.7), jitter=0.06)
        p.ico(tint(PECHAY, 1.15), 0.08, loc=(x, -0.75, 0.37))
    for i in range(4):  # kamatis
        x = -1.0 + i * 0.67
        p.rod(WOOD, (x + 0.12, 0, 0.2), (x + 0.12, 0, 0.9), 0.015)
        p.ico(GRASS_DARK, 0.2, loc=(x, 0, 0.55), scale=(1, 1, 1.3), jitter=0.06)
        for k in range(3):
            a = k * 2.2 + i
            p.ico(TOMATO, 0.06, loc=(x + 0.16 * math.cos(a), 0.16 * math.sin(a), 0.45 + 0.06 * k))
    for i in range(4):  # talong
        x = -1.0 + i * 0.67
        p.ico(GRASS_DARK, 0.2, loc=(x, 0.75, 0.45), jitter=0.06)
        for k in (-1, 1):
            p.ico(EGGPLANT, 0.06, loc=(x + 0.14 * k, 0.62, 0.33), scale=(1, 1, 2.2))
    # Bamboo fence with an opening at the front.
    fence = []
    for i in range(7):
        fence.append((-1.6 + i * 0.533, 1.3))
        fence.append((-1.6, -1.3 + i * 0.433))
        fence.append((1.6, -1.3 + i * 0.433))
    for i in range(3):
        fence += [(-1.6 + i * 0.4, -1.3), (1.6 - i * 0.4, -1.3)]
    for x, y in set(fence):
        p.rod(BAMBOO_A, (x, y, 0.0), (x, y, 0.55), 0.03)
    for z in (0.25, 0.5):
        p.rod(BAMBOO_B, (-1.6, 1.3, z), (1.6, 1.3, z), 0.025)
        p.rod(BAMBOO_B, (-1.6, -1.3, z), (-1.6, 1.3, z), 0.025)
        p.rod(BAMBOO_B, (1.6, -1.3, z), (1.6, 1.3, z), 0.025)
        p.rod(BAMBOO_B, (-1.6, -1.3, z), (-0.8, -1.3, z), 0.025)
        p.rod(BAMBOO_B, (0.8, -1.3, z), (1.6, -1.3, z), 0.025)
    p.finish()


def build_water_pump():
    """22 bituin: poso (hand pump) with a basin and a bamboo pipe that runs 1.75 m toward -X,
    over the garden fence, ending in a trickle of water. Origin at the pump base."""
    p = Part("WaterPump", seed=43)
    p.box(CONCRETE, (0.7, 0.7, 0.2), loc=(0, 0, 0.1), jitter=0.04)
    p.cone(shade_z(tint(METAL, 0.8), METAL, 0.2, 1.0), 8, 0.09, 0.08, 0.8, loc=(0, 0, 0.6))
    p.ico(METAL, 0.11, loc=(0, 0, 1.0))
    p.rod(METAL, (0.05, 0, 0.95), (0.55, 0, 1.15), 0.03)
    p.rod(METAL, (0, -0.05, 0.75), (0, -0.3, 0.72), 0.035)
    p.box(CONCRETE, (0.5, 0.4, 0.22), loc=(0, -0.45, 0.11), jitter=0.04)
    p.box(WATER, (0.42, 0.32, 0.02), loc=(0, -0.45, 0.21))
    # Bamboo pipe from the basin to the garden, on two forked supports.
    p.rod(BAMBOO_GREEN, (-0.25, -0.45, 0.65), (-1.75, -0.45, 0.65), 0.05, segments=7)
    p.rod(BAMBOO_GREEN, (-0.2, -0.45, 0.2), (-0.25, -0.45, 0.65), 0.05, segments=7)
    for x in (-0.8, -1.4):
        p.rod(WOOD_DARK, (x, -0.45, 0.0), (x, -0.45, 0.55), 0.03)
        p.rod(WOOD_DARK, (x, -0.45, 0.5), (x - 0.08, -0.45, 0.68), 0.02)
        p.rod(WOOD_DARK, (x, -0.45, 0.5), (x + 0.08, -0.45, 0.68), 0.02)
    p.rod(WATER, (-1.75, -0.45, 0.6), (-1.75, -0.45, 0.2), 0.02)
    p.finish()


def build_banana_trees():
    """35 bituin: two banana plants, the taller one with a bunch and a purple heart."""
    p = Part("BananaTrees", seed=44)
    for (bx, by, h, s, bunch) in ((0.0, 0.0, 1.7, 1.0, True), (0.75, 0.5, 1.3, 0.8, False)):
        p.cone(shade_z(tint(BANANA_TRUNK, 0.8), BANANA_TRUNK, 0.0, h), 7, 0.15 * s, 0.1 * s, h,
               loc=(bx, by, h / 2))
        top = (bx, by, h)
        length = 1.3 * s
        for k in range(6):
            pts, faces = [], []
            steps = 5
            for i in range(steps + 1):
                t = i / steps
                x, z = t * length, 0.5 * t - 0.9 * t * t
                w = 0.32 * s * math.sin(math.pi * min(t * 1.15, 1.0)) ** 0.6 + 0.01
                pts += [(x, w, z), (x, 0.0, z + 0.03), (x, -w, z)]
            for i in range(steps):
                a = i * 3
                faces += [[a, a + 3, a + 4, a + 1], [a + 1, a + 4, a + 5, a + 2]]
            p.poly(lambda co, n, top=top, length=length: mix(BANANA_LEAF, BANANA_LEAF_TIP,
                                                              math.dist((co.x, co.y, co.z), top) / length),
                   pts, faces, loc=top, rot=(0, -0.4, k * math.pi / 3 + bx), jitter=0.05, kind="two")
        if bunch:
            for k in range(8):
                a = k * math.pi / 4
                p.ico(BANANA_FRUIT, 0.05, loc=(bx + 0.28 + 0.07 * math.cos(a), by + 0.07 * math.sin(a),
                                                h - 0.25 - 0.03 * (k % 3)), scale=(1, 1, 1.8))
            p.rod(BANANA_TRUNK, (bx + 0.1, by, h - 0.05), (bx + 0.28, by, h - 0.2), 0.02)
            p.cone(BANANA_HEART, 6, 0.07, 0.0, 0.18, loc=(bx + 0.28, by, h - 0.5), rot=(math.pi, 0, 0))
    p.finish()


def build_hammock():
    """50 bituin: striped duyan between two posts. Origin at the ground, centre of the hammock."""
    p = Part("Hammock", seed=45)
    for x in (-1.5, 1.5):
        p.cone(shade_z(WOOD_WET, WOOD_DARK, 0.0, 0.5), 6, 0.08, 0.07, 1.6, loc=(x, 0, 0.8))
        p.ico(WOOD_DARK, 0.09, loc=(x, 0, 1.6))
    seg, half = 10, 1.1
    sag = lambda x: 0.95 - 0.45 * (1 - (x / half) ** 2)
    for i in range(seg):
        x0, x1 = -half + i * 2 * half / seg, -half + (i + 1) * 2 * half / seg
        pts = []
        for x in (x0, x1):
            z = sag(x)
            pts += [(x, -0.4, z), (x, 0.0, z - 0.08), (x, 0.4, z)]
        p.poly(STRIPES[i % 3], pts, [[0, 3, 4, 1], [1, 4, 5, 2]], kind="two")
    for sx in (-1, 1):
        for y in (-0.35, 0.0, 0.35):
            p.rod(ROPE, (sx * 1.5, 0, 1.35), (sx * half, y, sag(half) - 0.02), 0.012, segments=4)
    p.finish()


def build_net_rack():
    """70 bituin: fishing nets drying over a bamboo pole on two A-frames, with floats, and a basket."""
    p = Part("NetRack", seed=46)
    for x in (-1.2, 1.2):
        p.rod(WOOD_DARK, (x, -0.45, 0.0), (x, 0.0, 1.5), 0.05)
        p.rod(WOOD_DARK, (x, 0.45, 0.0), (x, 0.0, 1.5), 0.05)
    p.rod(BAMBOO_GREEN, (-1.35, 0, 1.5), (1.35, 0, 1.5), 0.05, segments=7)
    cols = 8
    for side in (-1, 1):
        pts, faces = [], []
        for i in range(cols + 1):
            x = -1.1 + i * 2.2 / cols
            wave = 0.06 * math.sin(i * 1.7)
            pts += [(x, 0.02 * side, 1.48), (x, side * (0.22 + wave), 0.95), (x, side * (0.34 + wave), 0.4)]
        for i in range(cols):
            a = i * 3
            faces += [[a, a + 3, a + 4, a + 1], [a + 1, a + 4, a + 5, a + 2]]
        p.poly(NET, pts, faces, jitter=0.08, kind="two")
        for i in range(0, cols + 1, 2):
            x = -1.1 + i * 2.2 / cols
            p.ico(FLOAT_ORANGE if (i // 2) % 2 == 0 else FLOAT_WHITE, 0.06,
                  loc=(x, side * (0.36 + 0.06 * math.sin(i * 1.7)), 0.38))
    p.cone(shade_z(tint(BAMBOO_B, 0.8), BAMBOO_B, 0.0, 0.3), 9, 0.22, 0.28, 0.3, loc=(0.9, -0.85, 0.15),
           jitter=0.05)
    p.finish()


def hen(p, x, y, angle, colour):
    f = (math.cos(angle), math.sin(angle))
    p.ico(colour, 0.14, loc=(x, y, 0.2), scale=(1.2, 1.0, 1.0), jitter=0.04)
    hx, hy = x + f[0] * 0.17, y + f[1] * 0.17
    p.ico(colour, 0.07, loc=(hx, hy, 0.33))
    p.box(COMB, (0.03, 0.06, 0.05), loc=(hx, hy, 0.41), rot=(0, 0, angle))
    p.cone(BEAK, 4, 0.025, 0.0, 0.06, loc=(hx + f[0] * 0.08, hy + f[1] * 0.08, 0.32),
           rot=(0, math.pi / 2, angle))
    p.cone(tint(colour, 0.8), 5, 0.06, 0.0, 0.14, loc=(x - f[0] * 0.15, y - f[1] * 0.15, 0.3),
           rot=(-f[1] * 0.6, f[0] * 0.6, 0))
    for k in (-1, 1):
        lx, ly = x - f[1] * 0.05 * k, y + f[0] * 0.05 * k
        p.rod(BEAK, (lx, ly, 0.0), (lx, ly, 0.1), 0.012, segments=4)


def build_chicken_coop():
    """95 bituin: small bamboo coop on stilts with a ramp, and three hens."""
    p = Part("ChickenCoop", seed=47)
    for x in (-0.5, 0.5):
        for y in (-0.35, 0.35):
            p.cone(WOOD_DARK, 6, 0.05, 0.05, 0.35, loc=(x, y, 0.175))
    p.box(BAMBOO_B, (1.2, 0.9, 0.7), loc=(0, 0, 0.7), jitter=0.04)
    for i in range(6):
        p.box(BAMBOO_A if i % 2 else BAMBOO_B, (0.2, 0.04, 0.7), loc=(-0.5 + i * 0.2, -0.46, 0.7), jitter=0.03)
    p.box(WOOD_DARK, (0.3, 0.04, 0.35), loc=(0.3, -0.49, 0.6))
    for s in (-1, 1):
        p.box(shade_z(NIPA_EDGE, NIPA_A, 0.95, 1.3), (1.45, 0.62, 0.06), loc=(0, s * 0.25, 1.16),
              rot=(s * 0.6, 0, 0), jitter=0.03)
    p.rod(WOOD_DARK, (-0.72, 0, 1.33), (0.72, 0, 1.33), 0.04)
    p.box(WOOD, (0.25, 0.7, 0.04), loc=(0.3, -0.75, 0.2), rot=(-0.57, 0, 0))
    for (x, y, a), c in zip(((0.95, -0.6, math.pi + 0.3), (-0.8, -0.75, 0.4), (0.15, -1.3, -1.2)), HEN_COLOURS):
        hen(p, x, y, a, c)
    p.finish()


def sag_points(a, b, sag, n):
    a, b = Vector(a), Vector(b)
    return [a.lerp(b, i / n) - Vector((0, 0, sag * 4 * (i / n) * (1 - i / n))) for i in range(n + 1)]


def flag_string(p, a, b, sag, rng):
    """A string of banderitas: rope sagging from a to b with small triangle flags."""
    pts = sag_points(a, b, sag, 8)
    for i in range(8):
        p.rod(ROPE, pts[i], pts[i + 1], 0.01, segments=4)
    length = (Vector(b) - Vector(a)).length
    count = max(3, int(length / 0.32))
    u = (Vector(b) - Vector(a)).normalized()
    full = sag_points(a, b, sag, count + 1)[1:-1]
    for i, c in enumerate(full):
        col = BANDERITAS[rng.randrange(len(BANDERITAS))]
        tri = [c - u * 0.09, c + u * 0.09, c + Vector((0, 0, -0.2))]
        p.poly(col, [tuple(v) for v in tri], [[0, 1, 2]], kind="two")


def build_kubo_upgrade():
    """125 bituin: side porch with railing, roof and steps on the hut's +X side, and banderitas
    strung from two bamboo poles to the roof. Origin = the hut's origin."""
    p = Part("KuboUpgrade", seed=48)
    rng = random.Random(49)
    p.box(WOOD, (1.25, 2.6, 0.16), loc=(1.975, 0, 1.12), jitter=0.04)
    for y in (-1.15, 1.15):
        p.cone(shade_z(WOOD_WET, WOOD_DARK, 0.0, 0.6), 6, 0.09, 0.09, 1.05, loc=(2.5, y, 0.52))
        p.cone(WOOD_DARK, 6, 0.06, 0.06, 1.15, loc=(2.55, y, 1.78))
    for y in (-0.4, 0.4):
        p.rod(WOOD_DARK, (2.55, y, 1.2), (2.55, y, 1.65), 0.035)
    p.rod(WOOD_DARK, (1.6, 1.25, 1.2), (1.6, 1.25, 1.65), 0.035)
    p.rod(BAMBOO_A, (2.55, -1.2, 1.65), (2.55, 1.2, 1.65), 0.035)
    p.rod(BAMBOO_A, (1.35, 1.25, 1.65), (2.55, 1.25, 1.65), 0.035)
    p.box(shade_z(NIPA_EDGE, NIPA_A, 2.3, 2.6), (1.5, 2.9, 0.08), loc=(2.05, 0, 2.5), rot=(0, 0.32, 0), jitter=0.03)
    p.box(WOOD, (0.6, 0.35, 0.12), loc=(2.0, -1.5, 0.8), jitter=0.05)
    p.box(WOOD, (0.6, 0.35, 0.12), loc=(2.0, -1.82, 0.4), jitter=0.05)
    left, right = (-2.5, -3.4, 3.0), (2.9, -3.4, 3.0)
    for x, y, z in (left, right):
        p.rod(BAMBOO_GREEN, (x, y, 0.0), (x, y, z), 0.05, segments=7)
    corner_l, corner_r = (-1.73, -1.73, 2.68), (1.73, -1.73, 2.68)
    flag_string(p, left, corner_l, 0.25, rng)
    flag_string(p, corner_l, corner_r, 0.15, rng)
    flag_string(p, corner_r, right, 0.25, rng)
    p.finish()


MODELS = [
    ("island_home", build_island),
    ("hut", build_hut),
    ("dock", build_dock),
    ("raft", build_raft),
    ("palm_tree", build_palm),
    ("rock", build_rock),
    ("person", build_person),
    ("hat_salakot", build_salakot),
    ("deco_flower_pots", build_flower_pots),
    ("deco_vegetable_garden", build_vegetable_garden),
    ("deco_water_pump", build_water_pump),
    ("deco_banana_trees", build_banana_trees),
    ("deco_hammock", build_hammock),
    ("deco_net_rack", build_net_rack),
    ("deco_chicken_coop", build_chicken_coop),
    ("deco_kubo_upgrade", build_kubo_upgrade),
]


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out_dir = os.path.abspath(argv[0] if argv else "assets/models")
    os.makedirs(out_dir, exist_ok=True)
    for file_name, build in MODELS:
        clear_scene()
        for mat in list(bpy.data.materials):
            bpy.data.materials.remove(mat)
        build()
        export(out_dir, file_name)


main()
