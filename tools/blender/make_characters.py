"""Rigged, animated characters for D-R Adventure: people, the cat, gulls, the parrot, the four
fish, plus the fishing rod. Same art rules as make_models.py: low-poly, NO textures, colour in
vertex colours, one flat material.

Run from the project folder (a-igame-dev):
    blender --background --factory-startup --python tools/blender/make_characters.py -- assets/models

Every model has a skeleton; each mesh piece follows exactly one bone (rigid, low-poly look).
Animations are exported as glTF animations (one per NLA track) and played in Godot by
scripts/world/animated_model.gd (looping ones are set to loop there).

Directions: Blender is Z-up. People and animals face -Y (towards the camera in Godot, +Z);
fish keep the head at +X with the tail flat on the water, as the fishing scene expects.

People: one body for everyone (child, Mang Ambo, Mang Tibo, Aling Nena, the kapitan,
villagers). The shirt, pants and hair are shaded white-to-grey ("shirt" material) so Godot can
colour them per person. Hats, moustache, hair bun, apron, sash and long trousers are separate
meshes that person.gd shows or hides.
"""

import math
import os
import sys

import bpy
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_models as mm  # noqa: E402  (helpers only; its main() does not run on import)
from make_models import mix, shade_z, tint  # noqa: E402

FPS = 24

# ---------------------------------------------------------------- palette (sRGB)
SKIN = (0.80, 0.58, 0.42)
SKIN_SHADE = (0.68, 0.47, 0.34)
WHITE = (1.0, 1.0, 1.0)
GREY_SHADE = (0.80, 0.80, 0.80)
EYE = (0.09, 0.07, 0.06)
BROW = (0.20, 0.13, 0.09)
GLINT = (1.0, 1.0, 1.0)
CHEEK = (0.94, 0.56, 0.50)
MOUTH = (0.52, 0.20, 0.18)
SLIPPER = (0.26, 0.21, 0.17)
MOUSTACHE = (0.86, 0.84, 0.80)
APRON = (0.97, 0.95, 0.88)
SASH = (0.80, 0.25, 0.18)
STRAW = (0.90, 0.75, 0.40)
STRAW_DARK = (0.70, 0.53, 0.26)
BUNTAL = (0.95, 0.90, 0.76)
BANDANA = (0.80, 0.27, 0.19)

CAT = (0.93, 0.60, 0.28)
CAT_DARK = (0.78, 0.44, 0.17)
CAT_CREAM = (0.98, 0.90, 0.76)
CAT_NOSE = (0.90, 0.50, 0.52)

GULL = (0.97, 0.97, 0.95)
GULL_GREY = (0.66, 0.70, 0.74)
GULL_TIP = (0.18, 0.18, 0.20)
BEAK = (0.97, 0.76, 0.20)

PARROT_GREEN = (0.25, 0.70, 0.30)
PARROT_RED = (0.88, 0.22, 0.20)
PARROT_BLUE = (0.20, 0.42, 0.85)

INK = (0.23, 0.14, 0.07)


def hexc(code):
    """'f47c5a' -> sRGB tuple (vertex colours are stored as sRGB)."""
    return tuple(int(code[i:i + 2], 16) / 255.0 for i in (0, 2, 4))


# ---------------------------------------------------------------- rigged parts

class Rig(mm.Part):
    """A Part whose pieces each follow one bone. Call .on("bone") before adding pieces."""

    def __init__(self, name, seed=1):
        super().__init__(name, seed)
        self.deform = self.bm.verts.layers.deform.verify()
        self.groups = []
        self.bone = None

    def on(self, bone):
        self.bone = bone
        return self

    def _place(self, verts, color, loc, rot, scale, jitter, kind):
        verts = super()._place(verts, color, loc, rot, scale, jitter, kind)
        if self.bone not in self.groups:
            self.groups.append(self.bone)
        index = self.groups.index(self.bone)
        for v in verts:
            v[self.deform][index] = 1.0
        return verts

    def sheet(self, color, points, kind="two"):
        """A flat shape through the points (fins, tails, wings), seen from both sides."""
        return self.poly(color, points, [list(range(len(points)))], kind=kind)

    def bind(self, arm):
        obj = self.finish()
        for g in self.groups:
            obj.vertex_groups.new(name=g)
        obj.parent = arm
        mod = obj.modifiers.new("Armature", "ARMATURE")
        mod.object = arm
        return obj


def armature(name, bones):
    """bones: (name, head, tail, parent). Returns the armature object."""
    data = bpy.data.armatures.new(name)
    arm = bpy.data.objects.new(name, data)
    bpy.context.scene.collection.objects.link(arm)
    bpy.context.view_layer.objects.active = arm
    arm.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    for bone, head, tail, parent in bones:
        eb = data.edit_bones.new(bone)
        eb.head, eb.tail, eb.roll = head, tail, 0.0
        if parent:
            eb.parent = data.edit_bones[parent]
            eb.use_connect = False
    bpy.ops.object.mode_set(mode="OBJECT")
    return arm


# ---------------------------------------------------------------- animation
# Poses give each bone a rotation about the WORLD axes (relative to its parent, in the rest
# frame) and optional world offsets; they are converted to each bone's own axes here, so the
# numbers read the same for every bone whatever way it points.

def rx(d):
    return Matrix.Rotation(math.radians(d), 3, "X")


def ry(d):
    return Matrix.Rotation(math.radians(d), 3, "Y")


def rz(d):
    return Matrix.Rotation(math.radians(d), 3, "Z")


