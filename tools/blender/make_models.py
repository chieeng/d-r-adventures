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
    village_props = [(-4, -3, 3.4), (11.5, 2, 2.5), (11, 4.6, 2.0), (3, 5, 2.0), (5, -6, 1.2), (-8, 5, 1.2),
                     (8, -10, 1.2), (-11.5, -4, 1.2), (-3, 8, 1.2), (0.6, -4.6, 2.2), (3.6, -4.1, 1.6),
                     (-7.5, -0.8, 2.6), (6, -1.5, 2.6), (10.8, -0.8, 2.2), (-6.8, 2.6, 2.0), (-1.4, 0.4, 1.6),
                     (1.6, 3.4, 1.4), (-4, -0.9, 1.8), (-5.3, -1.4, 1.0), (-2.7, -1.4, 1.0), (-6.0, -14.6, 2.5)]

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
    p.grade()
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
    p.grade()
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
    p.grade()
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
    """Rounded, uneven shore rock: dark at the base, lighter on top with a little moss."""
    random.seed(11)
    p = Part("Rock", seed=13)

    def rock_col(co, n):
        c = mix(ROCK_LOW, ROCK_HIGH, (co.z + 0.25) / 0.75)
        return mix(c, MOSS, 0.35) if n.z > 0.75 else c

    p.boulder(rock_col, 0.8, loc=(0, 0, 0.18), scale=(1.0, 1.0, 0.7), jitter=0.06)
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
    p.grade()
    p.finish()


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
