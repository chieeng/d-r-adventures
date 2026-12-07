"""Generate the low-poly models for D-R Adventure (Proposal: tech stack; SDD 2: tools/blender).

Rules from the documents: low-poly, NO textures, one light in the game, soft discs instead of
real-time shadows (the discs are made in Godot, not here).

Colour comes from per-corner vertex colours (not textures): a model can shade from dark to
light, vary plank by plank, and so on, while using a single flat material. This also keeps each
model to one or two draw calls.

Run from the project folder (a-igame-dev):
    blender --background --factory-startup --python tools/blender/make_models.py -- assets/models
Add model names after the folder to build only those (e.g. -- assets/models island_bukal).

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


# ---------------------------------------------------------------- Isla Tahanan, the home island
# The same flat middle as island_home (grass at 1.25, sand at 1.0, so every prop in
# home_island.tscn still stands on it), with ground of its own round it: a grassy hill behind
# the hut (north-west), a low rocky point with tide pools (south-west), a small sandy cove
# (south-east) and sand paths from the hut to Mang Ambo and the dock (east beach kept).
# Godot coordinates (x east, z south) turned into Blender's (x, -z) when the points are made.

TAHANAN_HILL = (-6.0, -14.0)
TAHANAN_HILL_R = 7.5
TAHANAN_HILL_H = 5.0
TAHANAN_HILL_DIR = math.radians(-112)     # the island grows this way for the hill
TAHANAN_POINT_DIR = math.radians(118)     # the rocky point
TAHANAN_COVE_DIR = math.radians(58)       # the cove
TAHANAN_POOLS = [(-7.6, 14.2, 0.9), (-8.9, 16.6, 0.65), (-6.4, 17.0, 0.55)]  # x, z, radius
TAHANAN_PATHS = [
    [(-4.0, -0.6), (-1.5, 1.4), (2.0, 2.4), (6.0, 2.4), (9.0, 2.2), (11.6, 2.0)],  # hut -> dock
    [(9.0, 2.2), (10.4, 3.9)],                                                # -> Mang Ambo
    [(-1.5, 1.4), (-2.2, 4.8), (-3.6, 8.6)],                                  # -> the rocky point
    [(0.0, 0.8), (0.4, -3.0)],                                                # -> the garden
]


def _ang_gap(a, b):
    return abs((a - b + math.pi) % (2 * math.pi) - math.pi)


def _lobe(a, centre, width):
    return math.exp(-(_ang_gap(a, centre) / width) ** 2)


def tahanan_radii(x, z):
    """(distance, grass edge, sand edge, point) for a point in Godot coordinates."""
    d = math.hypot(x, z)
    ab = math.atan2(-z, x)          # island_home's angle (Blender's frame)
    ag = math.atan2(z, x)
    grass = 10.0 + 0.6 * math.sin(2 * ab + 2.0) + 0.3 * math.sin(7 * ab)
    sand = 13.0 + 0.7 * math.sin(3 * ab + 1.0) + 0.4 * math.sin(5 * ab)
    hill = 7.0 * _lobe(ag, TAHANAN_HILL_DIR, 0.42)
    cove = 3.6 * _lobe(ag, TAHANAN_COVE_DIR, 0.26)
    grass += hill - cove * 0.8
    sand += hill + 0.6 * hill / 7.0 - cove
    point = 5.5 * _lobe(ag, TAHANAN_POINT_DIR, 0.2)
    return d, grass, sand, point


def tahanan_height(x, z):
    d, grass, sand, point = tahanan_radii(x, z)
    if d < grass:
        h = 1.25
    elif d < grass + 0.6:
        h = 1.25 - 0.25 * _smooth((d - grass) / 0.6)
    elif d < sand:
        h = 1.0
    else:
        h = 1.0 - 1.6 * _smooth((d - sand) / 2.4)
    if point > 0.3 and d > sand - 1.0:
        # The rock shelf: from the sand's height down to just over the water at the tip.
        t = (d - sand + 1.0) / (point + 1.0)
        shelf = 0.95 - 0.5 * _smooth(t) if t < 1.0 else 0.45 - 1.5 * _smooth((t - 1.0) * 2.5)
        shelf += 0.12 * math.sin(x * 1.7) * math.sin(z * 1.3)
        h = max(h, shelf)
        for px, pz, pr in TAHANAN_POOLS:
            dp = math.hypot(x - px, z - pz)
            if dp < pr + 0.3:
                h -= 0.3 * _smooth((pr + 0.3 - dp) / 0.5)
    hx, hz = TAHANAN_HILL
    e = math.hypot(x - hx, (z - hz) / 0.75) / TAHANAN_HILL_R
    if e < 1.0:
        h += TAHANAN_HILL_H * _smooth(1.0 - e) ** 1.2 * _smooth((grass + 0.3 - d) / 2.5)
    return h


def tahanan_on_point(x, z):
    d, grass, sand, point = tahanan_radii(x, z)
    return point > 0.3 and d > sand - 0.6 and tahanan_height(x, z) > -0.3


def build_island_tahanan():
    step = 0.6
    p = Part("Island", seed=21)
    xs = [-27.0 + i * step for i in range(int(54 / step) + 1)]
    zs = [-30.0 + i * step for i in range(int(56 / step) + 1)]
    index, pts = {}, []
    for j, z in enumerate(zs):
        for i, x in enumerate(xs):
            index[i, j] = len(pts)
            pts.append((x, -z, tahanan_height(x, z)))
    faces = []
    for j in range(len(zs) - 1):
        for i in range(len(xs) - 1):
            corners = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
            near = False
            for a, b in corners:
                d, grass, sand, point = tahanan_radii(xs[a], zs[b])
                if d < sand + max(point, 0.0) + 2.6:
                    near = True
            if not near:
                continue
            q = [index[c] for c in corners]
            if (i + j) % 2 == 0:
                faces += [[q[0], q[3], q[2]], [q[0], q[2], q[1]]]
            else:
                faces += [[q[0], q[3], q[1]], [q[1], q[3], q[2]]]

    def ground_col(co, nrm):
        x, z, h = co.x, -co.y, co.z
        d, grass, sand, point = tahanan_radii(x, z)
        if tahanan_on_point(x, z):
            rock = mix(ROCK_LOW, ROCK_HIGH, 0.35 + 0.3 * math.sin(x * 2.1 + z * 1.4))
            if h < 0.55:
                rock = mix(rock, WOOD_WET, 0.45)  # wet, weedy near the water
            if any(math.hypot(x - px, z - pz) < pr + 0.1 for px, pz, pr in TAHANAN_POOLS):
                rock = mix(WATER_DEEP, SEA, 0.4)  # the pools' floor
            return mix(SAND, rock, _smooth((d - sand + 0.6) / 1.2))
        if d > sand:
            return mix(SAND_WET, SAND_DEEP, (d - sand) / 2.4)
        if d > grass + 0.35:
            return mix(SAND, SAND_WET, (d - sand + 1.2) / 1.2)
        noise = math.sin(x * 0.45) + math.sin(z * 0.37 + 1.3) + math.sin((x + z) * 0.21)
        col = mix(GRASS_DARK, GRASS_LIGHT, (noise + 3.0) / 6.0)
        col = mix(col, GRASS_DRY, (d - grass + 1.5) / 1.5)
        hill = (h - 1.25) / TAHANAN_HILL_H
        if hill > 0.05:
            # Lighter towards the top so the hill reads as a hill from every side.
            col = mix(col, GRASS_LIGHT, hill * 0.8)
            if nrm.z < 0.8:
                col = mix(col, MOSS, (0.8 - nrm.z) * 1.5)
        for path in TAHANAN_PATHS:
            dp = _line_dist((x, z), path)
            if dp < 0.85:
                col = mix(col, PATH_COLOUR, _smooth((0.85 - dp) / 0.45))
        return col

    p.poly(ground_col, pts, faces, jitter=0.03)

    # Shallows following the new shore (lighter and wider in the cove).
    def shore_r(ag):
        x, z = math.cos(ag) * 12.0, math.sin(ag) * 12.0
        _, _, sand, point = tahanan_radii(x, z)
        return sand + max(point - 0.5, 0.0)

    def shallow_col(co, nrm):
        ag = math.atan2(-co.y, co.x)
        r = shore_r(ag)
        cove = _lobe(ag, TAHANAN_COVE_DIR, 0.3)
        t = max(0.0, (math.hypot(co.x, co.y) - r - 1.0 - 2.5 * cove) / 5.5)
        return mix(SHALLOW_LIGHT, SHALLOW_MID, t * 1.6) if t < 0.6 else mix(SHALLOW_MID, SEA, (t - 0.6) / 0.4)
    n = 72
    ring_pts = []
    for out in (7.0, 4.5, 2.0, 0.0, -3.0):
        for i in range(n):
            ag = i * 2 * math.pi / n
            r = shore_r(ag) + out
            ring_pts.append((r * math.cos(ag), -r * math.sin(ag), -0.05))
    ring_faces = []
    for ring in range(4):
        o, q = ring * n, (ring + 1) * n
        for i in range(n):
            k = (i + 1) % n
            ring_faces.append([o + i, o + k, q + k, q + i])
    p.poly(shallow_col, ring_pts, ring_faces, kind="two")

    # Rocks on the point and on the hill, a few bushes on the hill's slopes.
    rng = random.Random(8)
    rock_col = shade_z(ROCK_LOW, ROCK_HIGH, -0.2, 2.0)
    for k in range(16):
        ag = TAHANAN_POINT_DIR + rng.uniform(-0.28, 0.28)
        r = rng.uniform(12.5, 18.5)
        x, z = math.cos(ag) * r, math.sin(ag) * r
        if any(math.hypot(x - px, z - pz) < pr + 0.5 for px, pz, pr in TAHANAN_POOLS):
            continue
        if tahanan_height(x, z) < -0.2:
            continue
        size = rng.uniform(0.3, 0.75)
        p.ico(rock_col, size, loc=(x, -z, tahanan_height(x, z) + size * 0.15),
              scale=(1.0, rng.uniform(0.7, 1.0), rng.uniform(0.55, 0.8)), jitter=0.07)
    hx, hz = TAHANAN_HILL
    for k in range(9):
        ag = rng.uniform(0, 2 * math.pi)
        r = rng.uniform(1.0, 6.0)
        x, z = hx + math.cos(ag) * r, hz + math.sin(ag) * r * 0.75
        if math.hypot(x + 4.0, z + 3.0) < 5.5:
            continue  # keep clear of the hut
        size = rng.uniform(0.35, 0.7)
        p.ico(rock_col, size, loc=(x, -z, tahanan_height(x, z) + size * 0.1),
              scale=(1.0, 0.85, 0.7), jitter=0.07)
    bush_col = lambda co, nrm: mix(LEAF_DARK, LEAF_LIGHT, 0.3 + 0.5 * max(0.0, nrm.z))
    for k in range(12):
        ag = rng.uniform(0, 2 * math.pi)
        r = rng.uniform(2.0, 7.5)
        x, z = hx + math.cos(ag) * r, hz + math.sin(ag) * r * 0.75
        if math.hypot(x + 4.0, z + 3.0) < 6.0 or math.hypot(x - 0.6, z + 4.6) < 3.0:
            continue
        d, grass, sand, point = tahanan_radii(x, z)
        if d > grass - 0.5:
            continue
        size = rng.uniform(0.5, 0.9)
        y = tahanan_height(x, z)
        p.ico(bush_col, size, loc=(x, -z, y + size * 0.45), scale=(1.1, 1.0, 0.8), jitter=0.08)
        p.ico(bush_col, size * 0.7, loc=(x + 0.4, -z - 0.2, y + size * 0.7), scale=(1.0, 1.0, 0.8),
              jitter=0.08)
    p.finish()

    # Water in the tide pools (no collision in Godot: named Water).
    w = Part("Water", seed=22)
    for px, pz, pr in TAHANAN_POOLS:
        rim = min(tahanan_height(px + math.cos(a) * (pr + 0.4), pz + math.sin(a) * (pr + 0.4))
                  for a in [i * math.pi / 4 for i in range(8)])
        level = rim - 0.05
        ring = [(px, -pz, level)]
        for i in range(14):
            a = i * 2 * math.pi / 14
            r = pr * (1.0 + 0.12 * math.sin(3 * a + px))
            ring.append((px + r * math.cos(a), -(pz + r * math.sin(a)), level))
        w.poly(lambda co, nrm: mix(WATER_LIGHT, WATER_DEEP, 0.4), ring,
               [[0, 1 + (i + 1) % 14, 1 + i] for i in range(14)], kind="two")
    w.finish()

    # Check: every prop of home_island.tscn still stands where the scene puts it.
    props = {"Hut": (-4, -3, 1.25), "Dock end": (11.5, 2, 1.0), "MangAmbo": (11, 4.6, 1.0),
             "Player": (3, 5, 1.25), "Palm1": (5, -6, 1.25), "Palm2": (-8, 5, 1.25),
             "Palm3": (8, -10, 1.0), "Palm4": (-11.5, -4, 1.0), "Palm5": (-3, 8, 1.25),
             "Garden": (0.6, -4.6, 1.25), "Pump": (3.6, -4.1, 1.25), "Banana": (-7.5, -0.8, 1.25),
             "Hammock": (6, -1.5, 1.25), "NetRack": (10.8, -0.8, 1.0), "Coop": (-6.8, 2.6, 1.25),
             "MedalStand": (-1.4, 0.4, 1.25), "Signpost": (1.6, 3.4, 1.25)}
    for name, (x, z, want) in props.items():
        got = tahanan_height(x, z)
        print("PROP %-10s want %.2f got %.2f %s" % (name, want, got, "" if abs(got - want) < 0.04 else "<-- OFF"))


def build_medal_stand():
    """A little bamboo frame beside the hut for the islands' medals (pegs; the medals are
    added in Godot when won). Faces +Z in Godot (-Y here). Pegs at x = -0.45 and 0.45, z 1.15."""
    p = Part("MedalStand", seed=31)
    p.box(WOOD_DARK, (1.7, 0.5, 0.12), loc=(0, 0, 0.06), jitter=0.05)
    for x in (-0.8, 0.8):
        p.rod(BAMBOO_B, (x, 0, 0.1), (x, 0, 1.6), 0.06)
        p.ico(BAMBOO_NODE, 0.075, loc=(x, 0, 1.62))
    p.rod(BAMBOO_A, (-0.9, 0, 1.5), (0.9, 0, 1.5), 0.055)
    p.box(WOOD, (1.5, 0.06, 0.5), loc=(0, 0.02, 1.15), jitter=0.06)  # backboard
    p.box(PLANK_RED, (1.5, 0.07, 0.08), loc=(0, 0.0, 1.43))
    for x in (-0.45, 0.45):
        p.rod(WOOD_DARK, (x, -0.02, 1.32), (x, -0.16, 1.32), 0.025)
    p.finish()


def build_signpost():
    """A post with one board for each island and a lantern under it (lit in Godot when the
    island's medal is won). Boards at heights 1.75 and 1.2, pointing -X and +X in Godot."""
    p = Part("Signpost", seed=32)
    p.ico(ROCK_LOW, 0.25, loc=(0, 0, 0.05), scale=(1, 1, 0.5))
    p.box(shade_z(WOOD_DARK, WOOD, 0, 2.3), (0.16, 0.16, 2.3), loc=(0, 0, 1.15), jitter=0.04)
    p.cone(NIPA_B, 4, 0.2, 0.0, 0.22, loc=(0, 0, 2.4), rot=(0, 0, math.pi / 4))
    for side, z in ((-1, 1.75), (1, 1.2)):
        cx = side * 0.55
        p.box(WOOD, (0.95, 0.06, 0.3), loc=(cx, -0.1, z), jitter=0.05)
        tip = side * 1.08
        p.poly(WOOD, [(side * 1.02, -0.1 - 0.03, z + 0.15), (tip + side * 0.18, -0.1 - 0.03, z),
                      (side * 1.02, -0.1 - 0.03, z - 0.15),
                      (side * 1.02, -0.1 + 0.03, z + 0.15), (tip + side * 0.18, -0.1 + 0.03, z),
                      (side * 1.02, -0.1 + 0.03, z - 0.15)],
               [[0, 1, 2], [5, 4, 3], [0, 3, 4, 1], [1, 4, 5, 2], [2, 5, 3, 0]] if side > 0 else
               [[0, 2, 1], [3, 4, 5], [0, 1, 4, 3], [1, 2, 5, 4], [2, 0, 3, 5]])
        # hook for the lantern
        p.rod(WOOD_DARK, (side * 0.85, -0.1, z - 0.15), (side * 0.85, -0.1, z - 0.3), 0.02)
    p.finish()


# ---------------------------------------------------------------- Isla Bukal ("spring")
# Built in Godot coordinates (x east, z south, y up) and turned into Blender's (x, -z, y)
# when the vertices are made. The dock side (east) stays like the home island so the same
# dock fits; the island grows to the west, with a hill in the north-west, a spring at its
# foot and a stream down to the south beach.

BUKAL_HILL = (-8.0, -7.0)      # hill centre
BUKAL_HILL_R = 8.0
BUKAL_HILL_H = 4.5
BUKAL_SOURCE = (-4.6, -3.9)    # where the spring comes out of the hill
BUKAL_POOL = (-2.5, -1.0)
BUKAL_POOL_R = 1.8
BUKAL_STREAM = [(-2.5, -1.0), (-1.8, 2.0), (-2.4, 3.5), (-3.0, 5.0), (-2.0, 8.5), (-3.0, 12.0),
                (-2.6, 16.0), (-2.6, 19.5)]
BUKAL_FALL = [BUKAL_SOURCE, (-3.6, -2.4), BUKAL_POOL]
BUKAL_BRIDGE = (-2.4, 3.5)     # where the path crosses the stream
BUKAL_PATHS = [
    [(12.0, 2.0), (7.0, 1.2), (3.5, -0.8), (2.2, -4.0)],    # dock -> kapitan's plaza
    [(3.5, -0.8), (4.6, 3.0)],                              # -> Aling Nena's stall
    [(7.0, 1.2), (3.0, 2.6), (-0.6, 3.4), (-4.2, 3.6), (-7.0, 3.6)],  # -> bridge -> huts
    [(-0.6, 3.4), (-1.2, 0.6)],                             # -> the spring
]
PATH_COLOUR = (0.72, 0.60, 0.42)
WATER_LIGHT = (0.55, 0.86, 0.90)
WATER_DEEP = (0.30, 0.66, 0.80)


def bukal_shore(a):
    return 16.5 - 3.0 * math.cos(a) + 0.7 * math.sin(3 * a + 1.0) + 0.4 * math.sin(5 * a)


def _smooth(t):
    t = max(0.0, min(1.0, t))
    return t * t * (3 - 2 * t)


def _seg_dist(p, a, b):
    ax, az = a
    bx, bz = b
    dx, dz = bx - ax, bz - az
    t = max(0.0, min(1.0, ((p[0] - ax) * dx + (p[1] - az) * dz) / (dx * dx + dz * dz)))
    return math.hypot(p[0] - ax - dx * t, p[1] - az - dz * t)


def _line_dist(p, line):
    return min(_seg_dist(p, line[i], line[i + 1]) for i in range(len(line) - 1))


def bukal_ground(x, z):
    """Height of the land with no stream cut into it."""
    d = math.hypot(x, z)
    a = math.atan2(z, x)
    shore = bukal_shore(a)
    grass = shore - 3.2
    if d < grass:
        h = 1.25
    elif d < grass + 0.6:
        h = 1.25 - 0.25 * _smooth((d - grass) / 0.6)
    elif d < shore:
        h = 1.0 - 0.1 * (d - grass - 0.6) / (shore - grass - 0.6)
    else:
        h = 0.9 - 1.5 * _smooth((d - shore) / 2.5)
    hx, hz = BUKAL_HILL
    e = math.hypot(x - hx, (z - hz) / 0.8) / BUKAL_HILL_R
    if e < 1.0:
        lift = BUKAL_HILL_H * _smooth(1.0 - e) ** 1.3
        lift *= _smooth((grass + 0.4 - d) / 2.0)  # the hill ends before the sand
        h += lift
    return h


def bukal_cut(x, z):
    """How deep the spring pool, the stream and the fall are cut in at a point."""
    cut = 0.0
    dp = math.hypot(x - BUKAL_POOL[0], z - BUKAL_POOL[1])
    if dp < BUKAL_POOL_R + 0.6:
        cut = max(cut, 0.45 * _smooth((BUKAL_POOL_R + 0.6 - dp) / 0.9))
    ds = _line_dist((x, z), BUKAL_STREAM)
    if ds < 1.3:
        d = math.hypot(x, z)
        depth = 0.32 if d < bukal_shore(math.atan2(z, x)) - 3.0 else 0.18
        cut = max(cut, depth * _smooth((1.3 - ds) / 0.7))
    df = _line_dist((x, z), BUKAL_FALL)
    if df < 0.9:
        cut = max(cut, 0.22 * _smooth((0.9 - df) / 0.5))
    return cut


def bukal_height(x, z):
    return bukal_ground(x, z) - bukal_cut(x, z)


def build_island_bukal():
    step = 0.75
    p = Part("Island", seed=11)
    # Ground: a grid of triangles over the island, heights from bukal_height.
    xs = [-26.0 + i * step for i in range(int(50 / step) + 1)]
    zs = [-24.0 + i * step for i in range(int(48 / step) + 1)]
    index = {}
    pts = []
    for j, z in enumerate(zs):
        for i, x in enumerate(xs):
            index[i, j] = len(pts)
            pts.append((x, -z, bukal_height(x, z)))
    faces = []
    for j in range(len(zs) - 1):
        for i in range(len(xs) - 1):
            corners = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
            near = any(math.hypot(xs[a], zs[b]) < bukal_shore(math.atan2(zs[b], xs[a])) + 2.6
                       for a, b in corners)
            if not near:
                continue
            q = [index[c] for c in corners]
            # Blender faces wind counter-clockwise seen from above (+z): z is flipped.
            if (i + j) % 2 == 0:
                faces += [[q[0], q[3], q[2]], [q[0], q[2], q[1]]]
            else:
                faces += [[q[0], q[3], q[1]], [q[1], q[3], q[2]]]

    def ground_col(co, nrm):
        x, z, h = co.x, -co.y, co.z
        d = math.hypot(x, z)
        a = math.atan2(z, x)
        shore = bukal_shore(a)
        grass = shore - 3.2
        if d > shore:
            return mix(SAND_WET, SAND_DEEP, (d - shore) / 2.5)
        if d > grass + 0.35:
            return mix(SAND, SAND_WET, (d - shore + 1.2) / 1.2)
        noise = math.sin(x * 0.45) + math.sin(z * 0.37 + 1.3) + math.sin((x + z) * 0.21)
        col = mix(GRASS_DARK, GRASS_LIGHT, (noise + 3.0) / 6.0)
        col = mix(col, GRASS_DRY, (d - grass + 1.5) / 1.5)
        hill = (h - 1.25) / BUKAL_HILL_H
        if hill > 0.05:
            col = mix(col, GRASS_DARK, hill * 1.4)
            if nrm.z < 0.8:
                col = mix(col, mix(MOSS, ROCK_HIGH, hill), (0.8 - nrm.z) * 3.0)
        wet = bukal_cut(x, z)
        if wet > 0.02:
            col = mix(col, SOIL, min(1.0, wet * 5.0))
        elif _line_dist((x, z), BUKAL_STREAM) < 1.8 or math.hypot(x - BUKAL_POOL[0], z - BUKAL_POOL[1]) < BUKAL_POOL_R + 1.2:
            col = mix(col, GRASS_DARK, 0.6)  # lush banks
        for path in BUKAL_PATHS:
            dp = _line_dist((x, z), path)
            if dp < 0.9:
                col = mix(col, PATH_COLOUR, _smooth((0.9 - dp) / 0.5))
        return col

    p.poly(ground_col, pts, faces, jitter=0.03)

    # Shallows round the island, like the home island's.
    def shallow_col(co, nrm):
        d = math.hypot(co.x, co.y)
        r = bukal_shore(math.atan2(-co.y, co.x))
        t = max(0.0, (d - r - 1.0) / 5.0)
        return mix(SHALLOW_LIGHT, SHALLOW_MID, t * 1.6) if t < 0.6 else mix(SHALLOW_MID, SEA, (t - 0.6) / 0.4)
    n = 48
    ring_pts = []
    # Rings from 6 m out to well under the beach, so no deep sea shows at the waterline.
    for out in (6.0, 4.0, 2.0, 0.0, -3.0):
        for i in range(n):
            a = i * 2 * math.pi / n
            r = bukal_shore(a) + out
            ring_pts.append((r * math.cos(a), -r * math.sin(a), -0.05))
    ring_faces = []
    for ring in range(4):
        o, q = ring * n, (ring + 1) * n
        for i in range(n):
            k = (i + 1) % n
            ring_faces.append([o + i, q + i, q + k, o + k])
    p.poly(shallow_col, ring_pts, ring_faces, kind="two")

    # Rocks where the spring comes out of the hill, and round the pool.
    rng = random.Random(5)
    sx, sz = BUKAL_SOURCE
    for k in range(6):
        ang = -0.6 + k * 0.55
        rx, rz = sx + math.cos(ang) * 1.0 - 0.5, sz + math.sin(ang) * 0.8 - 0.6
        size = rng.uniform(0.45, 0.8)
        p.ico(shade_z(ROCK_LOW, ROCK_HIGH, 0, 4), size, loc=(rx, -rz, bukal_ground(rx, rz) + size * 0.3),
              scale=(1.0, 0.85, 0.75), jitter=0.06)
    px, pz = BUKAL_POOL
    for k in range(7):
        ang = 0.4 + k * 0.62
        if 1.0 < ang < 2.0:
            continue  # the stream leaves the pool this way (south)
        rx, rz = px + math.cos(ang) * (BUKAL_POOL_R + 0.3), pz + math.sin(ang) * (BUKAL_POOL_R + 0.3)
        size = rng.uniform(0.22, 0.4)
        p.ico(shade_z(ROCK_LOW, ROCK_HIGH, 0.8, 1.6), size, loc=(rx, -rz, bukal_ground(rx, rz) - 0.05),
              scale=(1.0, 0.9, 0.7), jitter=0.06)

    # A bamboo footbridge where the path crosses the stream (walkable: it is part of the ground).
    bx, bz = BUKAL_BRIDGE
    for k in range(7):
        x = bx - 1.5 + k * 0.5
        p.box(mix(BAMBOO_A, BAMBOO_B, (k % 2) * 0.8), (0.46, 1.3, 0.1), loc=(x, -bz, 1.38), jitter=0.04)
    for side in (-0.62, 0.62):
        p.rod(BAMBOO_B, (bx - 1.6, -bz + side, 1.33), (bx + 1.6, -bz + side, 1.33), 0.07)
        for x in (bx - 1.5, bx, bx + 1.5):
            p.rod(BAMBOO_NODE, (x, -bz + side, 1.1), (x, -bz + side, 1.85), 0.05)
        p.rod(BAMBOO_A, (bx - 1.5, -bz + side, 1.82), (bx + 1.5, -bz + side, 1.82), 0.05)
    p.finish()

    # Water: the pool, the stream and the little fall from the spring (no collision in Godot).
    w = Part("Water", seed=12)
    pool_pts = [(px, -pz, 1.08)]
    for i in range(20):
        a = i * 2 * math.pi / 20
        r = BUKAL_POOL_R + 0.15 * math.sin(3 * a)
        pool_pts.append((px + r * math.cos(a), -(pz + r * math.sin(a)), 1.08))
    pool_faces = [[0, 1 + i, 1 + (i + 1) % 20] for i in range(20)]
    pool_faces = [[f[0], f[2], f[1]] for f in pool_faces]
    w.poly(lambda co, nrm: mix(WATER_LIGHT, WATER_DEEP, math.hypot(co.x - px, co.y + pz) / BUKAL_POOL_R),
           pool_pts, pool_faces, kind="two")

    def ribbon(line, width, surface, colour):
        pts, faces = [], []
        samples = []
        for i in range(len(line) - 1):
            ax, az = line[i]
            bx2, bz2 = line[i + 1]
            count = max(2, int(math.hypot(bx2 - ax, bz2 - az) / 0.5))
            for k in range(count):
                t = k / count
                samples.append((ax + (bx2 - ax) * t, az + (bz2 - az) * t))
        samples.append(line[-1])
        for k, (x, z) in enumerate(samples):
            nx, nz = samples[min(k + 1, len(samples) - 1)]
            ox, oz = samples[max(k - 1, 0)]
            dx, dz = nx - ox, nz - oz
            length = math.hypot(dx, dz) or 1.0
            sx2, sz2 = -dz / length * width, dx / length * width
            y = surface(x, z)
            pts.append((x + sx2, -(z + sz2), y))
            pts.append((x - sx2, -(z - sz2), y))
        for k in range(len(samples) - 1):
            a0, b0, a1, b1 = 2 * k, 2 * k + 1, 2 * k + 2, 2 * k + 3
            faces.append([a0, a1, b1, b0])
        w.poly(colour, pts, faces, kind="two", jitter=0.03)

    def stream_surface(x, z):
        return max(-0.06, bukal_ground(x, z) - 0.16)

    ribbon(BUKAL_STREAM[1:], 0.62, stream_surface, lambda co, nrm: mix(WATER_LIGHT, WATER_DEEP, 0.35))
    # Join the pool to the stream's first point.
    ribbon([BUKAL_STREAM[0], BUKAL_STREAM[1]], 0.62, lambda x, z: min(1.08, stream_surface(x, z)),
           lambda co, nrm: mix(WATER_LIGHT, WATER_DEEP, 0.35))
    ribbon(BUKAL_FALL[:-1] + [(px - 0.6, pz - 0.9)], 0.32, lambda x, z: bukal_ground(x, z) - 0.08,
           lambda co, nrm: mix((0.85, 0.96, 0.98), WATER_LIGHT, 0.4))
    w.finish()


# ---------------------------------------------------------------- Isla Loro ("parrot")
# A big island, so the messenger's run (Takbo, GDD §7.2) has a long loop with new things to
# see: the village, the north coast, a river with a bamboo bridge, the west coast, a climb
# up the jungle mountain to a lookout at the top, the way down past a waterfall pool, and
# back. The east corner (dock, stall, plaza, huts) is laid out like the other islands, so
# the walkable hub fits. The loop road is graded into the ground and written to
# data/loro_route.json with the scenery spots, so the run screen follows the same road.

LORO_CENTRE = (-46.0, 0.0)
LORO_R = 58.5
LORO_PEAK = (-62.0, 6.0)
LORO_PEAK_H = 11.0
LORO_PEAK_R = 40.0
LORO_HILLS = [(-48.0, 48.0, 12.0, 12.0), (-18.0, 38.0, 4.0, 9.0)]   # x, z, height, radius
LORO_RIVER = [(-60.0, -16.0), (-55.0, -27.0), (-50.0, -38.0), (-48.0, -48.0), (-46.0, -58.0),
              (-45.0, -67.0)]
LORO_POOL = (-40.0, 35.0)
LORO_POOL_R = 2.8
LORO_FALL = [(-46.0, 43.0), (-43.0, 39.0), (-40.0, 35.0)]
LORO_STREAM = [(-40.0, 35.0), (-36.0, 43.0), (-31.0, 51.0), (-28.0, 58.0), (-27.0, 67.0)]
LORO_LOOKOUT = (-66.0, 9.0)
# The loop road (x, z), starting in the village between the huts and the plaza, heading
# north. Each point is tagged with the zone it starts.
LORO_ROUTE = [
    ((-3.0, 10.0), "village"), ((-4.0, -4.0), "village"), ((-8.0, -16.0), "coast"),
    ((-16.0, -26.0), "coast"), ((-27.0, -34.0), "coast"), ((-38.0, -40.0), "river"),
    ((-49.0, -44.0), "river"), ((-61.0, -46.0), "coast"), ((-73.0, -42.0), "coast"),
    ((-84.0, -34.0), "coast"), ((-93.0, -22.0), "climb"),
    # The switchback up the west side of the mountain: three legs, two hairpins.
    ((-97.0, -8.0), "climb"), ((-97.0, 5.0), "climb"), ((-94.0, 11.5), "climb"),
    ((-88.0, 11.5), "climb"), ((-85.0, 5.0), "climb"), ((-85.0, -8.0), "climb"),
    ((-83.0, -15.0), "climb"), ((-77.0, -17.5), "climb"), ((-72.0, -13.0), "climb"),
    ((-71.0, -2.0), "climb"), ((-69.0, 8.0), "peak"), ((-63.0, 9.0), "peak"),
    # Down the east side with a hairpin, then on to the falls.
    ((-58.0, 2.0), "descent"), ((-55.0, -7.0), "descent"), ((-50.0, -13.0), "descent"),
    ((-44.0, -11.0), "descent"), ((-41.0, -1.0), "descent"), ((-42.0, 13.0), "descent"),
    ((-44.0, 24.0), "falls"), ((-34.0, 27.0), "falls"),
    ((-28.0, 36.0), "south"), ((-18.0, 42.0), "south"), ((-8.0, 38.0), "south"),
    ((-2.0, 27.0), "village"),
]
LORO_ROAD_HALF = 3.4         # the run's path is 6 wide; a little more for the edge
LORO_VILLAGE_PATHS = [
    [(12.0, 2.0), (7.0, 1.2), (3.5, -0.8), (2.2, -4.0)],    # dock -> kapitan's plaza
    [(3.5, -0.8), (4.6, 3.0)],                              # -> Aling Nena's stall
    [(7.0, 1.2), (2.0, 3.0), (-3.2, 3.6)],                  # -> the road and the huts
]
LORO_CLEAR = [(-8.5, 1.5, 5.0), (-8.0, 8.5, 5.0), (3.0, -5.5, 5.0), (2.8, 5.2, 5.0),
              (10.0, 6.4, 4.0), (9.6, -1.6, 4.0), (-13.0, -1.0, 2.5), (-12.5, 6.5, 2.5),
              (-16.0, 3.5, 2.5), (-0.5, -12.0, 2.5), (-5.2, 13.0, 2.5), (6.0, 8.5, 2.5),
              (8.0, -10.0, 2.5), (0.6, 11.0, 2.5)]   # hub places, huts and palms
JUNGLE = (0.20, 0.44, 0.22)
JUNGLE_LIGHT = (0.33, 0.58, 0.26)
LEAF_DARK = (0.12, 0.36, 0.18)
LEAF_MID = (0.20, 0.50, 0.22)
LEAF_LIGHT = (0.38, 0.64, 0.26)
ROAD_DIRT = (0.60, 0.47, 0.31)


def loro_shore(a):
    return LORO_R + 2.0 * math.sin(3 * a + 0.5) + 1.2 * math.sin(5 * a + 1.0) + 0.6 * math.sin(9 * a)


def loro_polar(x, z):
    """Distance from the island's centre and the shore's distance in that direction."""
    dx, dz = x - LORO_CENTRE[0], z - LORO_CENTRE[1]
    return math.hypot(dx, dz), loro_shore(math.atan2(dz, dx))


def _bump(x, z, cx, cz, height, radius, power):
    d = math.hypot(x - cx, z - cz)
    return 0.0 if d >= radius else height * _smooth(1.0 - d / radius) ** power


def loro_lift(x, z):
    """The mountain and the hills, before they fade out at the beach."""
    a = math.atan2(z - LORO_PEAK[1], x - LORO_PEAK[0])
    lift = _bump(x, z, LORO_PEAK[0], LORO_PEAK[1], LORO_PEAK_H, LORO_PEAK_R, 1.4) * (1.0 + 0.1 * math.sin(5 * a))
    for hx, hz, hh, hr in LORO_HILLS:
        lift = max(lift, _bump(x, z, hx, hz, hh, hr, 1.2))
    return lift


def loro_land(x, z):
    """Height of the land with no road graded in and no water cut in."""
    d, shore = loro_polar(x, z)
    grass = shore - 3.2
    if d < grass:
        h = 1.25
    elif d < grass + 0.6:
        h = 1.25 - 0.25 * _smooth((d - grass) / 0.6)
    elif d < shore:
        h = 1.0 - 0.1 * (d - grass - 0.6) / (shore - grass - 0.6)
    else:
        h = 0.9 - 1.5 * _smooth((d - shore) / 2.5)
    return h + loro_lift(x, z) * _smooth((grass + 0.4 - d) / 4.0)


def loro_cut(x, z):
    """How deep the river, the falls, the pool and the stream are cut in at a point."""
    cut = 0.0
    d = _line_dist((x, z), LORO_RIVER)
    if d < 2.2:
        cut = max(cut, 0.45 * _smooth((2.2 - d) / 1.0))
    d = _line_dist((x, z), LORO_STREAM)
    if d < 1.4:
        cut = max(cut, 0.3 * _smooth((1.4 - d) / 0.7))
    d = _line_dist((x, z), LORO_FALL)
    if d < 1.0:
        cut = max(cut, 0.25 * _smooth((1.0 - d) / 0.5))
    d = math.hypot(x - LORO_POOL[0], z - LORO_POOL[1])
    if d < LORO_POOL_R + 0.7:
        cut = max(cut, 0.5 * _smooth((LORO_POOL_R + 0.7 - d) / 1.0))
    return cut


def _catmull(points, step):
    """A closed Catmull-Rom curve through the points, sampled about every `step` metres."""
    out = []
    n = len(points)
    for i in range(n):
        p0, p1, p2, p3 = points[i - 1], points[i], points[(i + 1) % n], points[(i + 2) % n]
        count = max(2, int(math.hypot(p2[0] - p1[0], p2[1] - p1[1]) / step * 1.2))
        for k in range(count):
            t = k / count
            t2, t3 = t * t, t * t * t
            out.append(tuple(0.5 * ((2 * p1[j]) + (-p0[j] + p2[j]) * t + (2 * p0[j] - 5 * p1[j] + 4 * p2[j] - p3[j]) * t2
                                    + (-p0[j] + 3 * p1[j] - 3 * p2[j] + p3[j]) * t3) for j in range(2)))
    # Even spacing: walk the dense curve and keep a point every `step` metres.
    even = [out[0]]
    carry = 0.0
    for i in range(1, len(out) + 1):
        a, b = out[i - 1], out[i % len(out)]
        seg = math.hypot(b[0] - a[0], b[1] - a[1])
        while carry + seg >= step:
            t = (step - carry) / seg
            a = (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
            seg = math.hypot(b[0] - a[0], b[1] - a[1])
            even.append(a)
            carry = 0.0
        carry += seg
    if math.hypot(even[-1][0] - even[0][0], even[-1][1] - even[0][1]) < step * 0.5:
        even.pop()
    return even


def loro_road():
    """The loop road: samples every metre with a smooth height, and each sample's zone."""
    pts = [p for p, _zone in LORO_ROUTE]
    samples = _catmull(pts, 1.0)
    n = len(samples)
    heights = [max(1.25, loro_land(x, z)) for x, z in samples]
    for _ in range(4):  # smooth the grade so the climb is a slope, not steps
        heights = [sum(heights[(i + k) % n] for k in range(-10, 11)) / 21.0 for i in range(n)]
    # The zone of each sample: the zone of the route point it comes after.
    zones = []
    marks = []
    for (wx, wz), zone in LORO_ROUTE:
        marks.append((min(range(n), key=lambda i: math.hypot(samples[i][0] - wx, samples[i][1] - wz)), zone))
    marks.sort()
    for i in range(n):
        zone = marks[-1][1]
        for at, z in marks:
            if at <= i:
                zone = z
        zones.append(zone)
    return samples, heights, zones


def build_island_loro():
    import json
    import numpy as np

    samples, road_h, zones = loro_road()
    sx = np.array([p[0] for p in samples])
    sz = np.array([p[1] for p in samples])
    sh = np.array(road_h)

    def nearest(xs, zs):
        """Distance to the road's centre line and the nearest sample, for many points."""
        best_d = np.full(len(xs), 1e9)
        best_i = np.zeros(len(xs), dtype=int)
        n = len(samples)
        for i in range(n):  # segment i -> i+1 (closed)
            ax, az = sx[i], sz[i]
            bx, bz = sx[(i + 1) % n], sz[(i + 1) % n]
            dx, dz = bx - ax, bz - az
            t = np.clip(((xs - ax) * dx + (zs - az) * dz) / (dx * dx + dz * dz), 0.0, 1.0)
            d = np.hypot(xs - ax - dx * t, zs - az - dz * t)
            closer = d < best_d
            best_d[closer] = d[closer]
            best_i[closer] = np.where(t[closer] < 0.5, i, (i + 1) % n)
        return best_d, best_i

    step = 1.0
    xs = [-112.0 + i * step for i in range(int(134 / step) + 1)]
    zs = [-68.0 + j * step for j in range(int(136 / step) + 1)]
    gx = np.array([x for z in zs for x in xs])
    gz = np.array([z for z in zs for x in xs])
    gd, gi = nearest(gx, gz)

    def final_height(k):
        x, z = gx[k], gz[k]
        cut = loro_cut(x, z)
        h = loro_land(x, z) - cut
        w = _smooth((7.5 - gd[k]) / 3.3)  # 1 on the road, fading out by 7.5 m
        w *= 1.0 - min(1.0, cut * 8.0)    # the river keeps its bed under the bridge
        return h + (sh[gi[k]] - h) * w

    heights = [final_height(k) for k in range(len(gx))]
    p = Part("Island", seed=21)
    index = {}
    pts = []
    for j, z in enumerate(zs):
        for i, x in enumerate(xs):
            k = j * len(xs) + i
            index[i, j] = len(pts)
            pts.append((x, -z, heights[k]))
    faces = []
    for j in range(len(zs) - 1):
        for i in range(len(xs) - 1):
            corners = [(i, j), (i + 1, j), (i + 1, j + 1), (i, j + 1)]
            near = False
            for a, b in corners:
                d, shore = loro_polar(xs[a], zs[b])
                near = near or d < shore + 2.6
            if not near:
                continue
            q = [index[c] for c in corners]
            if (i + j) % 2 == 0:
                faces += [[q[0], q[3], q[2]], [q[0], q[2], q[1]]]
            else:
                faces += [[q[0], q[3], q[1]], [q[1], q[3], q[2]]]
    road_at = {}  # grid point -> (distance to the road, zone), for the colours

    for j, z in enumerate(zs):
        for i, x in enumerate(xs):
            k = j * len(xs) + i
            road_at[round(x), round(z)] = (gd[k], zones[gi[k]])

    def ground_col(co, nrm):
        x, z, h = co.x, -co.y, co.z
        d, shore = loro_polar(x, z)
        grass = shore - 3.2
        if d > shore:
            return mix(SAND_WET, SAND_DEEP, (d - shore) / 2.5)
        if d > grass + 0.35:
            return mix(SAND, SAND_WET, (d - shore + 1.2) / 1.2)
        noise = math.sin(x * 0.45) + math.sin(z * 0.37 + 1.3) + math.sin((x + z) * 0.21)
        col = mix(GRASS_DARK, GRASS_LIGHT, (noise + 3.0) / 6.0)
        col = mix(col, GRASS_DRY, (d - grass + 1.5) / 1.5)
        hill = (h - 1.25) / LORO_PEAK_H
        if hill > 0.02:
            col = mix(col, mix(JUNGLE_LIGHT, JUNGLE, (noise + 3.0) / 6.0), min(1.0, hill * 4.0))
            if nrm.z < 0.78:
                col = mix(col, mix(MOSS, ROCK_HIGH, hill), (0.78 - nrm.z) * 2.5)
        wet = loro_cut(x, z)
        if wet > 0.02:
            col = mix(col, SOIL, min(1.0, wet * 5.0))
        rd, zone = road_at.get((round(x), round(z)), (99.0, ""))
        if rd < LORO_ROAD_HALF + 0.5:
            road = PATH_COLOUR if zone == "village" else ROAD_DIRT
            col = mix(col, road, _smooth((LORO_ROAD_HALF + 0.5 - rd) / 0.8))
        for path in LORO_VILLAGE_PATHS:
            dp = _line_dist((x, z), path)
            if dp < 0.9:
                col = mix(col, PATH_COLOUR, _smooth((0.9 - dp) / 0.5))
        return col

    p.poly(ground_col, pts, faces, jitter=0.03)

    # Shallows round the island.
    def shallow_col(co, nrm):
        d, r = loro_polar(co.x, -co.y)
        t = max(0.0, (d - r - 1.0) / 6.0)
        return mix(SHALLOW_LIGHT, SHALLOW_MID, t * 1.6) if t < 0.6 else mix(SHALLOW_MID, SEA, (t - 0.6) / 0.4)
    n = 120
    ring_pts = []
    cx, cz = LORO_CENTRE
    for out in (8.0, 5.0, 2.0, 0.0, -3.0):
        for i in range(n):
            a = i * 2 * math.pi / n
            r = loro_shore(a) + out
            ring_pts.append((cx + r * math.cos(a), -(cz + r * math.sin(a)), -0.05))
    ring_faces = []
    for ring in range(4):
        o, q = ring * n, (ring + 1) * n
        for i in range(n):
            k = (i + 1) % n
            ring_faces.append([o + i, q + i, q + k, o + k])
    p.poly(shallow_col, ring_pts, ring_faces, kind="two")

    rng = random.Random(9)

    def ground(x, z):
        k = int(round(z - zs[0])) * len(xs) + int(round(x - xs[0]))
        return heights[k] if 0 <= k < len(heights) else loro_land(x, z)

    # The bamboo bridge where the road crosses the river.
    cross = min(range(len(samples)), key=lambda i: _line_dist(samples[i], LORO_RIVER))
    bx, bz = samples[cross]
    fx, fz = samples[(cross + 2) % len(samples)][0] - samples[cross - 2][0], samples[(cross + 2) % len(samples)][1] - samples[cross - 2][1]
    fl = math.hypot(fx, fz)
    fx, fz = fx / fl, fz / fl
    rx, rz = -fz, fx  # across the road
    deck = road_h[cross] + 0.04
    for k in range(-6, 7):
        x, z = bx + fx * k * 0.5, bz + fz * k * 0.5
        p.box(mix(BAMBOO_A, BAMBOO_B, (k % 2) * 0.8), (0.46, 7.4, 0.12), loc=(x, -z, deck),
              rot=(0, 0, -math.atan2(fz, fx)), jitter=0.04)
    for side in (-3.6, 3.6):
        a = (bx - fx * 3.4 + rx * side, -(bz - fz * 3.4 + rz * side))
        b = (bx + fx * 3.4 + rx * side, -(bz + fz * 3.4 + rz * side))
        p.rod(BAMBOO_B, (a[0], a[1], deck + 0.9), (b[0], b[1], deck + 0.9), 0.07)
        for t in (-3.2, 0.0, 3.2):
            x, z = bx + fx * t + rx * side, bz + fz * t + rz * side
            p.rod(BAMBOO_NODE, (x, -z, deck - 0.6), (x, -z, deck + 1.0), 0.06)

    # The lookout at the top: a flag pole and a ring of rocks beside the road.
    li = min(range(len(samples)), key=lambda i: math.hypot(samples[i][0] - LORO_LOOKOUT[0], samples[i][1] - LORO_LOOKOUT[1]))
    lx, lz = samples[li]
    ox, oz = lx - LORO_PEAK[0], lz - LORO_PEAK[1]
    ol = math.hypot(ox, oz) or 1.0
    px2, pz2 = lx - ox / ol * 5.5, lz - oz / ol * 5.5  # on the peak side of the road
    g = ground(px2, pz2)
    p.rod(BAMBOO_B, (px2, -pz2, g - 0.2), (px2, -pz2, g + 5.0), 0.09)
    p.poly((0.86, 0.22, 0.20), [(px2, -pz2, g + 5.0), (px2 + 1.6, -pz2, g + 4.55), (px2, -pz2, g + 4.1)],
           [[0, 1, 2]], kind="two")
    for k in range(7):
        ang = k * 0.9
        x, z = px2 + math.cos(ang) * 1.6, pz2 + math.sin(ang) * 1.6
        size = rng.uniform(0.35, 0.6)
        p.ico(mix(MOSS, ROCK_HIGH, 0.5), size, loc=(x, -z, ground(x, z) + size * 0.2), scale=(1.0, 0.85, 0.7), jitter=0.06)

    # Rocks where the falls start and round the pool.
    for k in range(8):
        ang = k * 0.8
        x, z = LORO_FALL[0][0] + math.cos(ang) * 1.6, LORO_FALL[0][1] + math.sin(ang) * 1.4
        size = rng.uniform(0.6, 1.0)
        p.ico(shade_z(ROCK_LOW, ROCK_HIGH, 0, 8), size, loc=(x, -z, ground(x, z) + size * 0.3), scale=(1.0, 0.9, 0.8), jitter=0.06)
    for k in range(9):
        ang = k * 0.7
        if 0.6 < ang < 1.6:
            continue  # the stream leaves the pool this way
        x, z = LORO_POOL[0] + math.cos(ang) * (LORO_POOL_R + 0.4), LORO_POOL[1] + math.sin(ang) * (LORO_POOL_R + 0.4)
        size = rng.uniform(0.3, 0.55)
        p.ico(shade_z(ROCK_LOW, ROCK_HIGH, 0.8, 2.0), size, loc=(x, -z, ground(x, z)), scale=(1.0, 0.9, 0.7), jitter=0.06)

    # Jungle: trees on the mountain, the hills and in patches on the flat, clear of the
    # road, the water and the village. Trunks are part of the ground (the child walks
    # round them in the hub); the leaves get no collision.
    leaves = Part("Canopy", seed=22)
    tops = []
    candidates = []
    for j in range(-22, 23):
        for i in range(-36, 6):
            x = i * 3.1 + rng.uniform(-1.1, 1.1)
            z = j * 3.1 + rng.uniform(-1.1, 1.1)
            d, shore = loro_polar(x, z)
            if d > shore - 5.0:
                continue
            lift = loro_lift(x, z)
            patch = math.sin(x * 0.11 + 1.0) + math.sin(z * 0.13 - 0.4)
            if lift < 0.25 and (patch < 0.9 or x > -18):
                continue
            if any(math.hypot(x - cx2, z - cz2) < r for cx2, cz2, r in LORO_CLEAR):
                continue
            if _line_dist((x, z), LORO_RIVER) < 3.2 or _line_dist((x, z), LORO_STREAM) < 2.6                     or _line_dist((x, z), LORO_FALL) < 2.4 or math.hypot(x - LORO_POOL[0], z - LORO_POOL[1]) < 5.0                     or math.hypot(x - px2, z - pz2) < 3.0:
                continue
            candidates.append((x, z))
    cd, ci = nearest(np.array([c[0] for c in candidates]), np.array([c[1] for c in candidates]))
    # At sharp bends (the hairpins) the run's camera looks across the turn, so the trees
    # keep further back there.
    total = len(samples)

    def heading(i):
        a, b = samples[(i - 4) % total], samples[(i + 4) % total]
        return math.atan2(b[1] - a[1], b[0] - a[0])

    bend = []
    for i in range(total):
        turn = abs((heading(i + 8) - heading(i - 8) + math.pi) % (2 * math.pi) - math.pi)
        bend.append(turn)
    for (x, z), rd, near_i in zip(candidates, cd, ci):
        sharp = max(bend[(near_i + k) % total] for k in range(-5, 6))
        if rd < (9.5 if sharp > math.radians(120) else 5.8):
            continue
        g = ground(x, z)
        tall = rng.uniform(2.6, 4.2)
        p.rod(mix(TRUNK_LOW, WOOD_DARK, 0.4), (x, -z, g - 0.3), (x, -z, g + tall), rng.uniform(0.15, 0.24),
              segments=5, jitter=0.05)
        size = rng.uniform(1.3, 2.0)
        green = rng.choice([LEAF_DARK, LEAF_MID, LEAF_LIGHT])
        leaves.ico(shade_z(LEAF_DARK, green, g + tall - size, g + tall + size), size,
                   loc=(x, -z, g + tall + size * 0.35), scale=(1.0, 1.0, 0.8), jitter=0.08)
        ang = rng.uniform(0, 2 * math.pi)
        s2 = size * rng.uniform(0.55, 0.75)
        leaves.ico(shade_z(LEAF_DARK, green, g + tall - size, g + tall + size), s2,
                   loc=(x + math.cos(ang) * size * 0.75, -(z + math.sin(ang) * size * 0.75),
                        g + tall + rng.uniform(-0.1, 0.5)), scale=(1.0, 1.0, 0.8), jitter=0.08)
        if rd < 10.0:
            tops.append((x, z, g + tall + size * 1.15))
    print("trees", len(candidates), "candidates")

    # Parrots (loro) on treetops near the road, so the runner sees them.
    colours = [((0.88, 0.20, 0.16), (0.20, 0.55, 0.85)), ((0.25, 0.70, 0.25), (0.95, 0.80, 0.20)),
               ((0.20, 0.50, 0.90), (0.95, 0.78, 0.18)), ((0.88, 0.20, 0.16), (0.25, 0.70, 0.25))]
    rng.shuffle(tops)
    for k, (x, z, top) in enumerate(tops[:16]):
        body, wing = colours[k % len(colours)]
        turn = rng.uniform(0, 2 * math.pi)
        bird = Part("Bird", seed=30 + k)
        bird.ico(body, 0.34, loc=(0, 0, 0.42), scale=(1.0, 0.85, 1.25), jitter=0.04)
        bird.ico(body, 0.24, loc=(0.12, 0, 0.86), jitter=0.04)
        bird.cone((1.0, 0.85, 0.30), 6, 0.09, 0.0, 0.2, loc=(0.36, 0, 0.82), rot=(0, math.pi / 2 + 0.5, 0))
        bird.ico((1.0, 1.0, 1.0), 0.07, loc=(0.26, 0.15, 0.92))
        bird.ico((1.0, 1.0, 1.0), 0.07, loc=(0.26, -0.15, 0.92))
        bird.ico(EYE, 0.035, loc=(0.31, 0.17, 0.93))
        bird.ico(EYE, 0.035, loc=(0.31, -0.17, 0.93))
        for side in (-1, 1):
            bird.ico(wing, 0.2, loc=(-0.05, side * 0.28, 0.45), scale=(1.4, 0.35, 0.9), jitter=0.04)
        bird.box(wing, (0.5, 0.18, 0.06), loc=(-0.42, 0, 0.2), rot=(0, 0.9, 0))
        obj = bird.finish()
        obj.rotation_euler = (0, 0, -turn)
        obj.location = (x, -z, top - 0.15)
        obj.scale = (1.5, 1.5, 1.5)
        bpy.context.view_layer.objects.active = obj
        obj.select_set(True)
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        obj.select_set(False)
        tmp = bmesh.new()  # move the bird's faces into the canopy mesh (fewer meshes)
        tmp.from_mesh(obj.data)
        colour_layer = tmp.loops.layers.float_color.get("Color")
        mapping = {v: leaves.bm.verts.new(v.co) for v in tmp.verts}
        for f in tmp.faces:
            nf = leaves.bm.faces.new([mapping[v] for v in f.verts])
            nf.material_index = 0
            for loop_new, loop_old in zip(nf.loops, f.loops):
                loop_new[leaves.col] = loop_old[colour_layer]
        tmp.free()
        bpy.data.objects.remove(obj)
    p.finish()
    leaves.finish()

    # Water: the river, the falls, the pool and the stream to the south beach.
    w = Part("Water", seed=12)

    def ribbon(line, width, surface, colour):
        rpts, rfaces, dense = [], [], []
        for i in range(len(line) - 1):
            ax, az = line[i]
            bx2, bz2 = line[i + 1]
            count = max(2, int(math.hypot(bx2 - ax, bz2 - az) / 0.6))
            for k in range(count):
                t = k / count
                dense.append((ax + (bx2 - ax) * t, az + (bz2 - az) * t))
        dense.append(line[-1])
        for k, (x, z) in enumerate(dense):
            nx, nz = dense[min(k + 1, len(dense) - 1)]
            ox2, oz2 = dense[max(k - 1, 0)]
            dx, dz = nx - ox2, nz - oz2
            length = math.hypot(dx, dz) or 1.0
            sx2, sz2 = -dz / length * width, dx / length * width
            y = surface(x, z)
            rpts.append((x + sx2, -(z + sz2), y))
            rpts.append((x - sx2, -(z - sz2), y))
        for k in range(len(dense) - 1):
            rfaces.append([2 * k, 2 * k + 2, 2 * k + 3, 2 * k + 1])
        w.poly(colour, rpts, rfaces, kind="two", jitter=0.03)

    water = lambda co, nrm: mix(WATER_LIGHT, WATER_DEEP, 0.35)
    ribbon(LORO_RIVER, 1.25, lambda x, z: max(-0.06, loro_land(x, z) - 0.2), water)
    ribbon(LORO_STREAM, 0.7, lambda x, z: max(-0.06, loro_land(x, z) - 0.16), water)
    ribbon(LORO_FALL, 0.5, lambda x, z: loro_land(x, z) - 0.06, lambda co, nrm: mix((0.88, 0.97, 0.99), WATER_LIGHT, 0.3))
    qx, qz = LORO_POOL
    pool_y = loro_land(qx, qz) - 0.18
    pool_pts = [(qx, -qz, pool_y)]
    for i in range(20):
        a = i * 2 * math.pi / 20
        r = LORO_POOL_R + 0.2 * math.sin(3 * a)
        pool_pts.append((qx + r * math.cos(a), -(qz + r * math.sin(a)), pool_y))
    w.poly(lambda co, nrm: mix(WATER_LIGHT, WATER_DEEP, math.hypot(co.x - qx, co.y + qz) / LORO_POOL_R),
           pool_pts, [[0, 1 + (i + 1) % 20, 1 + i] for i in range(20)], kind="two")
    w.finish()

    # The road and its scenery spots for the run screen (data/loro_route.json).
    spots = []
    total = len(samples)
    for i in range(0, total, 8):
        x, z = samples[i]
        zone = zones[i]
        fx2 = samples[(i + 1) % total][0] - samples[i - 1][0]
        fz2 = samples[(i + 1) % total][1] - samples[i - 1][1]
        fl2 = math.hypot(fx2, fz2) or 1.0
        rx2, rz2 = -fz2 / fl2, fx2 / fl2
        # Which side is the sea: the side further from the island's centre.
        out_side = 1.0 if loro_polar(x + rx2 * 5, z + rz2 * 5)[0] > loro_polar(x - rx2 * 5, z - rz2 * 5)[0] else -1.0
        if zone in ("coast", "river", "south"):
            off = rng.uniform(6.5, 9.0) * out_side
            ax2, az2 = x + rx2 * off, z + rz2 * off
            d, shore = loro_polar(ax2, az2)
            if d < shore - 0.8 and _line_dist((ax2, az2), LORO_RIVER) > 3.0:
                spots.append({"kind": "palm", "x": round(ax2, 2), "y": round(ground(ax2, az2), 2), "z": round(az2, 2)})
        if zone == "village" and i % 16 == 0:
            for side in (-1.0, 1.0):
                off = side * 4.6
                ax2, az2 = x + rx2 * off, z + rz2 * off
                if all(math.hypot(ax2 - cx2, az2 - cz2) > 2.0 for cx2, cz2, _r in LORO_CLEAR[:6]):
                    spots.append({"kind": "villager", "x": round(ax2, 2), "y": round(ground(ax2, az2), 2), "z": round(az2, 2),
                                  "face": round(math.degrees(math.atan2(-rx2 * side, -rz2 * side)), 1)})
    route = {
        "note": "Made by tools/blender/make_models.py (build_island_loro). Godot x, y, z; one point a metre.",
        "points": [[round(x, 3), round(h + 0.03, 3), round(z, 3)] for (x, z), h in zip(samples, road_h)],
        "zones": zones,
        "spots": spots,
    }
    out = os.path.join(os.path.dirname(os.path.abspath(sys.argv[sys.argv.index("--") + 1])), "..", "data", "loro_route.json") \
        if "--" in sys.argv else "loro_route.json"
    out = os.path.normpath(os.path.join(os.path.abspath(sys.argv[sys.argv.index("--") + 1]), "..", "..", "data", "loro_route.json"))
    with open(out, "w", encoding="utf-8") as f:
        json.dump(route, f, separators=(",", ":"))
    print("wrote", out, "road", len(samples), "m, trees", len(tops), "near the road, spots", len(spots))


# ---------------------------------------------------------------- buildings and vessels

# ---------------------------------------------------------------- houses, one style per island
# Origin at the ground, door facing the camera (-Y in Blender = +Z in Godot). The home hut
# keeps the old floor (about 2.6 square at 1.2 high) and eave corners (±1.73, -1.73, 2.7),
# so the Kubo upgrade's porch and banderitas still fit it.

CLAY = (0.78, 0.45, 0.28)
CLAY_DARK = (0.58, 0.32, 0.20)
SHUTTER_BLUE = (0.27, 0.52, 0.76)
PLANK_RED = (0.55, 0.30, 0.20)
COGON = (0.70, 0.62, 0.36)
COGON_DARK = (0.52, 0.45, 0.24)
TRIM_RED = (0.84, 0.24, 0.20)
TRIM_YELLOW = (0.96, 0.78, 0.22)
TRIM_GREEN = (0.25, 0.62, 0.30)


def gable_roof(p, length, half, eave_z, ridge_z, base, edge, strips=4):
    """A thatched gable roof, ridge along X: each side is a few overlapping strips, lighter
    towards the ridge, so it reads as layered nipa or cogon."""
    run = half
    rise = ridge_z - eave_z
    slope = math.hypot(run, rise)
    angle = math.atan2(rise, run)
    for side in (-1, 1):
        for k in range(strips):
            t0 = k / strips
            t1 = (k + 1.25) / strips
            mid = (t0 + min(t1, 1.0)) / 2
            y = side * run * (1 - mid)
            z = eave_z + rise * mid + 0.03 * (strips - k)
            colour = mix(edge, base, mid)
            p.box(colour, (length + 0.1 * (strips - k), slope * (min(t1, 1.0) - t0), 0.1),
                  loc=(0, y, z), rot=(-side * angle, 0, 0), jitter=0.04)
    p.box(WOOD_DARK, (length + 0.3, 0.22, 0.16), loc=(0, 0, ridge_z + 0.06), jitter=0.03)


def gable_end(p, x, half, wall_top, ridge_z, colour):
    """The triangle under a gable roof, filled with woven wall."""
    p.poly(colour, [(x, -half, wall_top), (x, half, wall_top), (x, 0, ridge_z)], [[0, 1, 2]], kind="two")


def woven_wall(p, a, b, z0, z1, cols, rows, shade_a, shade_b, thick=0.07):
    """A sawali wall (woven bamboo) from corner a to corner b: a checker of small panels."""
    ax, ay = a
    bx, by = b
    length = math.hypot(bx - ax, by - ay)
    rot = math.atan2(by - ay, bx - ax)
    cw, rh = length / cols, (z1 - z0) / rows
    for i in range(cols):
        for j in range(rows):
            t = (i + 0.5) / cols
            colour = shade_a if (i + j) % 2 == 0 else shade_b
            p.box(colour, (cw * 0.98, thick, rh * 0.98),
                  loc=(ax + (bx - ax) * t, ay + (by - ay) * t, z0 + (j + 0.5) * rh), rot=(0, 0, rot), jitter=0.03)


def ladder(p, foot, top, colour, rungs=4):
    fx, fy, fz = foot
    tx, ty, tz = top
    for side in (-0.28, 0.28):
        p.rod(colour, (fx + side, fy, fz), (tx + side, ty, tz), 0.045, segments=6)
    for k in range(1, rungs + 1):
        t = k / (rungs + 1)
        x, y, z = fx + (tx - fx) * t, fy + (ty - fy) * t, fz + (tz - fz) * t
        p.rod(BAMBOO_NODE, (x - 0.3, y, z), (x + 0.3, y, z), 0.035, segments=5)


def jar(p, x, y, z, size=1.0):
    p.sphere(shade_z(CLAY_DARK, CLAY, z, z + 0.6 * size), 0.28 * size, u=10, v=6, loc=(x, y, z + 0.26 * size),
             scale=(1, 1, 1.1), jitter=0.03)
    p.cone(CLAY_DARK, 10, 0.13 * size, 0.15 * size, 0.1 * size, loc=(x, y, z + 0.56 * size))


def shutter_window(p, x, y, z, width, facing, colour, propped=True):
    """A window with a shutter hinged at the top and propped open with a stick (tukod)."""
    fy = -1 if facing == "front" else 1
    if facing in ("front", "back"):
        p.box(WOOD_DARK, (width, 0.06, 0.5), loc=(x, y, z))
        p.box(WOOD, (width + 0.14, 0.1, 0.07), loc=(x, y + fy * 0.03, z - 0.29))
        if propped:
            p.box(colour, (width + 0.06, 0.06, 0.55), loc=(x, y + fy * 0.24, z + 0.42), rot=(fy * 1.0, 0, 0), jitter=0.04)
            p.rod(BAMBOO_B, (x, y + fy * 0.03, z - 0.25), (x, y + fy * 0.45, z + 0.2), 0.02)
    else:
        sx = -1 if facing == "left" else 1
        p.box(WOOD_DARK, (0.06, width, 0.5), loc=(x, y, z))
        p.box(WOOD, (0.1, width + 0.14, 0.07), loc=(x + sx * 0.03, y, z - 0.29))
        if propped:
            p.box(colour, (0.06, width + 0.06, 0.55), loc=(x + sx * 0.24, y, z + 0.42), rot=(0, -sx * 1.0, 0), jitter=0.04)
            p.rod(BAMBOO_B, (x + sx * 0.03, y, z - 0.25), (x + sx * 0.45, y, z + 0.2), 0.02)


def build_hut():
    """Isla Tahanan: the family's bahay kubo. Woven sawali walls, a steep layered nipa gable
    roof, a window propped open with a tukod, a bamboo ladder to the door, and clay jars
    (banga) in the silong under the floor."""
    p = Part("Hut", seed=5)
    for x in (-1.15, 0.0, 1.15):
        for y in (-1.1, 1.1):
            p.ico(ROCK_LOW, 0.2, loc=(x, y, 0.05), scale=(1, 1, 0.6))
            p.cone(shade_z(WOOD_WET, WOOD_DARK, 0.0, 0.6), 6, 0.09, 0.09, 1.2, loc=(x, y, 0.6))
    p.box(WOOD, (2.9, 2.7, 0.16), loc=(0, 0, 1.2), jitter=0.05)
    for y in (-1.35, 1.35):
        p.box(WOOD_DARK, (2.95, 0.08, 0.12), loc=(0, y, 1.13))
    woven_wall(p, (-1.2, -1.15), (1.2, -1.15), 1.28, 2.6, 8, 4, BAMBOO_A, BAMBOO_GREEN)
    woven_wall(p, (-1.2, 1.15), (1.2, 1.15), 1.28, 2.6, 8, 4, BAMBOO_B, BAMBOO_A)
    woven_wall(p, (-1.2, -1.15), (-1.2, 1.15), 1.28, 2.6, 7, 4, BAMBOO_B, BAMBOO_A)
    woven_wall(p, (1.2, -1.15), (1.2, 1.15), 1.28, 2.6, 7, 4, BAMBOO_A, BAMBOO_GREEN)
    for x in (-1.22, 1.22):
        for y in (-1.17, 1.17):
            p.box(WOOD_DARK, (0.14, 0.14, 1.45), loc=(x, y, 1.95), jitter=0.04)
    for y in (-1.2, 1.2):
        p.box(WOOD_DARK, (2.6, 0.08, 0.1), loc=(0, y, 2.62))
    gable_end(p, -1.2, 1.15, 2.6, 3.9, BAMBOO_B)
    gable_end(p, 1.2, 1.15, 2.6, 3.9, BAMBOO_A)
    gable_roof(p, 3.46, 1.75, 2.66, 4.05, NIPA_A, NIPA_EDGE, strips=5)
    # Door with a frame, a propped window beside it and one on the side.
    p.box(WOOD_DARK, (0.72, 0.06, 1.12), loc=(0.35, -1.2, 1.86))
    p.box(WOOD, (0.86, 0.09, 0.08), loc=(0.35, -1.22, 2.45))
    for x in (-0.03, 0.73):
        p.box(WOOD, (0.07, 0.09, 1.15), loc=(x, -1.22, 1.86))
    shutter_window(p, -0.65, -1.2, 2.05, 0.6, "front", BAMBOO_B)
    shutter_window(p, -1.2, 0.2, 2.05, 0.7, "left", BAMBOO_B)
    ladder(p, (0.35, -2.05, 0.0), (0.35, -1.42, 1.18), BAMBOO_A)
    # Banga and a little bench in the silong.
    jar(p, -0.6, 0.4, 0.0, 1.0)
    jar(p, -0.15, 0.7, 0.0, 0.75)
    p.box(WOOD, (0.9, 0.3, 0.07), loc=(0.6, 0.6, 0.42))
    for x in (0.25, 0.95):
        p.box(WOOD_DARK, (0.07, 0.25, 0.4), loc=(x, 0.6, 0.2))
    p.finish()


def build_house_bukal():
    """Isla Bukal: a fishing family's house by the water. Taller stilts, plank walls with blue
    shutters, a front veranda with a rail, a nipa gable roof, a batalan (wash platform) on
    the side with a banga, and a net hung to dry."""
    p = Part("HouseBukal", seed=61)
    rng = random.Random(62)
    for x in (-1.3, 0.0, 1.3):
        for y in (-1.9, -1.1, 1.1):
            p.cone(shade_z(WOOD_WET, WOOD_DARK, 0.0, 0.8), 6, 0.1, 0.1, 1.55, loc=(x, y, 0.77))
    p.box(WOOD, (2.9, 3.2, 0.16), loc=(0, -0.38, 1.55), jitter=0.05)  # floor and veranda
    # Plank walls, horizontal, two shades.
    for k in range(6):
        z = 1.7 + k * 0.21
        c = WOOD if k % 2 == 0 else mix(WOOD, BAMBOO_B, 0.5)
        p.box(c, (2.5, 0.07, 0.2), loc=(0, -1.0, z), jitter=0.04)
        p.box(c, (2.5, 0.07, 0.2), loc=(0, 1.1, z), jitter=0.04)
        p.box(c, (0.07, 2.1, 0.2), loc=(-1.25, 0.05, z), jitter=0.04)
        p.box(c, (0.07, 2.1, 0.2), loc=(1.25, 0.05, z), jitter=0.04)
    for x in (-1.27, 1.27):
        for y in (-1.02, 1.12):
            p.box(WOOD_DARK, (0.13, 0.13, 1.35), loc=(x, y, 2.28))
    gable_end(p, -1.25, 1.05, 2.95, 4.05, BAMBOO_B)
    gable_end(p, 1.25, 1.05, 2.95, 4.05, BAMBOO_B)
    # Roof: ridge along X over the room, reaching out over the veranda in front.
    gable_roof(p, 3.3, 2.05, 2.75, 4.2, NIPA_B, NIPA_EDGE, strips=4)
    # Door and blue shutters.
    p.box(WOOD_DARK, (0.7, 0.06, 1.1), loc=(0.0, -1.04, 2.2))
    for x in (-0.36, 0.36):
        p.box(SHUTTER_BLUE, (0.1, 0.08, 1.12), loc=(x, -1.06, 2.2))
    for x in (-0.85, 0.85):
        p.box(WOOD_DARK, (0.42, 0.06, 0.42), loc=(x, -1.04, 2.35))
        for s in (-1, 1):
            p.box(SHUTTER_BLUE, (0.22, 0.05, 0.46), loc=(x + s * 0.34, -1.09, 2.35), rot=(0, 0, s * 0.5), jitter=0.03)
    # Veranda rail.
    for x in (-1.35, -0.7, 0.7, 1.35):
        p.rod(BAMBOO_A, (x, -1.95, 1.6), (x, -1.95, 2.2), 0.04)
    p.rod(BAMBOO_A, (-1.4, -1.95, 2.2), (-0.55, -1.95, 2.2), 0.04)
    p.rod(BAMBOO_A, (0.55, -1.95, 2.2), (1.4, -1.95, 2.2), 0.04)
    ladder(p, (0.0, -2.7, 0.0), (0.0, -2.0, 1.55), BAMBOO_B, rungs=5)
    # Batalan on the -X side: a slatted platform with a water jar.
    for k in range(6):
        p.box(BAMBOO_A if k % 2 else BAMBOO_B, (0.14, 1.4, 0.06), loc=(-1.55 - k * 0.17, 0.0, 1.32), jitter=0.04)
    for y in (-0.6, 0.6):
        p.cone(WOOD_DARK, 6, 0.06, 0.06, 1.3, loc=(-2.4, y, 0.65))
    jar(p, -2.05, 0.25, 1.35, 0.85)
    # A fishing net drying between two poles at the +X side.
    for y in (-1.2, 0.9):
        p.rod(BAMBOO_GREEN, (2.2, y, 0.0), (2.2, y, 2.0), 0.04)
    p.poly(lambda co, nrm: mix((0.45, 0.5, 0.42), (0.6, 0.62, 0.5), (co.z - 0.6) / 1.4),
           [(2.2, -1.2, 1.95), (2.2, 0.9, 1.95), (2.22, 0.75, 0.7), (2.22, -1.05, 0.6)], [[0, 1, 2, 3]], kind="two")
    for k in range(5):
        y = -1.1 + k * 0.48
        p.ico((0.95, 0.75, 0.25), 0.06, loc=(2.24, y, 1.95))  # floats
    p.finish()


def build_house_loro():
    """Isla Loro: a jungle house on tall log stilts. Dark plank walls with a painted band in
    the parrots' colours, a very steep cogon roof that comes down low, a long ladder and a
    lantern by the door."""
    p = Part("HouseLoro", seed=71)
    for x in (-1.1, 1.1):
        for y in (-1.1, 1.1):
            p.cone(shade_z(WOOD_WET, TRUNK_LOW, 0.0, 2.0), 7, 0.16, 0.13, 2.2, loc=(x, y, 1.1), jitter=0.04)
    for z in (0.7, 1.5):  # cross braces
        p.rod(WOOD_DARK, (-1.1, -1.1, z), (1.1, -1.1, z + 0.5), 0.05)
        p.rod(WOOD_DARK, (1.1, 1.1, z), (-1.1, 1.1, z + 0.5), 0.05)
    p.box(WOOD_DARK, (2.8, 2.8, 0.18), loc=(0, 0, 2.2), jitter=0.05)
    # Plank walls, vertical, dark red-brown.
    for i in range(9):
        o = -1.0 + i * 0.25
        c = PLANK_RED if i % 2 == 0 else mix(PLANK_RED, WOOD_DARK, 0.35)
        p.box(c, (0.25, 0.07, 1.2), loc=(o, -1.05, 2.9), jitter=0.04)
        p.box(c, (0.25, 0.07, 1.2), loc=(o, 1.05, 2.9), jitter=0.04)
        p.box(c, (0.07, 0.25, 1.2), loc=(-1.05, o, 2.9), jitter=0.04)
        p.box(c, (0.07, 0.25, 1.2), loc=(1.05, o, 2.9), jitter=0.04)
    # Painted band of triangles under the eaves: red, yellow and green, like the parrots.
    colours = [TRIM_RED, TRIM_YELLOW, TRIM_GREEN]
    for side in range(4):
        for k in range(8):
            t = -0.95 + k * 0.27
            c = colours[(k + side) % 3]
            if side == 0:
                pts = [(t - 0.12, -1.1, 3.42), (t + 0.12, -1.1, 3.42), (t, -1.1, 3.2)]
            elif side == 1:
                pts = [(t + 0.12, 1.1, 3.42), (t - 0.12, 1.1, 3.42), (t, 1.1, 3.2)]
            elif side == 2:
                pts = [(-1.1, t + 0.12, 3.42), (-1.1, t - 0.12, 3.42), (-1.1, t, 3.2)]
            else:
                pts = [(1.1, t - 0.12, 3.42), (1.1, t + 0.12, 3.42), (1.1, t, 3.2)]
            p.poly(c, pts, [[0, 1, 2]], kind="two")
    # Door and a small window.
    p.box(WOOD_DARK, (0.66, 0.06, 0.95), loc=(0, -1.09, 2.78))
    p.box(TRIM_YELLOW, (0.8, 0.08, 0.07), loc=(0, -1.11, 3.28))
    p.box(WOOD_DARK, (0.06, 0.45, 0.4), loc=(-1.09, 0.2, 2.95))
    # Very steep cogon roof in tiers, coming down low over the walls.
    tiers = ((2.35, 1.5, 1.0, 3.75, COGON), (1.6, 0.8, 1.1, 4.7, COGON_DARK), (0.9, 0.0, 1.3, 5.75, COGON))
    for r1, r2, depth, z, c in tiers:
        p.cone(shade_z(COGON_DARK, c, z - depth / 2, z + depth / 2), 4, r1, r2, depth, loc=(0, 0, z),
               rot=(0, 0, math.pi / 4), jitter=0.04)
    p.cone(WOOD_DARK, 6, 0.06, 0.0, 0.7, loc=(0, 0, 6.6))
    # A long ladder and a lantern by the door.
    ladder(p, (0.0, -2.2, 0.0), (0.0, -1.3, 2.18), BAMBOO_B, rungs=7)
    p.rod(WOOD_DARK, (0.55, -1.1, 3.25), (0.55, -1.45, 3.25), 0.025)
    p.box((1.0, 0.85, 0.4), (0.16, 0.16, 0.22), loc=(0.55, -1.45, 3.05))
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
    ("island_tahanan", build_island_tahanan),
    ("medal_stand", build_medal_stand),
    ("signpost", build_signpost),
    ("island_bukal", build_island_bukal),
    ("island_loro", build_island_loro),
    ("hut", build_hut),
    ("house_bukal", build_house_bukal),
    ("house_loro", build_house_loro),
    ("dock", build_dock),
    ("raft", build_raft),
    ("palm_tree", build_palm),
    ("rock", build_rock),
    # People, animals, fish and the rod are in make_characters.py (rigged and animated).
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
    only = argv[1:]  # model names to build (all when none are given)
    for file_name, build in MODELS:
        if only and file_name not in only:
            continue
        clear_scene()
        for mat in list(bpy.data.materials):
            bpy.data.materials.remove(mat)
        build()
        export(out_dir, file_name)


if __name__ == "__main__":  # make_characters.py imports the helpers above without running this
    main()