def limb(swing=0.0, spread=0.0, side=1, twist=0.0):
    """A hanging limb (arm or leg): swing > 0 moves the end forward (-Y), spread > 0 moves it
    out to its own side (side = +1 for the +X side, -1 for -X)."""
    return rz(twist * side) @ ry(-spread * side) @ rx(-swing)


def bend(knee=0.0, elbow=0.0):
    """Knee bends the shin back; elbow bends the forearm forward."""
    return rx(knee) if knee else rx(-elbow)


def lean(forward=0.0, side=0.0, turn=0.0):
    """For upward bones (spine, head): forward > 0 leans to -Y, side > 0 leans to +X."""
    return rz(turn) @ ry(side) @ rx(forward)


def add_action(arm, name, keys):
    """keys: list of (frame, rotations, offsets). Every bone is keyed on every key frame (rest
    where not given) so switching animations never leaves a bone in an old pose."""
    act = bpy.data.actions.new(name)
    arm.animation_data_create()
    arm.animation_data.action = act
    first = keys[0][0]
    for frame, rot, off in keys:
        frame -= first  # every animation starts at frame 0 (time 0 in Godot)
        for pb in arm.pose.bones:
            m = pb.bone.matrix_local.to_3x3()
            r = rot.get(pb.name, Matrix.Identity(3))
            pb.rotation_mode = "QUATERNION"
            pb.rotation_quaternion = (m.inverted() @ r @ m).to_quaternion()
            pb.keyframe_insert("rotation_quaternion", frame=frame)
            pb.location = m.inverted() @ Vector(off.get(pb.name, (0.0, 0.0, 0.0)))
            pb.keyframe_insert("location", frame=frame)
    track = arm.animation_data.nla_tracks.new()
    track.name = name
    strip = track.strips.new(name, 0, act)
    strip.name = name
    arm.animation_data.action = None
    return act


def export(out_dir, file_name):
    path = os.path.join(out_dir, file_name + ".glb")
    bpy.ops.export_scene.gltf(
        filepath=path, export_format="GLB",
        export_vertex_color="NAME", export_vertex_color_name="Color",
        export_skins=True, export_animations=True, export_animation_mode="NLA_TRACKS",
        export_force_sampling=True, export_def_bones=False, export_optimize_animation_size=False)
    print("wrote", path)


def clear():
    mm.clear_scene()
    for arm in list(bpy.data.armatures):
        bpy.data.armatures.remove(arm)
    for act in list(bpy.data.actions):
        bpy.data.actions.remove(act)
    for mat in list(bpy.data.materials):
        bpy.data.materials.remove(mat)


# ================================================================ people

HIP_Z, KNEE_Z, SHOULDER_Z, ELBOW_Z, NECK_Z = 0.62, 0.34, 1.17, 0.94, 1.24
LEG_X, ARM_X = 0.11, 0.31

PERSON_BONES = [
    ("root", (0, 0, 0), (0, 0, 0.25), None),
    ("hips", (0, 0, HIP_Z), (0, 0, 0.84), "root"),
    ("spine", (0, 0, 0.84), (0, 0, NECK_Z), "hips"),
    ("head", (0, 0, NECK_Z), (0, 0, 1.75), "spine"),
]
for _s, _n in ((1, "l"), (-1, "r")):
    PERSON_BONES += [
        ("thigh_" + _n, (_s * LEG_X, 0, HIP_Z), (_s * LEG_X, 0, KNEE_Z), "hips"),
        ("shin_" + _n, (_s * LEG_X, 0, KNEE_Z), (_s * LEG_X, 0, 0.04), "thigh_" + _n),
        ("upperarm_" + _n, (_s * ARM_X, 0, SHOULDER_Z), (_s * ARM_X, 0, ELBOW_Z), "spine"),
        ("forearm_" + _n, (_s * ARM_X, 0, ELBOW_Z), (_s * ARM_X, 0, 0.70), "upperarm_" + _n),
    ]


