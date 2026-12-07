"""Build the original offline incline guide with Blender 4.3.

blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
  --python experiments/guide_3d/build_incline.py -- assets/models/push_up_incline.glb
"""
import math
from pathlib import Path
import sys

import bpy
from mathutils import Vector

args = sys.argv[sys.argv.index("--") + 1:]
if len(args) not in (1, 2):
    raise SystemExit("Expected output.glb and optionally preview.png")
output = Path(args[0]).resolve()
if output.suffix != ".glb":
    raise ValueError("Expected a .glb output")

bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene
FPS, LAST = 24, 61
scene.render.fps = FPS
scene.frame_start, scene.frame_end = 1, LAST


def material(name, rgb, metal=0.0, roughness=0.48):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*rgb, 1)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*rgb, 1)
    bsdf.inputs["Metallic"].default_value = metal
    bsdf.inputs["Roughness"].default_value = roughness
    return mat


lime = material("Citrus | torso", (0.52, 0.83, 0.075), 0.08)
lavender = material("Ultraviolet | arms", (0.27, 0.115, 0.58), 0.12)
dark = material("Graphite | lower body", (0.043, 0.056, 0.10), 0.14)
sand = material("Porcelain | face and hands", (0.62, 0.49, 0.37))
pad = material("Violet | stable bench", (0.093, 0.055, 0.19), 0.15)
worktop = material("Slate | contact surface", (0.21, 0.16, 0.34), 0.08)
floor_mat = material("Floor | dark stage", (0.035, 0.041, 0.073), 0.12)


def primitive(name, mat, kind="orb", location=(0, 0, 0), scale=(1, 1, 1)):
    if kind == "orb":
        bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10)
    else:
        bpy.ops.mesh.primitive_cube_add()
    ob = bpy.context.object
    ob.name = name
    ob.data.materials.append(mat)
    ob.location = location
    ob.scale = scale
    if kind == "orb":
        for face in ob.data.polygons:
            face.use_smooth = True
    else:
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        if kind == "bevel":
            bevel = ob.modifiers.new("Soft manufactured edges", 'BEVEL')
            bevel.width = 0.018
            bevel.segments = 3
            bpy.ops.object.modifier_apply(modifier=bevel.name)
    return ob


def link(ob, a, b, rx, ry=None):
    direction = b - a
    ob.location = (a + b) * 0.5
    ob.rotation_mode = "QUATERNION"
    rotation = direction.to_track_quat("Z", "Y")
    if ob.rotation_quaternion.dot(rotation) < 0:
        rotation.negate()
    ob.rotation_quaternion = rotation
    ob.scale = (rx, rx if ry is None else ry, direction.length * 0.5 + 0.025)


# Coordinates are pedagogical model units, not anthropometric requirements.
TOP = 0.49
primitive("Stable platform | surface", worktop, "bevel",
          (1.69, 0, TOP - 0.043), (0.32, 0.41, 0.043))
for x in (1.50, 1.87):
    primitive(f"Stable platform | leg {x}", pad, "bevel",
              (x, 0, 0.202), (0.075, 0.37, 0.202))
primitive("Anti-slip base", dark, "bevel", (1.69, 0, 0.025), (0.315, 0.40, 0.025))
primitive("Ground", floor_mat, "bevel", (0.90, 0, -0.028), (1.18, 0.60, 0.028))

parts = {name: primitive(name, mat) for name, mat in [
    ("Torso", lime), ("Waist", dark), ("Pelvis", dark),
    ("Neck", sand), ("Head", sand), ("Visor", dark),
]}
animated = list(parts.values())
arms, legs = {}, {}
for sign, side in ((-1, "L"), (1, "R")):
    # These geometry-bearing objects never receive animation channels.
    primitive("Palm_" + side, sand, location=(1.53, sign * .235, TOP+.030),
              scale=(.082, .052, .030))
    primitive("Shoe_" + side, dark, location=(.14, sign * .120, .045),
              scale=(.13, .055, .045))
    arms[sign] = tuple(primitive(f"{name}_{side}", mat) for name, mat in [
        ("Upper_arm", lavender), ("Forearm", lavender),
        ("Elbow", lavender), ("Shoulder", lime),
    ])
    legs[sign] = tuple(primitive(f"{name}_{side}", dark) for name in [
        "Thigh", "Shin", "Knee",
    ])
    animated.extend((*arms[sign], *legs[sign]))


