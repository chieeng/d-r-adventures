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
SAND = (0.90, 0.83, 0.67)
SAND_WET = (0.74, 0.66, 0.52)
SAND_DEEP = (0.55, 0.62, 0.55)
GRASS = (0.47, 0.66, 0.30)
GRASS_DARK = (0.31, 0.50, 0.24)
GRASS_LIGHT = (0.62, 0.74, 0.36)
GRASS_DRY = (0.70, 0.70, 0.42)
SOIL = (0.48, 0.38, 0.24)
SHALLOW_LIGHT = (0.55, 0.78, 0.73)
SHALLOW_MID = (0.29, 0.58, 0.64)
SEA = (0.14, 0.42, 0.56)  # same as assets/materials/sea.tres so the edge blends in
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


def bark_skin(base, g, s=1.0, moss=0.5):
    """Bark that is not one flat colour: long vertical streaks of dark and pale, pale lichen
    blotches, and green moss on the lower trunk and on the tops of the limbs. Colours come
    from the vertex position, so neighbouring pieces of one tree blend into each other."""
    dark = tint(base, 0.42)
    pale = mix(base, (0.82, 0.78, 0.70), 0.5)
    lichen = (0.70, 0.73, 0.62)
    moss_c = (0.30, 0.42, 0.18)

    def paint(co, n):
        streak = 0.5 + 0.5 * math.sin(co.x * 7.3 + co.y * 5.9 + math.sin(co.z * 0.9) * 2.0)
        band = 0.5 + 0.5 * math.sin(co.z * 1.7 + co.x * 0.6)
        c = mix(dark, pale, 0.05 + 0.75 * streak * (0.6 + 0.4 * band))
        blot = math.sin(co.x * 0.9 + co.z * 1.3) * math.sin(co.y * 1.1 - co.z * 0.8)
        if blot > 0.35:
            c = mix(c, lichen, (blot - 0.35) * 1.8)
        h = (co.z - g) / s
        m = moss * (max(0.0, 1.0 - h / 3.0) + 0.6 * max(0.0, n.z))
        return mix(c, moss_c, min(0.9, m))
    return paint


# ---------------------------------------------------------------- materials
# One flat material whose base colour is the vertex colour. "two" is double-sided (leaves,
# water); "shirt" is recoloured per person in Godot.
KINDS = {"flat": False, "two": True, "shirt": False, "foam": True}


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

    force_kind = None  ## when set (a house to walk into), every piece is this kind: one surface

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
        kind = self.force_kind or kind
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
                alpha = rgb[3] if len(rgb) > 3 else 1.0  # only the foam uses alpha
                # Stored as sRGB on purpose: the exporter copies the numbers as they are and
                # Godot reads glTF vertex colours as sRGB, so the game shows the palette exactly.
                loop[self.col] = tint(rgb[:3], k) + (alpha,)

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

    def rod(self, color, a, b, r, segments=6, jitter=0.0, kind="flat", caps=True):
        """A thin cylinder from point a to point b (poles, ropes, pipes)."""
        a, b = Vector(a), Vector(b)
        d = b - a
        res = bmesh.ops.create_cone(self.bm, cap_ends=caps, cap_tris=False, segments=segments,
                                    radius1=r, radius2=r, depth=d.length)
        rot = Vector((0, 0, 1)).rotation_difference(d).to_euler()
        return self._place(res["verts"], color, (a + b) / 2, rot, (1, 1, 1), jitter, kind)

    def poly(self, color, points, faces, loc=(0, 0, 0), rot=(0, 0, 0), jitter=0.0, kind="flat"):
        verts = [self.bm.verts.new(p) for p in points]
        for f in faces:
            self.bm.faces.new([verts[i] for i in f])
        return self._place(verts, color, loc, rot, (1, 1, 1), jitter, kind)

    # --- designed shapes (same arguments as ico / rod, so they drop in without moving
    # anything): a leaf clump of a few big flat facets, a boulder of flat planes, and a
    # gently bent, tapered limb. Each takes its variant from this part's own generator.

    def _library(self, shapes, color, radius, loc, scale, jitter, kind, form):
        verts_co, faces = shapes[self.rng.randrange(len(shapes))]
        yaw = self.rng.uniform(0, 2 * math.pi)
        verts = [self.bm.verts.new(co) for co in verts_co]
        for f in faces:
            self.bm.faces.new([verts[i] for i in f])
        m = (Matrix.Translation(loc) @ Matrix.Diagonal((scale[0] * radius, scale[1] * radius,
             scale[2] * radius, 1.0)) @ Matrix.Rotation(yaw, 4, "Z"))
        bmesh.ops.transform(self.bm, matrix=m, verts=verts)
        self.paint(verts, form_shade(color) if form else color, jitter * 0.35, kind)
        return verts

    def clump(self, color, radius, loc=(0, 0, 0), scale=(1, 1, 1), sub=1, jitter=0.0, kind="flat"):
        """A clump of foliage: a few merged lobes cut to big flat facets, lit from above and
        dark underneath (replaces an icosphere of the same size)."""
        return self._library(clump_shapes(), color, radius, loc, scale, jitter, kind, True)

    def boulder(self, color, radius, loc=(0, 0, 0), scale=(1, 1, 1), sub=1, jitter=0.0, kind="flat"):
        """A boulder of a few large flat planes (replaces an icosphere rock of the same size)."""
        return self._library(rock_shapes(), color, radius, loc, scale, jitter, kind, True)

    def bush(self, color, radius, loc=(0, 0, 0), scale=(1, 1, 1), sub=1, jitter=0.0, kind="flat"):
        """A leafy bush (replaces an icosphere of the same size): a body clump, two smaller
        lobes breaking its outline, and a fringe of single leaves poking out of the sides
        and top, so it reads as foliage and never as a green stone."""
        loc = Vector(loc)
        sc = Vector(scale)
        rng = self.rng
        verts = list(self.clump(color, radius * 0.72, loc=tuple(loc), scale=tuple(sc), jitter=jitter, kind=kind))
        for k in range(2):
            a = rng.uniform(0, 2 * math.pi)
            off = Vector((math.cos(a) * sc.x, math.sin(a) * sc.y, 0.0)) * radius * 0.55
            off.z = radius * sc.z * rng.uniform(0.15, 0.45)
            verts += self.clump(color, radius * rng.uniform(0.45, 0.6), loc=tuple(loc + off),
                                scale=tuple(sc), jitter=jitter, kind=kind)
        for k in range(16):
            lift = rng.uniform(1.05, 1.4)
            light = (lambda co, n, lift=lift: tint(color(co, n) if callable(color) else color, lift))
            a = k * 2 * math.pi / 16 * 3 + rng.uniform(-0.3, 0.3)
            up = rng.uniform(-0.2, 0.9)
            d = Vector((math.cos(a) * math.sqrt(1 - up * up) * sc.x, math.sin(a) * math.sqrt(1 - up * up) * sc.y,
                        up * sc.z)).normalized()
            base = loc + Vector((d.x * sc.x, d.y * sc.y, d.z * sc.z)) * radius * 0.5
            tip = base + (d + Vector((0, 0, 0.3))).normalized() * radius * rng.uniform(0.7, 1.0)
            w = (tip - base).cross(Vector((0, 0, 1)))
            w = (w.normalized() if w.length > 1e-4 else Vector((1, 0, 0))) * radius * 0.24
            midp = base + (tip - base) * 0.45
            self.poly(light, [tuple(base), tuple(midp + w), tuple(tip), tuple(midp - w)], [[0, 1, 2, 3]],
                      kind="two", jitter=jitter)
        return verts

    def grade(self, ground=0.0, ao_height=1.2, desat=0.12):
        """Shades a built model like a painted one: darker toward the ground and in the
        shade under floors and eaves (faces looking down), a little lift on faces looking
        up, and the colours a touch less saturated so the houses sit in the calmer world."""
        for f in self.bm.faces:
            n = f.normal
            for loop in f.loops:
                c = loop[self.col]
                r, g, b = c[0], c[1], c[2]
                lum = 0.3 * r + 0.59 * g + 0.11 * b
                r, g, b = (r + (lum - r) * desat, g + (lum - g) * desat, b + (lum - b) * desat)
                h = max(0.0, min(1.0, (loop.vert.co.z - ground) / ao_height))
                k = 0.62 + 0.38 * h * h * (3 - 2 * h)
                if n.z < -0.3:
                    k *= 0.68
                elif n.z > 0.5:
                    k *= 1.06
                loop[self.col] = (min(1.0, r * k), min(1.0, g * k), min(1.0, b * k), c[3])

    def limb(self, color, a, b, r, segments=6, jitter=0.0, kind="flat", caps=True, taper=0.72, bend=0.08):
        """A trunk or branch from a to b that bends a little and thins toward b (replaces a
        straight rod). Two pieces with a soft bend, 4 or 5 sides."""
        a, b = Vector(a), Vector(b)
        d = b - a
        length = d.length
        if length < 1e-4:
            return []
        side = d.orthogonal().normalized()
        side = Matrix.Rotation(self.rng.uniform(0, 2 * math.pi), 3, d.normalized()) @ side
        sway = side * length * bend * self.rng.uniform(0.5, 1.0)
        pts = [a + d * t + sway * math.sin(math.pi * t) for t in (0.0, 0.5, 1.0)]
        sides = max(4, min(5, segments))
        rings = []
        for i, c in enumerate(pts):
            tg = (pts[min(i + 1, 2)] - pts[max(i - 1, 0)]).normalized()
            u = tg.orthogonal().normalized()
            v = tg.cross(u).normalized()
            rr = r * (1.0 - (1.0 - taper) * i / 2)
            rings.append([self.bm.verts.new(c + (u * math.cos(k * 2 * math.pi / sides)
                          + v * math.sin(k * 2 * math.pi / sides)) * rr) for k in range(sides)])
        for r0, r1 in zip(rings, rings[1:]):
            for k in range(sides):
                self.bm.faces.new((r0[k], r0[(k + 1) % sides], r1[(k + 1) % sides], r1[k]))
        if caps:  # the foot is under the ground; only the end shows
            self.bm.faces.new(rings[-1])
        verts = [v for ring in rings for v in ring]
        self.paint(verts, color, jitter * 0.35, kind)
        return verts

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


def form_shade(color):
    """Wraps a colour (tuple or function) with soft form shading: tops catch the sky, the
    undersides fall dark. This is what makes a clump read as a solid shape."""
    def shade(co, n):
        c = color(co, n) if callable(color) else color
        if n.z < 0.0:
            c = mix(c, tint(c, 0.55), -n.z * 0.9)
        else:
            c = mix(c, mix(c, (0.95, 0.95, 0.80), 0.18), n.z * n.z)
        return c
    return shade


_CLUMPS = None
_ROCKS = None


def _take_mesh(obj):
    me = obj.data
    shape = ([v.co.copy() for v in me.vertices], [list(p.vertices) for p in me.polygons])
    bpy.data.objects.remove(obj, do_unlink=True)
    bpy.data.meshes.remove(me)
    return shape


def _normalise(obj):
    """Scales a mesh object so its farthest vertex sits 1 m from the origin."""
    me = obj.data
    far = max(v.co.length for v in me.vertices) or 1.0
    me.transform(Matrix.Diagonal((1 / far, 1 / far, 1 / far, 1.0)))


def _decimate(obj, ratio=None, planar=None):
    mod = obj.modifiers.new("dec", "DECIMATE")
    if planar is not None:
        mod.decimate_type = "DISSOLVE"
        mod.angle_limit = math.radians(planar)
    else:
        mod.ratio = ratio
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(obj.evaluated_get(dg))
    old = obj.data
    obj.modifiers.clear()
    obj.data = me
    bpy.data.meshes.remove(old)


def clump_shapes():
    """Eight foliage clumps, each two to four merged lobes (metaballs) cut down to about 40
    big flat facets (about 22 triangles, the cost of the icosphere it replaces), sized to a 1 m radius. Built once per run, always the same."""
    global _CLUMPS
    if _CLUMPS is None:
        rng = random.Random(404)
        _CLUMPS = []
        for k in range(8):
            mb = bpy.data.metaballs.new("clump")
            mb.resolution = mb.render_resolution = 0.16
            mb.threshold = 0.6
            for j in range(rng.randint(2, 4)):
                e = mb.elements.new(type="ELLIPSOID")
                e.co = (rng.uniform(-0.35, 0.35), rng.uniform(-0.35, 0.35), rng.uniform(-0.15, 0.2)) if j else (0, 0, 0)
                e.radius = rng.uniform(0.55, 0.75) if j else 0.8
                e.size_x, e.size_y, e.size_z = 1.0, rng.uniform(0.85, 1.0), rng.uniform(0.75, 0.9)
            obj = bpy.data.objects.new("clump", mb)
            bpy.context.scene.collection.objects.link(obj)
            bpy.context.view_layer.update()
            dg = bpy.context.evaluated_depsgraph_get()
            me = bpy.data.meshes.new_from_object(obj.evaluated_get(dg))
            bpy.data.objects.remove(obj, do_unlink=True)
            bpy.data.metaballs.remove(mb)
            mobj = bpy.data.objects.new("clump_m", me)
            bpy.context.scene.collection.objects.link(mobj)
            _decimate(mobj, ratio=min(1.0, 13 / max(1, len(me.polygons))))
            _normalise(mobj)
            _CLUMPS.append(_take_mesh(mobj))
    return _CLUMPS


def rock_shapes():
    """Eight boulders: a lumpy, subdivided cube cut to flat planes, sized to a 1 m radius."""
    global _ROCKS
    if _ROCKS is None:
        from mathutils import noise
        rng = random.Random(505)
        _ROCKS = []
        for k in range(8):
            bm = bmesh.new()
            bmesh.ops.create_cube(bm, size=2.0)
            bmesh.ops.subdivide_edges(bm, edges=bm.edges[:], cuts=3, use_grid_fill=True)
            off = Vector((rng.uniform(0, 50), rng.uniform(0, 50), rng.uniform(0, 50)))
            for v in bm.verts:
                dn = v.co.normalized()
                r = 1.0 + 0.28 * noise.noise(dn * 1.3 + off) + 0.08 * noise.noise(dn * 3.1 + off)
                v.co = Vector((dn.x * 1.12, dn.y, dn.z * 0.8)) * r
            me = bpy.data.meshes.new("rock")
            bm.to_mesh(me)
            bm.free()
            obj = bpy.data.objects.new("rock", me)
            bpy.context.scene.collection.objects.link(obj)
            _decimate(obj, ratio=0.1)
            _decimate(obj, planar=9)
            _normalise(obj)
            _ROCKS.append(_take_mesh(obj))
    return _ROCKS


def split_tiles(name, size):
    """Cuts a finished object into square tiles (by each face's middle), one object per tile
    named name_i_j, so the game draws only the tiles in view. The faces are not changed."""
    src = bpy.data.objects[name]
    keys = {}
    for f in src.data.polygons:
        c = f.center
        keys.setdefault((math.floor(c.x / size), math.floor(c.y / size)), []).append(f.index)
    for (i, j), faces in keys.items():
        mesh = src.data.copy()
        bm = bmesh.new()
        bm.from_mesh(mesh)
        keep = set(faces)
        bm.faces.ensure_lookup_table()
        bmesh.ops.delete(bm, geom=[f for f in bm.faces if f.index not in keep], context="FACES")
        bm.to_mesh(mesh)
        bm.free()
        mesh.name = "%s_%d_%d" % (name, i + 50, j + 50)
        obj = bpy.data.objects.new(mesh.name, mesh)
        bpy.context.scene.collection.objects.link(obj)
    bpy.data.objects.remove(src, do_unlink=True)
    print("TILES", name, len(keys))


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
    foam_ring(lambda ag: sand_r(-ag) + 1.31)  # the sand skirt reaches the water 1.31 m out


# ---------------------------------------------------------------- shared scenery helpers
# Foam at the waterline, trees of a few kinds, the islands' landmark trees, rock outcrops
# and sea stacks. Positions are in Godot coordinates (x east, z south); Blender's are
# (x, -z, y), as everywhere in this file.

FOAM_WHITE = (1.0, 1.0, 1.0)
LEAF_YELLOW = (0.48, 0.58, 0.27)
LEAF_BLUE = (0.15, 0.34, 0.28)
BARK = (0.40, 0.31, 0.22)
BARK_LIGHT = (0.58, 0.48, 0.36)
STRATA = [(0.50, 0.46, 0.42), (0.62, 0.58, 0.52), (0.44, 0.42, 0.40), (0.70, 0.66, 0.58)]


def waterline(height, cx, cz, ag, r0, r1, step=0.1):
    """How far out from (cx, cz), along angle ag, the land goes under the water."""
    r = r0
    while r < r1:
        if height(cx + math.cos(ag) * r, cz + math.sin(ag) * r) < -0.04:
            return r
        r += step
    return r1


def foam_ring(radius, cx=0.0, cz=0.0, n=96):
    """A ring of foam on the water at the shore. `radius(ag)` is the waterline. The vertex
    colour's alpha says how far out a point is (0 at the sand, 1 at the outer edge): the
    game's foam shader makes the waves from it (assets/materials/foam.gdshader)."""
    f = Part("Foam", seed=40)
    pts, faces = [], []
    outs = [(-0.45, 0.0), (0.35, 0.35), (1.5, 1.0)]
    for out, t in outs:
        for i in range(n):
            ag = i * 2 * math.pi / n
            r = radius(ag) + out
            pts.append((cx + r * math.cos(ag), -(cz + r * math.sin(ag)), -0.02))
    for ring in range(len(outs) - 1):
        o, q = ring * n, (ring + 1) * n
        for i in range(n):
            k = (i + 1) % n
            faces.append([o + i, o + k, q + k, q + i])

    def colour(co, nrm):
        d = math.hypot(co.x - cx, co.y + cz)
        r = radius(math.atan2(-co.y - cz, co.x - cx))
        return FOAM_WHITE + (max(0.0, min(1.0, (d - r + 0.45) / 1.95)),)
    f.poly(colour, pts, faces, kind="foam")
    f.finish()


# Bamboo clumps are heavy (hundreds of canes and leaf blades), so while an island that has
# them is built they go into ground cells of their own ("CanopyBamboo_i_j"), which the game
# draws only near the camera (IslandLooks.cull_far_bamboo). None: into the tree's part.
BAMBOO_CELLS = None


def tree(p, leaves, x, z, g, rng, kind=None, green=None):
    """One jungle tree of a few kinds; trunk and leaves both go into `leaves` (no collision:
    the child's ground check rays from above and would stand on a trunk's top)."""
    kind = kind or rng.choices(["round", "umbrella", "mango", "bamboo"], [45, 25, 20, 10])[0]
    pick = rng.choice([LEAF_DARK, LEAF_MID, LEAF_LIGHT, LEAF_YELLOW, LEAF_BLUE])
    # Fewer greens, so the woods read as a few big masses: the bluish and yellowish picks
    # fold into the dark and light greens.
    green = green or {LEAF_BLUE: LEAF_DARK, LEAF_YELLOW: LEAF_LIGHT}.get(pick, pick)
    own = leaves.rng
    if kind == "round":  # a short trunk that forks into two or three limbs, a clump on each
        tall = rng.uniform(2.6, 4.2)
        fork = Vector((x, -z, g + tall * 0.62))
        leaves.limb(mix(TRUNK_LOW, WOOD_DARK, 0.4), (x, -z, g - 0.3), tuple(fork), rng.uniform(0.15, 0.24) * 1.15,
                    segments=5, jitter=0.05, taper=0.8)
        size = rng.uniform(1.3, 2.0) * 1.12
        col = shade_z(LEAF_DARK, green, g + tall - size, g + tall + size)
        main = Vector((x + own.uniform(-0.3, 0.3), -z + own.uniform(-0.3, 0.3), g + tall + size * 0.35))
        leaves.limb(BARK, tuple(fork), tuple(main - Vector((0, 0, size * 0.4))), 0.11, segments=4)
        leaves.clump(col, size, loc=tuple(main), scale=(1.15, 1.15, 0.78), jitter=0.08)
        ang = rng.uniform(0, 2 * math.pi)
        side = Vector((x + math.cos(ang) * size * 0.85, -(z + math.sin(ang) * size * 0.85),
                       g + tall + rng.uniform(-0.1, 0.5)))
        leaves.limb(BARK, tuple(fork), tuple(side - Vector((0, 0, size * 0.25))), 0.08, segments=4)
        leaves.clump(col, size * rng.uniform(0.55, 0.75), loc=tuple(side), scale=(1.1, 1.1, 0.75), jitter=0.08)
        if own.random() < 0.6:  # a third, lower limb on the other side
            a2 = ang + math.pi + own.uniform(-0.6, 0.6)
            low = Vector((x + math.cos(a2) * size * 0.7, -(z + math.sin(a2) * size * 0.7), g + tall * 0.85))
            leaves.limb(BARK, tuple(fork), tuple(low - Vector((0, 0, 0.2))), 0.07, segments=4)
            leaves.clump(col, size * 0.5, loc=tuple(low), scale=(1.1, 1.1, 0.7), jitter=0.08)
        return g + tall + size * 1.15
    if kind == "umbrella":  # a tall forest tree with a flat crown over the others
        tall = rng.uniform(6.0, 8.0)
        lean = (rng.uniform(-0.4, 0.4), rng.uniform(-0.4, 0.4))
        top = (x + lean[0], z + lean[1], g + tall)
        leaves.limb(BARK_LIGHT, (x, -z, g - 0.3), (top[0], -top[1], top[2]), rng.uniform(0.22, 0.3), segments=6,
                   jitter=0.05)
        col = shade_z(LEAF_DARK, green, top[2] - 0.6, top[2] + 1.4)
        crown = Vector((top[0], -top[1], top[2] - 0.9))
        for k in range(3):  # limbs spread out from below the crown to its flat pads
            ang = k * 2.1 + rng.uniform(0, 0.6)
            r = rng.uniform(1.0, 1.6) * 1.25
            at = Vector((top[0] + math.cos(ang) * r, -(top[1] + math.sin(ang) * r), top[2] + rng.uniform(0.2, 0.6)))
            leaves.limb(BARK_LIGHT, tuple(crown), tuple(at - Vector((0, 0, 0.3))), 0.1, segments=4)
            leaves.clump(col, rng.uniform(1.4, 1.9) * 1.15, loc=tuple(at), scale=(1.5, 1.5, 0.42), jitter=0.08)
        return top[2] + 1.0
    if kind == "mango":  # low and wide, a dense dark crown
        tall = rng.uniform(1.6, 2.4)
        leaves.limb(BARK, (x, -z, g - 0.3), (x, -z, g + tall), rng.uniform(0.22, 0.3), segments=5, jitter=0.05)
        col = shade_z(LEAF_DARK, mix(green, LEAF_DARK, 0.3), g + tall, g + tall + 3.0)
        top = Vector((x, -z, g + tall))
        for k in range(4):  # one wide dome over three low limbs
            ang = k * 1.6 + rng.uniform(0, 0.5)
            r = 0.0 if k == 0 else rng.uniform(1.0, 1.5) * 1.2
            at = Vector((x + math.cos(ang) * r, -(z + math.sin(ang) * r), g + tall + 1.1 + (0.5 if k == 0 else 0.0)))
            if k:
                leaves.limb(BARK, tuple(top), tuple(at - Vector((0, 0, 0.5))), 0.1, segments=4)
            leaves.clump(col, rng.uniform(1.2, 1.7) * 1.12, loc=tuple(at), scale=(1.1, 1.1, 0.8), sub=1, jitter=0.07)
        return g + tall + 2.8
    # bamboo: a dense clump of tall, nearly straight canes
    # (drawn from its own generator, seeded with as many draws as the old clump used, so
    # every tree after it on the island stays where it was)
    return bamboo(leaves, x, z, g, random.Random(sum(rng.random() for _ in range(28))))


def bamboo(leaves, x, z, g, rng, s=1.0):
    """A kawayan clump: twenty-odd straight green canes packed close at the foot and leaning
    out a little, ringed with pale nodes, and feathery sprays of narrow leaves along their
    upper half that droop at the ends. Returns the height of the top (where a bird sits)."""
    if BAMBOO_CELLS is not None:
        leaves = BAMBOO_CELLS.at(x, z)
    cane_lo = (0.20, 0.34, 0.15)
    cane_hi = (0.40, 0.55, 0.23)
    leaf_lo = (0.16, 0.32, 0.12)
    leaf_hi = (0.46, 0.66, 0.24)
    top_h = g + rng.uniform(6.2, 7.2) * s
    canes = rng.randint(18, 24)
    for k in range(canes):
        if k == 0:                         # the middle cane: the clump's top
            a, r, tall, lean = 0.0, 0.0, top_h - g, 0.15 * s
        else:
            a = rng.uniform(0, 2 * math.pi)
            r = math.sqrt(rng.random()) * 0.95 * s
            tall = rng.uniform(0.62, 0.95) * (top_h - g)
            lean = (0.15 + 0.9 * r / s) * s * rng.uniform(0.6, 1.2)
        d = (math.cos(a), math.sin(a))
        foot = Vector((x + d[0] * r, z + d[1] * r, g - 0.2))
        tip = Vector((x + d[0] * (r + lean), z + d[1] * (r + lean), g + tall))
        bow = (foot + tip) / 2 + Vector((d[0], d[1], 0.0)) * lean * 0.12
        shade = rng.uniform(0.0, 0.25)
        col = lambda co, n, lo=g, hi=g + tall, sh=shade: tint(mix(cane_lo, cane_hi, (co.z - lo) / (hi - lo)),
                                                                1.0 - sh + 0.15 * max(0.0, n.z))
        rad = rng.uniform(0.045, 0.07) * s
        leaves.rod(col, (foot.x, -foot.y, foot.z), (bow.x, -bow.y, bow.z), rad, segments=4, caps=False)
        leaves.rod(col, (bow.x, -bow.y, bow.z), (tip.x, -tip.y, tip.z), rad * 0.8, segments=4)
        # Nodes: pale rings up the cane.
        step = rng.uniform(0.75, 0.95) * s
        h = rng.uniform(0.3, 0.7) * s
        while h < tall * 0.62:             # higher up the leaves hide them
            t = h / tall
            q = foot + (tip - foot) * t + Vector((d[0], d[1], 0.0)) * lean * 0.12 * (1 - abs(2 * t - 1))
            node_c = mix(mix(cane_lo, cane_hi, t), (0.70, 0.72, 0.52), 0.35)
            leaves.rod(node_c, (q.x, -q.y, q.z - 0.02), (q.x, -q.y, q.z + 0.02), rad * 1.2, segments=4, caps=False)
            h += step
        # Leaf sprays on the upper half: a few narrow blades fanning out and drooping.
        sprays = rng.randint(5, 7)
        for j in range(sprays):
            t = 0.45 + 0.55 * (j + rng.uniform(0.2, 0.8)) / sprays
            q = foot + (tip - foot) * t
            sa = a + rng.uniform(-1.6, 1.6) if r > 0 else rng.uniform(0, 2 * math.pi)
            for b in range(rng.randint(4, 6)):
                ba = sa + rng.uniform(-0.9, 0.9)
                ln = rng.uniform(0.6, 1.05) * s
                bd = (math.cos(ba), math.sin(ba))
                base = (q.x, -q.y, q.z)
                tipb = (q.x + bd[0] * ln, -(q.y + bd[1] * ln), q.z - rng.uniform(0.15, 0.45) * s)
                _leaf(leaves, base, tipb, (-bd[1], -bd[0], 0.0), 0.07 * s, 0.12 * s, leaf_lo, leaf_hi)
        # A plume at the very tip.
        for b in range(5):
            ba = rng.uniform(0, 2 * math.pi)
            bd = (math.cos(ba), math.sin(ba))
            ln = rng.uniform(0.5, 0.8) * s
            base = (tip.x, -tip.y, tip.z)
            tipb = (tip.x + bd[0] * ln, -(tip.y + bd[1] * ln), tip.z + rng.uniform(-0.25, 0.2) * s)
            _leaf(leaves, base, tipb, (-bd[1], -bd[0], 0.0), 0.07 * s, 0.15 * s, leaf_lo, leaf_hi)
    # A little soft leaf mass inside the top, so the clump reads full from afar.
    for k in range(7):
        a = rng.uniform(0, 2 * math.pi)
        r = rng.uniform(0.3, 1.5) * s
        hh = g + (top_h - g) * rng.uniform(0.6, 0.9)
        leaves.ico(lambda co, n: mix(leaf_lo, leaf_hi, 0.3 + 0.5 * max(0.0, n.z)), rng.uniform(0.8, 1.15) * s,
                   loc=(x + math.cos(a) * r, -(z + math.sin(a) * r), hh), scale=(1.3, 1.3, 0.8), sub=0, jitter=0.1)
    return top_h


def acacia(leaves, x, z, g, s=1.0, green=None, seed=1):
    """A landmark: an acacia seen from the sea. A gnarled trunk that forks low into many
    spreading limbs, a wide crown of flat, layered foliage pads (dark underneath, sunlit on
    top), and bare roots spreading over a small mound of earth."""
    rng = random.Random(seed)
    green = green or LEAF_MID
    bark = mix(BARK, (0.45, 0.42, 0.38), 0.35)
    skin = bark_skin(bark, g, s, moss=0.45)
    # The mound and the roots over it.
    leaves.cone(lambda co, n: mix(SOIL, MOSS, 0.35 + 0.3 * max(0.0, n.z)), 9, 1.9 * s, 0.7 * s, 0.35 * s,
                loc=(x, -z, g - 0.05), jitter=0.06)
    for k in range(9):
        a = k * 2 * math.pi / 9 + rng.uniform(-0.2, 0.2)
        reach = rng.uniform(1.6, 2.6) * s
        mid = (x + math.cos(a) * reach * 0.5, z + math.sin(a) * reach * 0.5)
        end = (x + math.cos(a + rng.uniform(-0.3, 0.3)) * reach, z + math.sin(a + rng.uniform(-0.3, 0.3)) * reach)
        leaves.rod(skin, (x + math.cos(a) * 0.2 * s, -(z + math.sin(a) * 0.2 * s), g + 0.5 * s),
                   (mid[0], -mid[1], g + 0.22 * s), 0.11 * s, segments=4)
        leaves.rod(skin, (mid[0], -mid[1], g + 0.22 * s), (end[0], -end[1], g - 0.08), 0.06 * s, segments=3)
        if rng.random() < 0.6:  # a fork in the root
            fa = a + rng.choice([-0.6, 0.6])
            leaves.rod(skin, (mid[0], -mid[1], g + 0.2 * s),
                       (mid[0] + math.cos(fa) * 0.8 * s, -(mid[1] + math.sin(fa) * 0.8 * s), g - 0.05), 0.04 * s,
                       segments=3)

    pads = []

    def limb(start, d, length, radius, depth):
        # Two bent pieces per limb, so nothing is perfectly straight.
        kink = (d + Vector((rng.uniform(-0.25, 0.25), rng.uniform(-0.25, 0.25), rng.uniform(-0.1, 0.15)))).normalized()
        mid = start + kink * length * 0.5
        end = mid + d * length * 0.5
        leaves.limb(skin, tuple(start), tuple(mid), radius, segments=6 if depth == 0 else 4, jitter=0.12)
        leaves.limb(skin, tuple(mid), tuple(end), radius * 0.82, segments=6 if depth == 0 else 4, jitter=0.12)
        if depth >= 3:
            pads.append(end)
            return
        forks = 3 if depth == 0 else rng.choice([2, 2, 3])
        base_a = math.atan2(d.y, d.x) if depth else rng.uniform(0, 2 * math.pi)
        for k in range(forks):
            a = base_a + (k - (forks - 1) / 2) * (1.0 if depth else 2 * math.pi / forks) + rng.uniform(-0.3, 0.3)
            rise = (0.78, 0.38, 0.16)[depth] + rng.uniform(-0.1, 0.1)
            nd = Vector((math.cos(a) * (1 - rise), math.sin(a) * (1 - rise), rise)).normalized()
            limb(end, nd, length * rng.uniform(0.7, 0.85), radius * 0.62, depth + 1)
            if depth >= 1 and rng.random() < 0.5:  # a few twigs that carry a pad of their own
                pads.append(end + nd * length * 0.35 + Vector((0, 0, 0.2 * s)))

    lean = Vector((rng.uniform(-0.15, 0.15), rng.uniform(-0.15, 0.15), 1.0)).normalized()
    limb(Vector((x, -z, g - 0.3)), lean, 3.0 * s, 0.42 * s, 0)

    # The crown: flat pads of foliage, a few overlapping flattened blobs each, in layers.
    under = mix(LEAF_DARK, green, 0.25)
    top = mix(green, LEAF_LIGHT, 0.45)
    zs = [p.z for p in pads]
    z0, z1 = min(zs) - 0.6 * s, max(zs) + 0.6 * s
    col = lambda co, n: mix(under, top, 0.25 + 0.55 * max(0.0, n.z) + 0.2 * (co.z - z0) / max(0.1, z1 - z0))
    for c in pads:
        for k in range(rng.randint(2, 3)):
            off = Vector((rng.uniform(-0.6, 0.6) * s, rng.uniform(-0.6, 0.6) * s, rng.uniform(-0.1, 0.15) * s))
            size = rng.uniform(0.75, 1.15) * s
            leaves.clump(col, size, loc=tuple(c + off), scale=(2.0, 1.8, 0.3), sub=1, jitter=0.08)