def build_person():
    arm = armature("PersonRig", PERSON_BONES)
    skin = shade_z(SKIN_SHADE, SKIN, 0.0, 1.6)
    light = shade_z(GREY_SHADE, WHITE, 0.3, 1.3)  # recoloured in Godot (shirt, pants, hair)

    body = Rig("Body", seed=21)
    for s, n in ((1, "l"), (-1, "r")):
        x = s * LEG_X
        body.on("shin_" + n).cone(skin, 7, 0.075, 0.085, KNEE_Z - 0.08, loc=(x, 0, (KNEE_Z + 0.08) / 2))
        body.on("shin_" + n).ico(skin, 0.082, loc=(x, -0.005, KNEE_Z))  # the knee: no gap when the leg bends
        # A foot in a slipper: the sole, the foot on it with a rounded toe, and the strap.
        body.on("shin_" + n).box(SLIPPER, (0.15, 0.26, 0.045), loc=(x, -0.045, 0.022))
        body.on("shin_" + n).box(SKIN_SHADE, (0.115, 0.17, 0.055), loc=(x, -0.03, 0.07))
        body.on("shin_" + n).ico(SKIN, 0.062, loc=(x, -0.125, 0.07), scale=(1.0, 0.9, 0.55))
        body.on("shin_" + n).box(SLIPPER, (0.135, 0.035, 0.07), loc=(x, -0.085, 0.078), rot=(0.25, 0, 0))
        ax = s * ARM_X
        body.on("upperarm_" + n).cone(skin, 7, 0.065, 0.07, 0.12, loc=(ax, 0, ELBOW_Z + 0.04))
        body.on("forearm_" + n).cone(skin, 7, 0.058, 0.065, ELBOW_Z - 0.74, loc=(ax, 0, (ELBOW_Z + 0.74) / 2))
        body.on("forearm_" + n).ico(skin, 0.068, loc=(ax, 0, ELBOW_Z))  # the elbow
        body.on("forearm_" + n).ico(SKIN, 0.075, loc=(ax, -0.01, 0.70), scale=(0.85, 1.0, 1.1))
        body.on("forearm_" + n).ico(SKIN, 0.034, loc=(ax - s * 0.05, -0.05, 0.725))  # the thumb
    body.on("spine").cone(skin, 7, 0.07, 0.07, 0.1, loc=(0, 0, NECK_Z + 0.02))
    head_z = 1.47
    body.on("head").sphere(shade_z(SKIN_SHADE, SKIN, 1.25, 1.6), 0.26, u=12, v=8, loc=(0, 0, head_z))
    for s in (1, -1):
        body.on("head").ico(SKIN_SHADE, 0.06, loc=(s * 0.255, 0.01, head_z - 0.01), scale=(0.6, 1, 1))
        body.on("head").sphere(EYE, 0.042, u=8, v=6, loc=(s * 0.095, -0.228, head_z + 0.01),
                                scale=(1, 0.6, 1.25))
        body.on("head").ico(GLINT, 0.014, loc=(s * 0.095 + 0.012, -0.252, head_z + 0.035))
        body.on("head").sphere(CHEEK, 0.045, u=8, v=6, loc=(s * 0.165, -0.2, head_z - 0.065),
                                scale=(1, 0.35, 0.7))
        # An eyebrow, its inner end a touch lower than its outer end: a bright, friendly look.
        body.on("head").box(BROW, (0.075, 0.014, 0.018), loc=(s * 0.097, -0.238, head_z + 0.078),
                            rot=(0, s * -0.16, s * -0.12))
    body.on("head").ico(SKIN_SHADE, 0.024, loc=(0, -0.258, head_z - 0.03), scale=(1.0, 0.8, 0.8))  # a button nose
    # A smile: a wide mouth with its corners turned up.
    body.on("head").sphere(MOUTH, 0.04, u=8, v=6, loc=(0, -0.245, head_z - 0.098), scale=(1.0, 0.35, 0.42))
    for s in (1, -1):
        body.on("head").ico(MOUTH, 0.014, loc=(s * 0.046, -0.243, head_z - 0.086), scale=(1.2, 0.5, 1.0))
    body.bind(arm)

    shirt = Rig("Shirt", seed=22)
    trim = shade_z(tint(GREY_SHADE, 0.82), tint(GREY_SHADE, 0.95), 0.3, 1.3)  # collar, cuffs, hems: a darker shade
    shirt.on("spine").cone(light, 9, 0.24, 0.27, 0.46, loc=(0, 0, 1.0), kind="shirt")
    shirt.on("spine").cone(trim, 9, 0.248, 0.246, 0.045, loc=(0, 0, 0.792), kind="shirt")   # the hem
    shirt.on("spine").cone(trim, 9, 0.15, 0.11, 0.05, loc=(0, 0, 1.245), kind="shirt")      # the collar
    shirt.on("spine").box(trim, (0.1, 0.02, 0.085), loc=(0.11, -0.247, 1.07), kind="shirt")  # a chest pocket
    for s, n in ((1, "l"), (-1, "r")):
        shirt.on("upperarm_" + n).cone(light, 7, 0.09, 0.095, 0.2, loc=(s * ARM_X, 0, SHOULDER_Z - 0.06),
                                       kind="shirt")
        shirt.on("upperarm_" + n).ico(light, 0.1, loc=(s * (ARM_X - 0.01), 0, SHOULDER_Z + 0.025), kind="shirt")  # a round shoulder
        shirt.on("upperarm_" + n).cone(trim, 7, 0.098, 0.098, 0.035, loc=(s * ARM_X, 0, SHOULDER_Z - 0.15),
                                       kind="shirt")  # the sleeve's cuff
    shirt.bind(arm)

    pants = Rig("Pants", seed=23)
    pants.on("hips").cone(shade_z(GREY_SHADE, WHITE, 0.5, 0.85), 9, 0.25, 0.24, 0.28,
                          loc=(0, 0, 0.7), kind="shirt")
    for s, n in ((1, "l"), (-1, "r")):
        pants.on("thigh_" + n).cone(light, 7, 0.1, 0.11, 0.31, loc=(s * LEG_X, 0, HIP_Z - 0.145), kind="shirt")
        pants.on("thigh_" + n).cone(tint(GREY_SHADE, 0.85), 7, 0.108, 0.108, 0.035,
                                    loc=(s * LEG_X, 0, HIP_Z - 0.285), kind="shirt")  # the shorts' cuff
    pants.bind(arm)

    trousers = Rig("Trousers", seed=24)  # long pants (Mang Tibo): covers the shins
    for s, n in ((1, "l"), (-1, "r")):
        trousers.on("shin_" + n).cone(light, 7, 0.09, 0.1, KNEE_Z - 0.12,
                                      loc=(s * LEG_X, 0, (KNEE_Z + 0.12) / 2), kind="shirt")
    trousers.bind(arm)

    hair = Rig("Hair", seed=25)
    dark = shade_z(GREY_SHADE, WHITE, 1.3, 1.75)
    hair.on("head").sphere(dark, 0.275, u=12, v=8, loc=(0, 0.045, head_z + 0.07), scale=(1, 1, 0.82),
                           kind="shirt")
    # A fringe of chunky tufts, sideburns, hair down to the nape and a small cowlick, in
    # place of the one flat strip the hair had in front.
    for x, roll, drop in ((-0.17, -0.5, 0.03), (-0.06, 0.35, 0.0), (0.06, -0.3, 0.012), (0.17, 0.5, 0.035)):
        hair.on("head").box(dark, (0.135, 0.085, 0.125), loc=(x, -0.2 + abs(x) * 0.18, head_z + 0.17 - drop),
                            rot=(0.35, roll, 0), kind="shirt")
    for sd in (1, -1):
        hair.on("head").box(dark, (0.05, 0.11, 0.15), loc=(sd * 0.245, -0.07, head_z + 0.04), kind="shirt")
    hair.on("head").sphere(dark, 0.21, u=8, v=6, loc=(0, 0.1, head_z - 0.04), scale=(1.08, 0.8, 0.8), kind="shirt")
    hair.on("head").cone(dark, 4, 0.055, 0.0, 0.11, loc=(0.03, 0.0, head_z + 0.3), rot=(0.5, 0.35, 0), kind="shirt")
    hair.bind(arm)

    bun = Rig("Bun", seed=26)
    bun.on("head").sphere(dark, 0.12, u=8, v=6, loc=(0, 0.22, head_z + 0.2), kind="shirt")
    bun.bind(arm)

    moustache = Rig("Moustache", seed=27)
    for s in (1, -1):
        moustache.on("head").sphere(MOUSTACHE, 0.075, u=8, v=6, loc=(s * 0.07, -0.245, head_z - 0.06),
                                    scale=(1.15, 0.4, 0.5))
    moustache.bind(arm)

    apron = Rig("Apron", seed=28)
    apron.on("spine").box(APRON, (0.4, 0.04, 0.42), loc=(0, -0.265, 0.93))
    apron.on("spine").box(APRON, (0.5, 0.05, 0.05), loc=(0, -0.25, 1.12))
    apron.bind(arm)

    sash = Rig("Sash", seed=29)
    sash.on("hips").cone(SASH, 10, 0.265, 0.265, 0.1, loc=(0, 0, 0.84))
    sash.bind(arm)

    hat_z = head_z + 0.17
    salakot = Rig("Salakot", seed=31)
    straw = lambda co, n: STRAW_DARK if n.z < 0 else mix(STRAW_DARK, STRAW, (co.z - hat_z) / 0.25)
    salakot.on("head").cone(straw, 12, 0.48, 0.04, 0.27, loc=(0, 0.04, hat_z + 0.13), rot=(-0.22, 0, 0), jitter=0.05)
    salakot.on("head").cone(STRAW_DARK, 12, 0.49, 0.49, 0.03, loc=(0, 0.04, hat_z), rot=(-0.22, 0, 0))
    salakot.bind(arm)

    buntal = Rig("Buntal", seed=32)
    buntal.on("head").cone(BUNTAL, 14, 0.42, 0.42, 0.035, loc=(0, 0.04, hat_z), rot=(-0.17, 0, 0))
    buntal.on("head").cone(BUNTAL, 12, 0.25, 0.23, 0.17, loc=(0, 0.05, hat_z + 0.09), rot=(-0.17, 0, 0))
    buntal.on("head").cone(SASH, 12, 0.255, 0.255, 0.05, loc=(0, 0.045, hat_z + 0.04), rot=(-0.17, 0, 0))
    buntal.bind(arm)

    bandana = Rig("Bandana", seed=33)
    bandana.on("head").cone(BANDANA, 12, 0.28, 0.27, 0.09, loc=(0, 0.03, hat_z - 0.02), rot=(-0.14, 0, 0))
    bandana.on("head").ico(BANDANA, 0.07, loc=(0.18, 0.22, hat_z - 0.04), scale=(1.2, 0.7, 0.9))
    bandana.bind(arm)

    person_animations(arm)