def elbow_for(shoulder, wrist, sign):
    upper, fore = .285, .269
    ray = wrist - shoulder
    d = ray.length
    if not abs(upper - fore) < d < upper + fore:
        raise ValueError(f"Shoulder-to-wrist distance outside reach: {d}")
    ray.normalize()
    bend = Vector((-.88, sign * .55, 0.10))
    bend = (bend - ray * bend.dot(ray)).normalized()
    along = (upper**2 - fore**2 + d*d) / (2*d)
    elbow = shoulder + along*ray + math.sqrt(upper**2 - along**2)*bend
    assert abs((elbow - shoulder).length - upper) < 1e-6
    assert abs((wrist - elbow).length - fore) < 1e-6
    return elbow


for frame in range(1, LAST + 1):
    depth = .5 - .5 * math.cos(2 * math.pi * (frame - 1)/(LAST - 1))
    heel_axis = Vector((.17, 0, .12))
    dz = .88 - .225 * depth
    span = 1.42
    shoulder = heel_axis + Vector((math.sqrt(span**2 - dz**2), 0, dz))
    direction = (shoulder - heel_axis).normalized()
    hip = heel_axis.lerp(shoulder, .62)
    head = shoulder + direction * .23 + Vector((0, 0, .02))
    link(parts["Torso"], hip + direction*.10, shoulder, .160, .184)
    link(parts["Waist"], hip - direction*.03, hip + direction*.17, .111, .133)
    parts["Pelvis"].location, parts["Pelvis"].scale = hip, (.134, .151, .117)
    link(parts["Neck"], shoulder, head, .057)
    parts["Head"].location, parts["Head"].scale = head, (.109, .088, .104)
    parts["Visor"].location = head + Vector((.070, 0, -.019))
    parts["Visor"].scale = (.055, .087, .041)
    for sign in (-1, 1):
        s = shoulder + Vector((0, sign*.163, 0))
        w = Vector((1.49, sign*.235, TOP+.047))
        e = elbow_for(s, w, sign)
        upper, lower, joint, cap = arms[sign]
        link(upper, s, e, .062)
        link(lower, e, w, .052)
        joint.location, joint.scale = e, (.057,)*3
        cap.location, cap.scale = s, (.081,)*3
        h = hip + Vector((0, sign*.105, 0))
        ankle = heel_axis + Vector((0, sign*.120, 0))
        k = h.lerp(ankle, .51) + Vector((0, 0, .017))
        thigh, shin, knee = legs[sign]
        link(thigh, h, k, .086)
        link(shin, k, ankle, .066)
        knee.location, knee.scale = k, (.071,)*3
    for ob in animated:
        for attr in ("location", "rotation_quaternion", "scale"):
            if attr == "rotation_quaternion" and ob.rotation_mode != "QUATERNION":
                continue
            ob.keyframe_insert(data_path=attr, frame=frame)

scene.frame_set(1)
output.parent.mkdir(parents=True, exist_ok=True)
bpy.ops.export_scene.gltf(
    filepath=str(output),
    export_format="GLB",
    export_animation_mode="ACTIVE_ACTIONS",
    export_nla_strips_merged_animation_name="InclinePushUp",
    export_frame_range=True,
    export_force_sampling=True,
    export_rest_position_armature=False,
    export_yup=True,
    export_cameras=False,
    export_lights=False,
)

if len(args) == 2:
    # Preview-only lights and camera are added after the GLB export.
    def look_at(ob, position, target):
        ob.location = position
        ob.rotation_euler = (Vector(target)-ob.location).to_track_quat("-Z", "Y").to_euler()

    bpy.ops.object.camera_add()
    scene.camera = bpy.context.object
    look_at(scene.camera, (2.65,-4.0,2.55), (.96,0,.47))
    scene.camera.data.type = "ORTHO"
    scene.camera.data.ortho_scale = 2.75
    for pos, energy, size in [((0,-3,4), 450, 4), ((2.3,1.1,3), 520, 3)]:
        bpy.ops.object.light_add(type="AREA")
        light = bpy.context.object
        look_at(light, pos, (.92,0,.45))
        light.data.energy = energy
        light.data.shape = "DISK"
        light.data.size = size
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 12
    scene.cycles.use_denoising = False
    scene.render.resolution_x, scene.render.resolution_y = 720, 480
    scene.render.resolution_percentage = 100
    scene.render.threads_mode, scene.render.threads = "FIXED", 2
    scene.render.image_settings.file_format = "PNG"
    scene.render.filepath = str(Path(args[1]).resolve())
    scene.frame_set(31)
    bpy.ops.render.render(write_still=True)