def balete(leaves, x, z, g, s=1.0, seed=2):
    """Isla Loro's landmark: a huge, old balete. Its trunk is a tall column of hundreds of
    roots grown together, hanging straight down like a curtain; out of its top rise great
    pale limbs, steep like a fan, carrying a high, airy crown of leaf clusters, with leafy
    shoots growing on the trunk itself and thin aerial roots dropping from the lower limbs."""
    rng = random.Random(seed)
    bark_dark = mix(BARK, (0.28, 0.24, 0.20), 0.45)
    bark_mid = mix(BARK, BARK_LIGHT, 0.5)
    bark_pale = mix(BARK_LIGHT, (0.70, 0.66, 0.58), 0.3)
    column = 8.5 * s                       # height of the root column
    foot_r, top_r = 2.9 * s, 1.9 * s

    # The core, dark, so the gaps between root strands read as depth.
    leaves.cone(bark_skin(bark_dark, g, s, 0.6), 10, foot_r * 0.82, top_r * 0.8, column, loc=(x, -z, g + column / 2 - 0.3))
    # The root curtain: many near-vertical strands round the core, wavering a little.
    strands = 34
    for k in range(strands):
        a0 = k * 2 * math.pi / strands + rng.uniform(-0.08, 0.08)
        col = mix(bark_dark, bark_pale, rng.uniform(0.0, 1.0))
        out = rng.uniform(0.0, 0.25) * s
        thick = rng.uniform(0.12, 0.26) * s
        prev = None
        for i in range(5):
            t = i / 4
            r = foot_r + out - (foot_r - top_r) * t ** 0.7 + (0.5 * s if i == 0 else 0.0)
            a = a0 + math.sin(t * 3.0 + k) * 0.06
            pt = (x + math.cos(a) * r, -(z + math.sin(a) * r), g - 0.3 + t * column)
            if prev:
                leaves.rod(bark_skin(col, g, s, 0.7), prev, pt, thick * (1.15 - 0.3 * t), segments=4, jitter=0.12)
            prev = pt
    # Loose roots standing a little off the column, reaching the ground.
    for k in range(10):
        a = rng.uniform(0, 2 * math.pi)
        r = foot_r + rng.uniform(0.4, 1.1) * s
        top_h = g + rng.uniform(4.0, 7.5) * s
        tx, tz = x + math.cos(a) * (r - 0.6 * s), z + math.sin(a) * (r - 0.6 * s)
        leaves.rod(bark_skin(mix(bark_mid, bark_pale, rng.uniform(0, 1)), g, s, 0.5), (tx, -tz, top_h),
                   (x + math.cos(a) * r, -(z + math.sin(a) * r), g - 0.2), 0.07 * s, segments=4)

    foliage = []                           # (centre, size) of every leaf cluster
    hangs = []                             # limb segments aerial roots drop from

    def limb(base, d, length, radius, depth):
        end = base + d * length
        bend = base + d * length * 0.5 + Vector((rng.uniform(-0.3, 0.3), rng.uniform(-0.3, 0.3), 0.0)) * length * 0.25
        col = bark_skin(mix(bark_mid, bark_pale, 0.4 + 0.2 * depth), g, s, 0.35)
        leaves.limb(col, (base.x, -base.y, base.z), (bend.x, -bend.y, bend.z), radius, segments=5, jitter=0.12)
        leaves.limb(col, (bend.x, -bend.y, bend.z), (end.x, -end.y, end.z), radius * 0.8, segments=5, jitter=0.12)
        if depth <= 1 and d.z < 0.85:
            hangs.append((base, end))
        if depth >= 2:
            foliage.append((end, rng.uniform(1.3, 1.9) * s))
            foliage.append((bend + Vector((0, 0, 0.4 * s)), rng.uniform(0.9, 1.3) * s))
            return
        if depth == 1:                     # leaves along the upper half of the limb too
            foliage.append((bend + Vector((rng.uniform(-1, 1), rng.uniform(-1, 1), 0.6)) * s, rng.uniform(1.0, 1.5) * s))
        for k in range(rng.randint(2, 3)):
            a = math.atan2(d.y, d.x) + rng.uniform(-0.9, 0.9)
            rise = d.z + rng.uniform(-0.15, 0.1)
            flat = math.sqrt(max(0.05, 1 - rise * rise))
            nd = Vector((math.cos(a) * flat, math.sin(a) * flat, rise)).normalized()
            limb(end, nd, length * rng.uniform(0.55, 0.7), radius * 0.6, depth + 1)

    # Great limbs rising steeply out of the top of the column, fanned all round.
    for k in range(7):
        a = k * 2 * math.pi / 7 + rng.uniform(-0.25, 0.25)
        rise = rng.uniform(0.72, 0.9)
        flat = math.sqrt(1 - rise * rise)
        d = Vector((math.cos(a) * flat, math.sin(a) * flat, rise))
        base = Vector((x + math.cos(a) * top_r * 0.5, z + math.sin(a) * top_r * 0.5, g + column - 0.6 * s))
        limb(base, d, rng.uniform(5.5, 7.0) * s, 0.42 * s, 0)
    # One or two lower limbs reaching out sideways, the way old balete spread.
    for k in range(2):
        a = rng.uniform(0, 2 * math.pi)
        d = Vector((math.cos(a) * 0.82, math.sin(a) * 0.82, 0.57)).normalized()
        base = Vector((x + math.cos(a) * top_r, z + math.sin(a) * top_r, g + column * 0.8))
        limb(base, d, 5.0 * s, 0.3 * s, 1)

    # The crown: loose clusters, dark beneath and sunlit on top, sky showing between.
    lo = g + column
    hi = g + column + 13.0 * s
    under = mix(LEAF_DARK, (0.10, 0.22, 0.12), 0.3)
    top = mix(LEAF_LIGHT, (0.78, 0.90, 0.45), 0.35)
    for c, size in foliage:
        lift = min(1.0, max(0.0, (c.z - lo) / (hi - lo)))
        col = (lambda lf: lambda co, n: mix(under, top, min(1.0, 0.1 + 0.5 * max(0.0, n.z) ** 1.5 + 0.4 * lf)))(lift)
        for j in range(3):
            off = Vector((rng.uniform(-0.8, 0.8), rng.uniform(-0.8, 0.8), rng.uniform(-0.5, 0.4))) * size
            q = c + off
            leaves.clump(col, size * rng.uniform(0.8, 1.15), loc=(q.x, -q.y, q.z), scale=(1.2, 1.2, 0.95),
                       sub=1, jitter=0.1)
    # Leafy shoots growing on the trunk and in the forks, as on the old trees.
    for k in range(7):
        a = rng.uniform(0, 2 * math.pi)
        h = g + rng.uniform(0.45, 1.0) * column
        r = foot_r - (foot_r - top_r) * (h - g) / column + 0.3 * s
        leaves.clump(lambda co, n: mix(under, LEAF_MID, 0.4 + 0.4 * max(0.0, n.z)), rng.uniform(0.6, 1.0) * s,
                   loc=(x + math.cos(a) * r, -(z + math.sin(a) * r), h), scale=(1.2, 1.2, 0.8), sub=1, jitter=0.1)

    # Aerial roots: thin, straight down from the lower limbs; some reach the ground.
    for base, end in hangs:
        for k in range(rng.randint(3, 5)):
            t = rng.uniform(0.2, 0.9)
            hp = base + (end - base) * t
            grounded = rng.random() < 0.4
            bottom = g - 0.2 if grounded else hp.z - rng.uniform(2.0, 5.0) * s
            if hp.z - bottom < 1.0:
                continue
            leaves.rod(bark_skin(mix(bark_pale, bark_dark, rng.uniform(0, 0.4)), g, s, 0.25), (hp.x, -hp.y, hp.z), (hp.x, -hp.y, bottom),
                       (0.07 if grounded else 0.035) * s, segments=4 if grounded else 3)


def outcrop(p, x, z, g, rng, s=1.0):
    """Layered rock standing out of a hillside, with a grassy cap: the cliffs."""
    yaw = rng.uniform(0, math.pi)
    tiers = rng.randint(2, 4)
    w, d, h = rng.uniform(3.0, 4.5) * s, rng.uniform(2.2, 3.4) * s, 0.0
    base = g - 0.6
    for k in range(tiers):
        tall = rng.uniform(1.0, 1.8) * s
        colour = STRATA[(k + rng.randint(0, 3)) % len(STRATA)]
        p.box(colour, (w, d, tall), loc=(x, -z, base + h + tall / 2), rot=(0, 0, yaw + rng.uniform(-0.15, 0.15)),
              jitter=0.05)
        h += tall
        w *= rng.uniform(0.7, 0.85)
        d *= rng.uniform(0.7, 0.85)
    p.box(mix(GRASS_DARK, JUNGLE_LIGHT, 0.5), (w * 1.12, d * 1.12, 0.25 * s), loc=(x, -z, base + h + 0.1),
          rot=(0, 0, yaw), jitter=0.05)
    for k in range(3):
        ang = rng.uniform(0, 2 * math.pi)
        size = rng.uniform(0.5, 0.9) * s
        p.boulder(shade_z(ROCK_LOW, ROCK_HIGH, g - 1, g + 2), size,
              loc=(x + math.cos(ang) * 2.4 * s, -(z + math.sin(ang) * 2.4 * s), g), scale=(1.0, 0.9, 0.7), jitter=0.07)
    return base + h


def sea_stack(p, x, z, rng, s=1.0):
    """A rock pillar standing in the shallows, layered like the cliffs, with a green top."""
    h = rng.uniform(3.0, 5.5) * s
    w = rng.uniform(1.6, 2.6) * s
    yaw = rng.uniform(0, math.pi)
    y = -0.6
    while y < h:
        tall = rng.uniform(0.8, 1.4) * s
        p.box(STRATA[rng.randint(0, 3)], (w, w * 0.8, tall), loc=(x, -z, y + tall / 2), rot=(0, 0, yaw + rng.uniform(-0.2, 0.2)),
              jitter=0.05)
        y += tall
        w *= rng.uniform(0.82, 0.95)
    p.box(GRASS_DARK, (w * 1.1, w * 0.9, 0.25), loc=(x, -z, y + 0.08), rot=(0, 0, yaw))
    p.bush(mix(LEAF_DARK, LEAF_MID, 0.5), w * 0.55, loc=(x, -z, y + 0.4), scale=(1.0, 1.0, 0.6), jitter=0.08)


# ---------------------------------------------------------------- Isla Tahanan, the home island
# The same flat middle as island_home (grass at 1.25, sand at 1.0, so every prop in
# home_island.tscn still stands on it), with ground of its own round it: a grassy hill behind
# the hut (north-west), a low rocky point with tide pools (south-west), a small sandy cove
# (south-east) and sand paths from the hut to Mang Ambo and the dock (east beach kept).
# Godot coordinates (x east, z south) turned into Blender's (x, -z) when the points are made.