def person_animations(arm):
    def arms(f_l, f_r, e_l=10, e_r=10, spread=7):
        return {"upperarm_l": limb(f_l, spread, 1), "upperarm_r": limb(f_r, spread, -1),
                "forearm_l": bend(elbow=e_l), "forearm_r": bend(elbow=e_r)}

    def legs(f_l, f_r, k_l=0, k_r=0):
        return {"thigh_l": limb(f_l, 2, 1), "thigh_r": limb(f_r, 2, -1),
                "shin_l": bend(knee=k_l), "shin_r": bend(knee=k_r)}

    def pose(*parts, **bones):
        out = {}
        for p in parts:
            out.update(p)
        out.update(bones)
        return out

    up = lambda z: {"root": (0, 0, z)}
    still = {}

    # idle: breathing, arms hang loose
    add_action(arm, "idle", [
        (1, pose(arms(2, -2), spine=lean(0), head=lean(0)), still),
        (25, pose(arms(-2, 2, 14, 14, 9), spine=lean(2), head=lean(-3, 2)), up(-0.006)),
        (49, pose(arms(2, -2), spine=lean(0), head=lean(0)), still),
    ])
    # walk: legs and opposite arms swing, a small bob on the passing step
    # (left foot forward, then the right leg passes with a bent knee, then right foot forward...)
    walk = []
    for f, s in ((1, 1), (7, 0), (13, -1), (19, 0), (25, 1)):
        if s > 0:
            lg = legs(26, -26, 4, 28)
        elif s < 0:
            lg = legs(-26, 26, 28, 4)
        else:
            lg = legs(0, 0, 4, 34) if f == 7 else legs(0, 0, 34, 4)
        walk.append((f, pose(lg, arms(-22 * s, 22 * s, 18, 18),
                             hips=lean(turn=-5 * s), spine=lean(3, turn=6 * s)),
                     up(0.045) if s == 0 else still))
    add_action(arm, "walk", walk)
    # run: bigger swings, bent elbows, leaning forward
    run = []
    for f, s in ((1, 1), (5, 0), (9, -1), (13, 0), (17, 1)):
        if s:
            lg = legs(45 * s, -45 * s, 10 if s > 0 else 70, 70 if s > 0 else 10)
        else:
            lg = legs(0, 0, 10, 80) if f == 5 else legs(0, 0, 80, 10)
        run.append((f, pose(lg, arms(-50 * s, 50 * s, 75, 75), hips=lean(turn=-8 * s),
                            spine=lean(14, turn=10 * s), head=lean(-8)), up(0.09) if s == 0 else still))
    add_action(arm, "run", run)
    # wave: left arm up, hand waving
    add_action(arm, "wave", [
        (1, pose(arms(0, -2), upperarm_l=limb(10, 150, 1), forearm_l=bend(elbow=10), head=lean(0, 4)), still),
        (7, pose(arms(0, -2), upperarm_l=limb(10, 165, 1), forearm_l=bend(elbow=35), head=lean(0, 5)), still),
        (13, pose(arms(0, -2), upperarm_l=limb(10, 150, 1), forearm_l=bend(elbow=10), head=lean(0, 4)), still),
        (19, pose(arms(0, -2), upperarm_l=limb(10, 165, 1), forearm_l=bend(elbow=35), head=lean(0, 5)), still),
        (25, pose(arms(0, -2), upperarm_l=limb(10, 150, 1), forearm_l=bend(elbow=10), head=lean(0, 4)), still),
    ])
    # talk: nods and a hand that explains
    add_action(arm, "talk", [
        (1, pose(arms(2, 30, 10, 60), head=lean(0)), still),
        (9, pose(arms(2, 42, 10, 85), head=lean(7, 0, 4), spine=lean(2)), still),
        (17, pose(arms(2, 25, 10, 50), head=lean(-2, 0, -3)), still),
        (25, pose(arms(2, 40, 10, 80), head=lean(6, 2)), still),
        (33, pose(arms(2, 30, 10, 60), head=lean(0)), still),
    ])
    # hold: holding the rod out in front (fishing, waiting for a bite)
    hold = arms(40, 40, 38, 38, 4)
    add_action(arm, "hold", [
        (1, pose(hold, head=lean(4)), still),
        (25, pose(arms(42, 42, 40, 40, 4), head=lean(6), spine=lean(2)), up(-0.006)),
        (49, pose(hold, head=lean(4)), still),
    ])
    # cast: rod back over the shoulder, then whipped forward (plays once, then hold)
    add_action(arm, "cast", [
        (1, pose(hold, head=lean(4)), still),
        (7, pose(arms(150, 150, 40, 40, 4), spine=lean(-10), head=lean(-6)), still),
        (11, pose(arms(70, 70, 10, 10, 4), spine=lean(12), head=lean(6)), still),
        (19, pose(hold, head=lean(4)), still),
    ])
    # reel: pulls the fish up (plays once)
    add_action(arm, "reel", [
        (1, pose(hold), still),
        (6, pose(arms(95, 95, 60, 60, 4), spine=lean(-14), head=lean(-10)), still),
        (14, pose(arms(60, 60, 40, 40, 4), spine=lean(-4)), still),
    ])
    # cheer: both arms up, little hops
    cheer_up = arms(165, 165, 10, 10, 25)
    add_action(arm, "cheer", [
        (1, pose(cheer_up, legs(0, 0, 10, 10), head=lean(-8)), still),
        (6, pose(arms(175, 175, 25, 25, 35), head=lean(-12)), up(0.18)),
        (11, pose(cheer_up, legs(0, 0, 10, 10), head=lean(-8)), still),
        (16, pose(arms(175, 175, 25, 25, 35), head=lean(-12)), up(0.18)),
        (21, pose(cheer_up, legs(0, 0, 10, 10), head=lean(-8)), still),
    ])
    # jump (RAGASA): crouch, spring, tuck, land (plays once; the height comes from the game)
    add_action(arm, "jump", [
        (1, pose(legs(35, 35, 70, 70), arms(-35, -35, 20, 20), spine=lean(15)), up(-0.14)),
        (5, pose(legs(-5, -5, 5, 5), arms(130, 130, 10, 10, 20), spine=lean(-4)), still),
        (10, pose(legs(70, 50, 100, 90), arms(60, 60, 50, 50, 20), spine=lean(10)), up(0.1)),
        (15, pose(legs(20, -20, 20, 40), arms(-30, 30, 70, 70)), still),
    ])
    # duck (DAPA): drops flat on the tummy, crawls under the log on the elbows, gets up
    # (plays once; the game times it to the move, scripts/screens/running_screen.gd)
    flat = {"hips": lean(84), "spine": lean(-6), "head": lean(-62)}
    crawl_a = pose(legs(4, -8, 70, 15), arms(115, 70, 95, 110, 14), **flat)
    crawl_b = pose(legs(-8, 4, 15, 70), arms(70, 115, 110, 95, 14), **flat)
    down = {"root": (0, 0.55, -0.385)}  # flat on the ground, back a little: the head stays near the spot
    add_action(arm, "duck", [
        (1, pose(legs(30, 30, 45, 45), arms(30, 30, 40, 40), spine=lean(25), head=lean(-10)), up(-0.12)),
        (4, pose(legs(20, 20, 60, 60), arms(120, 120, 50, 50, 14), hips=lean(60), spine=lean(5),
                 head=lean(-45)), {"root": (0, 0.35, -0.34)}),
        (7, crawl_a, down),
        (11, crawl_b, down),
        (15, crawl_a, down),
        (18, pose(legs(40, 40, 85, 85), arms(110, 110, 60, 60, 14), hips=lean(55), spine=lean(0),
                  head=lean(-40)), {"root": (0, 0.3, -0.3)}),
        (21, pose(legs(30, 30, 45, 45), arms(30, 30, 40, 40), spine=lean(20), head=lean(-8)), up(-0.1)),
    ])
    # sit: on the raft or boat, legs out in front
    add_action(arm, "sit", [
        (1, pose(legs(88, 84, 0, 6), arms(-18, -18, 10, 10, 18), spine=lean(-6)), up(-0.56)),
        (25, pose(legs(88, 84, 0, 6), arms(-16, -16, 14, 14, 18), spine=lean(-4), head=lean(3, 2)),
         up(-0.565)),
        (49, pose(legs(88, 84, 0, 6), arms(-18, -18, 10, 10, 18), spine=lean(-6)), up(-0.56)),
    ])
    # oops (a wrong move in Takbo): stumbles back, arms flail (plays once)
    add_action(arm, "oops", [
        (1, pose(arms(-20, 20, 20, 20)), still),
        (5, pose(legs(-15, 25, 30, 10), arms(120, 150, 30, 30, 40), spine=lean(-16), head=lean(-10)), still),
        (12, pose(legs(10, -5, 10, 10), arms(40, 60, 30, 30, 20), spine=lean(5)), still),
        (18, pose(arms(2, -2)), still),
    ])


# ================================================================ animals

def build_cat():
    """Orange cat sitting about on the shore. Origin at the feet, facing -Y."""
    arm = armature("CatRig", [
        ("root", (0, 0, 0), (0, 0, 0.1), None),
        ("body", (0, 0.16, 0.28), (0, -0.14, 0.28), "root"),
        ("head", (0, -0.17, 0.33), (0, -0.17, 0.55), "body"),
        ("tail1", (0, 0.2, 0.3), (0, 0.3, 0.42), "body"),
        ("tail2", (0, 0.3, 0.42), (0, 0.33, 0.6), "tail1"),
        ("leg_fl", (0.07, -0.11, 0.22), (0.07, -0.11, 0.0), "body"),
        ("leg_fr", (-0.07, -0.11, 0.22), (-0.07, -0.11, 0.0), "body"),
        ("leg_bl", (0.07, 0.12, 0.22), (0.07, 0.12, 0.0), "body"),
        ("leg_br", (-0.07, 0.12, 0.22), (-0.07, 0.12, 0.0), "body"),
    ])
    p = Rig("Cat", seed=41)
    stripes = lambda co, n: CAT_CREAM if (n.z < -0.3 or co.z < 0.21) else (
        CAT_DARK if int((co.y + 1.0) * 14) % 3 == 0 else CAT)
    p.on("body").sphere(stripes, 0.16, u=10, v=7, loc=(0, 0.01, 0.29), scale=(0.8, 1.45, 0.82))
    p.on("head").sphere(shade_z(CAT_DARK, CAT, 0.3, 0.55), 0.14, u=10, v=7, loc=(0, -0.2, 0.44),
                        scale=(1.1, 0.95, 0.92))
    p.on("head").sphere(CAT_CREAM, 0.07, u=8, v=6, loc=(0, -0.32, 0.41), scale=(1.2, 0.7, 0.75))
    p.on("head").ico(CAT_NOSE, 0.018, loc=(0, -0.37, 0.43))
    for s in (1, -1):
        p.on("head").cone(CAT_DARK, 4, 0.055, 0.0, 0.1, loc=(s * 0.08, -0.18, 0.56), rot=(0, s * 0.25, 0))
        p.on("head").sphere(EYE, 0.022, u=6, v=5, loc=(s * 0.055, -0.325, 0.47), scale=(1, 0.6, 1.3))
        p.on("head").ico(GLINT, 0.008, loc=(s * 0.055 + 0.006, -0.338, 0.483))
    for leg, x, y in (("leg_fl", 0.07, -0.11), ("leg_fr", -0.07, -0.11), ("leg_bl", 0.07, 0.12),
                      ("leg_br", -0.07, 0.12)):
        p.on(leg).cone(shade_z(CAT_DARK, CAT, 0.0, 0.2), 6, 0.04, 0.045, 0.2, loc=(x, y, 0.11))
        p.on(leg).sphere(CAT_CREAM, 0.045, u=6, v=4, loc=(x, y - 0.015, 0.025), scale=(1, 1.3, 0.6))
    p.on("tail1").rod(CAT, (0, 0.2, 0.3), (0, 0.3, 0.42), 0.035)
    p.on("tail2").rod(CAT_DARK, (0, 0.3, 0.42), (0, 0.33, 0.6), 0.03)
    p.bind(arm)

    def legs(a):
        return {"leg_fl": rx(-a), "leg_br": rx(-a), "leg_fr": rx(a), "leg_bl": rx(a)}

    add_action(arm, "idle", [
        (1, {"tail1": ry(15), "tail2": ry(20), "head": lean(0, 0, 0)}, {}),
        (25, {"tail1": ry(-15), "tail2": ry(-25), "head": lean(-4, 0, 12)}, {"root": (0, 0, 0.005)}),
        (49, {"tail1": ry(15), "tail2": ry(20), "head": lean(0, 0, 0)}, {}),
    ])
    add_action(arm, "walk", [
        (1, {**legs(25), "tail1": ry(8)}, {}),
        (7, {**legs(0), "tail1": ry(0)}, {"root": (0, 0, 0.02)}),
        (13, {**legs(-25), "tail1": ry(-8)}, {}),
        (19, {**legs(0), "tail1": ry(0)}, {"root": (0, 0, 0.02)}),
        (25, {**legs(25), "tail1": ry(8)}, {}),
    ])
    add_action(arm, "happy", [
        (1, {"tail1": rx(-30), "tail2": rx(-20)}, {}),
        (5, {**legs(-15), "tail1": rx(-45), "tail2": rx(-30), "head": lean(-12)}, {"root": (0, 0, 0.22)}),
        (10, {"tail1": rx(-30), "tail2": ry(15)}, {}),
        (16, {"tail1": ry(15), "tail2": ry(20)}, {}),
    ])