TAHANAN_HILL = (-6.0, -14.0)
TAHANAN_HILL_R = 7.5
TAHANAN_HILL_H = 5.0
TAHANAN_HILL_DIR = math.radians(-112)
TAHANAN_TREE = (-6.0, -14.6)              # the acacia on the hilltop (IslandLooks.LANDMARKS)     # the island grows this way for the hill
TAHANAN_POINT_DIR = math.radians(118)     # the rocky point
TAHANAN_COVE_DIR = math.radians(58)       # the cove
TAHANAN_POOLS = [(-7.6, 14.2, 0.9), (-8.9, 16.6, 0.65), (-6.4, 17.0, 0.55)]  # x, z, radius
TAHANAN_PATHS = [
    [(-3.7, -1.0), (-1.5, 1.4), (2.0, 2.4), (6.0, 2.4), (9.0, 2.2), (11.6, 2.0)],  # the hut's stairs -> dock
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


def _tahanan_south(x, z):
    """The first island: the village's flat middle, the hill, the rocky point, the cove."""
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


# The north highland (pilot of the bigger home island): a second, larger body of land joined to
# the first one behind the hill. Its ground rises gently towards the north-west and ends in a
# grassy cliff over the sea; a meadow with a pond lies on its east side, and a stream runs from
# the pond to the east beach. Paths go from the garden to the pond and up to the cliff top.
NORTH_C = (-2.0, -27.0)          # centre of the highland's outline
NORTH_RX, NORTH_RZ = 19.0, 17.0
NORTH_CLIFF_DIR = math.radians(-128)   # the cliff faces this way (north-west)
NORTH_RISE = 8.5                 # how high the ground climbs towards the cliff
NORTH_KNOLL = (-13.0, -27.0, 2.6, 5.5)   # x, z, height, radius: a round knoll on the slope
NORTH_POND = (7.0, -24.0, 3.3)   # x, z, radius
NORTH_STREAM = [(7.0, -24.0), (10.5, -23.0), (13.5, -21.6), (16.5, -21.0), (19.0, -21.2), (22.0, -21.6)]
NORTH_PATHS = [
    [(0.4, -3.0), (0.8, -7.0), (2.4, -12.0), (3.8, -16.5), (5.0, -20.0)],          # garden -> pond
    [(3.8, -16.5), (0.0, -20.5), (-3.8, -25.0), (-7.5, -30.0), (-10.5, -34.5)],   # -> the cliff top
]
NORTH_LOOKOUT = (-11.0, -35.5)
LEAF_GOLD = (0.94, 0.72, 0.26)
LEAF_ORANGE = (0.92, 0.50, 0.20)
LEAF_BLOSSOM = (0.96, 0.67, 0.75)
FAR_HAZE = (0.40, 0.56, 0.62)
CLIFF_BANDS = [(0.88, 0.66, 0.44), (0.76, 0.54, 0.38), (0.93, 0.76, 0.54), (0.70, 0.50, 0.36), (0.84, 0.62, 0.42)]


def north_shape(x, z):
    """(outline distance e: 1 at the grass edge, how much the cliff is here)"""
    cx, cz = NORTH_C
    a = math.atan2(z - cz, x - cx)
    wob = 1.0 + 0.07 * math.sin(3 * a + 0.5) + 0.04 * math.sin(7 * a + 1.3)
    e = math.hypot((x - cx) / NORTH_RX, (z - cz) / NORTH_RZ) / wob
    return e, _lobe(a, NORTH_CLIFF_DIR, 0.42)


def north_rise(x, z):
    cx, cz = NORTH_C
    dx, dz = math.cos(NORTH_CLIFF_DIR), math.sin(NORTH_CLIFF_DIR)
    along = (x - cx) * dx + (z - cz) * dz
    side = abs((x - cx) * -dz + (z - cz) * dx)
    h = NORTH_RISE * _smooth((along + 3.0) / 17.0) ** 1.3 * _smooth((15.0 - side) / 9.0)
    kx, kz, kh, kr = NORTH_KNOLL
    h += kh * _smooth(1.0 - math.hypot(x - kx, z - kz) / kr)
    # Gentle rolls so the meadow is never a table top.
    h += 0.45 * math.sin(x * 0.27 + 0.4) * math.sin(z * 0.23 + 1.1) * _smooth((-z - 14.0) / 6.0)
    return h


def _north_carve(x, z):
    px, pz, pr = NORTH_POND
    dp = math.hypot(x - px, z - pz)
    cut = 1.0 * _smooth((pr + 1.0 - dp) / 1.6)
    ds = _line_dist((x, z), NORTH_STREAM)
    cut = max(cut, 0.75 * _smooth((1.3 - ds) / 0.8))
    return cut


def north_height(x, z):
    e, cliff = north_shape(x, z)
    metres = (e - 1.0) * 17.0                     # roughly metres past the grass edge
    sand_m = 2.2 * (1.0 - cliff)                  # no beach under the cliff
    if metres < 0.0:
        h = 1.25
    elif metres < 0.6:
        h = 1.25 - 0.25 * _smooth(metres / 0.6)
    elif metres < sand_m:
        h = 1.0
    else:
        h = 1.0 - 1.6 * _smooth((metres - max(sand_m, 0.6)) / (2.4 - 1.6 * cliff))
    inland = _smooth(-metres / (3.0 - 2.4 * cliff))   # the highland drops steeply at the cliff
    h += north_rise(x, z) * inland
    h -= _north_carve(x, z) * _smooth(-metres / 1.5 + 0.6)
    return h


def tahanan_height(x, z):
    return max(_tahanan_south(x, z), north_height(x, z))


def tahanan_in_north(x, z):
    return north_height(x, z) > _tahanan_south(x, z) + 0.001


def north_ground_col(x, z, h, nrm):
    e, cliff = north_shape(x, z)
    metres = (e - 1.0) * 17.0
    if nrm.z < 0.62 and h > 1.2:
        # The cliff and the steep banks: layered rock, mossy where it leans back.
        band = CLIFF_BANDS[int((h + 0.35 * math.sin(x * 0.7 + z * 0.4)) * 1.1) % len(CLIFF_BANDS)]
        band = mix(band, MOSS, max(0.0, (nrm.z - 0.3) * 2.5))
        streak = 0.5 + 0.5 * math.sin(x * 2.3 + z * 1.7)
        return mix(band, mix(GRASS_DARK, MOSS, 0.5), 0.35 * streak * _smooth((h - 6.0) / 3.0))
    sand_m = 2.2 * (1.0 - cliff)
    if metres > sand_m:
        return mix(SAND_WET, SAND_DEEP, (metres - sand_m) / 2.4)
    if metres > 0.35:
        return mix(SAND, SAND_WET, (metres - 0.35) / 1.8)
    noise = math.sin(x * 0.45) + math.sin(z * 0.37 + 1.3) + math.sin((x + z) * 0.21)
    col = mix(GRASS_DARK, GRASS_LIGHT, (noise + 3.0) / 6.0)
    up = north_rise(x, z) / NORTH_RISE
    col = mix(col, GRASS_DRY, max(0.0, up - 0.45) * 0.9)  # sun-dried towards the cliff top
    col = mix(col, GRASS_DRY, (metres + 1.5) / 1.5)
    if nrm.z < 0.85:
        col = mix(col, MOSS, (0.85 - nrm.z) * 2.0)
    px, pz, pr = NORTH_POND
    dp = math.hypot(x - px, z - pz)
    if dp < pr + 0.9:
        col = mix(col, SOIL, _smooth((pr + 0.9 - dp) / 0.8) * 0.7)  # the muddy bank
    if _line_dist((x, z), NORTH_STREAM) < 1.1:
        col = mix(col, mix(SOIL, ROCK_LOW, 0.5), 0.6)
    for path in NORTH_PATHS:
        dp = _line_dist((x, z), path)
        if dp < 0.85:
            col = mix(col, PATH_COLOUR, _smooth((0.85 - dp) / 0.45))
    return col


def build_far_range():
    """Hazy hills and mountains far out on every side of the sea: depth for the horizon.
    Two rows (green hills in front, taller blue mountains behind), rounded, few faces; the
    game's haze (fog) fades them towards the sky's colour, more the further they are."""
    p = Part("FarRange", seed=60)
    rng = random.Random(61)
    rows = [  # distance, count, height, width, colour at the foot, colour on top
        (320.0, 22, (30.0, 62.0), (100.0, 150.0), (0.14, 0.26, 0.32), (0.30, 0.42, 0.48)),
        (225.0, 30, (8.0, 18.0), (60.0, 100.0), (0.12, 0.28, 0.18), (0.24, 0.42, 0.26)),
    ]
    for dist, count, (h0, h1), (w0, w1), low, high in rows:
        for k in range(count):
            ag = k * 2 * math.pi / count + rng.uniform(-0.06, 0.06)
            r = dist + rng.uniform(-30.0, 30.0)
            tall = rng.uniform(h0, h1)
            wide = rng.uniform(w0, w1)
            x, z = math.cos(ag) * r, math.sin(ag) * r
            col = shade_z(low, high, -4.0, tall * 0.9)
            # A rounded peak: a squashed sphere half under the sea, and a smaller one on its shoulder.
            p.sphere(col, wide * 0.5, u=10, v=6, loc=(x, -z, -wide * 0.12), scale=(1.0, rng.uniform(0.55, 0.8), tall / (wide * 0.38)),
                     jitter=0.03)
            sa = ag + rng.uniform(-0.15, 0.15)
            p.sphere(col, wide * 0.32, u=8, v=5, loc=(math.cos(sa) * (r - 10), -math.sin(sa) * (r - 10), -wide * 0.05),
                     scale=(1.0, 0.7, tall * 0.7 / (wide * 0.25)), jitter=0.03)
    p.finish()


# ---------------------------------------------------------------- island plants (home highland)
# Low-poly plants of the islands, all double-sided leaves in the Canopy mesh (no collision):
# ferns under the trees, gabi (taro) by the water, reeds and lily pads in the pond, vines down
# the cliff, and three Philippine trees: banaba (lilac blossoms), the fire tree (a flame-orange
# crown) and agoho (slim and wispy, on the beach).
BANABA_BLOOM = (0.74, 0.56, 0.90)
FIRE_BLOOM = (0.95, 0.36, 0.16)
AGOHO = (0.20, 0.36, 0.28)
FERN_DARK = (0.16, 0.42, 0.18)
FERN_LIGHT = (0.46, 0.72, 0.28)
GABI_DARK = (0.18, 0.46, 0.24)
GABI_LIGHT = (0.40, 0.68, 0.34)
REED = (0.52, 0.62, 0.30)
CATTAIL = (0.45, 0.30, 0.17)
LILY = (0.30, 0.58, 0.26)
VINE = (0.24, 0.50, 0.22)


def _leaf(part, base, tip, side, width, lift, low, high):
    """One arched leaf blade from base to tip; `side` is the unit vector across it."""
    mid = [(base[i] + tip[i]) / 2 for i in range(3)]
    mid[2] += lift
    l = tuple(mid[i] + side[i] * width for i in range(3))
    r = tuple(mid[i] - side[i] * width for i in range(3))
    z0, z1 = min(base[2], tip[2]), max(mid[2], tip[2]) + 0.01
    part.poly(lambda co, nrm: mix(low, high, (co.z - z0) / (z1 - z0)), [base, l, tip, r], [[0, 1, 2, 3]], kind="two")


def fern(part, x, z, g, rng, s=1.0):
    n = rng.randint(7, 10)
    for k in range(n):
        a = k * 2 * math.pi / n + rng.uniform(-0.25, 0.25)
        ln = rng.uniform(0.75, 1.15) * s
        d = (math.cos(a), math.sin(a))
        base = (x, -z, g + 0.02)
        tip = (x + d[0] * ln, -(z + d[1] * ln), g + rng.uniform(0.05, 0.25) * s)
        _leaf(part, base, tip, (-d[1], -d[0], 0.0), 0.13 * s, 0.45 * s, FERN_DARK, FERN_LIGHT)


def gabi(part, x, z, g, rng, s=1.0):
    for k in range(rng.randint(3, 5)):
        a = rng.uniform(0, 2 * math.pi)
        tall = rng.uniform(0.55, 1.0) * s
        d = (math.cos(a), math.sin(a))
        top = (x + d[0] * 0.25 * s, -(z + d[1] * 0.25 * s), g + tall)
        part.rod(GABI_LIGHT, (x, -z, g - 0.05), top, 0.025 * s, segments=4)
        # The heart-shaped leaf hangs out from the stalk's top, tilted down.
        side = (-d[1], -d[0], 0.0)
        out = (d[0], -d[1], 0.0)
        c = top
        tip = (c[0] + out[0] * 0.65 * s, c[1] + out[1] * 0.65 * s, c[2] - 0.22 * s)
        lw = (c[0] + out[0] * 0.2 * s + side[0] * 0.33 * s, c[1] + out[1] * 0.2 * s + side[1] * 0.33 * s, c[2] - 0.02)
        rw = (c[0] + out[0] * 0.2 * s - side[0] * 0.33 * s, c[1] + out[1] * 0.2 * s - side[1] * 0.33 * s, c[2] - 0.02)
        lb = (c[0] - out[0] * 0.18 * s + side[0] * 0.2 * s, c[1] - out[1] * 0.18 * s + side[1] * 0.2 * s, c[2] + 0.04)
        rb = (c[0] - out[0] * 0.18 * s - side[0] * 0.2 * s, c[1] - out[1] * 0.18 * s - side[1] * 0.2 * s, c[2] + 0.04)
        part.poly(lambda co, nrm: mix(GABI_DARK, GABI_LIGHT, 0.4 + 0.6 * abs(nrm.z)),
                  [c, rb, rw, tip, lw, lb], [[0, 1, 2], [0, 2, 3], [0, 3, 4], [0, 4, 5]], kind="two")


def reeds(part, x, z, g, rng):
    for k in range(rng.randint(7, 11)):
        a = rng.uniform(0, 2 * math.pi)
        r = rng.uniform(0.0, 0.5)
        fx, fz = x + math.cos(a) * r, z + math.sin(a) * r
        tall = rng.uniform(0.9, 1.6)
        lean = (rng.uniform(-0.2, 0.2), rng.uniform(-0.2, 0.2))
        top = (fx + lean[0], -(fz + lean[1]), g + tall)
        _leaf(part, (fx, -fz, g - 0.1), top, (1.0, 0.0, 0.0), 0.025, 0.0, mix(REED, LEAF_DARK, 0.4), REED)
        if rng.random() < 0.45:
            part.rod(CATTAIL, (top[0], top[1], top[2] - 0.32), (top[0], top[1], top[2] - 0.05), 0.045, segments=5)


def lily_pads(part, cx, cz, radius, level, rng, n=7):
    """Lily pads in loose groups: round leaves with the notch cut in, a few overlapping,
    and some with an open pink or white flower."""
    groups = [(rng.uniform(0, 2 * math.pi), rng.uniform(0.35, 0.7) * radius) for _ in range(3)]
    for k in range(n + 4):
        ga, gr = groups[k % 3]
        a = ga + rng.uniform(-0.5, 0.5)
        r = min(radius * 0.85, gr + rng.uniform(-0.6, 0.6))
        x, z = cx + math.cos(a) * r, cz + math.sin(a) * r
        size = rng.uniform(0.18, 0.36)
        notch = rng.uniform(0, 2 * math.pi)
        col = mix(LILY, LEAF_LIGHT, rng.uniform(0.0, 0.45))
        pts = [(x, -z, level + 0.025)]
        for i in range(8):
            t = notch + 0.35 + i * (2 * math.pi - 0.7) / 7
            pts.append((x + math.cos(t) * size, -(z + math.sin(t) * size), level + 0.02))
        part.poly(lambda co, nrm, col=col: mix(col, tint(col, 1.2), 0.5), pts,
                  [[0, i + 1, i + 2] for i in range(7)], kind="two", jitter=0.05)
        if rng.random() < 0.3:
            c = Vector((x, -z, level + 0.05))
            _flower(part, c, Vector((0, 0, 1)), 0.11, rng.choice([LEAF_BLOSSOM, (1.0, 0.97, 0.92)]), 6, rng, cup=0.5)
            part.ico(STAMEN, 0.03, loc=tuple(c + Vector((0, 0, 0.03))), sub=0)


POND_RIM = (0.50, 0.66, 0.56)
POND_MID = (0.27, 0.48, 0.50)
POND_DEEP = (0.11, 0.27, 0.33)
POND_SKY = (0.76, 0.86, 0.86)


def pond(w, cx, cz, radius_at, level, rng, lilies=True, stones=6):
    """Still water that looks deep: rings from a pale shallow rim to a dark middle, a
    couple of pale streaks where the sky shows, a ripple ring, and stones on the bank.
    radius_at(angle) is the pond's edge."""
    n = 20
    rings = [1.0, 0.8, 0.5, 0.22]
    cols = [POND_RIM, mix(POND_RIM, POND_MID, 0.6), POND_MID, mix(POND_MID, POND_DEEP, 0.7)]
    pts = [(cx, -cz, level)]
    for f in rings:
        for i in range(n):
            a = i * 2 * math.pi / n
            r = radius_at(a) * f
            pts.append((cx + math.cos(a) * r, -(cz + math.sin(a) * r), level))
    faces = []
    for j in range(len(rings) - 1):
        o0, o1 = 1 + j * n, 1 + (j + 1) * n
        for i in range(n):
            faces.append([o0 + i, o1 + i, o1 + (i + 1) % n, o0 + (i + 1) % n])
    last = 1 + (len(rings) - 1) * n
    for i in range(n):
        faces.append([last + i, 0, last + (i + 1) % n])

    def depth_col(co, nrm):
        d = math.hypot(co.x - cx, co.y + cz)
        a = math.atan2(-(co.y + cz), co.x - cx)
        t = d / max(0.01, radius_at(a))
        for f, c in zip(rings[1:], cols):
            if t > f + 0.02:
                return c
        return POND_DEEP
    w.poly(depth_col, pts, faces, kind="two")
    # Sky streaks: thin pale slivers across the water.
    for k in range(2):
        a = rng.uniform(0, 2 * math.pi)
        r0 = radius_at(a) * rng.uniform(0.2, 0.45)
        sx, sz = cx + math.cos(a) * r0, cz + math.sin(a) * r0
        ln, wd, ang = radius_at(a) * rng.uniform(0.4, 0.65), rng.uniform(0.14, 0.24), rng.uniform(-0.3, 0.3)
        dx, dz = math.cos(ang), math.sin(ang)
        quad = [(sx - dx * ln, -(sz - dz * ln), level + 0.008), (sx - dz * wd, -(sz + dx * wd), level + 0.008),
                (sx + dx * ln, -(sz + dz * ln), level + 0.008), (sx + dz * wd, -(sz - dx * wd), level + 0.008)]
        w.poly(mix(POND_SKY, POND_MID, 0.45), quad, [[0, 1, 2, 3]], kind="two")
    # A ripple ring.
    a = rng.uniform(0, 2 * math.pi)
    rx, rz = cx + math.cos(a) * radius_at(a) * 0.4, cz + math.sin(a) * radius_at(a) * 0.4
    ring = []
    for i in range(12):
        t = i * 2 * math.pi / 12
        for rr in (0.32, 0.38):
            ring.append((rx + math.cos(t) * rr, -(rz + math.sin(t) * rr), level + 0.01))
    w.poly(mix(POND_SKY, POND_MID, 0.3), ring,
           [[2 * i, 2 * ((i + 1) % 12), 2 * ((i + 1) % 12) + 1, 2 * i + 1] for i in range(12)], kind="two")
    # Stones half in the water at the bank.
    for k in range(stones):
        a = k * 2 * math.pi / max(1, stones) + rng.uniform(-0.3, 0.3)
        r = radius_at(a) * rng.uniform(0.95, 1.08)
        size = rng.uniform(0.18, 0.4)
        w.boulder(lambda co, nrm: mix(ROCK_LOW, ROCK_HIGH, 0.25 + 0.5 * max(0.0, nrm.z)), size,
                  loc=(cx + math.cos(a) * r, -(cz + math.sin(a) * r), level + size * 0.15), scale=(1.2, 1.0, 0.7),
                  jitter=0.06)
    if lilies:
        lily_pads(w, cx, cz, min(radius_at(a) for a in [i * 0.5 for i in range(13)]), level, rng)


def vine(part, x, z, top, bottom, rng):
    """A vine hanging down a cliff face from (x, z) at height `top`."""
    y = top
    px, pz = x, z
    while y > bottom:
        step = rng.uniform(0.5, 0.9)
        nx, nz = px + rng.uniform(-0.15, 0.15), pz + rng.uniform(-0.15, 0.15)
        part.rod(VINE, (px, -pz, y), (nx, -nz, y - step), 0.04, segments=3)
        for leaf in range(2):
            part.ico(mix(VINE, LEAF_LIGHT, rng.uniform(0.0, 0.5)), rng.uniform(0.28, 0.42),
                     loc=(nx + rng.uniform(-0.25, 0.25), -(nz + rng.uniform(-0.25, 0.25)), y - step * rng.uniform(0.4, 1.0)),
                     scale=(1.0, 1.0, 0.75), sub=0, jitter=0.08)
        px, pz, y = nx, nz, y - step


def fallen_log(p, x, z, g, rng):
    a = rng.uniform(0, math.pi)
    ln = rng.uniform(2.2, 3.4)
    d = (math.cos(a) * ln / 2, math.sin(a) * ln / 2)
    r = rng.uniform(0.18, 0.26)
    p.rod(BARK, (x - d[0], -(z - d[1]), g + r * 0.7), (x + d[0], -(z + d[1]), g + r * 0.6), r, segments=6, jitter=0.05)
    p.rod(mix(BARK, MOSS, 0.6), (x - d[0] * 0.7, -(z - d[1] * 0.7), g + r * 1.45),
          (x + d[0] * 0.4, -(z + d[1] * 0.4), g + r * 1.4), r * 0.45, segments=5)  # moss along the top
    p.cone(BARK_LIGHT, 6, r * 0.9, r * 0.9, 0.04, loc=(x + d[0], -(z + d[1]), g + r * 0.6),
           rot=(math.pi / 2, 0, -a + math.pi / 2))


def stump(p, x, z, g, rng):
    r = rng.uniform(0.22, 0.32)
    p.cone(BARK, 7, r * 1.25, r, 0.45, loc=(x, -z, g + 0.15), jitter=0.05)
    p.cone(BARK_LIGHT, 7, r, r, 0.03, loc=(x, -z, g + 0.38))


def banaba(leaves, x, z, g, rng):
    tall = rng.uniform(2.4, 3.2)
    leaves.limb(BARK_LIGHT, (x, -z, g - 0.3), (x, -z, g + tall), 0.2, segments=5, jitter=0.05)
    col = shade_z(LEAF_DARK, LEAF_MID, g + tall - 1.0, g + tall + 2.0)
    crowns = []
    for k in range(3):
        a = k * 2.1 + rng.uniform(0, 0.5)
        r = 0.0 if k == 0 else rng.uniform(0.9, 1.3)
        c = (x + math.cos(a) * r, z + math.sin(a) * r, g + tall + (0.9 if k == 0 else 0.5))
        size = rng.uniform(1.2, 1.6)
        leaves.clump(col, size, loc=(c[0], -c[1], c[2]), scale=(1.0, 1.0, 0.8), jitter=0.07)
        crowns.append((c, size))
    for c, size in crowns:  # the lilac flower spikes on top of the crown
        for k in range(7):
            a = rng.uniform(0, 2 * math.pi)
            up = rng.uniform(0.3, 0.9)
            r = size * math.sqrt(max(0.0, 1.0 - up * up)) * 0.95
            leaves.ico(mix(BANABA_BLOOM, (0.92, 0.82, 0.98), rng.uniform(0, 0.4)), rng.uniform(0.22, 0.34),
                       loc=(c[0] + math.cos(a) * r, -(c[1] + math.sin(a) * r), c[2] + up * size * 0.8),
                       scale=(1.0, 1.0, 1.3), sub=0)
    return g + tall + 2.2


def fire_tree(leaves, x, z, g, rng):
    tall = rng.uniform(3.0, 3.8)
    top = (x + rng.uniform(-0.3, 0.3), z + rng.uniform(-0.3, 0.3), g + tall)
    leaves.limb(BARK, (x, -z, g - 0.3), (top[0], -top[1], top[2]), 0.24, segments=6, jitter=0.05)
    for k in range(5):
        a = k * 2 * math.pi / 5 + rng.uniform(-0.2, 0.2)
        end = (top[0] + math.cos(a) * 2.0, top[1] + math.sin(a) * 2.0, top[2] + rng.uniform(0.5, 1.0))
        leaves.limb(BARK, (top[0], -top[1], top[2] - 0.2), (end[0], -end[1], end[2]), 0.1, segments=4)
        leaves.clump(shade_z(LEAF_DARK, LEAF_MID, end[2] - 0.6, end[2] + 0.6), rng.uniform(1.2, 1.5),
                   loc=(end[0], -end[1], end[2] + 0.3), scale=(1.4, 1.4, 0.45), jitter=0.07)
        leaves.clump(mix(FIRE_BLOOM, (1.0, 0.55, 0.20), rng.uniform(0, 0.5)), rng.uniform(1.0, 1.3),
                   loc=(end[0], -end[1], end[2] + 0.75), scale=(1.35, 1.35, 0.4), jitter=0.08)
    leaves.clump(FIRE_BLOOM, 1.5, loc=(top[0], -top[1], top[2] + 1.2), scale=(1.4, 1.4, 0.45), jitter=0.08)
    return top[2] + 1.6


def agoho(leaves, x, z, g, rng):
    tall = rng.uniform(6.0, 8.5)
    lean = (rng.uniform(-0.5, 0.5), rng.uniform(-0.5, 0.5))
    leaves.limb(BARK, (x, -z, g - 0.3), (x + lean[0], -(z + lean[1]), g + tall), 0.14, segments=5, jitter=0.05)
    tiers = 5
    for k in range(tiers):
        t = (k + 1) / (tiers + 1)
        cx, cz = x + lean[0] * (0.35 + t * 0.65), z + lean[1] * (0.35 + t * 0.65)
        y = g + tall * (0.35 + t * 0.62)
        w = 1.3 * (1.0 - t * 0.7)
        leaves.cone(mix(AGOHO, LEAF_LIGHT, t * 0.35), 7, w, w * 0.25, 1.1, loc=(cx, -cz, y),
                    rot=(rng.uniform(-0.1, 0.1), rng.uniform(-0.1, 0.1), rng.uniform(0, 3.0)), jitter=0.07)
    return g + tall + 0.6


# The home island's signature plants: sampaguita (the national flower, a low jasmine bush
# with small white star flowers) and gumamela (hibiscus, a taller shrub with big red or pink
# five-petal flowers and a yellow stamen).
GLOSSY_DARK = (0.08, 0.27, 0.15)
GLOSSY_LIGHT = (0.24, 0.45, 0.23)
GUMAMELA_REDS = [(0.92, 0.12, 0.16), (0.98, 0.42, 0.55), (0.96, 0.30, 0.12), (0.88, 0.10, 0.30)]
SAMPAGUITA = (1.0, 0.99, 0.95)
STAMEN = (1.0, 0.86, 0.25)


def _flower(part, c, n, radius, colour, petals=5, rng=None, cup=0.35):
    """A flat flower facing `n` at point c: `petals` rounded petals round a centre."""
    n = Vector(n).normalized()
    u = n.cross(Vector((0, 0, 1)))
    if u.length < 0.01:
        u = Vector((1, 0, 0))
    u.normalize()
    v = n.cross(u)
    c = Vector(c)
    turn = rng.uniform(0, 1.2) if rng else 0.0
    for k in range(petals):
        a = turn + k * 2 * math.pi / petals
        d = u * math.cos(a) + v * math.sin(a)
        side = u * math.cos(a + math.pi / 2) + v * math.sin(a + math.pi / 2)
        tip = c + d * radius + n * radius * cup
        left = c + d * radius * 0.55 + side * radius * 0.42 + n * radius * cup * 0.4
        right = c + d * radius * 0.55 - side * radius * 0.42 + n * radius * cup * 0.4
        part.poly(colour, [tuple(c), tuple(left), tuple(tip), tuple(right)], [[0, 1, 2, 3]], kind="two")


def gumamela(part, x, z, g, rng, s=1.0):
    tall = rng.uniform(1.2, 1.7) * s
    for k in range(3):  # woody stems
        a = rng.uniform(0, 2 * math.pi)
        part.rod(BARK, (x, -z, g - 0.1), (x + math.cos(a) * 0.3 * s, -(z + math.sin(a) * 0.3 * s), g + tall * 0.6), 0.04,
                 segments=4)
    col = shade_z(GLOSSY_DARK, GLOSSY_LIGHT, g, g + tall + 0.3)
    blobs = []
    for k in range(5):
        a = rng.uniform(0, 2 * math.pi)
        r = 0.0 if k == 0 else rng.uniform(0.25, 0.45) * s
        size = rng.uniform(0.38, 0.52) * s
        c = (x + math.cos(a) * r, z + math.sin(a) * r, g + rng.uniform(0.45, 1.0) * tall)
        part.bush(col, size, loc=(c[0], -c[1], c[2]), scale=(1.0, 1.0, 0.9), sub=1, jitter=0.08)
        blobs.append((c, size))
    red = rng.choice(GUMAMELA_REDS)
    for k in range(rng.randint(6, 9)):
        c, size = rng.choice(blobs)
        a = rng.uniform(0, 2 * math.pi)
        up = rng.uniform(-0.1, 0.7)
        d = Vector((math.cos(a) * math.sqrt(1 - up * up), -math.sin(a) * math.sqrt(1 - up * up), up))
        at = Vector((c[0], -c[1], c[2])) + d * size * 0.98
        _flower(part, at, d, 0.17 * s, mix(red, (1.0, 0.75, 0.75), rng.uniform(0, 0.15)), 5, rng)
        part.rod(STAMEN, tuple(at), tuple(at + d * 0.16 * s), 0.012, segments=3)
        part.ico(STAMEN, 0.025, loc=tuple(at + d * 0.17 * s), sub=0)


def sampaguita(part, x, z, g, rng, s=1.0):
    tall = rng.uniform(0.55, 0.85) * s
    col = shade_z(GLOSSY_DARK, mix(GLOSSY_LIGHT, LEAF_LIGHT, 0.3), g, g + tall + 0.3)
    blobs = []
    for k in range(4):
        a = rng.uniform(0, 2 * math.pi)
        r = 0.0 if k == 0 else rng.uniform(0.2, 0.4) * s
        size = rng.uniform(0.28, 0.4) * s
        c = (x + math.cos(a) * r, z + math.sin(a) * r, g + rng.uniform(0.35, 0.75) * tall)
        part.bush(col, size, loc=(c[0], -c[1], c[2]), scale=(1.15, 1.15, 0.85), sub=1, jitter=0.08)
        blobs.append((c, size))
    for k in range(rng.randint(14, 20)):
        c, size = rng.choice(blobs)
        a = rng.uniform(0, 2 * math.pi)
        up = rng.uniform(0.15, 0.95)
        d = Vector((math.cos(a) * math.sqrt(1 - up * up), -math.sin(a) * math.sqrt(1 - up * up), up))
        at = Vector((c[0], -c[1], c[2])) + d * size * 1.0
        if rng.random() < 0.25:  # a bud
            part.ico(SAMPAGUITA, 0.035 * s, loc=tuple(at), scale=(1, 1, 1.5), sub=0)
        else:
            _flower(part, at, d, 0.07 * s, SAMPAGUITA, rng.choice([5, 6, 8]), rng, cup=0.15)
            part.ico(mix(SAMPAGUITA, STAMEN, 0.4), 0.015, loc=tuple(at + d * 0.01), sub=0)


class PlantCells:
    """Small plants grouped by ground cell, each cell its own mesh ("CanopyPlants_i_j": no
    collision, no grass). The game hides a cell when the camera is far from it, so a view
    across the whole island does not draw every flower."""
    SIZE = 16.0

    def __init__(self, seed, prefix="CanopyPlants"):
        self.parts = {}
        self.seed = seed
        self.prefix = prefix

    def at(self, x, z):
        key = (math.floor(x / self.SIZE), math.floor(z / self.SIZE))
        if key not in self.parts:
            self.parts[key] = Part("%s_%d_%d" % (self.prefix, key[0] + 50, key[1] + 50), seed=self.seed + len(self.parts))
        return self.parts[key]

    def finish(self):
        for part in self.parts.values():
            part.finish()


def build_island_tahanan():
    step = 0.6
    p = Part("Island", seed=21)
    xs = [-27.0 + i * step for i in range(int(54 / step) + 1)]
    zs = [-49.8 + i * step for i in range(int(75.8 / step) + 1)]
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
                if d < sand + max(point, 0.0) + 2.6 or north_shape(xs[a], zs[b])[0] < 1.0 + 5.0 / 17.0:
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
        if tahanan_in_north(x, z):
            return north_ground_col(x, z, h, nrm)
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

    # Shallows following the whole shore (lighter and wider in the cove), in bands from the
    # palest turquoise at the sand out to the open sea's blue.
    shore_c = (0.0, -14.0)
    shore = {}

    def shore_r(ag):
        key = round(ag, 4)
        if key not in shore:
            shore[key] = waterline(tahanan_height, shore_c[0], shore_c[1], ag, 4.0, 80.0, step=0.15)
        return shore[key]

    def shallow_col(co, nrm):
        x, z = co.x - shore_c[0], -co.y - shore_c[1]
        ag = math.atan2(z, x)
        r = shore_r(round(ag * 140 / (2 * math.pi)) * 2 * math.pi / 140)
        cove = _lobe(math.atan2(-co.y, co.x), TAHANAN_COVE_DIR, 0.3)
        t = max(0.0, (math.hypot(x, z) - r - 0.5 - 2.5 * cove) / 7.0)
        return mix(SHALLOW_LIGHT, SHALLOW_MID, t * 1.6) if t < 0.6 else mix(SHALLOW_MID, SEA, (t - 0.6) / 0.4)
    n = 140
    ring_pts = []
    for out in (9.0, 5.5, 2.5, 0.5, -2.5):
        for i in range(n):
            ag = i * 2 * math.pi / n
            r = shore_r(ag) + out
            ring_pts.append((shore_c[0] + r * math.cos(ag), -(shore_c[1] + r * math.sin(ag)), -0.05))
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
        if math.hypot(x + 4.3, z + 5.0) < 6.5:
            continue  # keep clear of the hut (it is big enough to walk into now)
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
        p.bush(bush_col, size, loc=(x, -z, y + size * 0.45), scale=(1.1, 1.0, 0.8), jitter=0.08)
        p.bush(bush_col, size * 0.7, loc=(x + 0.4, -z - 0.2, y + size * 0.7), scale=(1.0, 1.0, 0.8),
              jitter=0.08)
    # Layered rock on the hill's seaward side and two sea stacks off the rocky point.
    for x, z, size in [(-9.5, -21.5, 0.6), (-3.0, -22.0, 0.5)]:
        outcrop(p, x, z, tahanan_height(x, z), rng, size)
    for ag, out, size in [(math.radians(126), 4.5, 0.55), (math.radians(108), 6.0, 0.4)]:
        r = waterline(tahanan_height, 0, 0, ag, 8.0, 40.0) + out
        sea_stack(p, math.cos(ag) * r, math.sin(ag) * r, rng, size)

    # The highland: layered rock where the slope breaks, mossy boulders with grass on top,
    # sea stacks under the cliff, and flowering bushes along the paths.
    north_rng = random.Random(31)
    for x, z, size in [(-17.5, -24.0, 0.7), (-6.0, -40.5, 0.8), (-14.5, -36.5, 0.55), (12.5, -33.5, 0.5)]:
        outcrop(p, x, z, tahanan_height(x, z), north_rng, size)

    def mossy(co, nrm):
        rock = mix(ROCK_LOW, ROCK_HIGH, 0.4 + 0.25 * math.sin(co.x * 1.3 + co.y))
        return mix(rock, mix(GRASS_DARK, GRASS, 0.5), _smooth((nrm.z - 0.45) / 0.3))
    placed = 0
    while placed < 14:
        x, z = north_rng.uniform(-18, 16), north_rng.uniform(-42, -14)
        e, cliff = north_shape(x, z)
        if e > 0.93 or not tahanan_in_north(x, z) or _north_carve(x, z) > 0.05:
            continue
        if any(_line_dist((x, z), path) < 1.6 for path in NORTH_PATHS):
            continue
        size = north_rng.uniform(0.45, 1.1)
        p.ico(mossy, size, loc=(x, -z, tahanan_height(x, z) + size * 0.1),
              scale=(1.2, north_rng.uniform(0.8, 1.0), north_rng.uniform(0.55, 0.75)), jitter=0.06)
        placed += 1
    # The cliff's face: columns of layered rock from the water up to the grass, a little
    # out of line with each other, so the cliff reads as strata, not a smooth wall.
    cx, cz = NORTH_C
    for k in range(9):
        ag = NORTH_CLIFF_DIR + (k - 4) * 0.12 + north_rng.uniform(-0.03, 0.03)
        a_dir = (math.cos(ag), math.sin(ag))
        r = 4.0
        while r < 40.0 and north_shape(cx + a_dir[0] * r, cz + a_dir[1] * r)[0] < 0.985:
            r += 0.2
        x, z = cx + a_dir[0] * (r - 0.5), cz + a_dir[1] * (r - 0.5)
        top = north_height(cx + a_dir[0] * (r - 1.6), cz + a_dir[1] * (r - 1.6))
        if top < 3.0:
            continue
        y, yaw, w = -0.6, ag + north_rng.uniform(-0.4, 0.4), north_rng.uniform(4.0, 5.8)
        layer = north_rng.randint(0, 4)
        while y < top - 0.45:
            tall = min(north_rng.uniform(0.8, 1.5), top - 0.3 - y)
            push = north_rng.uniform(-0.35, 0.45)
            p.box(CLIFF_BANDS[layer % len(CLIFF_BANDS)], (2.4, w, tall),
                  loc=(x + a_dir[0] * push, -(z + a_dir[1] * push), y + tall / 2),
                  rot=(north_rng.uniform(-0.06, 0.06), north_rng.uniform(-0.06, 0.06), -yaw + north_rng.uniform(-0.2, 0.2)),
                  jitter=0.05)
            if north_rng.random() < 0.3 and y > 1.5:  # grass on a ledge
                p.box(mix(GRASS_DARK, MOSS, 0.4), (2.0, w * 0.6, 0.18),
                      loc=(x + a_dir[0] * (push + 0.3), -(z + a_dir[1] * (push + 0.3)), y + tall + 0.05),
                      rot=(0, 0, -yaw), jitter=0.05)
            y += tall
            layer += 1
            w *= north_rng.uniform(0.92, 1.04)
    lrng = random.Random(37)
    for x, z in [(-12.5, -27.5), (5.5, -33.0), (-3.0, -34.5)]:
        fallen_log(p, x, z, tahanan_height(x, z), lrng)
    for x, z in [(-9.5, -24.0), (9.0, -31.5), (-1.0, -29.5)]:
        stump(p, x, z, tahanan_height(x, z), lrng)
    bush = lambda co, nrm: mix(LEAF_DARK, LEAF_LIGHT, 0.3 + 0.5 * max(0.0, nrm.z))
    made = 0
    while made < 16:
        x, z = lrng.uniform(-18, 16), lrng.uniform(-42, -13)
        e, cliff = north_shape(x, z)
        if e > 0.9 or not tahanan_in_north(x, z) or _north_carve(x, z) > 0.05:
            continue
        if any(_line_dist((x, z), path) < 1.5 for path in NORTH_PATHS):
            continue
        y = tahanan_height(x, z)
        bloom = lrng.choice([LEAF_BLOSSOM, (1.0, 0.95, 0.85), LEAF_GOLD, (0.80, 0.55, 0.92), FIRE_BLOOM])
        for b in range(lrng.randint(2, 3)):
            bx, bz = x + lrng.uniform(-0.7, 0.7), z + lrng.uniform(-0.7, 0.7)
            size = lrng.uniform(0.4, 0.65)
            p.bush(bush, size, loc=(bx, -bz, y + size * 0.35), scale=(1.2, 1.0, 0.8), jitter=0.08)
            for f in range(4):
                fa = lrng.uniform(0, 2 * math.pi)
                p.ico(bloom, 0.09, loc=(bx + math.cos(fa) * size * 0.7, -(bz + math.sin(fa) * size * 0.7),
                      y + size * 0.7 + lrng.uniform(-0.1, 0.1)), sub=0)
        made += 1
    for ag, out, size in [(math.radians(-140), 3.5, 0.8), (math.radians(-118), 5.0, 0.6),
                          (math.radians(-100), 3.0, 0.45)]:
        r = waterline(tahanan_height, 0.0, -14.0, ag, 4.0, 80.0, step=0.15) + out
        sea_stack(p, math.cos(ag) * r, -14.0 + math.sin(ag) * r, north_rng, size)
    for path in NORTH_PATHS:
        for k in range(len(path) - 1):
            (x0, z0), (x1, z1) = path[k], path[k + 1]
            for t in (0.3, 0.75):
                side = 1.0 if north_rng.random() < 0.5 else -1.0
                dx, dz = x1 - x0, z1 - z0
                ln = math.hypot(dx, dz) or 1.0
                x = x0 + dx * t - dz / ln * 1.6 * side
                z = z0 + dz * t + dx / ln * 1.6 * side
                if not tahanan_in_north(x, z) or _north_carve(x, z) > 0.05:
                    continue
                y = tahanan_height(x, z)
                size = north_rng.uniform(0.45, 0.7)
                bush = lambda co, nrm: mix(LEAF_DARK, LEAF_LIGHT, 0.3 + 0.5 * max(0.0, nrm.z))
                p.bush(bush, size, loc=(x, -z, y + size * 0.4), scale=(1.2, 1.0, 0.8), jitter=0.08)
                bloom = north_rng.choice([LEAF_BLOSSOM, (1.0, 0.95, 0.85), LEAF_GOLD, (0.80, 0.55, 0.92)])
                for f in range(5):
                    fa = north_rng.uniform(0, 2 * math.pi)
                    p.ico(bloom, 0.09, loc=(x + math.cos(fa) * size * 0.75, -(z + math.sin(fa) * size * 0.75),
                          y + size * 0.75 + north_rng.uniform(-0.1, 0.1)), sub=0)
    p.finish()

    # The landmark: a wide acacia on top of the hill, and a few small trees round it.
    leaves = Part("Canopy", seed=23)
    lx, lz = TAHANAN_TREE
    acacia(leaves, lx, lz, tahanan_height(lx, lz), 0.85, LEAF_MID, seed=4)
    print("LANDMARK tahanan", lx, round(tahanan_height(lx, lz), 2), lz)
    for x, z, kind in [(-11.0, -12.5, "mango"), (-2.5, -17.5, "round"), (-10.0, -17.0, "round")]:
        tree(p, leaves, x, z, tahanan_height(x, z), rng, kind)
    # The highland's woods: trees in clusters (not one by one), mostly greens of a few shades,
    # each cluster with one warm tree (gold, orange or blossom) that catches the eye.
    trunks = [[-11.0, -12.5, 0.6], [-2.5, -17.5, 0.5], [-10.0, -17.0, 0.5]]
    clusters = [(-15.5, -31.0, 4, LEAF_GOLD), (11.5, -28.5, 3, LEAF_ORANGE), (2.0, -37.5, 4, LEAF_BLOSSOM),
                (-6.5, -21.5, 2, None), (13.0, -16.0, 2, LEAF_GOLD), (-17.0, -19.5, 3, LEAF_ORANGE)]
    trng = random.Random(33)
    for cx, cz, count, warm in clusters:
        done, tries = 0, 0
        while done < count and tries < 80:
            tries += 1
            ang = trng.uniform(0, 2 * math.pi)
            r = trng.uniform(0.0, 4.5)
            x, z = cx + math.cos(ang) * r, cz + math.sin(ang) * r
            e, cliff = north_shape(x, z)
            if not tahanan_in_north(x, z) or e > 0.9 or _north_carve(x, z) > 0.02:
                continue
            if any(_line_dist((x, z), path) < 2.2 for path in NORTH_PATHS + TAHANAN_PATHS):
                continue
            if any(math.hypot(x - tx, z - tz) < 3.4 for tx, tz, _ in trunks):
                continue
            kind = trng.choices(["round", "round", "umbrella"], [55, 30, 15])[0]
            g = tahanan_height(x, z)
            if done == 0 and warm == LEAF_ORANGE:
                fire_tree(leaves, x, z, g, trng)
            elif done == 0 and warm == LEAF_BLOSSOM:
                banaba(leaves, x, z, g, trng)
            elif done == 1 and warm is not None and count >= 5:
                banaba(leaves, x, z, g, trng)  # a second flowering tree in the big clusters
            else:
                tree(p, leaves, x, z, g, trng, kind, warm if done == 0 else None)
            trunks.append([round(x, 2), round(z, 2), 0.5])
            done += 1

    # The ground layer: ferns in the woods, gabi by the water, reeds round the pond.
    prng = random.Random(35)
    cells = PlantCells(50)

    def free(x, z, clear=1.2, wet_ok=False):
        e, cliff = north_shape(x, z)
        if not tahanan_in_north(x, z) or e > 0.93:
            return False
        if not wet_ok and _north_carve(x, z) > 0.05:
            return False
        if any(_line_dist((x, z), path) < clear for path in NORTH_PATHS + TAHANAN_PATHS):
            return False
        return all(math.hypot(x - tx, z - tz) > 0.8 for tx, tz, _ in trunks)
    for cx, cz, count, warm in clusters:
        for k in range(count):
            a, r = prng.uniform(0, 2 * math.pi), prng.uniform(0.5, 5.5)
            x, z = cx + math.cos(a) * r, cz + math.sin(a) * r
            if free(x, z):
                fern(cells.at(x, z), x, z, tahanan_height(x, z), prng, prng.uniform(0.8, 1.2))
    px, pz, pr = NORTH_POND
    for k in range(10):
        a = k * 2 * math.pi / 10 + prng.uniform(-0.2, 0.2)
        r = pr + prng.uniform(0.6, 1.3)
        x, z = px + math.cos(a) * r, pz + math.sin(a) * r
        if _line_dist((x, z), NORTH_STREAM[1:]) < 1.0 or not free(x, z, 1.0, True):
            continue
        if k % 2 == 0:
            reeds(cells.at(x, z), x, z, tahanan_height(x, z), prng)
        else:
            gabi(cells.at(x, z), x, z, tahanan_height(x, z), prng)
    for k in range(len(NORTH_STREAM) - 1):
        (x0, z0), (x1, z1) = NORTH_STREAM[k], NORTH_STREAM[k + 1]
        dx, dz = x1 - x0, z1 - z0
        ln = math.hypot(dx, dz) or 1.0
        side = 1.0 if k % 2 == 0 else -1.0
        x, z = x0 + dx * 0.5 - dz / ln * 1.6 * side, z0 + dz * 0.5 + dx / ln * 1.6 * side
        if free(x, z, 1.0, True):
            gabi(cells.at(x, z), x, z, tahanan_height(x, z), prng, 0.9)
    # Vines down the cliff's face, from its grassy edge.
    ncx, ncz = NORTH_C
    for k in range(15):
        ag = NORTH_CLIFF_DIR + (k - 7) * 0.075 + prng.uniform(-0.03, 0.03)
        r = 4.0
        while r < 40.0 and north_shape(ncx + math.cos(ag) * r, ncz + math.sin(ag) * r)[0] < 0.985:
            r += 0.2
        top = north_height(ncx + math.cos(ag) * (r - 1.2), ncz + math.sin(ag) * (r - 1.2))
        if top < 4.0:
            continue
        x, z = ncx + math.cos(ag) * (r + 0.9), ncz + math.sin(ag) * (r + 0.9)
        vine(leaves, x, z, top - 0.1, prng.uniform(top * 0.3, top * 0.6), prng)
    # Agoho trees on the north-east beach, by the stream's mouth.
    placed = 0
    for k in range(40):
        if placed >= 5:
            break
        x, z = prng.uniform(8.0, 20.0), prng.uniform(-36.0, -15.0)
        e, cliff = north_shape(x, z)
        metres = (e - 1.0) * 17.0
        if not (0.2 < metres < 1.8) or not tahanan_in_north(x, z) or _line_dist((x, z), NORTH_STREAM) < 2.0:
            continue
        if any(math.hypot(x - tx, z - tz) < 2.5 for tx, tz, _ in trunks):
            continue
        agoho(leaves, x, z, tahanan_height(x, z), prng)
        trunks.append([round(x, 2), round(z, 2), 0.35])
        placed += 1

    # The signature plants: gumamela and sampaguita in the village's yards and along the
    # highland's paths (never on a path, a prop, or where someone stands to talk).
    srng = random.Random(41)
    village_props = [(-4.3, -5.0, 4.8), (-3.7, -9.2, 1.6), (11.5, 2, 2.5), (11, 4.6, 2.0), (3, 5, 2.0), (5, -6, 1.2), (-8, 5, 1.2),
                     (8, -10, 1.2), (-11.5, -4, 1.2), (-3, 8, 1.2), (0.6, -4.6, 2.2), (3.6, -4.1, 1.6),
                     (-8.4, 0.6, 2.6), (6, -1.5, 2.6), (10.8, -0.8, 2.2), (-6.8, 2.6, 2.0), (-1.4, 0.4, 1.6),
                     (1.6, 3.4, 1.4), (-3.7, -1.0, 1.8), (-5.2, -1.3, 1.0), (-2.2, -1.3, 1.0), (-6.0, -14.6, 2.5)]

    def yard(x, z, clear=1.6):
        if any(math.hypot(x - px, z - pz) < pr + 0.8 for px, pz, pr in village_props):
            return False
        if any(_line_dist((x, z), path) < clear for path in NORTH_PATHS + TAHANAN_PATHS):
            return False
        if any(math.hypot(x - tx, z - tz) < 1.6 for tx, tz, _ in trunks):
            return False
        if tahanan_in_north(x, z):
            e, cliff = north_shape(x, z)
            return e < 0.9 and _north_carve(x, z) < 0.02 and north_rise(x, z) < 6.0
        d, grass, sand, point = tahanan_radii(x, z)
        return d < grass - 0.8 and abs(_tahanan_south(x, z) - 1.25) < 0.02  # the village's flat grass

    def plant_along(count, kind, area, s):
        done, tries = 0, 0
        while done < count and tries < 600:
            tries += 1
            x, z = srng.uniform(area[0], area[1]), srng.uniform(area[2], area[3])
            if not yard(x, z):
                continue
            g = tahanan_height(x, z)
            if kind == "gumamela":
                gumamela(cells.at(x, z), x, z, g, srng, s)
                trunks.append([round(x, 2), round(z, 2), 0.55])
            else:
                sampaguita(cells.at(x, z), x, z, g, srng, s)
                trunks.append([round(x, 2), round(z, 2), 0.45])
            done += 1
    plant_along(4, "gumamela", (-10, 9, -9, 6), 1.15)       # the village
    plant_along(4, "sampaguita", (-10, 9, -9, 6), 1.1)
    plant_along(5, "gumamela", (-16, 14, -38, -12), 1.25)   # the highland
    plant_along(6, "sampaguita", (-16, 14, -38, -12), 1.15)
    leaves.finish()
    cells.finish()
    # Where the trunks stand, for the child's ground check (home_island.gd keeps it out of them).
    import json
    out = os.path.normpath(os.path.join(os.path.abspath(sys.argv[sys.argv.index("--") + 1]), "..", "..",
                                        "data", "home_trees.json"))
    with open(out, "w", encoding="utf-8") as f:
        json.dump({"note": "Made by tools/blender/make_models.py (build_island_tahanan): x, z, radius.",
                   "trunks": trunks}, f, separators=(",", ":"))
    print("wrote", out, len(trunks), "trunks")
    foam_ring(lambda ag: waterline(tahanan_height, 0.0, -14.0, ag, 4.0, 80.0, step=0.15), 0.0, -14.0, n=150)

    # Water in the tide pools (no collision in Godot: named Water).
    w = Part("Water", seed=22)
    for px, pz, pr in TAHANAN_POOLS:
        rim = min(tahanan_height(px + math.cos(a) * (pr + 0.4), pz + math.sin(a) * (pr + 0.4))
                  for a in [i * math.pi / 4 for i in range(8)])
        level = rim - 0.05
        pond(w, px, pz, lambda a, px=px, pr=pr: pr * (1.0 + 0.12 * math.sin(3 * a + px)), level,
             random.Random(int(px * 7 + pz * 13)), lilies=False, stones=3)
    # The highland's pond, and the stream from it to the east beach.
    px, pz, pr = NORTH_POND
    level = tahanan_height(px, pz) + 0.5  # the stream's mouth is lower: the pond spills into it
    samples = []
    for k in range(len(NORTH_STREAM) - 1):
        (x0, z0), (x1, z1) = NORTH_STREAM[k], NORTH_STREAM[k + 1]
        steps = max(2, int(math.hypot(x1 - x0, z1 - z0) / 0.8))
        for t in range(steps):
            samples.append((x0 + (x1 - x0) * t / steps, z0 + (z1 - z0) * t / steps))
    samples.append(NORTH_STREAM[-1])
    pts, faces, prev = [], [], level
    for i, (x, z) in enumerate(samples):
        nx, nz = samples[min(i + 1, len(samples) - 1)]
        bx, bz = samples[max(i - 1, 0)]
        dx, dz = nx - bx, nz - bz
        ln = math.hypot(dx, dz) or 1.0
        y = min(prev, tahanan_height(x, z) + 0.2)  # the water only runs downhill
        y = max(y, -0.04)
        prev = y
        for side in (-0.85, 0.85):
            pts.append((x - dz / ln * side, -(z + dx / ln * side), y))
        if i > 0:
            o = (i - 1) * 2
            faces.append([o, o + 1, o + 3, o + 2])
    w.poly(lambda co, nrm: mix(POND_RIM, POND_MID, 0.55), pts, faces, kind="two")
    pond(w, px, pz, lambda a: (pr + 0.9) * (1.0 + 0.08 * math.sin(3 * a + 1.0)), level, random.Random(39), stones=7)
    w.finish()

    # Check: every prop of home_island.tscn still stands where the scene puts it.
    props = {"Hut": (-4, -3, 1.25), "Dock end": (11.5, 2, 1.0), "MangAmbo": (11, 4.6, 1.0),
             "Player": (3, 5, 1.25), "Palm1": (5, -6, 1.25), "Palm2": (-8, 5, 1.25),
             "Palm3": (8, -10, 1.0), "Palm4": (-11.5, -4, 1.0), "Palm5": (-3, 8, 1.25),
             "Garden": (0.6, -4.6, 1.25), "Pump": (3.6, -4.1, 1.25), "Banana": (-7.5, -0.8, 1.25),
             "Hammock": (6, -1.5, 1.25), "NetRack": (10.8, -0.8, 1.2), "Coop": (-6.8, 2.6, 1.25),
             "MedalStand": (-1.4, 0.4, 1.25), "Signpost": (1.6, 3.4, 1.25)}
    for name, (x, z, want) in props.items():
        got = tahanan_height(x, z)
        print("PROP %-10s want %.2f got %.2f %s" % (name, want, got, "" if abs(got - want) < 0.04 else "<-- OFF"))


def rope_wrap(p, x, y, z, r, turns=3, colour=None):
    """A few turns of rope round a post at (x, y, z): the lashings that hold island
    carpentry together."""
    for k in range(turns):
        p.cone(tint(colour or ROPE, 0.92 + 0.08 * (k % 2)), 6, r, r, 0.035, loc=(x, y, z + k * 0.04))


def base_stones(p, spots, s=1.0):
    """Small stones round the foot of a post, mossy on top."""
    def col(co, n):
        c = mix(ROCK_LOW, ROCK_HIGH, min(max(co.z / (0.3 * s), 0.0), 1.0))
        return mix(c, MOSS, 0.4) if n.z > 0.8 else c
    for (x, y, r) in spots:
        p.boulder(col, r * s, loc=(x, y, r * s * 0.35), scale=(1.0, 1.0, 0.7), jitter=0.06)


def grass_tuft(p, x, y, s=1.0, blades=5):
    """A tuft of grass blades at the foot of something standing on the ground."""
    for k in range(blades):
        a = k * 2 * math.pi / blades + p.rng.uniform(-0.3, 0.3)
        d = (math.cos(a), math.sin(a), 0.0)
        reach = s * p.rng.uniform(0.16, 0.26)
        base = (x, y, 0.0)
        tip = (x + d[0] * reach, y + d[1] * reach, s * p.rng.uniform(0.22, 0.34))
        _leaf(p, base, tip, (-d[1], d[0], 0.0), 0.035 * s, 0.08 * s, GRASS_DARK, GRASS_LIGHT)


def build_medal_stand():
    """A little bamboo frame beside the hut for the islands' medals (pegs; the medals are
    added in Godot when won). Faces +Z in Godot (-Y here). Pegs at x = -0.45 and 0.45, z 1.15.
    It has a small nipa roof, rope lashings at the joints and stones at its feet."""
    p = Part("MedalStand", seed=31)
    p.box(shade_z(WOOD_DARK, tint(WOOD_DARK, 1.2), 0.0, 0.12), (1.7, 0.5, 0.12), loc=(0, 0, 0.06), jitter=0.05)
    for x in (-0.8, 0.8):
        for k in range(3):  # bamboo in joints, a node ring between them
            p.cone(tint(BAMBOO_B, 0.95 + 0.05 * k), 6, 0.06, 0.06, 0.5, loc=(x, 0, 0.35 + k * 0.5))
            p.cone(BAMBOO_NODE, 6, 0.068, 0.068, 0.03, loc=(x, 0, 0.6 + k * 0.5))
        rope_wrap(p, x, 0, 1.44, 0.075)
    p.rod(BAMBOO_A, (-0.95, 0, 1.5), (0.95, 0, 1.5), 0.055)
    p.box(WOOD, (1.5, 0.06, 0.5), loc=(0, 0.02, 1.15), jitter=0.06)  # backboard
    for x in (-0.5, 0.0, 0.5):  # the gaps between its three planks
        if x != 0.0:
            p.box(WOOD_DARK, (0.015, 0.065, 0.5), loc=(x * 0.5, 0.02, 1.15))
    p.box(PLANK_RED, (1.5, 0.07, 0.08), loc=(0, 0.0, 1.43))
    for x in (-0.45, 0.45):
        p.rod(WOOD_DARK, (x, -0.02, 1.32), (x, -0.16, 1.32), 0.025)
    # A small nipa roof over the board: two thatch slopes and a ridge pole.
    for side in (-1, 1):
        pts = [(-1.05, 0.0, 1.95), (1.05, 0.0, 1.95), (1.1, side * 0.42, 1.66), (-1.1, side * 0.42, 1.66)]
        p.poly(lambda co, n: mix(NIPA_EDGE, NIPA_A, (co.z - 1.66) / 0.29), pts,
               [[0, 1, 2, 3]] if side < 0 else [[3, 2, 1, 0]], kind="two", jitter=0.05)
        for k in range(5):  # the thatch's ragged lower edge
            x = -0.84 + k * 0.42
            p.poly(NIPA_EDGE, [(x - 0.2, side * 0.42, 1.66), (x + 0.2, side * 0.42, 1.66), (x, side * 0.47, 1.58)],
                   [[0, 1, 2]], kind="two")
    p.rod(BAMBOO_B, (-1.1, 0, 1.96), (1.1, 0, 1.96), 0.04)
    for x in (-0.8, 0.8):
        p.rod(BAMBOO_B, (x, 0, 1.6), (x, 0, 1.93), 0.04)
    base_stones(p, [(-0.95, -0.2, 0.13), (0.92, 0.18, 0.11), (0.6, -0.3, 0.08)])
    grass_tuft(p, -0.7, 0.3)
    grass_tuft(p, 0.98, -0.2, 0.8)
    p.grade(ao_height=0.9)
    p.finish()


def build_signpost():
    """A post with one board for each island and a lantern under it (lit in Godot when the
    island's medal is won). Boards at heights 1.75 and 1.2, pointing -X and +X in Godot.
    The boards' faces stay plain for the names Godot writes on them."""
    p = Part("Signpost", seed=32)
    base_stones(p, [(0.0, 0.12, 0.2), (-0.2, -0.1, 0.14), (0.2, -0.12, 0.12), (0.1, 0.3, 0.09)])
    p.box(shade_z(WOOD_DARK, WOOD, 0, 2.3), (0.16, 0.16, 2.3), loc=(0, 0, 1.15), jitter=0.04)
    p.cone(NIPA_B, 4, 0.24, 0.0, 0.24, loc=(0, 0, 2.42), rot=(0, 0, math.pi / 4))
    p.box(WOOD_DARK, (0.22, 0.22, 0.04), loc=(0, 0, 2.3))  # the cap's lip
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
        # a darker frame strip above and below the board (the names sit between them)
        for dz in (-0.165, 0.165):
            p.box(WOOD_DARK, (0.95, 0.07, 0.03), loc=(cx, -0.1, z + dz))
        # the brace that holds the board, and the rope that ties it to the post
        p.rod(WOOD_DARK, (side * 0.08, 0.0, z - 0.42), (side * 0.5, -0.06, z - 0.16), 0.022, segments=4)
        rope_wrap(p, 0, 0, z - 0.06, 0.125)
        # hook for the lantern
        p.rod(WOOD_DARK, (side * 0.85, -0.1, z - 0.15), (side * 0.85, -0.1, z - 0.3), 0.02)
    grass_tuft(p, 0.28, 0.1)
    grass_tuft(p, -0.26, 0.2, 0.8)
    p.grade(ao_height=0.8)
    p.finish()


# ---------------------------------------------------------------- Isla Bukal ("spring")
# Built in Godot coordinates (x east, z south, y up) and turned into Blender's (x, -z, y)
# when the vertices are made. The dock side (east) stays like the home island so the same
# dock fits; the island grows to the west, with a hill in the north-west, a spring at its
# foot and a stream down to the south beach.

BUKAL_HILL = (-8.0, -7.0)      # hill centre
BUKAL_HILL_R = 8.0
BUKAL_HILL_H = 4.5
BUKAL_TREE = (-10.5, -9.0)     # the big tree on the hill (IslandLooks.LANDMARKS)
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
WATER_LIGHT = (0.50, 0.70, 0.64)
WATER_DEEP = (0.16, 0.36, 0.42)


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
        p.boulder(shade_z(ROCK_LOW, ROCK_HIGH, 0, 4), size, loc=(rx, -rz, bukal_ground(rx, rz) + size * 0.3),
              scale=(1.0, 0.85, 0.75), jitter=0.06)
    px, pz = BUKAL_POOL
    for k in range(7):
        ang = 0.4 + k * 0.62
        if 1.0 < ang < 2.0:
            continue  # the stream leaves the pool this way (south)
        rx, rz = px + math.cos(ang) * (BUKAL_POOL_R + 0.3), pz + math.sin(ang) * (BUKAL_POOL_R + 0.3)
        size = rng.uniform(0.22, 0.4)
        p.boulder(shade_z(ROCK_LOW, ROCK_HIGH, 0.8, 1.6), size, loc=(rx, -rz, bukal_ground(rx, rz) - 0.05),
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
    for ag, out, size in [(math.radians(-150), 5.0, 0.6), (math.radians(-125), 7.0, 0.45)]:
        r = waterline(bukal_height, 0, 0, ag, 8.0, 40.0) + out
        sea_stack(p, math.cos(ag) * r, math.sin(ag) * r, rng, size)
    p.finish()

    # The landmark: a big mango-green acacia on the spring's hill.
    leaves = Part("Canopy", seed=24)
    lx, lz = BUKAL_TREE
    acacia(leaves, lx, lz, bukal_height(lx, lz), 0.8, LEAF_YELLOW, seed=6)
    print("LANDMARK bukal", lx, round(bukal_height(lx, lz), 2), lz)
    leaves.finish()
    foam_ring(lambda ag: waterline(bukal_height, 0, 0, ag, 8.0, 40.0))

    # Water: the pool, the stream and the little fall from the spring (no collision in Godot).
    w = Part("Water", seed=12)
    pond(w, px, pz, lambda a: BUKAL_POOL_R + 0.15 * math.sin(3 * a), 1.08, random.Random(17), lilies=True, stones=0)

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
JUNGLE = (0.18, 0.36, 0.22)
JUNGLE_LIGHT = (0.31, 0.48, 0.26)
LEAF_DARK = (0.10, 0.27, 0.17)
LEAF_MID = (0.20, 0.41, 0.22)
LEAF_LIGHT = (0.42, 0.58, 0.28)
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
    global BAMBOO_CELLS
    BAMBOO_CELLS = PlantCells(seed=60, prefix="CanopyBamboo")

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
        p.boulder(shade_z(ROCK_LOW, ROCK_HIGH, 0, 8), size, loc=(x, -z, ground(x, z) + size * 0.3), scale=(1.0, 0.9, 0.8), jitter=0.06)
    for k in range(9):
        ang = k * 0.7
        if 0.6 < ang < 1.6:
            continue  # the stream leaves the pool this way
        x, z = LORO_POOL[0] + math.cos(ang) * (LORO_POOL_R + 0.4), LORO_POOL[1] + math.sin(ang) * (LORO_POOL_R + 0.4)
        size = rng.uniform(0.3, 0.55)
        p.boulder(shade_z(ROCK_LOW, ROCK_HIGH, 0.8, 2.0), size, loc=(x, -z, ground(x, z)), scale=(1.0, 0.9, 0.7), jitter=0.06)

    # Jungle: trees on the mountain, the hills and in patches on the flat, clear of the
    # road, the water and the village. Trunks are part of the ground (the child walks
    # round them in the hub); the leaves get no collision.
    leaves = Part("Canopy", seed=22)
    tops = []
    # The landmark balete: the highest spot near the peak well clear of the road and water.
    spots = [(LORO_PEAK[0] + i * 2.0, LORO_PEAK[1] + j * 2.0) for i in range(-15, 16) for j in range(-15, 16)]
    sd, _ = nearest(np.array([q[0] for q in spots]), np.array([q[1] for q in spots]))
    best = None
    for (x, z), rd in zip(spots, sd):
        if rd < 13.0 or _line_dist((x, z), LORO_RIVER) < 7 or _line_dist((x, z), LORO_FALL) < 7 \
                or math.hypot(x - px2, z - pz2) < 9 or math.hypot(x - LORO_POOL[0], z - LORO_POOL[1]) < 9:
            continue
        h = ground(x, z)
        if best is None or h > best[2]:
            best = (x, z, h)
    bx2, bz2, bg = best
    balete(leaves, bx2, bz2, bg, 1.0, seed=3)
    print("LANDMARK loro", round(bx2, 2), round(bg, 2), round(bz2, 2))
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
            if _line_dist((x, z), LORO_RIVER) < 3.2 or _line_dist((x, z), LORO_STREAM) < 2.6                     or _line_dist((x, z), LORO_FALL) < 2.4 or math.hypot(x - LORO_POOL[0], z - LORO_POOL[1]) < 5.0                     or math.hypot(x - px2, z - pz2) < 3.0 or math.hypot(x - bx2, z - bz2) < 8.0:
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
    far_count = 0
    for (x, z), rd, near_i in zip(candidates, cd, ci):
        sharp = max(bend[(near_i + k) % total] for k in range(-5, 6))
        if rd < (9.5 if sharp > math.radians(120) else 5.8):
            continue
        g = ground(x, z)
        # Near the road only the smaller kinds, so the run's camera sees past them.
        kind = "round" if rd < 9.0 and rng.random() < 0.5 else None
        leaves.bm.verts.ensure_lookup_table()
        first = len(leaves.bm.verts)
        top = tree(p, leaves, x, z, g, rng, kind)
        if rd < 10.0:
            tops.append((x, z, top))
        else:
            # Away from the road, every other tree is left out (still drawn from rng, so
            # every spot after it stays put): fewer, bigger shapes on the hills.
            far_count += 1
            if far_count % 2 == 0:
                leaves.bm.verts.ensure_lookup_table()
                bmesh.ops.delete(leaves.bm, geom=list(leaves.bm.verts[first:]), context="VERTS")
    print("trees", len(candidates), "candidates")

    # Cliffs: layered rock outcrops on the mountain and the hills, away from the road.
    crops = [(x, z) for x in range(-104, -10, 5) for z in range(-56, 57, 5)]
    cd2, _ = nearest(np.array([float(c[0]) for c in crops]), np.array([float(c[1]) for c in crops]))
    placed = 0
    for (x, z), rd in zip(crops, cd2):
        x, z = x + rng.uniform(-1.5, 1.5), z + rng.uniform(-1.5, 1.5)
        if loro_lift(x, z) < 0.3 or rd < 8.5 or rng.random() > 0.3:
            continue
        if _line_dist((x, z), LORO_RIVER) < 5 or _line_dist((x, z), LORO_STREAM) < 4 or _line_dist((x, z), LORO_FALL) < 5 \
                or math.hypot(x - bx2, z - bz2) < 9 or math.hypot(x - px2, z - pz2) < 6:
            continue
        outcrop(p, x, z, ground(x, z), rng, rng.uniform(0.8, 1.3))
        placed += 1
    print("outcrops", placed)
    # Sea stacks off the west and north coasts (not the village side).
    for k in range(10):
        ag = math.radians(100 + k * 17 + rng.uniform(-5, 5))
        r = loro_shore(ag) + rng.uniform(4.0, 9.0)
        sea_stack(p, LORO_CENTRE[0] + math.cos(ag) * r, LORO_CENTRE[1] + math.sin(ag) * r, rng, rng.uniform(0.8, 1.3))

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
    BAMBOO_CELLS.finish()
    BAMBOO_CELLS = None
    foam_ring(lambda ag: waterline(loro_land, LORO_CENTRE[0], LORO_CENTRE[1], ag, 40.0, 80.0, 0.2),
              LORO_CENTRE[0], LORO_CENTRE[1], n=180)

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
# Origin at the ground, door facing the camera (-Y in Blender = +Z in Godot).

CLAY = (0.78, 0.45, 0.28)
CLAY_DARK = (0.58, 0.32, 0.20)
SHUTTER_BLUE = (0.27, 0.52, 0.76)
PLANK_RED = (0.55, 0.30, 0.20)
COGON = (0.70, 0.62, 0.36)
COGON_DARK = (0.52, 0.45, 0.24)
TRIM_RED = (0.84, 0.24, 0.20)
TRIM_YELLOW = (0.96, 0.78, 0.22)
TRIM_GREEN = (0.25, 0.62, 0.30)


# ---------------------------------------------------------------- house building kit
# Small pieces the houses and the yard props are put together from. Walls and roofs are
# built from single flat faces (2 triangles) instead of boxes (12), so a house can carry
# far more detail for the same number of triangles.

DARK_INSIDE = (0.15, 0.10, 0.07)   # what is seen through a door or a window
THATCH_UNDER = (0.36, 0.27, 0.15)  # the shaded underside of a thatch roof


def facing(pts, toward):
    """Orders a flat polygon's points so that its front looks `toward`."""
    a, b, c = Vector(pts[0]), Vector(pts[1]), Vector(pts[2])
    return list(pts) if (b - a).cross(c - a).dot(Vector(toward)) >= 0 else list(reversed(pts))


def face(p, colour, pts, toward, kind="flat", jitter=0.0):
    """One flat polygon through the points, its front toward `toward`."""
    pts = facing(pts, toward)
    return p.poly(colour, [tuple(q) for q in pts], [list(range(len(pts)))], kind=kind, jitter=jitter)


def pole(p, colour, a, b, r, sides=4, caps=False):
    """A thin pole from a to b with few sides (rails, rafters, ropes)."""
    return p.rod(colour, a, b, r, segments=sides, caps=caps)


def bead(p, colour, r, loc, scale=(1, 1, 1)):
    """A tiny round thing (a fruit, a float, a bud): an eight-sided gem, 8 triangles."""
    return p.sphere(colour, r, u=4, v=2, loc=loc, scale=scale)


def thatch(p, e0, e1, r0, r1, base, edge, strips=5, teeth=10, lift=0.07, tooth=0.1, rng=None, wide=0.0):
    """A slope of thatch between the eave line e0-e1 and the ridge line r0-r1: overlapping
    layers, each lifted at its lower edge like a shingle and cut ragged along it, darker
    where it tucks under the layer above. The lowest layer is seen from below too."""
    e0, e1, r0, r1 = Vector(e0), Vector(e1), Vector(r0), Vector(r1)
    n = (e1 - e0).cross(r0 - e0).normalized()
    flip = n.z < 0
    if flip:
        n = -n
    rng = rng or random.Random(1)
    pointed = (r1 - r0).length < 1e-5
    for k in range(strips):
        t0 = k / strips
        t1 = min(1.0, (k + 1.3) / strips)
        b0, b1 = e0.lerp(r0, t0), e1.lerp(r1, t0)
        u0, u1 = e0.lerp(r0, t1), e1.lerp(r1, t1)
        if wide and (b1 - b0).length > 1e-5:
            ext = (b1 - b0).normalized() * wide * (strips - k) / strips  # lower layers a little wider
            b0, b1 = b0 - ext, b1 + ext
        apex = pointed and t1 >= 1.0
        bottom, top = [], []
        for i in range(teeth + 1):
            f = i / teeth
            pb = b0.lerp(b1, f) + n * lift
            pt = u0.lerp(u1, f) + n * 0.012
            if 0 < i < teeth:
                d = (pb - pt)
                if d.length > 1e-5:
                    pb = pb + d.normalized() * tooth * ((i % 2) * rng.uniform(0.6, 1.0) + rng.uniform(0.0, 0.25))
            bottom.append(pb)
            top.append(pt)
        lo = mix(edge, base, 0.1 + 0.45 * t0)
        hi = mix(edge, base, 0.65 + 0.35 * t1)
        mid_b = (b0 + b1) / 2 + n * lift
        span = (u0 + u1) / 2 - mid_b
        l2 = max(span.length_squared, 1e-6)

        def col(co, nrm, mid_b=mid_b, span=span, l2=l2, lo=lo, hi=hi):
            s = max(0.0, min(1.0, (co - mid_b).dot(span) / l2))
            return mix(lo, hi, s ** 0.6)

        if apex:
            pts = bottom + [top[0]]
            faces = [[i, i + 1, teeth + 1] for i in range(teeth)]
        else:
            pts = bottom + top
            faces = [[i, i + 1, teeth + 2 + i, teeth + 1 + i] for i in range(teeth)]
        if flip:
            faces = [list(reversed(f)) for f in faces]
        p.poly(col, [tuple(q) for q in pts], faces, kind="flat" if k else "two", jitter=0.07)


def thatch_roof(p, length, half, eave_z, ridge_z, base, edge, strips=6, teeth=11, rng=None,
                wall_half=None, wall_top=None, rafters=5, crossed=True, weights=True, s=1.0):
    """A thatched gable roof, ridge along X: layered thatch on both slopes over a dark
    underside, a ridge cap with a bamboo pole, poles down the gable edges (crossed over
    the ridge in the old way when `crossed`), rafter tails under the eaves and bamboo
    weights laid over the thatch. `s` scales the poles and the thatch's thickness for a
    small roof (a coop)."""
    rng = rng or random.Random(3)
    hx = length / 2
    rise = ridge_z - eave_z
    slope = math.hypot(half, rise)
    for side in (-1, 1):
        thatch(p, (-hx, side * half, eave_z), (hx, side * half, eave_z), (-hx, 0, ridge_z), (hx, 0, ridge_z),
               base, edge, strips, teeth, lift=0.07 * s, tooth=0.1 * s, rng=rng, wide=0.06 * s)
        face(p, THATCH_UNDER, [(-hx, side * half * 0.97, eave_z + 0.01), (hx, side * half * 0.97, eave_z + 0.01),
                               (hx, 0, ridge_z - 0.03 * s), (-hx, 0, ridge_z - 0.03 * s)], (0, -side * rise, -half))
        # the ridge cap: a short darker layer folded over the top
        cap = 0.34 * s
        cz = ridge_z - cap * rise / half + 0.1 * s
        thatch(p, (-hx - 0.08 * s, side * cap, cz), (hx + 0.08 * s, side * cap, cz),
               (-hx - 0.08 * s, 0, ridge_z + 0.1 * s), (hx + 0.08 * s, 0, ridge_z + 0.1 * s), mix(edge, base, 0.45),
               tint(edge, 0.85), strips=1, teeth=teeth, lift=0.03 * s, tooth=0.07 * s, rng=rng)
        up = Vector((0, -side * half, rise)) / slope  # up the slope on this side
        for x in (-hx + 0.03 * s, hx - 0.03 * s):
            foot = Vector((x, side * half * 1.02, eave_z + 0.06 * s))
            top = Vector((x, 0, ridge_z + 0.12 * s)) + (up * 0.5 * s if crossed else Vector((0, 0, 0)))
            pole(p, BAMBOO_B, foot, top, 0.045 * s, sides=4, caps=True)
        if weights:
            t = 0.42
            y, z = side * half * (1 - t), eave_z + rise * t + 0.16 * s
            pole(p, BAMBOO_GREEN, (-hx + 0.05, y, z), (hx - 0.05, y, z), 0.035 * s, sides=4, caps=True)
        if wall_half is not None:  # rafter tails under the eave, following the slope
            under = lambda y: eave_z + rise * (1 - abs(y) / half) - 0.06
            for i in range(rafters):
                x = -hx * 0.82 + i * (hx * 1.64) / (rafters - 1)
                y0, y1 = wall_half - 0.12, half - 0.08
                pole(p, WOOD_DARK, (x, side * y0, under(y0)), (x, side * y1, under(y1)), 0.035)
    pole(p, BAMBOO_B, (-hx - 0.28 * s, 0, ridge_z + 0.19 * s), (hx + 0.28 * s, 0, ridge_z + 0.19 * s), 0.055 * s, sides=6,
         caps=True)


def batten(p, colour, a, b, z, out, h=0.06, proud=0.055):
    """A split-bamboo strip along a wall from a to b at height z, standing proud of it."""
    (ax, ay), (bx, by), (ox, oy) = a, b, out
    f0, f1 = (ax + ox * proud, ay + oy * proud), (bx + ox * proud, by + oy * proud)
    face(p, colour, [(f0[0], f0[1], z - h / 2), (f1[0], f1[1], z - h / 2), (f1[0], f1[1], z + h / 2),
                     (f0[0], f0[1], z + h / 2)], (ox, oy, 0), jitter=0.04)
    face(p, tint(colour, 1.1), [(ax, ay, z + h / 2), (bx, by, z + h / 2), (f1[0], f1[1], z + h / 2),
                                (f0[0], f0[1], z + h / 2)], (0, 0, 1))
    face(p, tint(colour, 0.6), [(ax, ay, z - h / 2), (bx, by, z - h / 2), (f1[0], f1[1], z - h / 2),
                                (f0[0], f0[1], z - h / 2)], (0, 0, -1))


def jar(p, x, y, z, size=1.0):
    """A banga (clay water jar): round belly, a neck and a dark mouth."""
    p.sphere(shade_z(CLAY_DARK, CLAY, z, z + 0.6 * size), 0.28 * size, u=7, v=4, loc=(x, y, z + 0.26 * size),
             scale=(1, 1, 1.1), jitter=0.03)
    p.cone(lambda co, n: DARK_INSIDE if n.z > 0.9 else CLAY_DARK, 7, 0.13 * size, 0.155 * size, 0.1 * size,
           loc=(x, y, z + 0.56 * size))


def potted_plant(p, x, y, z=0.0, s=1.0, flower=None, rng=None):
    """A small clay pot with a fan of leaves and, when a colour is given, two flowers."""
    rng = rng or random.Random(int(x * 100 + y * 10))
    p.cone(shade_z(tint(TERRACOTTA, 0.75), TERRACOTTA, z, z + 0.2 * s), 6, 0.09 * s, 0.13 * s, 0.2 * s, loc=(x, y, z + 0.1 * s))
    top = z + 0.2 * s
    for k in range(5):
        a = k * 2 * math.pi / 5 + rng.uniform(-0.3, 0.3)
        d = (math.cos(a), math.sin(a))
        reach = s * rng.uniform(0.16, 0.24)
        _leaf(p, (x, y, top), (x + d[0] * reach, y + d[1] * reach, top + s * rng.uniform(0.16, 0.3)),
              (-d[1], d[0], 0.0), 0.05 * s, 0.07 * s, GLOSSY_DARK, GLOSSY_LIGHT)
    if flower:
        for k in range(2):
            a = 1.0 + k * 2.6
            bead(p, flower, 0.04 * s, (x + 0.07 * s * math.cos(a), y + 0.07 * s * math.sin(a), top + 0.2 * s + 0.04 * k))


def lantern(p, x, y, z, glow=(1.0, 0.86, 0.42)):
    """A small hanging lantern: a glowing box under a cap, on a hook."""
    p.box(glow, (0.13, 0.13, 0.17), loc=(x, y, z))
    p.cone(WOOD_DARK, 4, 0.12, 0.02, 0.07, loc=(x, y, z + 0.12), rot=(0, 0, math.pi / 4))
    p.box(WOOD_DARK, (0.15, 0.15, 0.025), loc=(x, y, z - 0.095))


def firewood(p, x, y, length=0.6, along="x"):
    """A small stack of split logs, three under two."""
    for row, count in ((0, 3), (1, 2)):
        for k in range(count):
            off = (k - (count - 1) / 2) * 0.125
            z = 0.065 + row * 0.105
            c = tint(WOOD, 0.85 + 0.12 * ((k + row) % 2))
            col = lambda co, n, c=c: tint(BAMBOO_A, 0.95) if abs(n.x if along == "x" else n.y) > 0.9 else c
            if along == "x":
                pole(p, col, (x - length / 2, y + off, z), (x + length / 2, y + off, z), 0.062, sides=5, caps=True)
            else:
                pole(p, col, (x + off, y - length / 2, z), (x + off, y + length / 2, z), 0.062, sides=5, caps=True)


# ---------------------------------------------------------------- bahay kubo to walk into
# Every island house is a bahay kubo, built the way they are in the Philippines and big
# enough to go inside (asked for after the proposal: see the scope note in the QA report):
#   - raised on posts (haligi), the space under the floor (silong) used for the mortar,
#     firewood, jars and the hens;
#   - a floor of split-bamboo slats (sahig);
#   - walls of woven bamboo (sawali, amakan) or nipa shingles (pawid), framed with split
#     bamboo, their windows shut with a panel hinged at the top and propped out with a
#     stick (tukod);
#   - a steep four-sided roof of nipa or cogon in layers, held down with bamboo, a short
#     ridge and a small upright vent under each end of it for the kitchen's smoke;
#   - bamboo stairs (hagdan) to the door, a wash platform with water jars (batalan) and a
#     slatted rack outside the kitchen window where the dishes dry (banggera).
# Each island's house differs in its walls and thatch, not in how it is built.
# Each is exported as two pictures and three unseen shapes:
#   <Name>         the shell: floor, posts, stairs, back and side walls, furniture
#   <Name>Lid      the roof and the front wall, hidden while the child is in the room, so the
#                  room is seen from the front like a doll's house
#   <Name>Solid    floors, stairs, walls and furniture: what the child stands on or bumps into
#   <Name>RoofCam  the roof: only the camera's ray sees it (it never looks through a roof)
#   <Name>Room     the box that says where "inside" is
# Everything in a house is drawn double-sided, so each picture is one surface (one draw
# call) and a wall is a single skin seen from outside and from inside.

class Solid:
    """Unseen shapes exported with a house. Godot reads a mesh named '...-colonly' as a
    static body with that shape and no picture."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()

    def _face(self, pts, toward):
        self.bm.faces.new([self.bm.verts.new(tuple(q)) for q in facing(pts, toward)])

    def box(self, x0, x1, y0, y1, z0, z1):
        res = bmesh.ops.create_cube(self.bm, size=1.0)
        m = (Matrix.Translation(((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2))
             @ Matrix.Diagonal((abs(x1 - x0), abs(y1 - y0), abs(z1 - z0), 1.0)))
        bmesh.ops.transform(self.bm, matrix=m, verts=res["verts"])

    def ramp(self, a, b, c, d, thick=0.5):
        """A sloping slab under the four corners a, b (top edge), c, d (foot edge): stairs
        to walk up."""
        a, b, c, d = Vector(a), Vector(b), Vector(c), Vector(d)
        n = (b - a).cross(d - a).normalized()
        if n.z < 0:
            n = -n
        top = (a, b, c, d)
        low = [q - Vector((0, 0, thick)) for q in top]
        centre = (a + b + c + d) / 4 - Vector((0, 0, thick / 2))
        self._face(top, n)
        self._face(low, -n)
        for i, j in ((0, 1), (1, 2), (2, 3), (3, 0)):
            quad = [top[i], top[j], low[j], low[i]]
            mid = (quad[0] + quad[1] + quad[2] + quad[3]) / 4
            self._face(quad, mid - centre)

    def sheet(self, pts):
        """A thin surface hit from both sides (a roof slope)."""
        self.bm.faces.new([self.bm.verts.new(tuple(q)) for q in pts])
        self.bm.faces.new([self.bm.verts.new(tuple(q)) for q in reversed(pts)])

    def finish(self):
        mesh = bpy.data.meshes.new(self.name)
        self.bm.normal_update()
        self.bm.to_mesh(mesh)
        self.bm.free()
        obj = bpy.data.objects.new(self.name + "-colonly", mesh)
        bpy.context.scene.collection.objects.link(obj)
        return obj


class House:
    """The two pictures and three unseen shapes of a house to walk into (see above)."""

    def __init__(self, name, seed):
        self.shell = Part(name, seed=seed)
        self.lid = Part(name + "Lid", seed=seed + 100)
        self.shell.force_kind = self.lid.force_kind = "two"
        self.solid = Solid(name + "Solid")
        self.cam = Solid(name + "RoofCam")
        self.room = Solid(name + "Room")

    def finish(self):
        for part in (self.shell, self.lid):
            part.grade()
            part.finish()
        for shape in (self.solid, self.cam, self.room):
            shape.finish()


def wall_cells(length, z0, z1, openings):
    """The rectangles (u0, u1, v0, v1) that tile a wall round its openings (u along the
    wall, v up)."""
    us = sorted({0.0, length} | {o[0] for o in openings} | {o[1] for o in openings})
    vs = sorted({z0, z1} | {o[2] for o in openings} | {o[3] for o in openings})
    cells = []
    for ua, ub in zip(us, us[1:]):
        for va, vb in zip(vs, vs[1:]):
            um, vm = (ua + ub) / 2, (va + vb) / 2
            if ub - ua < 1e-4 or vb - va < 1e-4:
                continue
            if any(o[0] < um < o[1] and o[2] < vm < o[3] for o in openings):
                continue
            cells.append((ua, ub, va, vb))
    return cells


def wall_frame(a, b, out):
    """Returns at(u, v, w) for a wall from a to b facing `out`, and the wall's turn."""
    (ax, ay), (bx, by), (ox, oy) = a, b, out
    length = math.hypot(bx - ax, by - ay)
    tx, ty = (bx - ax) / length, (by - ay) / length
    return (lambda u, v, w=0.0: (ax + tx * u + ox * w, ay + ty * u + oy * w, v)), math.atan2(ty, tx)


def wall(p, a, b, z0, z1, out, style, shades, openings=(), rng=None):
    """A wall from corner a to corner b (x, y), its outside toward `out`, with holes for the
    door and the windows: `openings` are (u0, u1, v0, v1), u in metres along the wall from
    a, v heights. One skin, seen from both sides. Styles:
      "sawali"  woven split bamboo: a checker of cells, each two tilted facets, so the weave
                catches the light
      "amakan"  woven bamboo in two tones that make a pattern of diamonds
      "pawid"   nipa shingles in overlapping rows, ragged along their lower edges"""
    (ax, ay), (bx, by) = a, b
    length = math.hypot(bx - ax, by - ay)
    at, _turn = wall_frame(a, b, out)
    rng = rng or random.Random(int(ax * 31 + ay * 17 + z0 * 7))
    for (ua, ub, va, vb) in wall_cells(length, z0, z1, openings):
        if style in ("sawali", "amakan"):
            cu, cv = (0.5, 0.46) if style == "sawali" else (0.46, 0.46)
            nu, nv = max(1, round((ub - ua) / cu)), max(1, round((vb - va) / cv))
            iu, iv = round(ua / cu), round(va / cv)
            push = 0.03 if style == "sawali" else 0.012

            def g(i, j, nu=nu, nv=nv, ua=ua, ub=ub, va=va, vb=vb):
                inner = 0 < i < nu and 0 < j < nv
                w = (push if (i + j) % 2 == 0 else -push) if inner else 0.0
                return at(ua + (ub - ua) * i / nu, va + (vb - va) * j / nv, w)

            for i in range(nu):
                for j in range(nv):
                    quad = [g(i, j), g(i + 1, j), g(i + 1, j + 1), g(i, j + 1)]
                    gi, gj = i + iu, j + iv
                    if style == "sawali":
                        tris = [[0, 1, 2], [0, 2, 3]] if (i + j) % 2 == 0 else [[0, 1, 3], [1, 2, 3]]
                        p.poly(shades[(gi + gj) % 2], quad, tris, kind="two", jitter=0.08)
                    elif (gi + gj) % 2 == 0:  # each triangle belongs to the diamond round one corner
                        p.poly(shades[gi % 2], [quad[0], quad[1], quad[3]], [[0, 1, 2]], kind="two", jitter=0.05)
                        p.poly(shades[(gi + 1) % 2], [quad[1], quad[2], quad[3]], [[0, 1, 2]], kind="two", jitter=0.05)
                    else:
                        p.poly(shades[(gi + 1) % 2], [quad[0], quad[1], quad[2]], [[0, 1, 2]], kind="two", jitter=0.05)
                        p.poly(shades[gi % 2], [quad[0], quad[2], quad[3]], [[0, 1, 2]], kind="two", jitter=0.05)
        else:  # pawid
            nv = max(1, round((vb - va) / 0.42))
            teeth = max(2, round((ub - ua) / 0.4))
            for j in range(nv):
                v0, v1 = va + (vb - va) * j / nv, va + (vb - va) * min(j + 1.25, nv) / nv
                low, high = shades[0], shades[1 + j % (len(shades) - 1)]
                pts = []
                for i in range(teeth + 1):
                    u = ua + (ub - ua) * i / teeth
                    drop = 0.0 if i in (0, teeth) or j == 0 else 0.07 * ((i % 2) * rng.uniform(0.5, 1.0) + rng.uniform(0.0, 0.3))
                    pts.append(at(u, v0 - drop, 0.07))
                for i in range(teeth + 1):
                    pts.append(at(ua + (ub - ua) * i / teeth, v1, 0.01))
                faces = [[i, i + 1, teeth + 2 + i, teeth + 1 + i] for i in range(teeth)]
                p.poly(lambda co, n, v0=v0, v1=v1, low=low, high=high: mix(low, high, max(0.0, min(1.0, (co.z - v0) / (v1 - v0))) ** 0.6), pts, faces,
                       kind="two", jitter=0.08)


def wall_battens(p, a, b, z0, z1, out, openings, colour, rows, spacing=1.1):
    """The split bamboo that frames a woven wall: strips across it at the heights `rows`
    and upright strips about `spacing` apart, broken at the door and the windows. They
    stand on the outside of the wall."""
    (ax, ay), (bx, by) = a, b
    length = math.hypot(bx - ax, by - ay)
    at, _turn = wall_frame(a, b, out)
    h, proud = 0.07, 0.05
    for v in rows:
        cuts = sorted((o[0] - 0.09, o[1] + 0.09) for o in openings if o[2] < v < o[3])
        start = 0.0
        for (c0, c1) in cuts + [(length, length)]:
            if c0 - start > 0.05:
                for (va, vb, wa, wb, k) in ((v - h / 2, v + h / 2, proud, proud, 1.0), (v + h / 2, v + h / 2, 0.0, proud, 1.12),
                                            (v - h / 2, v - h / 2, 0.0, proud, 0.6)):
                    p.poly(tint(colour, k), [at(start, va, wa), at(c0, va, wa), at(c0, vb, wb), at(start, vb, wb)], [[0, 1, 2, 3]], jitter=0.04)
            start = max(start, c1)
    count = max(1, round(length / spacing))
    for i in range(1, count):
        u = length * i / count
        if any(o[0] - 0.12 < u < o[1] + 0.12 for o in openings):
            continue
        for (ua, ub, wa, wb, k) in ((u - h / 2, u + h / 2, proud, proud, 1.0), (u - h / 2, u - h / 2, 0.0, proud, 0.75),
                                    (u + h / 2, u + h / 2, 0.0, proud, 0.75)):
            p.poly(tint(colour, k), [at(ua, z0, wa), at(ub, z0, wb), at(ub, z1, wb), at(ua, z1, wa)], [[0, 1, 2, 3]], jitter=0.04)


def opening_frame(p, a, b, out, o, colour, sill=True, head=True, jambs=True, t=0.08, d=0.2):
    """The bamboo frame round a door or window opening o = (u0, u1, v0, v1): it stands
    through the wall, so it is seen from both sides."""
    at, turn = wall_frame(a, b, out)
    u0, u1, v0, v1 = o
    if jambs:
        for u in (u0 - t / 2, u1 + t / 2):
            p.box(colour, (t, d, v1 - v0), loc=at(u, (v0 + v1) / 2), rot=(0, 0, turn), jitter=0.04)
    if head:
        p.box(colour, (u1 - u0 + 2 * t, d, t), loc=at((u0 + u1) / 2, v1 + t / 2), rot=(0, 0, turn), jitter=0.04)
    if sill:
        p.box(tint(colour, 1.12), (u1 - u0 + 0.2, d + 0.1, 0.06), loc=at((u0 + u1) / 2, v0 - 0.03), rot=(0, 0, turn))


def tukod(p, a, b, out, o, shades, drop=0.42, reach=0.58):
    """A window's shutter the way a bahay kubo has it: a woven panel hinged at the top of
    the opening, pushed out at the bottom and held there by a stick (the tukod), so it
    shades the window like an awning."""
    at, _turn = wall_frame(a, b, out)
    u0, u1, v0, v1 = o
    hinge_v, hinge_w = v1 + 0.04, 0.09
    tip_v, tip_w = hinge_v - drop, hinge_w + reach
    cols, rows = 3, 2
    for i in range(cols):
        for j in range(rows):
            ua, ub = u0 - 0.05 + (u1 - u0 + 0.1) * i / cols, u0 - 0.05 + (u1 - u0 + 0.1) * (i + 1) / cols
            f0, f1 = j / rows, (j + 1) / rows
            pts = [at(ua, hinge_v + (tip_v - hinge_v) * f0, hinge_w + (tip_w - hinge_w) * f0),
                   at(ub, hinge_v + (tip_v - hinge_v) * f0, hinge_w + (tip_w - hinge_w) * f0),
                   at(ub, hinge_v + (tip_v - hinge_v) * f1, hinge_w + (tip_w - hinge_w) * f1),
                   at(ua, hinge_v + (tip_v - hinge_v) * f1, hinge_w + (tip_w - hinge_w) * f1)]
            p.poly(shades[(i + j) % len(shades)], pts, [[0, 1, 2, 3]], kind="two", jitter=0.06)
    for u in (u0 - 0.05, u1 + 0.05):  # the panel's bamboo edges
        pole(p, BAMBOO_B, at(u, hinge_v, hinge_w), at(u, tip_v, tip_w), 0.02)
    pole(p, BAMBOO_B, at(u1 - 0.14, v0 + 0.02, 0.1), at(u1 - 0.14, tip_v + 0.02, tip_w - 0.03), 0.018)


def door_leaf(p, hinge, width, z0, z1, out, swing, shades, cols=2, rows=4, flip=1):
    """A woven door standing open: hinged at `hinge` (x, y) on a wall facing `out`, swung
    by `swing` radians; `flip` -1 hinges it on the other side. A checker of panels with a
    Z of bamboo across it, seen from both sides."""
    ox, oy = out
    tx, ty = -oy * flip, ox * flip
    dx, dy = tx * math.cos(swing) + ox * math.sin(swing), ty * math.cos(swing) + oy * math.sin(swing)
    hx, hy = hinge
    rh = (z1 - z0) / rows
    at = lambda u, v: (hx + dx * u, hy + dy * u, v)
    for i in range(cols):
        for j in range(rows):
            p.poly(shades[(i + j) % len(shades)], [at(width * i / cols, z0 + j * rh), at(width * (i + 1) / cols, z0 + j * rh),
                                                  at(width * (i + 1) / cols, z0 + (j + 1) * rh), at(width * i / cols, z0 + (j + 1) * rh)],
                   [[0, 1, 2, 3]], kind="two", jitter=0.05)
    for (u0, v0, u1, v1) in ((0.04, z0 + 0.12, width - 0.04, z0 + 0.12), (0.04, z1 - 0.12, width - 0.04, z1 - 0.12),
                             (0.04, z0 + 0.12, width - 0.04, z1 - 0.12)):
        pole(p, tint(shades[0], 0.7), at(u0, v0), at(u1, v1), 0.03, sides=4, caps=True)


def hip_roof(h, hx, hy, eave_z, ridge_z, gablet, base, edge, rng, strips=6, teeth=(13, 11), y0=0.0):
    """The roof of a bahay kubo, all of it in the lid: four steep slopes of thatch in ragged
    layers under a short ridge, a small upright triangle under each end of the ridge (a vent
    for the kitchen's smoke), bamboo along the hips and over the ridge, and split bamboo
    laid across the thatch to hold it down. hx, hy: half the roof's length and depth at the
    eaves. Returns half the ridge's length."""
    lid, cam = h.lid, h.cam
    rise = ridge_z - eave_z
    slope = rise / hy
    gz = ridge_z - gablet
    gy = hy * gablet / rise
    rh = max(0.3, hx - (rise - gablet) / slope)
    lower = max(1, strips - 1)
    under = lambda pts: [(q[0] * 0.985, y0 + (q[1] - y0) * 0.985, q[2] - 0.05) for q in pts]
    lerp3 = lambda a, b, t: tuple(a[i] + (b[i] - a[i]) * t for i in range(3))
    for s in (-1, 1):
        # the long slope on this side of the ridge
        e0, e1 = (-hx, y0 + s * hy, eave_z), (hx, y0 + s * hy, eave_z)
        g0, g1 = (-rh, y0 + s * gy, gz), (rh, y0 + s * gy, gz)
        r0, r1 = (-rh, y0, ridge_z), (rh, y0, ridge_z)
        thatch(lid, e0, e1, g0, g1, base, edge, lower, teeth[0], rng=rng)
        thatch(lid, (g0[0] - 0.04, g0[1], g0[2]), (g1[0] + 0.04, g1[1], g1[2]), (r0[0] - 0.04, r0[1], r0[2]),
               (r1[0] + 0.04, r1[1], r1[2]), base, edge, 1, 5, rng=rng)
        six = [e0, e1, g1, r1, r0, g0]
        lid.poly(THATCH_UNDER, under(six), [[0, 1, 2, 3, 4, 5]])
        cam.sheet(six)
        c0, c1 = lerp3(e0, g0, 0.42), lerp3(e1, g1, 0.42)
        pole(lid, BAMBOO_GREEN, (c0[0], c0[1], c0[2] + 0.16), (c1[0], c1[1], c1[2] + 0.16), 0.035, sides=4, caps=True)
        # the ridge's cap: a short layer of thatch folded over the top
        cap = 0.32
        thatch(lid, (-rh - 0.2, y0 + s * cap, ridge_z - cap * slope + 0.12), (rh + 0.2, y0 + s * cap, ridge_z - cap * slope + 0.12),
               (-rh - 0.2, y0, ridge_z + 0.12), (rh + 0.2, y0, ridge_z + 0.12), mix(edge, base, 0.45), tint(edge, 0.85),
               strips=1, teeth=5, lift=0.03, tooth=0.07, rng=rng)
        # the short slope at this end of the house
        a0, a1 = (s * hx, y0 - hy, eave_z), (s * hx, y0 + hy, eave_z)
        b0, b1 = (s * rh, y0 - gy, gz), (s * rh, y0 + gy, gz)
        thatch(lid, a0, a1, b0, b1, base, edge, lower, teeth[1], rng=rng)
        four = [a0, a1, b1, b0]
        lid.poly(THATCH_UNDER, under(four), [[0, 1, 2, 3]])
        cam.sheet(four)
        d0, d1 = lerp3(a0, b0, 0.42), lerp3(a1, b1, 0.42)
        pole(lid, BAMBOO_GREEN, (d0[0], d0[1], d0[2] + 0.16), (d1[0], d1[1], d1[2] + 0.16), 0.035, sides=4, caps=True)
        # the vent under this end of the ridge: woven, with slats across it
        tip = (s * rh, y0, ridge_z)
        lid.poly(mix(edge, base, 0.25), [b0, b1, tip], [[0, 1, 2]], jitter=0.04)
        for f in (0.35, 0.68):
            lid.poly(DARK_INSIDE, [(s * (rh + 0.01), y0 - gy * (1 - f), gz + gablet * f - 0.03), (s * (rh + 0.01), y0 + gy * (1 - f), gz + gablet * f - 0.03),
                                   (s * (rh + 0.01), y0 + gy * (1 - f) * 0.9, gz + gablet * f + 0.03),
                                   (s * (rh + 0.01), y0 - gy * (1 - f) * 0.9, gz + gablet * f + 0.03)], [[0, 1, 2, 3]])
        cam.sheet([b0, b1, tip])
        for t in (-1, 1):  # bamboo down the two hips at this end
            pole(lid, BAMBOO_B, (s * hx, y0 + t * hy, eave_z + 0.1), (s * rh, y0 + t * gy, gz + 0.1), 0.05, sides=4, caps=True)
    pole(lid, BAMBOO_B, (-rh - 0.34, y0, ridge_z + 0.2), (rh + 0.34, y0, ridge_z + 0.2), 0.06, sides=6, caps=True)
    return rh


def bamboo_stairs(h, cx, width, top, foot, steps, rail=0.85):
    """Bamboo stairs (hagdan) from `top` (y, z) down to `foot` (y, z), `width` wide round
    x = cx: two thick poles with a pair of bamboo lengths for each step, a handrail on each
    side, and the slope the child walks up (it runs on under the ground, so it meets the
    ground on a slope too)."""
    p = h.shell
    (yt, zt), (yf, zf) = top, foot
    slope = (zt - zf) / abs(yt - yf)
    sign = 1 if yt > yf else -1
    deep_y, deep_z = yf - sign * 0.7 / slope, zf - 0.7
    for s in (-1, 1):
        x = cx + s * (width / 2 - 0.05)
        pole(p, shade_z(tint(BAMBOO_B, 0.7), BAMBOO_B, zf, zt), (x, yt + sign * 0.05, zt + 0.02), (x, deep_y, deep_z + 0.02), 0.075, sides=6)
        pole(p, BAMBOO_B, (x, yt, zt), (x, yt, zt + rail + 0.06), 0.04, sides=5, caps=True)
        pole(p, BAMBOO_B, (x, yf, zf - 0.6), (x, yf, zf + rail + 0.06), 0.04, sides=5, caps=True)
        pole(p, BAMBOO_A, (x, yt, zt + rail), (x, yf, zf + rail), 0.035, sides=4, caps=True)
    run = abs(yt - yf) / steps
    for k in range(1, steps):
        f = k / steps
        y, z = yt + (yf - yt) * f, zt + (zf - zt) * f
        for j in (-1, 1):
            pole(p, BAMBOO_A if (k + j) % 3 else tint(BAMBOO_A, 0.9), (cx - width / 2 - 0.06, y + j * run * 0.22, z + 0.03),
                 (cx + width / 2 + 0.06, y + j * run * 0.22, z + 0.03), 0.05, sides=4, caps=True)
    h.solid.ramp((cx - width / 2, yt, zt), (cx + width / 2, yt, zt), (cx + width / 2, deep_y, deep_z),
                 (cx - width / 2, deep_y, deep_z))


def floor_slats(p, x0, x1, y0, y1, z, count, shades, along="x"):
    """A deck of split-bamboo slats (sahig), in two shades."""
    for i in range(count):
        if along == "x":
            a, b = y0 + (y1 - y0) * i / count, y0 + (y1 - y0) * (i + 1) / count - 0.02
            pts = [(x0, a, z), (x1, a, z), (x1, b, z), (x0, b, z)]
        else:
            a, b = x0 + (x1 - x0) * i / count, x0 + (x1 - x0) * (i + 1) / count - 0.02
            pts = [(a, y0, z), (b, y0, z), (b, y1, z), (a, y1, z)]
        p.poly(shades[i % len(shades)], pts, [[0, 1, 2, 3]], kind="two", jitter=0.06)


def woven_mat(p, x0, x1, y0, y1, z, cols, rows, shades):
    """A banig (woven sleeping mat) or a doormat lying on the floor."""
    for i in range(cols):
        for j in range(rows):
            xa, xb = x0 + (x1 - x0) * i / cols, x0 + (x1 - x0) * (i + 1) / cols
            ya, yb = y0 + (y1 - y0) * j / rows, y0 + (y1 - y0) * (j + 1) / rows
            p.poly(shades[(i + j) % len(shades)], [(xa, ya, z), (xb, ya, z), (xb, yb, z), (xa, yb, z)], [[0, 1, 2, 3]],
                   kind="two", jitter=0.05)


def low_table(h, x, y, z, w, d, height, colour=None, solid=True):
    """A table (a dulang when it is low): a top on four legs. With `solid` the child cannot
    walk through it (and can jump up onto it)."""
    p = h.shell
    colour = colour or WOOD
    p.box(colour, (w, d, 0.05), loc=(x, y, z + height - 0.025), jitter=0.05)
    for sx in (-1, 1):
        for sy in (-1, 1):
            p.box(tint(colour, 0.7), (0.06, 0.06, height - 0.05), loc=(x + sx * (w / 2 - 0.07), y + sy * (d / 2 - 0.07),
                                                                  z + (height - 0.05) / 2))
    if solid:
        h.solid.box(x - w / 2, x + w / 2, y - d / 2, y + d / 2, z, z + height)


def star_shape(p, c, r, colour, out):
    """A five-pointed star standing on a chest front that faces `out` (x, y)."""
    ox, oy = out
    tx, ty = -oy, ox
    pts = []
    for k in range(10):
        a = math.pi / 2 + k * math.pi / 5
        rr = r if k % 2 == 0 else r * 0.42
        pts.append((c[0] + tx * rr * math.cos(a) + ox * 0.012, c[1] + ty * rr * math.cos(a) + oy * 0.012, c[2] + rr * math.sin(a)))
    centre = (c[0] + ox * 0.012, c[1] + oy * 0.012, c[2])
    for k in range(10):
        p.poly(colour, [centre, pts[k], pts[(k + 1) % 10]], [[0, 1, 2]], kind="two")


def dapugan(h, x0, x1, y0, y1, z, pot=True):
    """The kitchen's hearth: a bamboo-framed box of earth and ash (dapugan) with the clay
    stove (kalan) on it, the rice pot (palayok), firewood pushed in and a glow of embers."""
    p = h.shell
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    p.box((0.5, 0.42, 0.33), (x1 - x0, y1 - y0, 0.42), loc=(cx, cy, z + 0.21), jitter=0.04)
    for y in (y0, y1):
        p.box(tint(BAMBOO_B, 0.75), (x1 - x0 + 0.06, 0.06, 0.46), loc=(cx, y, z + 0.23))
    for x in (x0, x1):
        p.box(tint(BAMBOO_B, 0.75), (0.06, y1 - y0, 0.46), loc=(x, cy, z + 0.23))
    p.cone(shade_z(CLAY_DARK, CLAY, z + 0.42, z + 0.6), 7, 0.2, 0.16, 0.16, loc=(cx, cy + 0.03, z + 0.5))
    if pot:
        p.sphere((0.2, 0.17, 0.16), 0.16, u=8, v=5, loc=(cx, cy + 0.03, z + 0.7), scale=(1, 1, 0.85))
        p.cone((0.26, 0.22, 0.2), 8, 0.12, 0.1, 0.03, loc=(cx, cy + 0.03, z + 0.83))
    for k in range(3):
        pole(p, tint(WOOD, 0.9), (cx + 0.06 * (k - 1), cy - 0.03, z + 0.46), (cx + 0.14 * (k - 1), y0 - 0.02, z + 0.48), 0.028, caps=True)
    bead(p, (1.0, 0.5, 0.15), 0.045, (cx, cy - 0.15, z + 0.47))
    h.solid.box(x0 - 0.05, x1 + 0.05, y0 - 0.05, y1 + 0.05, z, z + 0.9)


def wall_shelf(p, a, b, out, u, v, length, things):
    """A bamboo shelf on the inside of a wall (a paminggalan's open shelf) with jars and
    cups on it. `u`: its middle along the wall; `things`: their colours."""
    at, turn = wall_frame(a, b, out)
    p.box(tint(BAMBOO_B, 0.9), (length, 0.24, 0.04), loc=at(u, v, -0.14), rot=(0, 0, turn))
    for s in (-1, 1):
        pole(p, tint(BAMBOO_B, 0.75), at(u + s * (length / 2 - 0.06), v, -0.24), at(u + s * (length / 2 - 0.06), v - 0.22, -0.02), 0.018)
    for k, c in enumerate(things):
        uu = u - length / 2 + 0.16 + k * (length - 0.32) / max(len(things) - 1, 1)
        q = at(uu, v + 0.02 + (0.07 + 0.02 * (k % 2)), -0.14)
        p.cone(c, 6, 0.065, 0.08, 0.14 + 0.04 * (k % 2), loc=q)


def banggera(p, a, b, out, o):
    """The banggera: a rack of bamboo slats outside the kitchen window where the washed
    dishes dry: plates on their edges, cups upside down, a pot and the water dipper."""
    at, turn = wall_frame(a, b, out)
    u0, u1, v0, _v1 = o
    v = v0 - 0.06
    for u in (u0 + 0.06, u1 - 0.06):                      # two brackets and their props
        pole(p, BAMBOO_B, at(u, v, 0.0), at(u, v, 0.62), 0.03, caps=True)
        pole(p, tint(BAMBOO_B, 0.8), at(u, v - 0.4, 0.02), at(u, v - 0.02, 0.55), 0.022)
    for k in range(6):                                    # the slats
        w = 0.08 + k * 0.1
        p.poly(BAMBOO_A if k % 2 else tint(BAMBOO_A, 0.88), [at(u0 - 0.08, v + 0.045, w), at(u1 + 0.08, v + 0.045, w),
                                                            at(u1 + 0.08, v + 0.045, w + 0.06), at(u0 - 0.08, v + 0.045, w + 0.06)], [[0, 1, 2, 3]],
               jitter=0.05)
    top = v + 0.06
    tx, ty = math.cos(turn), math.sin(turn)
    for k in range(3):                                    # plates on their edges, leaning on a rail
        c = at(u0 + 0.2 + k * 0.1, top + 0.1, 0.5)
        ring = [(c[0] + out[0] * 0.1 * math.cos(a) + tx * 0.025 * math.sin(a),
                 c[1] + out[1] * 0.1 * math.cos(a) + ty * 0.025 * math.sin(a), c[2] + 0.1 * math.sin(a)) for a in
                (i * math.pi / 4 for i in range(8))]
        p.poly((0.93, 0.92, 0.88) if k % 2 else (0.86, 0.87, 0.9), ring, [list(range(8))])
    pole(p, BAMBOO_B, at(u0 + 0.1, top + 0.14, 0.58), at(u0 + 0.5, top + 0.14, 0.58), 0.012)
    for k in range(2):                                    # cups upside down
        p.cone((0.62, 0.4, 0.24), 6, 0.045, 0.035, 0.07, loc=at(u1 - 0.42 + k * 0.13, top + 0.035, 0.22))
    p.sphere((0.22, 0.19, 0.17), 0.12, u=8, v=4, loc=at(u1 - 0.2, top + 0.09, 0.42), scale=(1, 1, 0.8))  # a pot
    p.cone(lambda co, n: DARK_INSIDE if n.z > 0.9 else (0.45, 0.3, 0.18), 6, 0.05, 0.065, 0.08, loc=at((u0 + u1) / 2, top + 0.04, 0.15))


def batalan(h, x0, x1, y0, y1, z, rail_sides, rng):
    """The batalan: an open platform of bamboo slats beside the kitchen, lower than the
    floor, where the family washes: the big water jars (tapayan, banga), the dipper (tabo),
    a wash basin on a stand and a cloth hung over the rail. `rail_sides`: which of its
    edges ("x0", "x1", "y0", "y1") have a rail. Nobody walks on it."""
    p = h.shell
    count = max(4, round((x1 - x0) / 0.2))
    floor_slats(p, x0, x1, y0, y1, z, count, (BAMBOO_A, tint(BAMBOO_B, 0.95)), along="y")
    p.box(tint(BAMBOO_B, 0.7), (x1 - x0, 0.08, 0.08), loc=((x0 + x1) / 2, y0 + 0.05, z - 0.05))
    p.box(tint(BAMBOO_B, 0.7), (x1 - x0, 0.08, 0.08), loc=((x0 + x1) / 2, y1 - 0.05, z - 0.05))
    post = shade_z(WOOD_WET, tint(BAMBOO_B, 0.8), 0.0, 0.8)
    for x in (x0 + 0.06, x1 - 0.06):
        for y in (y0 + 0.06, y1 - 0.06):
            pole(p, post, (x, y, -0.8), (x, y, z + 0.82), 0.05, sides=5, caps=True)
    edges = {"x0": ((x0 + 0.06, y0 + 0.06), (x0 + 0.06, y1 - 0.06)), "x1": ((x1 - 0.06, y0 + 0.06), (x1 - 0.06, y1 - 0.06)),
             "y0": ((x0 + 0.06, y0 + 0.06), (x1 - 0.06, y0 + 0.06)), "y1": ((x0 + 0.06, y1 - 0.06), (x1 - 0.06, y1 - 0.06))}
    for side in rail_sides:
        a, b = edges[side]
        pole(p, BAMBOO_A, (a[0], a[1], z + 0.78), (b[0], b[1], z + 0.78), 0.032, caps=True)
        pole(p, BAMBOO_B, (a[0], a[1], z + 0.4), (b[0], b[1], z + 0.4), 0.026)
    cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
    jar(p, x0 + 0.42, cy + 0.15, z + 0.01, 1.15)                       # the tapayan
    p.cone(lambda co, n: tint(BAMBOO_B, 0.6) if n.z > 0.9 else tint(BAMBOO_A, 0.85), 8, 0.2, 0.2, 0.03, loc=(x0 + 0.42, cy + 0.15, z + 0.68))
    jar(p, x0 + 0.95, cy - 0.3, z + 0.01, 0.7)                         # a banga
    p.cone(lambda co, n: DARK_INSIDE if n.z > 0.9 else (0.45, 0.3, 0.18), 6, 0.06, 0.075, 0.09, loc=(x0 + 0.9, cy + 0.42, z + 0.05))  # the tabo
    p.cone(lambda co, n: tint(WATER, 0.9) if n.z > 0.9 else (0.62, 0.6, 0.56), 8, 0.2, 0.27, 0.12, loc=(x1 - 0.42, cy, z + 0.45))    # a basin
    for (dx, dy) in ((-0.16, -0.16), (0.16, -0.16), (0.0, 0.2)):
        pole(p, BAMBOO_B, (x1 - 0.42 + dx, cy + dy, z), (x1 - 0.42 + dx * 0.4, cy + dy * 0.4, z + 0.4), 0.02)
    if rail_sides:
        a, b = edges[rail_sides[0]]
        m = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
        d = (b[0] - a[0], b[1] - a[1])
        ln = math.hypot(d[0], d[1])
        d = (d[0] / ln, d[1] / ln)
        nrm = (-d[1], d[0])
        for s, c in ((-1, STRIPES[1]), (1, STRIPES[0])):                 # cloths over the rail
            q = (m[0] + d[0] * s * 0.3, m[1] + d[1] * s * 0.3)
            p.poly(c, [(q[0] - d[0] * 0.16, q[1] - d[1] * 0.16, z + 0.8), (q[0] + d[0] * 0.16, q[1] + d[1] * 0.16, z + 0.8),
                       (q[0] + d[0] * 0.16 + nrm[0] * 0.04, q[1] + d[1] * 0.16 + nrm[1] * 0.04, z + 0.42),
                       (q[0] - d[0] * 0.16 + nrm[0] * 0.04, q[1] - d[1] * 0.16 + nrm[1] * 0.04, z + 0.42)], [[0, 1, 2, 3]], jitter=0.04)
    h.solid.box(x0, x1, y0, y1, z - 0.3, z + 1.7)


def lusong(p, x, y):
    """The wooden rice mortar (lusong) with its pestle (halo) standing in it."""
    p.cone(lambda co, n: DARK_INSIDE if n.z > 0.9 else mix(WOOD_DARK, WOOD, co.z / 0.4), 7, 0.17, 0.24, 0.46, loc=(x, y, 0.23))
    pole(p, WOOD, (x, y, 0.32), (x + 0.2, y - 0.2, 1.1), 0.04, sides=5, caps=True)


def hen_basket(p, x, y, colour):
    """A hen under her woven basket (salakab) in the silong."""
    weave = shade_z(tint(BAMBOO_B, 0.7), BAMBOO_A, 0.0, 0.45)
    ring = lambda r, z, a: (x + r * math.cos(a), y + r * math.sin(a), z)
    for k in range(6):  # six ribs and two hoops, in flat strips
        a = k * math.pi / 3
        p.poly(weave, [ring(0.36, 0.0, a - 0.05), ring(0.36, 0.0, a + 0.05), ring(0.08, 0.46, a + 0.1), ring(0.08, 0.46, a - 0.1)], [[0, 1, 2, 3]])
        a1 = (k + 1) * math.pi / 3
        for (r, z) in ((0.33, 0.06), (0.21, 0.26)):
            p.poly(weave, [ring(r, z, a), ring(r, z, a1), ring(r - 0.012, z + 0.04, a1), ring(r - 0.012, z + 0.04, a)], [[0, 1, 2, 3]])
    hen(p, x, y, 0.6, colour, s=0.9)


def kubo(h, rng, W, Y0, Y1, F, style, shades, door, windows, thatch_colours, stairs_at, landing=0.5, lip=0.3, wall_h=2.3,
         overhang=0.75, pitch=1.05, gablet=0.6, strips=5, balkon=False, frame=None, shutter=None):
    """What every bahay kubo here shares: the posts and their stones, the slat floor on its
    girders, four woven walls with a door and tukod windows, the split bamboo that frames
    them, the four-sided thatch roof, the bamboo stairs and, when `balkon`, a railed porch
    in front of the door; and the unseen shapes the child stands on and bumps into.
    W: half the room's width; Y0, Y1: the front and back walls; F: the floor's height.
    door: (x0, x1). windows: {"front" | "back": [(middle x, width)], "left" | "right":
    [(middle y, width)]}. stairs_at: (middle x, width, run). Returns what the house's own
    parts need: the walls, their openings and the heights."""
    p, lid = h.shell, h.lid
    TOP = F + wall_h
    x0, x1 = -W - lip, W + lip
    yf, yb = Y0 - landing, Y1 + lip
    frame = frame or tint(BAMBOO_B, 0.82)
    shutter = shutter or (BAMBOO_B, tint(BAMBOO_B, 0.84))
    stone = lambda co, n: mix(mix(ROCK_LOW, ROCK_HIGH, co.z / 0.2), MOSS, 0.3 if n.z > 0.8 else 0.0)
    post = shade_z(WOOD_WET, tint(BAMBOO_B, 0.78), 0.0, 0.9)
    upper = shade_z(tint(BAMBOO_B, 0.78), tint(BAMBOO_B, 0.95), F, TOP)
    # The posts (haligi): the corner ones run from their stones up to the roof.
    xs = (-W - 0.03, 0.0, W + 0.03)
    ys = [Y0 - 0.03, (Y0 + Y1) / 2, Y1 + 0.03] + ([yf + 0.08] if balkon else [])
    for x in xs:
        for y in ys:
            corner = x != 0.0 and y in (ys[0], ys[2])
            edge_post = x != 0.0 or y != ys[1]
            if edge_post:
                p.boulder(stone, 0.26 if corner else 0.22, loc=(x, y, 0.05), scale=(1, 1, 0.6), jitter=0.05)
            pole(p, post, (x, y, -0.8), (x, y, F - 0.1), 0.1 if corner else 0.085, sides=5)
            if corner:
                pole(p, upper, (x, y, F - 0.1), (x, y, TOP + 0.1), 0.09, sides=6)
    # The floor: girders and joists under a deck of split bamboo.
    p.box(tint(BAMBOO_B, 0.9), (x1 - x0, yb - yf, 0.14), loc=(0, (yf + yb) / 2, F - 0.07), jitter=0.05)
    for k in range(4):
        x = x0 + (x1 - x0) * (k + 0.5) / 4
        pole(p, tint(BAMBOO_B, 0.7), (x, yf - 0.1, F - 0.2), (x, yb + 0.1, F - 0.2), 0.055, sides=5, caps=True)
    for y in (yf + 0.12, yb - 0.12):
        pole(p, tint(BAMBOO_B, 0.62), (x0 - 0.12, y, F - 0.3), (x1 + 0.12, y, F - 0.3), 0.065, sides=5, caps=True)
    deck = (tint(BAMBOO_A, 0.92), tint(BAMBOO_B, 0.92))
    floor_slats(p, x0, x1, yf, yb, F + 0.006, max(8, round((yb - yf) / 0.33)), deck)
    n_ends = max(8, round((x1 - x0) / 0.31))
    for i in range(n_ends):  # the slats' ends show along the front edge
        xa, xb = x0 + i * (x1 - x0) / n_ends, x0 + (i + 1) * (x1 - x0) / n_ends - 0.02
        p.poly(BAMBOO_A if i % 2 else BAMBOO_B, [(xa, yf - 0.006, F - 0.08), (xb, yf - 0.006, F - 0.08), (xb, yf - 0.006, F + 0.006),
                                                 (xa, yf - 0.006, F + 0.006)], [[0, 1, 2, 3]], jitter=0.06)
    # The walls. The front one is in the lid.
    v0, v1 = F + 0.85, F + 1.55
    walls = {"front": ((-W, Y0), (W, Y0), (0, -1)), "back": ((W, Y1), (-W, Y1), (0, 1)),
             "left": ((-W, Y1), (-W, Y0), (-1, 0)), "right": ((W, Y0), (W, Y1), (1, 0))}
    to_u = {"front": lambda c: c + W, "back": lambda c: W - c, "left": lambda c: Y1 - c, "right": lambda c: c - Y0}
    door_o = (door[0] + W, door[1] + W, F, F + 1.95)
    openings = {}
    for name in walls:
        openings[name] = [(to_u[name](c) - w / 2, to_u[name](c) + w / 2, v0, v1) for (c, w) in windows.get(name, [])]
    for index, name in enumerate(("front", "back", "left", "right")):
        a, b, out = walls[name]
        part = lid if name == "front" else p
        holes = openings[name] + ([door_o] if name == "front" else [])
        wall(part, a, b, F, TOP, out, style, shades[index % len(shades)], holes, rng=rng)
        wall_battens(part, a, b, F, TOP, out, holes, frame, rows=(F + 0.08, v0 - 0.12, v1 + 0.18))
        for o in openings[name]:
            opening_frame(part, a, b, out, o, frame)
            tukod(part, a, b, out, o, shutter)
    opening_frame(lid, *walls["front"], door_o, frame, sill=False, jambs=False)
    opening_frame(p, *walls["front"], door_o, frame, sill=False, head=False)
    p.box(tint(BAMBOO_B, 0.7), (door[1] - door[0] + 0.16, 0.24, 0.05), loc=((door[0] + door[1]) / 2, Y0, F + 0.02))
    door_leaf(p, (door[0], Y0 + 0.07), door[1] - door[0] - 0.05, F + 0.04, F + 1.9, (0, 1), math.radians(170), shutter, flip=-1)
    # The wall plates the roof sits on, and the roof.
    lid.box(tint(BAMBOO_B, 0.7), (2 * W + 0.2, 0.11, 0.11), loc=(0, Y0 - 0.02, TOP + 0.03))
    p.box(tint(BAMBOO_B, 0.7), (2 * W + 0.2, 0.11, 0.11), loc=(0, Y1 + 0.02, TOP + 0.03))
    for x in (-W - 0.02, W + 0.02):
        p.box(tint(BAMBOO_B, 0.7), (0.11, Y1 - Y0, 0.11), loc=(x, (Y0 + Y1) / 2, TOP + 0.03))
    yc, hy, hx = (Y0 + Y1) / 2, (Y1 - Y0) / 2 + overhang, W + overhang
    eave = TOP + 0.05 - overhang * pitch
    ridge = eave + hy * pitch
    hip_roof(h, hx, hy, eave, ridge, gablet, thatch_colours[0], thatch_colours[1], rng, strips=strips,
             teeth=(max(9, round(hx * 4.4)), max(7, round(hy * 4.2))), y0=yc)
    # The stairs, and the porch's rail.
    cx, sw, run = stairs_at
    bamboo_stairs(h, cx, sw, (yf, F), (yf - run, 0.0), max(5, round(F / 0.2)))
    RZ = F + 0.9
    if balkon:
        E = 0.07
        for (xa, xb) in ((x0 + E, cx - sw / 2 - 0.05), (cx + sw / 2 + 0.05, x1 - E)):
            pole(p, BAMBOO_A, (xa, yf + E, RZ), (xb, yf + E, RZ), 0.04, caps=True)
            pole(p, BAMBOO_B, (xa, yf + E, F + 0.45), (xb, yf + E, F + 0.45), 0.03)
            pole(p, BAMBOO_B, ((xa + xb) / 2, yf + E, F), ((xa + xb) / 2, yf + E, RZ), 0.03)
        for x in (x0 + E, x1 - E):
            pole(p, BAMBOO_B, (x, yf + E, F), (x, yf + E, RZ + 0.05), 0.045, sides=5, caps=True)
            pole(p, BAMBOO_A, (x, yf + E, RZ), (x, Y0 - 0.06, RZ), 0.04)
            pole(p, BAMBOO_B, (x, yf + E, F + 0.45), (x, Y0 - 0.06, F + 0.45), 0.03)
    # What the child stands on and bumps into.
    T = 0.3
    gap = ((door[0] + door[1]) / 2 - 0.4, (door[0] + door[1]) / 2 + 0.4)  # a forgiving doorway: a child need not aim
    s = h.solid
    s.box(x0, x1, yf, yb, F - 0.3, F)
    s.box(x0, -W + T, Y0 - T, yb, F, TOP + 0.6)
    s.box(W - T, x1, Y0 - T, yb, F, TOP + 0.6)
    s.box(x0, x1, Y1 - T, yb, F, TOP + 0.6)
    s.box(x0, gap[0], Y0 - T, Y0 + T, F, TOP + 0.6)
    s.box(gap[1], x1, Y0 - T, Y0 + T, F, TOP + 0.6)
    if balkon:
        s.box(x0, cx - sw / 2, yf, yf + 0.22, F, RZ + 0.1)
        s.box(cx + sw / 2, x1, yf, yf + 0.22, F, RZ + 0.1)
        s.box(x0, x0 + 0.22, yf, Y0, F, RZ + 0.1)
        s.box(x1 - 0.22, x1, yf, Y0, F, RZ + 0.1)
    else:
        s.box(x0, cx - sw / 2, yf, Y0, F, TOP + 0.6)
        s.box(cx + sw / 2, x1, yf, Y0, F, TOP + 0.6)
    h.room.box(-W, W, Y0, Y1, F - 0.4, F + 3.2)
    return {"walls": walls, "openings": openings, "top": TOP, "eave": eave, "ridge": ridge, "x0": x0, "x1": x1, "yf": yf, "yb": yb,
            "rail": RZ}


def fish_shape(p, c, length, colour, toward, tail=1, hang=False, flat=False):
    """A small flat fish (a drying daing, a wooden sign) facing along X at point c."""
    x, y, z = c
    l = length
    if hang:  # head down on a line
        pts = [(x, y, z), (x + l * 0.2, y, z - l * 0.35), (x, y, z - l * 0.85), (x - l * 0.2, y, z - l * 0.35)]
        tailp = [(x, y, z - l * 0.05), (x + l * 0.16, y, z + l * 0.15), (x - l * 0.16, y, z + l * 0.15)]
    else:
        pts = [(x - l * 0.5, y, z), (x - l * 0.1, y, z + l * 0.24), (x + l * 0.32, y, z), (x - l * 0.1, y, z - l * 0.24)]
        tailp = [(x + l * 0.26, y, z), (x + l * 0.5, y, z + l * 0.2), (x + l * 0.5, y, z - l * 0.2)]
        if tail < 0:
            pts = [(2 * x - q[0], q[1], q[2]) for q in pts]
            tailp = [(2 * x - q[0], q[1], q[2]) for q in tailp]
    if flat:  # lying on its side (in a basket): the same outline in the ground plane
        pts = [(q[0], y + (q[2] - z), z) for q in pts]
        tailp = [(q[0], y + (q[2] - z), z) for q in tailp]
    face(p, colour, pts, toward, kind="two")
    face(p, tint(colour, 0.85), tailp, toward, kind="two")


def net_lattice(p, a, b, c, d, colour, lines=8, width=0.022, toward=(1, 0, 0), slant=0.45):
    """A fishing net hung flat between four corners (a-b the top, d-c the bottom): two sets
    of slanting cords that cross each other, so the net is seen through, not a solid sheet."""
    a, b, c, d = Vector(a), Vector(b), Vector(c), Vector(d)

    def at(u, v):
        return a.lerp(b, u).lerp(d.lerp(c, u), v)

    for slant in (slant, -slant):
        for k in range(-lines, 2 * lines + 1):
            c0 = k / lines                    # the cord is u = c0 + slant * v
            va, vb = (0.0 - c0) / slant, (1.0 - c0) / slant
            lo, hi = max(0.0, min(va, vb)), min(1.0, max(va, vb))
            if hi - lo < 0.08:
                continue
            p0, p1 = at(c0 + slant * lo, lo), at(c0 + slant * hi, hi)
            side = (p1 - p0).cross(Vector(toward))
            if side.length < 1e-5:
                continue
            side = side.normalized() * width / 2
            face(p, colour, [p0 - side, p0 + side, p1 + side, p1 - side], toward, kind="two", jitter=0.1)


def paddle(p, foot, top, colour=None):
    """A paddle leaning from `foot` to `top`, its blade at the top."""
    colour = colour or WOOD
    a, b = Vector(foot), Vector(top)
    d = (b - a).normalized()
    pole(p, colour, a, b, 0.02, caps=True)
    side = d.cross(Vector((0, 0, 1)))
    side = (side.normalized() if side.length > 1e-4 else Vector((1, 0, 0))) * 0.085
    m0, m1 = a.lerp(b, 0.62), a.lerp(b, 0.92)
    out = side.cross(d)
    face(p, tint(colour, 1.1), [m0, m1 + side, b + d * 0.05, m1 - side], out, kind="two")




HUT_W, HUT_D, HUT_FLOOR = 2.2, 1.9, 1.2     # half the room's width and depth, the floor's height
HUT_DOOR = (0.05, 1.15)
HUT_STAIRS = (0.6, 1.3, 1.5)                # middle x, width, run


def build_hut():
    """Isla Tahanan (and Isla Kabibe): the family's bahay kubo. Sawali walls framed with
    split bamboo, a steep nipa roof, tukod windows, bamboo stairs to the door; at the back
    the batalan with its water jars, at the kitchen window the banggera; in the silong the
    rice mortar, firewood, a jar and a hen under her basket. Inside: the banig and pillows,
    a low table (dulang) set for a meal, the hearth (dapugan) with the rice pot, a shelf, a
    bench, the big water jar and the baul (chest) that opens Isla Ko."""
    h = House("Hut", seed=5)
    p, lid = h.shell, h.lid
    rng = random.Random(6)
    W, D, F = HUT_W, HUT_D, HUT_FLOOR
    weave_a = (BAMBOO_A, tint(BAMBOO_GREEN, 0.84))
    weave_b = (tint(BAMBOO_A, 0.96), tint(BAMBOO_B, 0.86))
    k = kubo(h, rng, W, -D, D, F, "sawali", (weave_a, weave_b, weave_b, weave_a), HUT_DOOR,
             {"front": [(-1.2, 0.9)], "back": [(-0.7, 1.1)], "left": [(0.3, 1.0)], "right": [(0.95, 0.9)]},
             (NIPA_A, NIPA_EDGE), HUT_STAIRS)
    walls, openings = k["walls"], k["openings"]
    banggera(p, *walls["right"], openings["right"][0])
    batalan(h, 0.2, 2.5, k["yb"], k["yb"] + 1.35, F - 0.28, ("y1", "x1"), rng)
    # A winnowing tray (bilao) and a string of garlic hang on the front wall.
    lid.cone(STRAW_DARK, 8, 0.26, 0.26, 0.03, loc=(1.72, -D - 0.08, F + 1.2), rot=(math.pi / 2, 0, 0))
    lid.cone(STRAW, 8, 0.2, 0.2, 0.03, loc=(1.72, -D - 0.1, F + 1.2), rot=(math.pi / 2, 0, 0))
    for i in range(4):
        bead(lid, (0.95, 0.93, 0.86), 0.05, (-0.38, -D - 0.09, F + 1.75 - 0.11 * i), scale=(1, 1, 1.2))
    hut_inside(h, k, rng)
    # In the silong: the mortar and pestle, firewood, a jar, a bench, a hen under her basket.
    lusong(p, -1.4, -1.3)
    firewood(p, -1.5, 0.5, length=0.7, along="y")
    jar(p, 1.45, 1.2, 0.0, 0.85)
    p.box(WOOD, (1.0, 0.32, 0.07), loc=(1.2, -0.6, 0.42))
    for x in (0.8, 1.6):
        p.box(WOOD_DARK, (0.07, 0.27, 0.4), loc=(x, -0.6, 0.2))
    hen_basket(p, -0.3, 0.9, HEN_COLOURS[1])
    h.finish()


def hut_inside(h, k, rng):
    """The room of the family's bahay kubo."""
    p = h.shell
    W, D, F = HUT_W, HUT_D, HUT_FLOOR
    walls = k["walls"]
    # The banig with two pillows and a folded blanket, in the back-left corner.
    woven_mat(p, -2.0, -0.45, 0.45, 1.72, F + 0.014, 5, 4, ((0.86, 0.74, 0.44), (0.72, 0.56, 0.3), (0.8, 0.36, 0.28)))
    for x in (-1.72, -1.12):
        p.box((0.96, 0.94, 0.88), (0.44, 0.28, 0.1), loc=(x, 1.48, F + 0.07), jitter=0.04)
    p.box(STRIPES[2], (0.55, 0.38, 0.07), loc=(-0.85, 0.85, F + 0.05), rot=(0, 0, 0.2))
    p.box(STRIPES[0], (0.55, 0.12, 0.075), loc=(-0.85, 0.85, F + 0.052), rot=(0, 0, 0.2))
    # The low table (dulang) set for a meal: rice, fish, mangoes, cups, a small lamp.
    tx, ty = -0.5, -0.45
    low_table(h, tx, ty, F, 1.0, 0.68, 0.36)
    top = F + 0.36
    p.cone(lambda co, n: (0.97, 0.96, 0.92) if n.z > 0.9 else (0.55, 0.36, 0.22), 7, 0.1, 0.14, 0.07, loc=(tx - 0.2, ty + 0.05, top + 0.035))
    p.cone((0.86, 0.84, 0.8), 7, 0.14, 0.14, 0.015, loc=(tx + 0.15, ty - 0.1, top + 0.008))
    fish_shape(p, (tx + 0.15, ty - 0.1, top + 0.02), 0.22, (0.72, 0.5, 0.3), (0, 0, 1), flat=True)
    for (dx, dy) in ((0.3, 0.2), (0.38, 0.12)):
        bead(p, (0.98, 0.78, 0.2), 0.05, (tx + dx, ty + dy, top + 0.045), scale=(1.2, 0.9, 0.9))
    for (dx, dy) in ((-0.36, -0.2), (-0.02, 0.22)):
        p.cone((0.62, 0.4, 0.24), 6, 0.035, 0.045, 0.07, loc=(tx + dx, ty + dy, top + 0.035))
    p.cone((0.3, 0.32, 0.36), 6, 0.05, 0.03, 0.06, loc=(tx - 0.4, ty + 0.22, top + 0.03))
    bead(p, (1.0, 0.86, 0.42), 0.035, (tx - 0.4, ty + 0.22, top + 0.1), scale=(1, 1, 1.5))
    # The kitchen corner: the hearth, and a shelf of jars over it on the back wall.
    dapugan(h, 1.15, 2.1, 1.1, 1.82, F)
    wall_shelf(p, *walls["back"], W - 1.55, F + 1.9, 1.0, (CLAY, (0.86, 0.84, 0.8), CLAY_DARK))
    # The baul (chest) with a gold star: it opens Isla Ko.
    p.box(tint(WOOD_DARK, 1.15), (0.5, 0.86, 0.42), loc=(1.85, -0.5, F + 0.21), jitter=0.05)
    p.box(tint(WOOD, 0.95), (0.54, 0.9, 0.1), loc=(1.85, -0.5, F + 0.47), jitter=0.05)
    for y in (-0.85, -0.15):
        p.box((0.75, 0.6, 0.25), (0.52, 0.05, 0.44), loc=(1.85, y, F + 0.22))
    star_shape(p, (1.6, -0.5, F + 0.23), 0.13, (0.99, 0.82, 0.22), (-1, 0))
    h.solid.box(1.55, W, -1.25, -0.02, F, F + 0.52)
    # A sack of rice and a basket of mangoes by the door.
    p.sphere((0.9, 0.86, 0.74), 0.24, u=6, v=4, loc=(1.82, -1.52, F + 0.26), scale=(0.9, 0.9, 1.15), jitter=0.05)
    weave = shade_z(tint(BAMBOO_B, 0.72), BAMBOO_A, F, F + 0.26)
    p.cone(lambda co, n: tint(BAMBOO_B, 0.5) if n.z > 0.9 else weave(co, n), 8, 0.17, 0.22, 0.24, loc=(1.38, -1.58, F + 0.12))
    for i in range(4):
        a = i * 1.6
        bead(p, (0.98, 0.76, 0.2) if i % 2 else (0.7, 0.78, 0.25), 0.06, (1.38 + 0.09 * math.cos(a), -1.58 + 0.09 * math.sin(a), F + 0.27),
             scale=(1.2, 0.9, 0.9))
    h.solid.box(1.15, W, -D, -1.25, F, F + 0.55)
    # The big water jar (tapayan) with its dipper, and a bench under the side window with
    # folded clothes and a toy boat.
    jar(p, -1.82, -1.52, F, 0.9)
    p.cone(lambda co, n: DARK_INSIDE if n.z > 0.9 else (0.42, 0.3, 0.2), 6, 0.06, 0.075, 0.08, loc=(-1.82, -1.52, F + 0.62))
    p.box(tint(BAMBOO_B, 0.95), (0.36, 1.3, 0.05), loc=(-1.95, -0.4, F + 0.4), jitter=0.05)
    for y in (-0.95, 0.15):
        p.box(tint(BAMBOO_B, 0.7), (0.32, 0.06, 0.38), loc=(-1.95, y, F + 0.19))
    for i, c in enumerate((STRIPES[0], STRIPES[1], STRIPES[2])):
        p.box(c, (0.26, 0.3, 0.045), loc=(-1.95, -0.05, F + 0.45 + 0.045 * i), jitter=0.04)
    p.box((0.62, 0.36, 0.2), (0.12, 0.3, 0.06), loc=(-1.95, -0.7, F + 0.46))
    pole(p, WOOD_DARK, (-1.95, -0.7, F + 0.48), (-1.95, -0.7, F + 0.72), 0.01, sides=3)
    p.poly((0.97, 0.95, 0.9), [(-1.95, -0.7, F + 0.72), (-1.95, -0.7, F + 0.52), (-1.95, -0.55, F + 0.52)], [[0, 1, 2]])
    h.solid.box(-W, -1.7, -D, 0.3, F, F + 0.6)
    # On the back wall a salakot on its peg; a doormat at the door.
    p.cone(lambda co, n: mix(STRAW_DARK, STRAW, (D - co.y) / 0.2), 9, 0.3, 0.03, 0.16, loc=(0.35, D - 0.1, F + 1.9),
           rot=(math.pi / 2, 0, 0), jitter=0.05)
    woven_mat(p, HUT_DOOR[0] + 0.1, HUT_DOOR[1] - 0.1, -D + 0.12, -D + 0.6, F + 0.014, 3, 2, ((0.78, 0.36, 0.28), (0.86, 0.74, 0.44)))


BK_W, BK_Y0, BK_Y1, BK_FLOOR = 2.1, -1.2, 2.2, 1.3   # half the room's width, front and back walls, floor
BK_DOOR = (-0.55, 0.55)
BK_STAIRS = (0.0, 1.3, 1.6)
NIPA_WALL = ((0.4, 0.3, 0.17), (0.66, 0.52, 0.3), (0.58, 0.45, 0.25))  # pawid: the shaded edge, two tones of leaf


def build_house_bukal():
    """Isla Bukal: a fishing family's bahay kubo by the water. Walls of nipa shingles
    (pawid) held with split bamboo, a steep nipa roof, tukod windows, a railed porch
    (balkon) at the top of bamboo stairs where fish dry on a line; a batalan with its water
    jars at one side and a net hung over the rail to dry; paddles, fish traps and crates in
    the silong. Inside: a bamboo bed (papag), a table and stools, the hearth with a basket
    of the day's catch, a food shelf, the nets and traps in a corner."""
    h = House("HouseBukal", seed=61)
    p, lid = h.shell, h.lid
    rng = random.Random(62)
    W, Y0, Y1, F = BK_W, BK_Y0, BK_Y1, BK_FLOOR
    k = kubo(h, rng, W, Y0, Y1, F, "pawid", (NIPA_WALL,), BK_DOOR,
             {"front": [(-1.4, 0.8), (1.4, 0.8)], "back": [(-0.5, 1.1)], "left": [(0.7, 1.0)], "right": [(1.3, 0.9)]},
             (NIPA_B, NIPA_EDGE), BK_STAIRS, landing=1.5, balkon=True,
             shutter=((0.62, 0.48, 0.27), (0.52, 0.4, 0.22)))
    walls, openings, yf, RZ = k["walls"], k["openings"], k["yf"], k["rail"]
    banggera(p, *walls["right"], openings["right"][0])
    batalan(h, -W - 0.3 - 1.4, -W - 0.3, 0.3, 2.3, F - 0.28, ("x0", "y1"), rng)
    # On the porch: fish drying on a line between two poles, a bench, a fish trap.
    for x in (-2.3, -0.85):
        pole(p, BAMBOO_B, (x, yf + 0.07, RZ), (x, yf + 0.07, F + 1.75), 0.03, caps=True)
    pole(p, ROPE, (-2.3, yf + 0.07, F + 1.7), (-0.85, yf + 0.07, F + 1.66), 0.009, sides=3)
    for i in range(6):
        fish_shape(p, (-2.15 + i * 0.23, yf + 0.07, F + 1.69 - 0.006 * i), 0.26, (0.83, 0.74, 0.6) if i % 2 else (0.74, 0.66, 0.56),
                   (0, -1, 0), hang=True)
    p.box(tint(BAMBOO_B, 0.95), (1.0, 0.3, 0.05), loc=(1.5, Y0 - 0.5, F + 0.42))
    for x in (1.1, 1.9):
        p.box(tint(BAMBOO_B, 0.7), (0.06, 0.26, 0.4), loc=(x, Y0 - 0.5, F + 0.2))
    h.solid.box(0.95, 2.18, Y0 - 0.7, Y0 - 0.3, F, F + 0.45)
    p.cone(shade_z(tint(BAMBOO_B, 0.75), BAMBOO_A, F, F + 0.5), 7, 0.2, 0.09, 0.46, loc=(-1.9, Y0 - 0.55, F + 0.23), jitter=0.05)
    h.solid.box(-2.18, -1.6, Y0 - 0.85, Y0 - 0.3, F, F + 0.5)
    # A fishing net hung over the porch rail to dry, its floats along the foot.
    net_lattice(p, (0.74, yf + 0.03, RZ + 0.03), (2.3, yf + 0.03, RZ + 0.03), (2.34, yf - 0.32, F - 0.5), (0.7, yf - 0.32, F - 0.45),
                (0.5, 0.56, 0.46), lines=9, width=0.028, toward=(0, -1, 0.2))
    for i in range(6):
        bead(p, FLOAT_ORANGE if i % 2 == 0 else FLOAT_WHITE, 0.07, (0.76 + i * 0.31, yf - 0.33, F - 0.5 + 0.02 * (i % 2)))
    bukal_inside(h, k, rng)
    # In the silong: fish crates, a coil of rope, paddles against a post, a fish trap.
    p.box(tint(WOOD, 1.05), (0.7, 0.5, 0.36), loc=(0.9, 1.0, 0.18), rot=(0, 0, 0.2), jitter=0.06)
    p.box(tint(WOOD, 0.9), (0.64, 0.46, 0.32), loc=(1.0, 0.95, 0.52), rot=(0, 0, -0.15), jitter=0.06)
    for i in range(3):
        p.cone(tint(ROPE, 0.88 + 0.07 * i), 7, 0.28 - 0.045 * i, 0.28 - 0.045 * i, 0.06, loc=(-0.9, 0.8, 0.03 + 0.06 * i))
    paddle(p, (1.6, -0.6, 0.0), (2.05, -1.1, 1.2))
    paddle(p, (2.6, -0.75, 0.0), (2.2, -1.12, 1.15))
    p.cone(shade_z(tint(BAMBOO_B, 0.75), BAMBOO_A, 0.0, 0.5), 7, 0.24, 0.1, 0.55, loc=(-1.3, -0.4, 0.28), rot=(0.0, 1.2, 0.4), jitter=0.05)
    h.finish()


def bukal_inside(h, k, rng):
    """The room of the fishing family's bahay kubo."""
    p = h.shell
    W, Y0, Y1, F = BK_W, BK_Y0, BK_Y1, BK_FLOOR
    walls = k["walls"]
    # A papag (bamboo bed) in the back-left corner: frame, slats, a mat, a pillow, a blanket.
    bx0, bx1, by0, by1 = -2.0, -0.55, 1.15, 2.1
    p.box(tint(BAMBOO_B, 0.85), (bx1 - bx0, by1 - by0, 0.08), loc=((bx0 + bx1) / 2, (by0 + by1) / 2, F + 0.36), jitter=0.05)
    for x in (bx0 + 0.06, bx1 - 0.06):
        for y in (by0 + 0.06, by1 - 0.06):
            pole(p, BAMBOO_B, (x, y, F), (x, y, F + 0.56 if y > 1.5 else F + 0.4), 0.045, sides=5, caps=True)
    floor_slats(p, bx0, bx1, by0, by1, F + 0.405, 6, (BAMBOO_A, tint(BAMBOO_A, 0.9)), along="y")
    woven_mat(p, bx0 + 0.1, bx1 - 0.1, by0 + 0.08, by1 - 0.3, F + 0.415, 4, 3, ((0.86, 0.74, 0.44), (0.72, 0.56, 0.3)))
    p.box((0.96, 0.94, 0.88), (0.5, 0.26, 0.1), loc=(bx0 + 0.4, by1 - 0.17, F + 0.47), jitter=0.04)
    p.box(STRIPES[2], (0.5, 0.4, 0.07), loc=(bx1 - 0.4, by0 + 0.3, F + 0.46), rot=(0, 0, 0.15))
    h.solid.box(bx0 - 0.1, bx1 + 0.05, by0 - 0.05, Y1, F, F + 0.45)
    # A table with two stools, set with grilled fish, rice and a lamp.
    tx, ty = 0.2, 0.25
    low_table(h, tx, ty, F, 1.1, 0.7, 0.62, colour=tint(BAMBOO_B, 0.95))
    top = F + 0.62
    p.cone((0.86, 0.84, 0.8), 7, 0.16, 0.16, 0.015, loc=(tx + 0.2, ty, top + 0.008))
    fish_shape(p, (tx + 0.2, ty, top + 0.02), 0.26, (0.7, 0.5, 0.3), (0, 0, 1), flat=True)
    p.cone(lambda co, n: (0.97, 0.96, 0.92) if n.z > 0.9 else (0.55, 0.36, 0.22), 7, 0.1, 0.14, 0.07, loc=(tx - 0.25, ty + 0.1, top + 0.035))
    p.cone((0.3, 0.32, 0.36), 6, 0.05, 0.03, 0.06, loc=(tx - 0.35, ty - 0.2, top + 0.03))
    bead(p, (1.0, 0.86, 0.42), 0.035, (tx - 0.35, ty - 0.2, top + 0.1), scale=(1, 1, 1.5))
    for (sx, sy) in ((tx - 0.3, ty - 0.62), (tx + 0.3, ty + 0.62)):
        p.cone(lambda co, n: tint(WOOD, 1.1) if n.z > 0.9 else WOOD_DARK, 6, 0.16, 0.17, 0.36, loc=(sx, sy, F + 0.18))
        h.solid.box(sx - 0.17, sx + 0.17, sy - 0.17, sy + 0.17, F, F + 0.36)
    # The kitchen corner: the hearth, a basket of the day's catch beside it, a shelf of jars.
    dapugan(h, 1.15, 2.0, 1.4, 2.1, F)
    weave = shade_z(tint(BAMBOO_B, 0.72), BAMBOO_A, F, F + 0.3)
    p.cone(lambda co, n: tint(BAMBOO_B, 0.5) if n.z > 0.9 else weave(co, n), 8, 0.18, 0.24, 0.28, loc=(0.72, Y1 - 0.38, F + 0.14))
    for i in range(3):
        fish_shape(p, (0.7 + 0.05 * i, Y1 - 0.4 + 0.07 * (i % 2), F + 0.29 + 0.01 * i), 0.26, (0.62, 0.7, 0.76) if i % 2 else (0.78, 0.8, 0.82),
                   (0, 0, 1), flat=True, tail=1 if i % 2 else -1)
    h.solid.box(0.45, 1.15, Y1 - 0.7, Y1, F, F + 0.4)
    wall_shelf(p, *walls["back"], W - 1.5, F + 1.9, 1.2, (CLAY, (0.86, 0.84, 0.8), CLAY_DARK, (0.62, 0.4, 0.24)))
    # A food cabinet (paminggalan) of bamboo slats by the door.
    cab = tint(BAMBOO_B, 0.9)
    p.box(cab, (0.9, 0.46, 1.3), loc=(1.5, Y0 + 0.36, F + 0.75), jitter=0.05)
    for z in (F + 0.1,):
        for x in (1.1, 1.9):
            pole(p, tint(BAMBOO_B, 0.7), (x, Y0 + 0.36, F), (x, Y0 + 0.36, F + 0.12), 0.03)
    for i in range(7):  # its slatted front
        x = 1.12 + i * 0.127
        p.poly(tint(BAMBOO_A, 0.95) if i % 2 else tint(BAMBOO_B, 0.8), [(x, Y0 + 0.6, F + 0.2), (x + 0.08, Y0 + 0.6, F + 0.2),
                                                                      (x + 0.08, Y0 + 0.6, F + 1.32), (x, Y0 + 0.6, F + 1.32)], [[0, 1, 2, 3]])
    p.box(tint(BAMBOO_B, 0.7), (0.96, 0.5, 0.05), loc=(1.5, Y0 + 0.36, F + 1.42))
    h.solid.box(1.0, W, Y0, Y0 + 0.65, F, F + 1.5)
    # The fishing gear in the front-left corner: a heap of net with floats, a trap, a rod.
    net = (0.42, 0.5, 0.42)
    p.clump(lambda co, n: mix(tint(net, 0.7), tint(net, 1.2), (co.z - F) / 0.4), 0.34, loc=(-1.6, Y0 + 0.5, F + 0.16), scale=(1.2, 1, 0.55),
            jitter=0.08)
    for i in range(4):
        bead(p, FLOAT_ORANGE if i % 2 else FLOAT_WHITE, 0.06, (-1.85 + 0.17 * i, Y0 + 0.42 + 0.1 * (i % 2), F + 0.36))
    p.cone(shade_z(tint(BAMBOO_B, 0.75), BAMBOO_A, F, F + 0.5), 7, 0.22, 0.1, 0.48, loc=(-0.95, Y0 + 0.42, F + 0.24), jitter=0.05)
    pole(p, (0.35, 0.23, 0.12), (-1.95, Y0 + 0.2, F), (-1.6, Y0 + 0.12, F + 1.9), 0.02, caps=True)
    h.solid.box(-W, -0.72, Y0, Y0 + 0.85, F, F + 0.6)
    # A salakot on the back wall; mats on the floor.
    p.cone(lambda co, n: mix(STRAW_DARK, STRAW, (Y1 - co.y) / 0.2), 9, 0.3, 0.03, 0.16, loc=(-0.2, Y1 - 0.1, F + 1.95),
           rot=(math.pi / 2, 0, 0), jitter=0.05)
    woven_mat(p, -1.1, -0.2, -0.75, 0.65, F + 0.014, 3, 4, ((0.86, 0.74, 0.44), (0.72, 0.56, 0.3)))
    woven_mat(p, -0.45, 0.45, Y0 + 0.12, Y0 + 0.58, F + 0.014, 3, 2, ((0.78, 0.36, 0.28), (0.86, 0.74, 0.44)))


LR_W, LR_FLOOR = 1.9, 2.0                  # half the room's side, the floor's height
LR_DOOR = (-0.55, 0.55)
LR_STAIRS = (0.0, 1.3, 2.2)
AMAKAN = ((0.84, 0.72, 0.45), (0.46, 0.3, 0.17))   # woven bamboo in two tones


def build_house_loro():
    """Isla Loro: a bahay kubo of the wet uplands, on tall posts. Walls of amakan (bamboo
    woven in two tones that make diamonds), a very steep cogon roof, tukod windows, a
    railed porch at the top of long bamboo stairs; a hammock (duyan) slung under the floor,
    the mortar, firewood and a water jar filled by a bamboo gutter (alulod); a vine up one
    post and a perch for the island's parrots. Inside: a hammock, the banig, a low round
    table of fruit, the hearth, baskets (bayong) and a carved parrot on its perch."""
    h = House("HouseLoro", seed=71)
    p, lid = h.shell, h.lid
    rng = random.Random(72)
    W, F = LR_W, LR_FLOOR
    k = kubo(h, rng, W, -W, W, F, "amakan", (AMAKAN,), LR_DOOR,
             {"front": [(-1.25, 0.7), (1.25, 0.7)], "back": [(-0.5, 1.0)], "left": [(0.0, 1.0)], "right": [(0.85, 0.9)]},
             (COGON, COGON_DARK), LR_STAIRS, landing=1.1, balkon=True, overhang=0.65, pitch=1.22, gablet=0.7, strips=6,
             shutter=(AMAKAN[0], tint(AMAKAN[0], 0.82)))
    walls, openings, yf, RZ, x1 = k["walls"], k["openings"], k["yf"], k["rail"], k["x1"]
    banggera(p, *walls["right"], openings["right"][0])
    # A perch for the parrots on the porch rail, and plants hung under the floor.
    pole(p, BAMBOO_B, (x1 - 0.07, yf + 0.07, RZ), (x1 - 0.07, yf + 0.07, RZ + 0.75), 0.035, caps=True)
    pole(p, BAMBOO_A, (x1 - 0.47, yf + 0.07, RZ + 0.7), (x1 + 0.33, yf + 0.07, RZ + 0.7), 0.03, caps=True)
    for (x, y) in ((-W - 0.35, -0.9), (W + 0.35, 0.2)):
        hanging_plant(p, x, y, F - 0.3, JUNGLE, JUNGLE_LIGHT, flower=LEAF_BLOSSOM, drop=0.5)
    # In the tall silong: a hammock between two posts, the mortar, firewood, a hen.
    a, b = Vector((-W, -W, 1.35)), Vector((-W, W, 1.35))
    for i in range(8):
        t0, t1 = 0.1 + 0.8 * i / 8, 0.1 + 0.8 * (i + 1) / 8
        pts = []
        for t in (t0, t1):
            c = a.lerp(b, t) - Vector((0, 0, 0.55 * 4 * t * (1 - t)))
            pts += [(c.x + 0.42, c.y, c.z + 0.1), (c.x + 0.05, c.y, c.z - 0.06), (c.x - 0.3, c.y, c.z + 0.1)]
        p.poly(STRIPES[i % 3], pts, [[0, 3, 4, 1], [1, 4, 5, 2]], jitter=0.05)
    for end, t in ((a, 0.1), (b, 0.9)):
        c = a.lerp(b, t) - Vector((0, 0, 0.55 * 4 * t * (1 - t)))
        for off in (0.42, 0.05, -0.3):
            pole(p, ROPE, (end.x + 0.03, end.y + (0.05 if t < 0.5 else -0.05), end.z + 0.2), (c.x + off, c.y, c.z + 0.05), 0.012, sides=3)
    lusong(p, 1.1, -1.0)
    firewood(p, 0.9, 1.0, length=0.7, along="y")
    hen_basket(p, -0.2, 0.3, HEN_COLOURS[0])
    # A big water jar at the corner, filled from the roof by a bamboo gutter (alulod).
    jar(p, x1 + 0.45, k["yb"] - 0.2, 0.0, 1.3)
    pole(p, BAMBOO_GREEN, (x1 + 0.5, k["yb"] + 0.35, k["eave"] - 0.02), (x1 + 0.46, k["yb"] - 0.15, 0.95), 0.045, sides=5)
    # A vine climbing a post.
    for i in range(10):
        ang = i * 1.25
        z = 0.2 + i * 0.2
        c = (-W + 0.2 * math.cos(ang), W + 0.2 * math.sin(ang), z)
        tip = (-W + 0.44 * math.cos(ang + 0.5), W + 0.44 * math.sin(ang + 0.5), z + 0.12)
        _leaf(p, c, tip, (-math.sin(ang), math.cos(ang), 0.0), 0.08, 0.06, JUNGLE, JUNGLE_LIGHT)
    loro_inside(h, k, rng)
    h.finish()


def loro_inside(h, k, rng):
    """The room of the upland bahay kubo."""
    p = h.shell
    W, F = LR_W, LR_FLOOR
    walls = k["walls"]
    # A hammock (duyan) across the back-left corner.
    a, b = Vector((-W + 0.08, 0.2, F + 1.25)), Vector((-0.3, W - 0.08, F + 1.25))
    along = (b - a)
    side = Vector((along.y, -along.x, 0)).normalized()
    sag = lambda t: 0.62 * 4 * t * (1 - t)
    for i in range(8):
        t0, t1 = 0.12 + 0.76 * i / 8, 0.12 + 0.76 * (i + 1) / 8
        pts = []
        for t in (t0, t1):
            c = a + along * t - Vector((0, 0, sag(t)))
            pts += [tuple(c + side * 0.34 + Vector((0, 0, 0.08))), tuple(c - Vector((0, 0, 0.06))), tuple(c - side * 0.34 + Vector((0, 0, 0.08)))]
        p.poly(STRIPES[i % 3], pts, [[0, 3, 4, 1], [1, 4, 5, 2]], jitter=0.05)
    for end, t in ((a, 0.12), (b, 0.88)):
        c = a + along * t - Vector((0, 0, sag(t)))
        for off in (-0.3, 0.0, 0.3):
            pole(p, ROPE, tuple(end), tuple(c + side * off + Vector((0, 0, 0.04))), 0.012, sides=3)
    h.solid.box(-W, -0.15, 0.35, W, F, F + 0.85)
    # The hearth in the back-right corner, with a shelf of jars.
    dapugan(h, 0.95, 1.8, 1.1, 1.8, F)
    wall_shelf(p, *walls["back"], W - 1.35, F + 1.9, 0.9, (CLAY, CLAY_DARK, (0.86, 0.84, 0.8)))
    # A low round table of fruit in the middle, and the banig rolled up beside it.
    tx, ty = 0.15, -0.35
    p.cone(lambda co, n: tint(WOOD, 1.1) if n.z > 0.9 else WOOD_DARK, 9, 0.5, 0.5, 0.06, loc=(tx, ty, F + 0.33))
    p.cone(WOOD_DARK, 6, 0.16, 0.12, 0.3, loc=(tx, ty, F + 0.15))
    h.solid.box(tx - 0.45, tx + 0.45, ty - 0.45, ty + 0.45, F, F + 0.36)
    top = F + 0.36
    weave = shade_z(tint(BAMBOO_B, 0.72), BAMBOO_A, top, top + 0.12)
    p.cone(lambda co, n: tint(BAMBOO_B, 0.5) if n.z > 0.9 else weave(co, n), 8, 0.16, 0.24, 0.1, loc=(tx, ty, top + 0.05))
    for i in range(5):
        ang = i * 1.26
        colour = ((0.98, 0.78, 0.2), (0.92, 0.5, 0.2), (0.7, 0.78, 0.25), TRIM_RED, (0.98, 0.84, 0.3))[i]
        bead(p, colour, 0.06, (tx + 0.1 * math.cos(ang), ty + 0.1 * math.sin(ang), top + 0.13), scale=(1.2, 0.9, 0.9))
    for i in range(3):  # a hand of bananas
        p.box(BANANA_FRUIT, (0.05, 0.22, 0.05), loc=(tx - 0.3 + 0.045 * i, ty + 0.18, top + 0.03), rot=(0, 0, 0.3 + 0.12 * i))
    pole(p, lambda co, n: (0.86, 0.74, 0.44) if abs(n.y) < 0.9 else (0.72, 0.56, 0.3), (-1.0, -1.0, F + 0.11), (-1.0, 0.05, F + 0.11),
         0.11, sides=7, caps=True)
    h.solid.box(-1.12, -0.88, -1.0, 0.05, F, F + 0.22)
    # Baskets (bayong) of fruit along the right wall.
    for i, (y, s) in enumerate(((-0.75, 1.0), (-0.15, 0.8))):
        wv = shade_z(tint(BAMBOO_B, 0.72), BAMBOO_A, F, F + 0.3)
        p.cone(lambda co, n, wv=wv: tint(BAMBOO_B, 0.5) if n.z > 0.9 else wv(co, n), 8, 0.2 * s, 0.26 * s, 0.3 * s, loc=(W - 0.32, y, F + 0.15 * s),
               jitter=0.05)
        for j in range(4):
            ang = j * 1.6 + i
            bead(p, (BANANA_FRUIT, (0.92, 0.5, 0.2), (0.98, 0.78, 0.2), TRIM_RED)[(j + i) % 4], 0.065 * s,
                 (W - 0.32 + 0.1 * s * math.cos(ang), y + 0.1 * s * math.sin(ang), F + 0.33 * s), scale=(1.2, 0.9, 0.9))
    h.solid.box(W - 0.65, W, -1.2, 0.2, F, F + 0.4)
    # A carved parrot on its perch in the front-left corner, and a water jar by the door.
    px, py = -1.45, -1.45
    pole(p, WOOD_DARK, (px, py, F), (px, py, F + 1.3), 0.04, sides=5)
    pole(p, WOOD, (px - 0.3, py, F + 1.28), (px + 0.3, py, F + 1.28), 0.03, caps=True)
    p.cone(WOOD_DARK, 6, 0.2, 0.16, 0.06, loc=(px, py, F + 0.03))
    bead(p, (0.25, 0.70, 0.30), 0.1, (px + 0.12, py, F + 1.43), scale=(0.9, 0.9, 1.5))
    bead(p, (0.88, 0.22, 0.20), 0.075, (px + 0.12, py - 0.03, F + 1.62))
    p.poly(BEAK, [(px + 0.12, py - 0.09, F + 1.64), (px + 0.12, py - 0.09, F + 1.58), (px + 0.12, py - 0.17, F + 1.59)], [[0, 1, 2]])
    p.poly((0.20, 0.42, 0.85), [(px + 0.1, py + 0.06, F + 1.36), (px + 0.14, py + 0.06, F + 1.36), (px + 0.13, py + 0.2, F + 1.0),
                               (px + 0.11, py + 0.2, F + 1.0)], [[0, 1, 2, 3]])
    for s in (-1, 1):
        p.poly((0.20, 0.42, 0.85), [(px + 0.12 + s * 0.09, py - 0.02, F + 1.52), (px + 0.12 + s * 0.1, py + 0.1, F + 1.36),
                                   (px + 0.12 + s * 0.09, py + 0.02, F + 1.3)], [[0, 1, 2]])
    h.solid.box(-W, -1.2, -W, -1.2, F, F + 1.7)
    jar(p, 1.5, -1.5, F, 0.8)
    h.solid.box(1.2, W, -W, -1.2, F, F + 0.7)
    # A salakot on the back wall; mats on the floor.
    p.cone(lambda co, n: mix(STRAW_DARK, STRAW, (W - co.y) / 0.2), 9, 0.3, 0.03, 0.16, loc=(0.35, W - 0.1, F + 1.95),
           rot=(math.pi / 2, 0, 0), jitter=0.05)
    woven_mat(p, -0.45, 0.45, -W + 0.12, -W + 0.58, F + 0.014, 3, 2, ((0.78, 0.36, 0.28), (0.86, 0.74, 0.44)))


def build_dock():
    """Plank dock from the shore (x = 0) out to sea (x = 8); top of the boards at 1.04.
    Each plank has its own shade; posts are dark and wet below the water line, tied with
    rope and braced under the boards. Nothing is added on top of the boards: the child
    walks there."""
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
            rope_wrap(p, x, y, 0.68, 0.14)                               # rope lashing under the boards
            p.cone(tint(WOOD_WET, 0.8), 6, 0.15, 0.13, 0.1, loc=(x, y, -0.02))  # the dark wet line
        # A cross beam and an X brace between each pair of posts, under the boards.
        p.box(WOOD_DARK, (0.12, 2.1, 0.1), loc=(x, 0, 0.72))
        for s in (-1, 1):
            p.rod(tint(WOOD_DARK, 1.15), (x, -1.0 * s, 0.62), (x, 1.0 * s, 0.12), 0.04, segments=4)
    # An old tyre-less fender of rope and a mooring line hang at the sea end, below the boards.
    p.rod(ROPE, (7.95, -0.7, 0.85), (7.95, -0.7, 0.45), 0.02, segments=4)
    p.cone(ROPE, 7, 0.14, 0.14, 0.09, loc=(8.0, -0.7, 0.36), rot=(0, math.pi / 2, 0))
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
    # Rope lashings where each cross-pole sits on the outer poles, and a coil of spare
    # rope at one corner (all low: the child stands in the middle).
    for x in (-1.0, 1.0):
        for y in (-0.9, 0.0, 0.9):
            p.cone(tint(ROPE, 0.95), 6, 0.125, 0.125, 0.07, loc=(x, y, 0.38), rot=(math.pi / 2, 0, 0))
    for k in range(3):
        p.cone(tint(ROPE, 0.9 + 0.07 * k), 8, 0.17 - 0.035 * k, 0.17 - 0.035 * k, 0.035,
               loc=(-0.45, -0.72, 0.36 + 0.035 * k))
    p.finish()


# ---------------------------------------------------------------- plants, rocks

PALM_TRUNK = (0.72, 0.60, 0.46)
PALM_TRUNK_DARK = (0.52, 0.42, 0.32)
PALM_LEAF_BASE = (0.36, 0.50, 0.24)
PALM_LEAF_TIP = (0.66, 0.74, 0.40)
PALM_LEAF_OLD = (0.72, 0.66, 0.30)
# Four trunk shapes (Blender x is the way the palm leans): height, then the trunk's centre
# line as a function of t (0 at the foot, 1 at the crown).
PALM_SHAPES = {
    "PalmA": lambda t: (0.35 * t * t, 5.4 * t),                                   # nearly straight
    "PalmB": lambda t: (0.25 * math.sin(t * math.pi) + 0.55 * t * t, 6.1 * t),    # tall, a soft bend
    "PalmC": lambda t: (2.7 * math.sin(t * math.pi / 2) ** 0.8, 4.5 * t ** 1.45), # low and leaning far out
    "PalmD": lambda t: (0.55 * math.sin(t * math.pi * 1.3), 5.2 * t),             # an S-curve
}


def palm(p, shape, rng):
    """A coconut palm: a curved ringed trunk, a crown of broad arching fronds, and coconuts
    under the crown."""
    line = PALM_SHAPES[shape]
    rings, sides = 11, 6
    pts, faces = [], []
    for i in range(rings + 1):
        t = i / rings
        x, z = line(t)
        t2 = min(1.0, t + 0.02)
        dx, dz = line(t2)[0] - x, line(t2)[1] - z
        ln = math.hypot(dx, dz) or 1.0
        nx, nz = -dz / ln, dx / ln            # across the trunk, in the lean's plane
        r = 0.24 - 0.09 * t + (0.08 * (1 - t) ** 6)   # a wider foot
        for k in range(sides):
            a = k * 2 * math.pi / sides
            pts.append((x + nx * math.cos(a) * r, math.sin(a) * r, z + nz * math.cos(a) * r))
    for i in range(rings):
        for k in range(sides):
            a0, a1 = i * sides + k, i * sides + (k + 1) % sides
            faces.append([a0, a1, a1 + sides, a0 + sides])
    top_x, top_z = line(1.0)
    p.poly(lambda co, n: mix(PALM_TRUNK_DARK, PALM_TRUNK, 0.55 + 0.45 * math.sin(co.z * 9.0)), pts, faces, jitter=0.04)
    top = Vector((top_x, 0.0, top_z))
    p.ico(mix(PALM_LEAF_BASE, PALM_TRUNK_DARK, 0.4), 0.3, loc=tuple(top), scale=(1, 1, 0.8), jitter=0.05)
    for k in range(4):
        a = k * 1.7 + rng.uniform(0, 0.5)
        p.ico(rng.choice([COCONUT, COCONUT_GREEN]), 0.15,
              loc=(top.x + math.cos(a) * 0.22, math.sin(a) * 0.22, top.z - 0.28), jitter=0.06)

    # The crown: a dozen broad fronds, each one solid ribbon folded along its midrib into a
    # shallow V, with a saw-toothed edge for the leaflets. Few big shapes, lit on top and
    # dark underneath, instead of hundreds of loose triangles.
    n_fronds = 12
    golden = math.pi * (3 - math.sqrt(5))
    for f in range(n_fronds):
        age = f / (n_fronds - 1)              # 0: young, pointing up; 1: old, hanging
        az = f * golden + rng.uniform(-0.15, 0.15)
        elev = math.radians(58 - 88 * age + rng.uniform(-6, 6))
        length = rng.uniform(2.5, 3.1) * (0.75 if age < 0.12 else 1.0)
        bend = rng.uniform(0.9, 1.3) * (1.0 + age * 0.6)
        old = age > 0.88 and rng.random() < 0.6
        base_c = mix(PALM_LEAF_BASE, PALM_LEAF_OLD, 0.7) if old else PALM_LEAF_BASE
        tip_c = PALM_LEAF_OLD if old else mix(PALM_LEAF_TIP, PALM_LEAF_BASE, rng.uniform(0, 0.3))
        steps = 8
        d = Vector((math.cos(az) * math.cos(elev), math.sin(az) * math.cos(elev), math.sin(elev)))
        spine = [top + d * 0.12]
        for i in range(steps):
            d = (d + Vector((0, 0, -bend * length / steps * 0.55))).normalized()
            spine.append(spine[-1] + d * (length / steps))
        mid, left, right = [], [], []
        for i, c in enumerate(spine):
            t = i / steps
            tg = (spine[min(i + 1, steps)] - spine[max(i - 1, 0)]).normalized()
            side = tg.cross(Vector((0, 0, 1)))
            if side.length < 0.01:
                side = Vector((1, 0, 0))
            side.normalize()
            # widest a third of the way out, a point at the tip; every other ring a little
            # narrower, which gives the edge its leaflet teeth
            w = length * 0.24 * math.sin(math.pi * min(1.0, 0.12 + t * 0.95)) ** 0.7
            w *= 0.72 if i % 2 else 1.0
            droop = Vector((0, 0, -w * 0.55))  # the leaflets hang: the V opens downward
            mid.append(c)
            left.append(c + side * w + droop)
            right.append(c - side * w + droop)
        pts = mid + left + right
        n = steps + 1
        faces = []
        for i in range(steps):
            faces.append([i, i + 1, n + i + 1, n + i])                 # left half
            faces.append([i, 2 * n + i, 2 * n + i + 1, i + 1])         # right half

        def frond_col(co, nrm, a=spine[0], base_c=base_c, tip_c=tip_c, length=length):
            c = mix(base_c, tip_c, min(1.0, (co - a).length / length) ** 1.3)
            return mix(c, tint(c, 0.6), 0.5) if nrm.z < 0 else mix(c, mix(c, (0.95, 0.95, 0.8), 0.15), nrm.z)
        p.poly(frond_col, [tuple(v) for v in pts], faces, kind="two", jitter=0.05)


def build_palm():
    """Coconut palms in four trunk shapes, each its own mesh (PalmA-D) at the origin;
    scenes/world/props/palm_tree.tscn shows one of them, picked by where the palm stands."""
    for k, shape in enumerate(PALM_SHAPES):
        p = Part(shape, seed=12 + k)
        palm(p, shape, random.Random(70 + k))
        p.finish()


def build_rock():
    """Shore rocks: one big uneven boulder with two smaller ones leaning on it, dark at
    the base, lighter on top, moss on the flat tops. About as wide as the single rock it
    replaces, so it blocks the same ground."""
    random.seed(11)
    p = Part("Rock", seed=13)

    def rock_col(co, n):
        c = mix(ROCK_LOW, ROCK_HIGH, (co.z + 0.25) / 0.75)
        c = mix(c, (0.52, 0.47, 0.42), 0.25 * max(-n.y, 0.0))  # a warm side, away from the sea wind
        return mix(c, MOSS, 0.4) if n.z > 0.75 else c

    p.boulder(rock_col, 0.74, loc=(-0.06, 0.04, 0.2), scale=(1.0, 0.95, 0.74), jitter=0.06)
    p.boulder(rock_col, 0.4, loc=(0.42, -0.26, 0.1), scale=(1.0, 1.0, 0.7), jitter=0.06)
    p.boulder(rock_col, 0.24, loc=(-0.36, -0.42, 0.05), scale=(1.1, 0.9, 0.6), jitter=0.06)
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
    """5 bituin: three clay pots of flowers in a row, each a leafy plant with open flowers.
    Origin at the ground."""
    p = Part("FlowerPots", seed=41)
    rng = random.Random(42)
    for i, x in enumerate((-0.4, 0.0, 0.4)):
        p.cone(shade_z(tint(TERRACOTTA, 0.75), TERRACOTTA, 0.0, 0.26), 8, 0.13, 0.17, 0.26, loc=(x, 0, 0.13))
        p.cone(tint(TERRACOTTA, 1.08), 8, 0.19, 0.19, 0.05, loc=(x, 0, 0.25))
        p.cone(tint(TERRACOTTA, 0.7), 8, 0.14, 0.15, 0.03, loc=(x, 0, 0.015))   # the saucer's shadowed foot
        p.cone((0.3, 0.2, 0.13), 8, 0.165, 0.165, 0.02, loc=(x, 0, 0.275))      # soil
        p.bush(lambda co, n: mix(GLOSSY_DARK, GLOSSY_LIGHT, min(max((co.z - 0.28) / 0.3, 0.0), 1.0)),
               0.17, loc=(x, 0, 0.4), jitter=0.08)
        for k in range(4):
            a = k * 1.7 + i
            c = (x + 0.11 * math.cos(a), 0.11 * math.sin(a), 0.5 + 0.03 * (k % 2))
            n = (0.5 * math.cos(a), 0.5 * math.sin(a), 1.0)
            _flower(p, c, n, 0.075, FLOWERS[i], petals=5, rng=rng)
            p.ico((1.0, 0.88, 0.3), 0.016, loc=(c[0], c[1], c[2] + 0.012))
    p.finish()


def veg_leaf(p, c, d, length, width, low, high, lift=0.5):
    """A broad leaf from point c out along the flat unit direction d, arching up."""
    tip = (c[0] + d[0] * length, c[1] + d[1] * length, c[2] + length * lift)
    _leaf(p, c, tip, (-d[1], d[0], 0.0), width, length * 0.25, low, high)


def build_vegetable_garden():
    """12 bituin: a fenced raised bed (3.0 x 2.4 m) with three rows on ridges of dark soil:
    pechay in leafy rosettes, kamatis tied to stakes and talong; a squash vine in a corner,
    a scarecrow in a straw hat at the back, a bean arch over the gate and a watering can.
    The +X fence stays low: the water pump's bamboo pipe comes in over it."""
    p = Part("VegetableGarden", seed=42)
    rng = random.Random(43)
    p.box(shade_z(SOIL_DARK, SOIL, 0.0, 0.18), (3.0, 2.4, 0.18), loc=(0, 0, 0.09))
    for y in (-1.2, 1.2):
        p.box(WOOD, (3.1, 0.08, 0.24), loc=(0, y, 0.12), jitter=0.05)
    for x in (-1.5, 1.5):
        p.box(WOOD, (0.08, 2.4, 0.24), loc=(x, 0, 0.12), jitter=0.05)
    for y in (-0.75, 0.0, 0.75):  # the rows: ridges of dark soil
        face(p, SOIL_DARK, [(-1.38, y - 0.22, 0.181), (1.38, y - 0.22, 0.181), (1.38, y, 0.27), (-1.38, y, 0.27)],
             (0, -1, 1), jitter=0.06)
        face(p, tint(SOIL_DARK, 1.2), [(-1.38, y + 0.22, 0.181), (1.38, y + 0.22, 0.181), (1.38, y, 0.27), (-1.38, y, 0.27)],
             (0, 1, 1), jitter=0.06)
    for i in range(6):  # pechay: a rosette of broad leaves round a pale heart
        x = -1.1 + i * 0.44
        for k in range(5):
            a = k * 2 * math.pi / 5 + i * 0.7
            veg_leaf(p, (x, -0.75, 0.26), (math.cos(a), math.sin(a)), 0.19, 0.075, tint(PECHAY, 0.62), tint(PECHAY, 1.08),
                     lift=0.6)
        bead(p, tint(PECHAY, 1.2), 0.05, (x, -0.75, 0.33))
    tomato_leaf = lambda co, n: mix((0.16, 0.36, 0.17), (0.34, 0.56, 0.24), (co.z - 0.3) / 0.5)
    for i in range(4):  # kamatis: tied to a stake, ripe and unripe fruit
        x = -1.0 + i * 0.67
        pole(p, BAMBOO_B, (x + 0.1, 0.02, 0.2), (x + 0.1, 0.02, 1.0), 0.016, sides=3, caps=True)
        p.clump(tomato_leaf, 0.2, loc=(x, 0, 0.56), scale=(1, 1, 1.3), jitter=0.07)
        for k in range(4):
            a = k * 1.6 + i
            veg_leaf(p, (x, 0, 0.52 + 0.08 * (k % 2)), (math.cos(a), math.sin(a)), 0.26, 0.06, (0.16, 0.36, 0.17),
                     (0.4, 0.6, 0.26), lift=0.25)
        for k in range(3):
            a = k * 2.2 + i
            bead(p, TOMATO if (k + i) % 3 else (0.62, 0.72, 0.25), 0.055,
                 (x + 0.17 * math.cos(a), 0.17 * math.sin(a), 0.42 + 0.07 * k))
    for i in range(4):  # talong: glossy fruit hanging under broad leaves
        x = -1.0 + i * 0.67
        p.clump(lambda co, n: mix((0.2, 0.4, 0.22), (0.38, 0.58, 0.3), (co.z - 0.3) / 0.4), 0.19, loc=(x, 0.75, 0.47),
                jitter=0.07)
        for k in range(4):
            a = k * 1.57 + 0.5 * i
            veg_leaf(p, (x, 0.75, 0.48), (math.cos(a), math.sin(a)), 0.25, 0.085, (0.2, 0.4, 0.22), (0.42, 0.6, 0.3),
                     lift=0.2)
        for k in (-1, 1):
            bead(p, EGGPLANT, 0.05, (x + 0.13 * k, 0.63, 0.34), scale=(1, 1, 2.3))
    # A squash vine in the back corner.
    p.ico((0.9, 0.56, 0.16), 0.13, loc=(-0.45, 1.0, 0.27), scale=(1, 1, 0.72))
    bead(p, (0.5, 0.62, 0.22), 0.07, (-0.75, 1.02, 0.25))
    for k in range(4):
        a = k * 1.7 + 0.4
        veg_leaf(p, (-0.6, 1.0, 0.24), (math.cos(a), math.sin(a)), 0.28, 0.11, (0.18, 0.4, 0.2), (0.4, 0.6, 0.28), lift=0.3)
    # Bamboo fence with an opening at the front.
    fence = []
    for i in range(6):
        fence.append((-1.6 + i * 0.64, 1.3))
        fence.append((-1.6, -1.3 + i * 0.52))
        fence.append((1.6, -1.3 + i * 0.52))
    fence += [(-1.2, -1.3), (1.2, -1.3)]
    for x, y in sorted(set(fence)):
        pole(p, tint(BAMBOO_A, rng.uniform(0.9, 1.05)), (x, y, 0.0), (x, y, 0.55 + rng.uniform(0.0, 0.06)), 0.032, sides=3,
             caps=True)
    for z in (0.25, 0.5):
        pole(p, BAMBOO_B, (-1.6, 1.3, z), (1.6, 1.3, z), 0.024)
        pole(p, BAMBOO_B, (-1.6, -1.3, z), (-1.6, 1.3, z), 0.024)
        pole(p, BAMBOO_B, (1.6, -1.3, z), (1.6, 1.3, z), 0.024)
        pole(p, BAMBOO_B, (-1.6, -1.3, z), (-0.8, -1.3, z), 0.024)
        pole(p, BAMBOO_B, (0.8, -1.3, z), (1.6, -1.3, z), 0.024)
    # The gate: two tall posts and an arch with a bean vine growing over it.
    arch = [(-0.8, 0.0), (-0.8, 1.45), (-0.45, 1.75), (0.45, 1.75), (0.8, 1.45), (0.8, 0.0)]
    for (x0, z0), (x1, z1) in zip(arch, arch[1:]):
        pole(p, BAMBOO_A, (x0, -1.3, z0), (x1, -1.3, z1), 0.035, sides=4, caps=True)
    vine_low, vine_high = (0.16, 0.4, 0.18), (0.42, 0.64, 0.28)
    for k in range(11):
        t = k / 10
        seg = min(int(t * 4.999), 4)
        f = t * 5 - seg
        x = arch[seg][0] + (arch[seg + 1][0] - arch[seg][0]) * f
        z = arch[seg][1] + (arch[seg + 1][1] - arch[seg][1]) * f
        if z < 0.5:
            continue
        a = k * 2.4
        veg_leaf(p, (x, -1.3, z), (math.cos(a) * 0.6, math.sin(a)), 0.2, 0.07, vine_low, vine_high, lift=0.2)
    for x in (-0.3, 0.1, 0.38):  # bean pods hang from the arch
        face(p, (0.45, 0.66, 0.26), [(x - 0.012, -1.3, 1.73), (x + 0.012, -1.3, 1.73), (x + 0.02, -1.31, 1.42), (x, -1.31, 1.4)],
             (0, -1, 0), kind="two")
    # The scarecrow at the back: a cross of poles in an old shirt, a sack head, a straw hat.
    sx, sy = 1.3, 1.02
    pole(p, WOOD, (sx, sy, 0.18), (sx, sy, 1.32), 0.03, sides=4)
    pole(p, WOOD, (sx - 0.48, sy, 1.06), (sx + 0.48, sy, 1.06), 0.024, sides=4, caps=True)
    p.box((0.78, 0.3, 0.24), (0.34, 0.12, 0.42), loc=(sx, sy, 0.96), jitter=0.06)
    p.box((0.72, 0.27, 0.22), (0.8, 0.1, 0.13), loc=(sx, sy, 1.07), jitter=0.06)
    for k in (-1, 1):
        bead(p, STRAW, 0.06, (sx + k * 0.44, sy, 1.04), scale=(1.4, 1, 1))
    p.ico((0.9, 0.82, 0.6), 0.125, loc=(sx, sy, 1.3))
    for k in (-1, 1):
        bead(p, (0.15, 0.1, 0.08), 0.02, (sx + k * 0.045, sy - 0.115, 1.32))
    p.cone(lambda co, n: STRAW_DARK if n.z < 0 else mix(STRAW_DARK, STRAW, (co.z - 1.38) / 0.16), 8, 0.25, 0.03, 0.16,
           loc=(sx, sy, 1.46), jitter=0.05)
    # A watering can by the gate.
    can = (0.46, 0.6, 0.66)
    cx, cy, cz = 0.5, -1.06, 0.18
    p.cone(lambda co, n: tint(can, 0.5) if n.z > 0.9 else can, 7, 0.11, 0.1, 0.2, loc=(cx, cy, cz + 0.1))
    pole(p, can, (cx + 0.08, cy, cz + 0.1), (cx + 0.32, cy, cz + 0.27), 0.022, caps=True)
    pole(p, can, (cx - 0.1, cy, cz + 0.2), (cx - 0.18, cy, cz + 0.12), 0.014, sides=3)
    pole(p, can, (cx - 0.18, cy, cz + 0.12), (cx - 0.1, cy, cz + 0.04), 0.014, sides=3)
    p.grade(ao_height=0.7, desat=0.05)
    p.finish()


def build_water_pump():
    """22 bituin: poso (hand pump) on a concrete pad with a basin, a pail and a dipper, and
    a bamboo pipe that runs 1.75 m toward -X, over the garden fence, ending in a trickle of
    water. Origin at the pump base."""
    p = Part("WaterPump", seed=43)
    rng = random.Random(44)
    wet = (0.4, 0.33, 0.24)
    face(p, wet, [(-0.5, -0.85, 0.012), (0.1, -0.95, 0.012), (0.62, -0.75, 0.012), (0.7, -0.2, 0.012), (0.5, 0.4, 0.012),
                  (-0.2, 0.52, 0.012), (-0.55, 0.2, 0.012)], (0, 0, 1), jitter=0.04)  # the wet ground round it
    p.box(tint(CONCRETE, 0.86), (0.92, 0.92, 0.06), loc=(0, 0, 0.03))
    p.box(CONCRETE, (0.78, 0.78, 0.16), loc=(0, 0, 0.1), jitter=0.04)
    # The pump: a tapered body with a band, a flared head, the spout, the long handle.
    p.cone(shade_z(tint(METAL, 0.72), METAL, 0.18, 1.0), 8, 0.1, 0.075, 0.78, loc=(0, 0, 0.57))
    p.cone(tint(METAL, 1.25), 8, 0.105, 0.105, 0.05, loc=(0, 0, 0.5))
    p.cone(lambda co, n: DARK_INSIDE if n.z > 0.9 else tint(METAL, 1.1), 8, 0.085, 0.135, 0.17, loc=(0, 0, 1.03))
    pole(p, METAL, (0, -0.06, 0.82), (0, -0.36, 0.8), 0.042, sides=6, caps=True)
    pole(p, tint(METAL, 0.85), (0, -0.345, 0.82), (0, -0.345, 0.7), 0.042, sides=6, caps=True)
    p.box(tint(METAL, 0.8), (0.05, 0.1, 0.16), loc=(0.02, 0.0, 1.14))
    pole(p, tint(METAL, 1.2), (-0.1, 0, 1.14), (0.5, 0, 1.3), 0.026, sides=5, caps=True)
    pole(p, WOOD, (0.46, 0, 1.29), (0.66, 0, 1.343), 0.036, sides=5, caps=True)
    pole(p, tint(METAL, 1.3), (-0.08, 0, 1.145), (-0.03, 0, 1.0), 0.016, sides=3)
    # The basin, a pail of water and a dipper.
    p.box(CONCRETE, (0.56, 0.44, 0.24), loc=(0, -0.47, 0.12), jitter=0.04)
    face(p, WATER, [(-0.23, -0.64, 0.243), (0.23, -0.64, 0.243), (0.23, -0.3, 0.243), (-0.23, -0.3, 0.243)], (0, 0, 1))
    pail = (0.27, 0.46, 0.7)
    p.cone(lambda co, n: tint(WATER, 0.95) if n.z > 0.9 else mix(tint(pail, 0.75), pail, co.z / 0.26), 8, 0.11, 0.14, 0.26,
           loc=(0.5, -0.5, 0.13))
    for k in (-1, 1):
        pole(p, (0.55, 0.57, 0.58), (0.5 + k * 0.14, -0.5, 0.25), (0.5, -0.5, 0.4), 0.01, sides=3)
    p.cone(lambda co, n: DARK_INSIDE if n.z > 0.9 else (0.82, 0.3, 0.25), 6, 0.055, 0.07, 0.09, loc=(0.2, 0.25, 0.225))
    pole(p, (0.82, 0.3, 0.25), (0.25, 0.25, 0.25), (0.42, 0.3, 0.27), 0.014, sides=3, caps=True)
    # Bamboo pipe from the basin to the garden, on two forked supports, jointed at its nodes.
    pole(p, BAMBOO_GREEN, (-0.25, -0.45, 0.65), (-1.75, -0.45, 0.62), 0.05, sides=6, caps=True)
    pole(p, BAMBOO_GREEN, (-0.2, -0.45, 0.2), (-0.25, -0.45, 0.67), 0.05, sides=6, caps=True)
    for x in (-0.6, -1.05, -1.5):
        p.cone(BAMBOO_NODE, 6, 0.058, 0.058, 0.03, loc=(x, -0.45, 0.642 - (x + 0.25) * -0.02), rot=(0, math.pi / 2, 0))
    for x in (-0.8, -1.4):
        pole(p, WOOD_DARK, (x, -0.45, 0.0), (x, -0.45, 0.55), 0.03)
        pole(p, WOOD_DARK, (x, -0.45, 0.5), (x - 0.09, -0.45, 0.7), 0.02, caps=True)
        pole(p, WOOD_DARK, (x, -0.45, 0.5), (x + 0.09, -0.45, 0.7), 0.02, caps=True)
    face(p, WATER, [(-1.77, -0.47, 0.6), (-1.77, -0.43, 0.6), (-1.79, -0.42, 0.22), (-1.79, -0.48, 0.22)], (-1, 0, 0), kind="two")
    grass_tuft(p, 0.5, 0.42, 0.9)
    grass_tuft(p, -0.5, 0.3, 0.8)
    base_stones(p, [(0.62, 0.1, 0.09), (-0.5, -0.85, 0.07)])
    p.grade(ao_height=0.6, desat=0.05)
    p.finish()


def banana_leaf(p, top, length, width, pitch, turn, droop, rng):
    """One banana leaf from the top of the stem: a pale midrib, two blades that fold down
    from it, a tip that droops, and torn notches along the edges as on a real plant."""
    steps = 7
    pts, faces = [], []
    for i in range(steps + 1):
        t = i / steps
        x = t * length
        z = pitch * x - droop * t * t * length
        w = width * math.sin(math.pi * min(t * 1.08 + 0.04, 1.0)) ** 0.55 + 0.005
        if i % 2 == 1 and 1 < i < steps:
            w *= rng.uniform(0.7, 0.86)  # a tear
        pts += [(x, w, z - w * 0.32), (x, 0.0, z + 0.02), (x, -w, z - w * 0.32)]
    for i in range(steps):
        a = i * 3
        faces += [[a, a + 3, a + 4, a + 1], [a + 1, a + 4, a + 5, a + 2]]

    def col(co, n, top=top, length=length):
        d = math.dist((co.x, co.y, co.z), top) / length
        return mix(BANANA_LEAF, BANANA_LEAF_TIP, min(d, 1.0))
    p.poly(col, pts, faces, loc=top, rot=(0, 0, turn), jitter=0.06, kind="two")
    # the midrib, a thin lighter strip lying on the leaf
    rib = []
    for i in range(steps + 1):
        t = i / steps
        x = t * length
        z = pitch * x - droop * t * t * length + 0.03
        rib += [(x, 0.012, z), (x, -0.012, z)]
    p.poly(tint(BANANA_LEAF_TIP, 1.12), rib, [[i * 2, i * 2 + 2, i * 2 + 3, i * 2 + 1] for i in range(steps)],
           loc=top, rot=(0, 0, turn), kind="two")


def build_banana_trees():
    """35 bituin: a clump of three banana plants, the tallest with a bunch and a purple
    heart, the smallest a young sucker. The stems are wrapped in leaf sheaths."""
    p = Part("BananaTrees", seed=44)
    rng = random.Random(45)
    for (bx, by, h, s, bunch, leaves) in ((0.0, 0.0, 1.75, 1.0, True, 7), (0.75, 0.5, 1.3, 0.8, False, 6),
                                          (-0.45, 0.55, 0.7, 0.5, False, 4)):
        # The stem in three sheaths, each a little narrower and lighter than the one below.
        for k in range(3):
            z0, z1 = h * k / 3, h * (k + 1) / 3
            r0 = (0.16 - 0.022 * k) * s
            p.cone(shade_z(tint(BANANA_TRUNK, 0.78 + 0.1 * k), tint(BANANA_TRUNK, 0.95 + 0.08 * k), z0, z1),
                   7, r0, r0 - 0.03 * s, z1 - z0 + 0.03, loc=(bx, by, (z0 + z1) / 2))
        top = (bx, by, h)
        for k in range(leaves):
            turn = k * 2 * math.pi / leaves + bx * 2 + rng.uniform(-0.2, 0.2)
            pitch = rng.uniform(0.25, 0.75) if k else 1.6  # one young leaf stands nearly upright
            banana_leaf(p, top, 1.3 * s * (0.75 if not k else rng.uniform(0.9, 1.1)), 0.3 * s,
                        pitch, turn, 0.75 if k else 0.15, rng)
        if bunch:
            for row in range(3):
                for k in range(5):
                    a = k * 2 * math.pi / 5 + row * 0.6
                    p.ico(tint(BANANA_FRUIT, 1.0 + 0.06 * row), 0.045,
                          loc=(bx + 0.3 + 0.07 * math.cos(a), by + 0.07 * math.sin(a), h - 0.24 - 0.09 * row),
                          scale=(1, 1, 1.9))
            p.rod(BANANA_TRUNK, (bx + 0.08, by, h - 0.02), (bx + 0.3, by, h - 0.18), 0.022, segments=5)
            p.rod(BANANA_TRUNK, (bx + 0.3, by, h - 0.18), (bx + 0.3, by, h - 0.52), 0.016, segments=5)
            p.cone(BANANA_HEART, 6, 0.075, 0.0, 0.2, loc=(bx + 0.3, by, h - 0.62), rot=(math.pi, 0, 0))
    grass_tuft(p, 0.3, -0.25)
    grass_tuft(p, -0.3, -0.1, 0.8)
    p.grade(ao_height=1.0, desat=0.06)
    p.finish()


def hanging_plant(p, x, y, z_hook, low, high, flower=None, drop=0.38):
    """A clay pot hung on a cord, its leaves spilling over the rim."""
    z = z_hook - drop
    pole(p, ROPE, (x, y, z_hook), (x, y, z), 0.008, sides=3)
    p.cone(shade_z(tint(TERRACOTTA, 0.7), TERRACOTTA, z - 0.2, z), 6, 0.07, 0.11, 0.2, loc=(x, y, z - 0.1))
    for k in range(5):
        a = k * 2 * math.pi / 5 + x
        d = (math.cos(a), math.sin(a))
        _leaf(p, (x, y, z - 0.02), (x + d[0] * 0.26, y + d[1] * 0.26, z - 0.2 + 0.1 * (k % 2)), (-d[1], d[0], 0.0), 0.05, 0.12,
              low, high)
    if flower:
        bead(p, flower, 0.04, (x, y, z + 0.06))


def build_hammock():
    """50 bituin: a striped duyan between two posts, its cloth cupped and fringed, on fans
    of cord; a pillow in it, a straw hat on one post and a pair of slippers kicked off
    below. Origin at the ground, centre of the hammock."""
    p = Part("Hammock", seed=45)
    for x in (-1.5, 1.5):
        base_stones(p, [(x + 0.13, 0.1, 0.1), (x - 0.11, -0.12, 0.08)])
        p.cone(shade_z(WOOD_WET, WOOD_DARK, 0.0, 0.5), 6, 0.08, 0.07, 1.6, loc=(x, 0, 0.8))
        p.cone(WOOD_DARK, 6, 0.092, 0.035, 0.1, loc=(x, 0, 1.65))
        rope_wrap(p, x, 0, 1.3, 0.085)
    seg, half = 12, 1.1
    sag = lambda x: 0.95 - 0.45 * (1 - (x / half) ** 2)
    across = ((-0.42, 0.0), (-0.25, -0.075), (0.0, -0.11), (0.25, -0.075), (0.42, 0.0))  # the cloth cups a little
    for i in range(seg):
        x0, x1 = -half + i * 2 * half / seg, -half + (i + 1) * 2 * half / seg
        pts, faces = [], []
        for x in (x0, x1):
            pts += [(x, y, sag(x) + dz) for (y, dz) in across]
        for j in range(4):
            faces.append([j, 5 + j, 6 + j, 1 + j])
        p.poly(STRIPES[i % 3], pts, faces, kind="two", jitter=0.05)
        for y in (-0.42, 0.42):  # the fringe along each edge
            xm = (x0 + x1) / 2
            face(p, (0.96, 0.92, 0.82), [(x0, y, sag(x0)), (x1, y, sag(x1)), (xm, y * 1.06, sag(xm) - 0.08)], (0, y, 0),
                 kind="two")
    for sx in (-1, 1):
        for (y, dz) in across:
            pole(p, ROPE, (sx * 1.5, 0, 1.34), (sx * half, y, sag(half) + dz), 0.011, sides=3)
    px = -0.78
    p.sphere((0.95, 0.93, 0.86), 0.17, u=6, v=4, loc=(px, 0, sag(px) - 0.03), scale=(1.0, 1.5, 0.5))
    p.cone(lambda co, n: STRAW_DARK if n.z < -0.2 else mix(STRAW_DARK, STRAW, (co.z - 1.66) / 0.2), 9, 0.27, 0.03, 0.15,
           loc=(1.5, 0.02, 1.76), rot=(0.22, 0.18, 0), jitter=0.05)
    for k, (x, y, turn) in enumerate(((0.15, -0.58, 0.35), (0.34, -0.5, -0.2))):
        p.box((0.84, 0.3, 0.26), (0.09, 0.21, 0.03), loc=(x, y, 0.015), rot=(0, 0, turn))
        p.box((0.95, 0.92, 0.85), (0.1, 0.03, 0.035), loc=(x - 0.03 * math.sin(turn), y - 0.03 * math.cos(turn), 0.035),
              rot=(0, 0, turn))
    p.grade(ao_height=0.8, desat=0.04)
    p.finish()


def build_net_rack():
    """70 bituin: fishing nets drying over a bamboo pole on two A-frames. The net is open
    mesh (crossing cords) with floats along its foot; a basket of the day's catch, a spare
    basket, a coil of rope and a pair of paddles stand by."""
    p = Part("NetRack", seed=46)
    for x in (-1.2, 1.2):
        pole(p, WOOD_DARK, (x, -0.45, 0.0), (x, 0.04, 1.6), 0.05, sides=5, caps=True)
        pole(p, WOOD_DARK, (x, 0.45, 0.0), (x, -0.04, 1.6), 0.05, sides=5, caps=True)
        pole(p, tint(WOOD_DARK, 1.2), (x, -0.27, 0.6), (x, 0.27, 0.6), 0.03)
        rope_wrap(p, x, 0, 1.44, 0.075, turns=2)
    pole(p, BAMBOO_GREEN, (-1.42, 0, 1.5), (1.42, 0, 1.5), 0.05, sides=6, caps=True)
    for x in (-0.7, 0.0, 0.7):
        p.cone(BAMBOO_NODE, 6, 0.058, 0.058, 0.03, loc=(x, 0, 1.5), rot=(0, math.pi / 2, 0))
    lines = 7
    for side in (-1, 1):
        wave = lambda u: 0.05 * math.sin(u * 9.0)
        top = lambda u: (-1.1 + 2.2 * u, 0.03 * side, 1.5)
        mid = lambda u: (-1.1 + 2.2 * u, side * (0.22 + wave(u)), 0.95)
        low = lambda u: (-1.1 + 2.2 * u, side * (0.34 + wave(u)), 0.42)
        net = tint(NET, 1.3) if side < 0 else tint(NET, 1.12)
        net_lattice(p, top(0), top(1), mid(1), mid(0), net, lines=lines, toward=(0, side, 0.3), slant=3 / lines)
        net_lattice(p, mid(0), mid(1), low(1), low(0), net, lines=lines, toward=(0, side, 0.3), slant=3 / lines)
        pole(p, tint(ROPE, 0.9), low(0), low(1), 0.012, sides=3)
        for i in range(6):
            u = i / 5
            c = low(u)
            bead(p, FLOAT_ORANGE if i % 2 == 0 else FLOAT_WHITE, 0.06, (c[0], c[1], c[2] - 0.03))
    # A basket of fish, a spare basket, a coil of rope, two paddles against the frame.
    weave = shade_z(tint(BAMBOO_B, 0.72), BAMBOO_A, 0.0, 0.3)
    p.cone(lambda co, n: tint(BAMBOO_B, 0.5) if n.z > 0.9 else weave(co, n), 9, 0.22, 0.28, 0.3, loc=(0.9, -0.85, 0.15),
           jitter=0.05)
    for k, (dx, dy) in enumerate(((-0.1, 0.03), (0.07, -0.07), (0.02, 0.11))):
        fish_shape(p, (0.9 + dx, -0.85 + dy, 0.31 + 0.012 * k), 0.26, (0.62, 0.7, 0.76) if k % 2 else (0.78, 0.8, 0.82),
                   (0, 0, 1), tail=1 if k % 2 else -1, flat=True)
    p.cone(lambda co, n: tint(BAMBOO_B, 0.5) if n.z > 0.9 else weave(co, n), 8, 0.15, 0.19, 0.22, loc=(0.42, -0.98, 0.11),
           jitter=0.05)
    for k in range(3):
        p.cone(tint(ROPE, 0.88 + 0.07 * k), 7, 0.2 - 0.035 * k, 0.2 - 0.035 * k, 0.045, loc=(-0.75, -0.8, 0.025 + 0.045 * k))
    paddle(p, (-1.5, 0.75, 0.0), (-1.24, 0.22, 1.42))
    paddle(p, (-0.9, 0.85, 0.0), (-1.16, 0.2, 1.36), tint(WOOD, 0.85))
    p.grade(ao_height=0.8, desat=0.04)
    p.finish()


def hen(p, x, y, angle, colour, s=1.0, rooster=False, z=0.0):
    """A hen (or a rooster): round body, a wing on each side, a fan of tail feathers, a red
    comb and wattle, standing on two thin legs."""
    f = (math.cos(angle), math.sin(angle))
    side = (-f[1], f[0])
    dark = tint(colour, 0.78)
    p.ico(colour, 0.14 * s, loc=(x, y, z + 0.2 * s), scale=(1.12, 1.12, 1.0), jitter=0.04)
    hx, hy, hz = x + f[0] * 0.16 * s, y + f[1] * 0.16 * s, z + 0.34 * s
    p.ico(colour, 0.07 * s, loc=(hx, hy, hz))
    face(p, COMB, [(hx - f[0] * 0.05 * s, hy - f[1] * 0.05 * s, hz + 0.05 * s), (hx + f[0] * 0.05 * s, hy + f[1] * 0.05 * s, hz + 0.05 * s),
                   (hx + f[0] * 0.01 * s, hy + f[1] * 0.01 * s, hz + (0.15 if rooster else 0.11) * s)], side + (0,), kind="two")
    face(p, COMB, [(hx + f[0] * 0.05 * s, hy + f[1] * 0.05 * s, hz - 0.02 * s), (hx + f[0] * 0.07 * s, hy + f[1] * 0.07 * s, hz - 0.03 * s),
                   (hx + f[0] * 0.05 * s, hy + f[1] * 0.05 * s, hz - 0.09 * s)], side + (0,), kind="two")
    bx, by = hx + f[0] * 0.065 * s, hy + f[1] * 0.065 * s
    face(p, BEAK, [(bx + side[0] * 0.02 * s, by + side[1] * 0.02 * s, hz), (bx - side[0] * 0.02 * s, by - side[1] * 0.02 * s, hz),
                   (bx + f[0] * 0.06 * s, by + f[1] * 0.06 * s, hz - 0.015 * s)], (0, 0, 1), kind="two")
    for k in (-1, 1):
        bead(p, (0.08, 0.06, 0.05), 0.012 * s, (hx + f[0] * 0.035 * s + side[0] * k * 0.055 * s,
                                               hy + f[1] * 0.035 * s + side[1] * k * 0.055 * s, hz + 0.015 * s))
        wx, wy = x + side[0] * k * 0.135 * s, y + side[1] * k * 0.135 * s  # a wing
        face(p, dark, [(wx + f[0] * 0.09 * s, wy + f[1] * 0.09 * s, z + 0.27 * s), (wx - f[0] * 0.13 * s, wy - f[1] * 0.13 * s, z + 0.25 * s),
                       (wx - f[0] * 0.07 * s, wy - f[1] * 0.07 * s, z + 0.14 * s), (wx + f[0] * 0.07 * s, wy + f[1] * 0.07 * s, z + 0.17 * s)],
             (side[0] * k, side[1] * k, 0.2), kind="two")
        lx, ly = x + side[0] * 0.05 * k * s, y + side[1] * 0.05 * k * s
        pole(p, BEAK, (lx, ly, z), (lx, ly, z + 0.1 * s), 0.011 * s, sides=3)
    tail = (0.12, 0.2, 0.16) if rooster else dark
    tx, ty = x - f[0] * 0.12 * s, y - f[1] * 0.12 * s
    for k in (-1, 0, 1):  # the tail: a fan of three feathers
        tip = (tx - f[0] * (0.16 if rooster else 0.12) * s + side[0] * k * 0.06 * s,
               ty - f[1] * (0.16 if rooster else 0.12) * s + side[1] * k * 0.06 * s, z + (0.5 if rooster else 0.4) * s - abs(k) * 0.04 * s)
        face(p, tint(tail, 1.0 + 0.12 * k), [(tx + side[0] * 0.03 * s, ty + side[1] * 0.03 * s, z + 0.24 * s),
                                             (tx - side[0] * 0.03 * s, ty - side[1] * 0.03 * s, z + 0.24 * s), tip], f + (0.3,), kind="two")


def chick(p, x, y, angle):
    """A yellow chick: two little balls and a beak."""
    f = (math.cos(angle), math.sin(angle))
    bead(p, (0.98, 0.86, 0.34), 0.05, (x, y, 0.055))
    bead(p, (1.0, 0.9, 0.42), 0.035, (x + f[0] * 0.045, y + f[1] * 0.045, 0.105))
    face(p, BEAK, [(x + f[0] * 0.07, y + f[1] * 0.07, 0.115), (x + f[0] * 0.07, y + f[1] * 0.07, 0.095),
                   (x + f[0] * 0.105, y + f[1] * 0.105, 0.1)], (-f[1], f[0], 0), kind="two")


def build_chicken_coop():
    """95 bituin: a small bamboo coop on stilts: slatted walls you can see into, a nipa roof
    laid in layers, a nesting box with two eggs, a ramp with cleats and a feeding trough;
    three hens and two chicks scratch about and a rooster stands on the roof."""
    p = Part("ChickenCoop", seed=47)
    rng = random.Random(48)
    for x in (-0.55, 0.55):
        for y in (-0.4, 0.4):
            pole(p, shade_z(WOOD_WET, WOOD_DARK, 0.0, 0.3), (x, y, 0.0), (x, y, 1.08), 0.045, sides=5)
    p.box(WOOD, (1.3, 1.0, 0.07), loc=(0, 0, 0.35), jitter=0.04)
    X, Y, Z0, Z1 = 0.6, 0.45, 0.385, 1.05
    for (a, b, out, n) in (((-X, -Y), (X, -Y), (0, -1), 9), ((X, Y), (-X, Y), (0, 1), 9),
                           ((-X, Y), (-X, -Y), (-1, 0), 7), ((X, -Y), (X, Y), (1, 0), 7)):
        face(p, DARK_INSIDE, [(a[0], a[1], Z0), (b[0], b[1], Z0), (b[0], b[1], Z1), (a[0], a[1], Z1)], (out[0], out[1], 0))
        for i in range(n):  # upright slats with gaps between them
            if out == (0, -1) and 5 <= i <= 6:
                continue      # the pop-hole
            f0, f1 = (i + 0.14) / n, (i + 0.86) / n
            c = BAMBOO_A if i % 2 else BAMBOO_B
            q = lambda f, z, a=a, b=b, out=out: (a[0] + (b[0] - a[0]) * f + out[0] * 0.02, a[1] + (b[1] - a[1]) * f + out[1] * 0.02, z)
            face(p, c, [q(f0, Z0), q(f1, Z0), q(f1, Z1), q(f0, Z1)], (out[0], out[1], 0), jitter=0.06)
        for z in (Z0 + 0.03, Z1 - 0.03):
            batten(p, tint(BAMBOO_B, 0.8), a, b, z, out, h=0.05, proud=0.035)
    face(p, BAMBOO_B, [(0.07, -Y - 0.02, 0.7), (0.33, -Y - 0.02, 0.7), (0.33, -Y - 0.02, Z1), (0.07, -Y - 0.02, Z1)], (0, -1, 0), jitter=0.05)
    thatch_roof(p, 1.56, 0.68, 0.98, 1.4, NIPA_A, NIPA_EDGE, strips=3, teeth=7, rng=rng, crossed=False, weights=False,
                s=0.5)
    for x in (-0.6, 0.6):
        face(p, tint(BAMBOO_B, 0.9), [(x, -Y, Z1), (x, Y, Z1), (x, 0, 1.36)], (x, 0, 0))
    # The nesting box on the side, its lid propped open, two eggs in the straw.
    p.box(WOOD, (0.34, 0.5, 0.26), loc=(X + 0.18, 0.05, 0.56), jitter=0.05)
    face(p, STRAW, [(X + 0.03, -0.17, 0.692), (X + 0.33, -0.17, 0.692), (X + 0.33, 0.27, 0.692), (X + 0.03, 0.27, 0.692)], (0, 0, 1))
    for k in (0, 1):
        bead(p, (0.97, 0.94, 0.86), 0.038, (X + 0.14 + 0.09 * k, 0.0 + 0.1 * k, 0.72), scale=(1, 1, 1.25))
    face(p, tint(WOOD, 0.85), [(X + 0.01, -0.2, 0.7), (X + 0.01, 0.3, 0.7), (X + 0.2, 0.3, 0.98), (X + 0.2, -0.2, 0.98)], (1, 0, 0.6), kind="two")
    for y in (-0.2, 0.3):
        pole(p, WOOD_DARK, (X + 0.3, y, 0.0), (X + 0.3, y, 0.44), 0.025)
    # The ramp with its cleats, and a trough.
    p.box(WOOD, (0.25, 0.78, 0.04), loc=(0.2, -0.82, 0.2), rot=(0.5, 0, 0))
    for k in range(4):
        t = (k + 0.5) / 4
        p.box(WOOD_DARK, (0.25, 0.03, 0.025), loc=(0.2, -0.5 - 0.66 * t, 0.39 - 0.36 * t))
    p.box(tint(WOOD, 0.9), (0.5, 0.14, 0.07), loc=(-0.55, -0.95, 0.035), rot=(0, 0, 0.2))
    face(p, (0.9, 0.78, 0.4), [(-0.77, -1.03, 0.072), (-0.33, -0.94, 0.072), (-0.345, -0.87, 0.072), (-0.785, -0.96, 0.072)], (0, 0, 1))
    for (x, y, a), c in zip(((0.95, -0.6, math.pi + 0.3), (-0.8, -0.72, -1.2), (0.6, -1.3, -1.9)), HEN_COLOURS):
        hen(p, x, y, a, c)
    chick(p, -0.25, -1.2, 0.6)
    chick(p, -0.05, -1.08, 2.4)
    hen(p, -0.2, 0.0, math.pi * 0.85, (0.74, 0.36, 0.14), s=1.15, rooster=True, z=1.5)
    grass_tuft(p, -0.72, 0.5, 0.9)
    grass_tuft(p, 0.75, 0.52, 0.8)
    p.grade(ao_height=0.7, desat=0.04)
    p.finish()


def sag_points(a, b, sag, n):
    a, b = Vector(a), Vector(b)
    return [a.lerp(b, i / n) - Vector((0, 0, sag * 4 * (i / n) * (1 - i / n))) for i in range(n + 1)]


def flag_string(p, a, b, sag, rng):
    """A string of banderitas: rope sagging from a to b with small triangle flags."""
    pts = sag_points(a, b, sag, 8)
    for i in range(8):
        pole(p, ROPE, pts[i], pts[i + 1], 0.01, sides=3)
    length = (Vector(b) - Vector(a)).length
    count = max(3, int(length / 0.32))
    u = (Vector(b) - Vector(a)).normalized()
    full = sag_points(a, b, sag, count + 1)[1:-1]
    for i, c in enumerate(full):
        col = BANDERITAS[rng.randrange(len(BANDERITAS))]
        tri = [c - u * 0.09, c + u * 0.09, c + Vector((0, 0, -0.2))]
        p.poly(col, [tuple(v) for v in tri], [[0, 1, 2]], kind="two")


class Addon:
    """A decoration built with the house kit: one picture (one surface) and the shapes the
    child walks on."""

    def __init__(self, name, seed):
        self.shell = Part(name, seed=seed)
        self.lid = self.shell
        self.shell.force_kind = "two"
        self.solid = Solid(name + "Solid")
        self.cam = Solid(name + "Unused")  # not exported

    def finish(self):
        self.shell.grade()
        self.shell.finish()
        self.solid.finish()


def build_kubo_upgrade():
    """125 bituin: a side porch (balkon) on the hut's -X side, level with its floor: a deck
    of bamboo slats on posts under its own small nipa roof, a rail, a bench, a hanging
    plant and bamboo steps the child can climb; and banderitas strung along the hut's front
    eave for the fiesta. Origin = the hut's origin."""
    h = Addon("KuboUpgrade", seed=48)
    p = h.shell
    rng = random.Random(49)
    F = HUT_FLOOR
    CX, HX, HY = -4.35, 1.35, 1.6            # the porch roof's middle and half sizes at its eaves
    EAVE, PITCH = F + 1.85, 0.75
    # The little roof first (it is made round the origin, then moved over the deck).
    hip_roof(h, HX, HY, EAVE, EAVE + HY * PITCH, 0.4, NIPA_A, NIPA_EDGE, rng, strips=4, teeth=(6, 7))
    bmesh.ops.translate(p.bm, verts=p.bm.verts[:], vec=(CX, 0.0, 0.0))
    x0, x1, y0, y1 = -5.6, -(HUT_W + 0.3), -1.5, 1.5
    stone = lambda co, n: mix(mix(ROCK_LOW, ROCK_HIGH, co.z / 0.2), MOSS, 0.3 if n.z > 0.8 else 0.0)
    post = shade_z(WOOD_WET, tint(BAMBOO_B, 0.78), 0.0, 0.9)
    for x in (x0 + 0.08, x1 - 0.62):
        for y in (y0 + 0.1, y1 - 0.1):
            p.boulder(stone, 0.2, loc=(x, y, 0.04), scale=(1, 1, 0.6), jitter=0.05)
            pole(p, post, (x, y, -0.8), (x, y, F), 0.08, sides=6)
            pole(p, shade_z(tint(BAMBOO_B, 0.78), tint(BAMBOO_B, 0.95), F, EAVE), (x, y, F), (x, y, EAVE + 0.25), 0.07, sides=6)
    p.box(tint(BAMBOO_B, 0.9), (x1 - x0, y1 - y0, 0.14), loc=((x0 + x1) / 2, 0, F - 0.07), jitter=0.05)
    for y in (y0 + 0.12, y1 - 0.12):
        pole(p, tint(BAMBOO_B, 0.62), (x0 - 0.1, y, F - 0.26), (x1, y, F - 0.26), 0.06, sides=5, caps=True)
    floor_slats(p, x0, x1, y0, y1, F + 0.006, 9, (tint(BAMBOO_A, 0.92), tint(BAMBOO_B, 0.92)))
    # The rail on the outer side and at the back; the front is open at the steps.
    RZ = F + 0.9
    sx, sw = CX, 1.2
    spans = [((x0 + 0.08, y0 + 0.1), (x0 + 0.08, y1 - 0.1)), ((x0 + 0.08, y1 - 0.1), (x1 - 0.62, y1 - 0.1)),
             ((x0 + 0.08, y0 + 0.1), (sx - sw / 2 - 0.05, y0 + 0.1)), ((sx + sw / 2 + 0.05, y0 + 0.1), (x1 - 0.62, y0 + 0.1))]
    for (a, b) in spans:
        pole(p, BAMBOO_A, (a[0], a[1], RZ), (b[0], b[1], RZ), 0.038, caps=True)
        pole(p, BAMBOO_B, (a[0], a[1], F + 0.45), (b[0], b[1], F + 0.45), 0.028)
        mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
        if math.hypot(b[0] - a[0], b[1] - a[1]) > 1.2:
            pole(p, BAMBOO_B, (mid[0], mid[1], F), (mid[0], mid[1], RZ), 0.03)
    bamboo_stairs(h, sx, sw, (y0, F), (y0 - 1.5, 0.0), 6)
    # A bench along the back rail with a water jar, and a plant hung from the roof.
    p.box(tint(BAMBOO_B, 0.95), (1.5, 0.34, 0.05), loc=(CX, y1 - 0.38, F + 0.42))
    for x in (CX - 0.62, CX + 0.62):
        p.box(tint(BAMBOO_B, 0.7), (0.06, 0.3, 0.4), loc=(x, y1 - 0.38, F + 0.2))
    jar(p, CX + 0.4, y1 - 0.38, F + 0.445, 0.5)
    hanging_plant(p, x0 + 0.5, y0 + 0.45, EAVE + 0.2, GLOSSY_DARK, GLOSSY_LIGHT, flower=FLOWERS[0], drop=0.55)
    # Banderitas along the hut's front eave, and from its corner to the porch.
    eave_z = F + 2.3 + 0.05 - 0.75 * 1.05
    left, right = (-(HUT_W + 0.75), -(HUT_D + 0.78), eave_z + 0.02), (HUT_W + 0.75, -(HUT_D + 0.78), eave_z + 0.02)
    flag_string(p, left, right, 0.22, rng)
    flag_string(p, left, (x0 + 0.08, y0 + 0.1, EAVE + 0.2), 0.2, rng)
    # What the child walks on and bumps into.
    s = h.solid
    s.box(x0, x1, y0, y1, F - 0.3, F)
    s.box(x0, x0 + 0.22, y0, y1, F, RZ + 0.1)
    s.box(x0, x1, y1 - 0.6, y1, F, RZ + 0.1)          # the back rail and the bench
    s.box(x0, sx - sw / 2, y0, y0 + 0.22, F, RZ + 0.1)
    s.box(sx + sw / 2, x1, y0, y0 + 0.22, F, RZ + 0.1)
    s.box(x1 - 0.5, x1, -0.35, 0.95, F, F + 1.7)       # under the hut's propped window: no head-bumping
    h.finish()


MODELS = [
    ("island_home", build_island),
    ("island_tahanan", build_island_tahanan),
    ("far_range", build_far_range),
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