def bird(name, rig_name, colours, size, wing_span, tail_len):
    """A bird for flying: body along Y (head at -Y), wings out to +X / -X."""
    body_c, wing_c, tip_c, head_c, beak_c = colours
    arm = armature(rig_name, [
        ("body", (0, 0.2 * size, 0), (0, -0.2 * size, 0), None),
        ("wing_l", (0.06 * size, 0, 0.02 * size), (wing_span * size, 0, 0.02 * size), "body"),
        ("wing_r", (-0.06 * size, 0, 0.02 * size), (-wing_span * size, 0, 0.02 * size), "body"),
    ])
    p = Rig(name, seed=51)
    p.on("body").sphere(body_c, 0.12 * size, u=10, v=7, loc=(0, 0, 0), scale=(0.85, 1.9, 0.9))
    p.on("body").sphere(head_c, 0.085 * size, u=8, v=6, loc=(0, -0.24 * size, 0.07 * size))
    p.on("body").cone(beak_c, 5, 0.03 * size, 0.0, 0.11 * size, loc=(0, -0.34 * size, 0.06 * size),
                      rot=(math.pi / 2 + 0.2, 0, 0))
    for s in (1, -1):
        p.on("body").sphere(EYE, 0.017 * size, u=6, v=4, loc=(s * 0.055 * size, -0.28 * size, 0.1 * size))
    p.on("body").sheet(tip_c if tail_len < 0.4 else wing_c,
                       [(0.05 * size, 0.18 * size, 0), (0.09 * size, (0.2 + tail_len) * size, -0.01 * size),
                        (-0.09 * size, (0.2 + tail_len) * size, -0.01 * size), (-0.05 * size, 0.18 * size, 0)])
    for s, bone in ((1, "wing_l"), (-1, "wing_r")):
        w = wing_span * size
        inner = [(s * 0.05 * size, -0.1 * size, 0.02 * size), (s * w * 0.55, -0.08 * size, 0.02 * size),
                 (s * w * 0.55, 0.12 * size, 0.02 * size), (s * 0.05 * size, 0.14 * size, 0.02 * size)]
        outer = [(s * w * 0.55, -0.08 * size, 0.02 * size), (s * w, 0.02 * size, 0.02 * size),
                 (s * w * 0.9, 0.12 * size, 0.02 * size), (s * w * 0.55, 0.12 * size, 0.02 * size)]
        if s < 0:
            inner.reverse()
            outer.reverse()
        p.on(bone).sheet(wing_c, inner)
        p.on(bone).sheet(tip_c, outer)
    p.bind(arm)

    def flap(a):
        return {"wing_l": ry(-a), "wing_r": ry(a)}

    add_action(arm, "fly", [
        (1, flap(40), {"body": (0, 0, -0.02 * size)}),
        (5, flap(-35), {"body": (0, 0, 0.03 * size)}),
        (9, flap(40), {"body": (0, 0, -0.02 * size)}),
    ])
    add_action(arm, "glide", [
        (1, flap(6), {}),
        (25, flap(-4), {"body": (0, 0, 0.02 * size)}),
        (49, flap(6), {}),
    ])


def build_gull():
    bird("Gull", "GullRig", (GULL, GULL_GREY, GULL_TIP, GULL, BEAK), 1.0, 0.62, 0.22)


def build_parrot():
    bird("Parrot", "ParrotRig", (PARROT_GREEN, PARROT_BLUE, PARROT_RED, PARROT_RED, BEAK), 1.3, 0.5, 0.45)


# ================================================================ fish

def build_fish(name, body_code, belly_code, tail_kind):
    """A fish, head at +X, tail flat on the water. The TAIL is the lesson (same shapes as before):
      open  : wide soft fan           -> word ends in a vowel, w or y   (r form)
      shut  : stiff narrow spike       -> word ends in a consonant       (d form)
      spiny : fan with hard spines     -> -ra, -ri, -raw, -ray           (d form)
      plain : small plain tail, shown when the help has faded"""
    body_c, belly_c = hexc(body_code), hexc(belly_code)
    arm = armature("FishRig", [
        ("body", (-0.3, 0, 0), (0.45, 0, 0), None),
        ("tail", (-0.4, 0, 0), (-1.0, 0, 0), "body"),
    ])
    p = Rig(name, seed=61)

    def tapered(verts):
        for v in verts:
            x = v.co.x / 0.52
            k = 1.0 if x > 0 else 1.0 - 0.6 * (-x) ** 1.6
            v.co.y *= k
            v.co.z *= k

    tapered(p.on("body").sphere(shade_z(tint(body_c, 0.8), body_c, -0.2, 0.2), 1.0, u=14, v=9,
                                scale=(0.52, 0.2, 0.25)))
    tapered(p.on("body").sphere(belly_c, 1.0, u=12, v=7, loc=(0.04, 0, -0.05), scale=(0.44, 0.185, 0.2)))
    for s in (1, -1):
        p.on("body").sphere(WHITE, 0.062, u=8, v=6, loc=(0.3, s * 0.13, 0.07))
        p.on("body").sphere(EYE, 0.034, u=6, v=4, loc=(0.325, s * 0.17, 0.08))
        p.on("body").sheet(body_c, [(0.1, s * 0.17, -0.02), (-0.14, s * 0.36, -0.04), (-0.1, s * 0.16, -0.02)])
    p.on("body").sheet(body_c, [(0.16, 0, 0.2), (-0.26, 0, 0.19), (-0.14, 0, 0.42), (0.02, 0, 0.36)])

    t = p.on("tail")
    if tail_kind == "open":
        t.sheet(hexc("ffd23f"), [(-0.44, 0.05, 0), (-0.72, 0.5, 0), (-0.98, 0.5, 0), (-0.84, 0.17, 0),
                                 (-0.92, 0, 0), (-0.84, -0.17, 0), (-0.98, -0.5, 0), (-0.72, -0.5, 0),
                                 (-0.44, -0.05, 0)])
    elif tail_kind == "shut":
        t.rod(hexc("1c2f52"), (-0.42, 0, 0), (-1.05, 0, 0), 0.06)
        t.sheet(hexc("1c2f52"), [(-0.82, 0.02, 0), (-1.02, 0.15, 0), (-0.98, 0, 0), (-1.02, -0.15, 0),
                                 (-0.82, -0.02, 0)])
    elif tail_kind == "spiny":
        t.sheet(hexc("f08ad0"), [(-0.44, 0.05, 0), (-0.72, 0.5, 0), (-0.94, 0.46, 0), (-0.84, 0.17, 0),
                                 (-0.9, 0, 0), (-0.84, -0.17, 0), (-0.94, -0.46, 0), (-0.72, -0.5, 0),
                                 (-0.44, -0.05, 0)])
        for y in (-0.36, -0.12, 0.12, 0.36):
            t.cone(INK, 5, 0.035, 0.0, 0.46, loc=(-0.93, y * 1.12, 0.02),
                   rot=(0, -math.pi / 2, math.atan2(y * 0.25, 0.46)))
    else:
        t.sheet(hexc("8f9aa3"), [(-0.44, 0.05, 0), (-0.7, 0.2, 0), (-0.8, 0, 0), (-0.7, -0.2, 0),
                                 (-0.44, -0.05, 0)])
    p.bind(arm)

    add_action(arm, "swim", [
        (1, {"tail": rz(22), "body": rz(-4)}, {}),
        (13, {"tail": rz(-22), "body": rz(4)}, {}),
        (25, {"tail": rz(22), "body": rz(-4)}, {}),
    ])
    add_action(arm, "flop", [
        (1, {"tail": rz(35), "body": rx(12)}, {}),
        (5, {"tail": rz(-35), "body": rx(-12)}, {"body": (0, 0, 0.04)}),
        (9, {"tail": rz(35), "body": rx(12)}, {}),
    ])


def build_rod():
    """The fishing rod. Origin at the hands so it can swing (not rigged)."""
    p = mm.Part("Rod", seed=71)
    p.rod(hexc("c9a06a"), (0, 0, 0), (0, -0.25, 0.2), 0.05)
    p.rod(hexc("5a3a1e"), (0, -0.25, 0.2), (0, -1.4, 1.2), 0.03)
    p.cone(hexc("9aa7b0"), 10, 0.07, 0.07, 0.05, loc=(0.05, -0.22, 0.14), rot=(0, math.pi / 2, 0))
    p.ico(hexc("e8443a"), 0.04, loc=(0, -1.4, 1.2))
    p.finish()


MODELS = [
    ("person", build_person),
    ("cat", build_cat),
    ("gull", build_gull),
    ("parrot", build_parrot),
    ("fish_open", lambda: build_fish("FishOpen", "f47c5a", "ffd9b8", "open")),
    ("fish_shut", lambda: build_fish("FishShut", "4f9de0", "cfe6f7", "shut")),
    ("fish_plain", lambda: build_fish("FishPlain", "b8c2ca", "e6ebee", "plain")),
    ("fish_spiny", lambda: build_fish("FishSpiny", "9a6fd6", "e2d2f5", "spiny")),
    ("rod", build_rod),
]


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    out_dir = os.path.abspath(argv[0] if argv else "assets/models")
    only = set(argv[1:])
    os.makedirs(out_dir, exist_ok=True)
    bpy.context.scene.render.fps = FPS
    for file_name, build in MODELS:
        if only and file_name not in only:
            continue
        clear()
        build()
        export(out_dir, file_name)


if __name__ == "__main__":
    main()
