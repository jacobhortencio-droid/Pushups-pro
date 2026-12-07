"""Build the original incline, wall or knee guide with Blender 4.3.

blender -b --factory-startup --disable-autoexec --python-exit-code 1 \
  --python experiments/guide_3d/build_incline.py -- assets/models/push_up_incline.glb
"""
import math
from pathlib import Path
import sys

import bpy
from mathutils import Quaternion, Vector

args = sys.argv[sys.argv.index("--") + 1:]
is_wall = "--wall" in args
if is_wall:
    args.remove("--wall")
is_knees = "--knees" in args
if is_knees:
    args.remove("--knees")
if (is_wall and is_knees) or len(args) not in (1, 2):
    raise SystemExit("Expected [--wall | --knees] output.glb [preview.png]")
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


lime = material("Citrus | training jersey", (0.33, 0.63, 0.035), roughness=.72)
seam = material("Pale lime | jersey trim", (0.60, 0.83, 0.17), roughness=.78)
dark = material("Graphite | shorts", (0.037, 0.047, 0.084), roughness=.81)
skin = material("Warm umber | skin", (0.48, 0.245, 0.139), roughness=.60)
skin_shadow = material("Warm umber | facial detail", (0.24, 0.089, 0.055))
hair = material("Espresso | cropped hair", (0.027, 0.014, 0.011), roughness=.70)
sole = material("Slate rubber | sole", (0.17, 0.19, 0.24), roughness=.81)
pad = material("Violet | stable bench", (0.093, 0.055, 0.19), 0.15)
worktop = material("Slate | contact surface", (0.21, 0.16, 0.34), 0.08)
floor_mat = material("Floor | dark stage", (0.035, 0.041, 0.073), 0.12)

# Each material shares its unit mesh. Add detail without duplicating geometry
# for every arm, hand or shoe, and retain standard glTF materials.
orbs = {}


def primitive(name, mat, kind="orb", location=(0, 0, 0), scale=(1, 1, 1)):
    if kind == "orb" and mat.name in orbs:
        ob = bpy.data.objects.new(name, orbs[mat.name])
        scene.collection.objects.link(ob)
        ob.location, ob.scale = location, scale
        return ob
    if kind == "orb":
        bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=12)
    else:
        bpy.ops.mesh.primitive_cube_add()
    ob = bpy.context.object
    ob.name = name
    ob.data.materials.append(mat)
    ob.location = location
    ob.scale = scale
    if kind == "orb":
        orbs[mat.name] = ob.data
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


def create_head():
    anchor = bpy.data.objects.new("Head", None)
    scene.collection.objects.link(anchor)
    anchor.rotation_mode = "QUATERNION"

    def detail(name, mat, position, scale):
        ob = primitive(name, mat, location=position, scale=scale)
        ob.parent = anchor
        return ob

    face = detail("Face | head and jaw", skin, (0, 0, 0), (1, 1, 1))
    face.data = face.data.copy()
    for vertex in face.data.vertices:
        x, y, z = vertex.co
        lower = max(0.0, -z)
        # Narrow the jaw, flatten the face slightly, and keep a distinct chin.
        vertex.co.x = x*.095 + .020*lower + .009*max(0.0, x)
        vertex.co.y = y*.076*(1-.25*lower)
        vertex.co.z = z*.114
    detail("Nose", skin, (.097, 0, -.013), (.020, .018, .023))
    detail("Lower mouth", skin_shadow, (.093, 0, -.048), (.003, .020, .003))
    for sign in (-1, 1):
        detail("Ear", skin, (-.015, sign*.074, -.016), (.017, .013, .026))
        detail("Eye contour", skin_shadow, (.087, sign*.039, .009),
               (.004, .015, .003))
        detail("Brow", hair, (.090, sign*.039, .023), (.004, .015, .003))

    # Close-cropped cap: drape a hairline over the scalp rather than using a
    # second sphere, which would produce a helmet-like ridge at the temple.
    segments, rings = 28, 10
    vertices = [(0, 0, .118)]
    for r in range(1, rings+1):
        for j in range(segments):
            a = 2*math.pi*j/segments
            cutoff = 1.51 - .54*math.cos(a)
            polar = cutoff*r/rings
            vertices.append((.103*math.sin(polar)*math.cos(a)-.006,
                             .081*math.sin(polar)*math.sin(a),
                             .119*math.cos(polar)))
    faces = [(0, 1+j, 1+(j+1)%segments) for j in range(segments)]
    for r in range(rings-1):
        for j in range(segments):
            u = 1+r*segments+j
            v = 1+r*segments+(j+1)%segments
            faces.append((u, u+segments, v+segments, v))
    cap_mesh = bpy.data.meshes.new("Cropped hair surface")
    cap_mesh.from_pydata(vertices, [], faces)
    cap_mesh.update()
    for face in cap_mesh.polygons:
        face.use_smooth = True
    cap_mesh.materials.append(hair)
    cap = bpy.data.objects.new("Cropped hair", cap_mesh)
    scene.collection.objects.link(cap)
    cap.parent = anchor
    return anchor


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
TOP = .49
if is_knees:
    primitive("Ground", floor_mat, "bevel", (.66, 0, -.028), (.99, .60, .028))
    primitive("Knee mat", pad, "bevel", (.37, 0, .010), (.23, .32, .010))
elif is_wall:
    primitive("Vertical support", worktop, "bevel",
              (1.20, 0, .89), (.06,.52,.89))
    primitive("Ground", floor_mat, "bevel", (.61, 0, -.028), (.72,.59,.028))
else:
    primitive("Stable platform | surface", worktop, "bevel",
              (1.69, 0, TOP - 0.043), (0.32, 0.41, 0.043))
    for x in (1.50, 1.87):
        primitive(f"Stable platform | leg {x}", pad, "bevel",
                  (x, 0, 0.202), (0.075, 0.37, 0.202))
    primitive("Anti-slip base", dark, "bevel", (1.69, 0, 0.025), (0.315, 0.40, 0.025))
    primitive("Ground", floor_mat, "bevel", (0.90, 0, -0.028), (1.18, 0.60, 0.028))

parts = {name: primitive(name, mat) for name, mat in [
    ("Torso", lime), ("Waist", lime), ("Pelvis", dark), ("Neck", skin),
]}
parts["Head"] = create_head()
torso = parts["Torso"]
torso.data = torso.data.copy()
for vertex in torso.data.vertices:
    # Fill out the shoulder/waist silhouette instead of a spherical torso.
    x, y, z = vertex.co
    shape = 1 + .14*abs(z) + .20*z
    vertex.co = (x*shape, y*shape, z)
animated = list(parts.values())
arms, legs = {}, {}
for sign, side in ((-1, "L"), (1, "R")):
    # Geometry-bearing contact points do not receive animation channels.
    y = sign*.235
    if is_knees:
        primitive("Palm_" + side, skin, location=(1.175, y, .030),
                  scale=(.072, .044, .030))
        for digit, dy in enumerate((-.030, -.010, .010, .030)):
            reach = (.039, .051, .048, .038)[digit]
            primitive("Finger", skin, location=(1.222, y+dy, .015),
                      scale=(reach, .011, .015))
        primitive("Thumb", skin, location=(1.177, y-sign*.040, .018),
                  scale=(.036, .014, .018))
        sy = sign*.120
        primitive("Shoe_" + side, dark, location=(-.125, sy, .115),
                  scale=(.116, .055, .043))
        primitive("Shoe sole", sole, location=(-.132, sy, .086),
                  scale=(.116, .060, .014))
    elif is_wall:
        primitive("Palm_" + side, skin, location=(1.110,y,1.26),
                  scale=(.030,.044,.072))
        for digit, dy in enumerate((-.030,-.010,.010,.030)):
            reach = (.039,.051,.048,.038)[digit]
            primitive("Finger", skin, location=(1.125,y+dy,1.315),
                      scale=(.015,.011,reach))
        primitive("Thumb", skin, location=(1.122,y-sign*.04,1.26),
                  scale=(.018,.014,.036))
        shoe_y = sign*.120
        primitive("Shoe_" + side, dark, location=(.132,shoe_y,.045),
                  scale=(.13,.055,.045))
        primitive("Shoe sole", sole, location=(.136,shoe_y,.015),
                  scale=(.137,.059,.015))
        primitive("Shoe laces", seam, location=(.199,shoe_y,.075),
                  scale=(.048,.033,.012))
    else:
        primitive("Palm_" + side, skin, location=(1.53, y, TOP+.030),
                  scale=(.072, .044, .030))
        for digit, dy in enumerate((-.030, -.010, .010, .030)):
            reach = (.039, .051, .048, .038)[digit]
            primitive("Finger", skin, location=(1.577, y+dy, TOP+.015),
                      scale=(reach, .011, .015))
        primitive("Thumb", skin, location=(1.532, y-sign*.040, TOP+.018),
                  scale=(.036, .014, .018))
        shoe_y = sign*.120
        primitive("Shoe_" + side, dark, location=(.14, shoe_y, .045),
                  scale=(.13, .055, .045))
        primitive("Shoe sole", sole, location=(.143, shoe_y, .015),
                  scale=(.137,.059,.015))
        primitive("Shoe laces", seam, location=(.199, shoe_y, .075),
                  scale=(.048,.033,.012))

    arms[sign] = tuple(primitive(f"{name}_{side}", mat) for name, mat in [
        ("Upper_arm", skin), ("Forearm", skin),
        ("Elbow", skin), ("Short sleeve", lime), ("Sleeve trim", seam),
    ])
    legs[sign] = tuple(primitive(f"{name}_{side}", mat) for name, mat in [
        ("Thigh", skin), ("Shorts leg", dark), ("Calf", skin),
        ("Knee", skin), ("Sock", sole),
    ])
    # For the kneeling variant the calf, knee and sock are fixed in space.
    moving_leg = legs[sign][:2] if is_knees else legs[sign]
    animated.extend((*arms[sign], *moving_leg))


def elbow_for(shoulder, wrist, sign):
    upper, fore = .285, .269
    ray = wrist - shoulder
    d = ray.length
    if not abs(upper - fore) < d < upper + fore:
        raise ValueError(f"Shoulder-to-wrist distance outside reach: {d}")
    ray.normalize()
    bend = Vector((-.04, sign*.36, -.95) if is_wall
                  else (-.88, sign*.55, .10))
    bend = (bend - ray * bend.dot(ray)).normalized()
    along = (upper**2 - fore**2 + d*d) / (2*d)
    elbow = shoulder + along*ray + math.sqrt(upper**2 - along**2)*bend
    assert abs((elbow - shoulder).length - upper) < 1e-6
    assert abs((wrist - elbow).length - fore) < 1e-6
    return elbow


for frame in range(1, LAST + 1):
    depth = .5 - .5 * math.cos(2 * math.pi * (frame - 1)/(LAST - 1))
    if is_knees:
        heel_axis = Vector((.37, 0, .076))
        dz = .498 - .245*depth
        span = .84
        shoulder = heel_axis + Vector((math.sqrt(span**2 - dz**2), 0, dz))
    elif is_wall:
        heel_axis = Vector((.09, 0, .09))
        sx = .56 + .22*depth
        span = 1.42
        shoulder = Vector((sx, 0, heel_axis.z+math.sqrt(span**2-(sx-heel_axis.x)**2)))
    else:
        heel_axis = Vector((.17, 0, .12))
        dz = .88 - .225 * depth
        span = 1.42
        shoulder = heel_axis + Vector((math.sqrt(span**2 - dz**2), 0, dz))

    direction = (shoulder - heel_axis).normalized()
    hip = heel_axis.lerp(shoulder, .425 if is_knees else .62)
    head = shoulder + direction*.205 + Vector((.018, 0, .024))
    link(parts["Torso"], hip + direction*.045, shoulder + direction*.025,
         .123, .153)
    link(parts["Waist"], hip - direction*.035, hip + direction*.12, .091, .126)
    parts["Pelvis"].location, parts["Pelvis"].scale = hip, (.127, .141, .095)
    link(parts["Neck"], shoulder + direction*.02,
         head - Vector((.035, 0, .008)), .052)
    parts["Head"].location = head
    parts["Head"].rotation_quaternion = Quaternion(
        (0, 1, 0), .12 - depth*.02 if is_wall else .42 - depth*.12)
    for sign in (-1, 1):
        shoulder_joint = shoulder + Vector((0, sign*.163, 0))
        wrist = Vector((1.135, sign*.235, .047) if is_knees
                       else (1.07, sign*.235, 1.24) if is_wall
                       else (1.49, sign*.235, TOP+.047))
        elbow = elbow_for(shoulder_joint, wrist, sign)
        upper, lower, joint, sleeve, trim = arms[sign]
        link(upper, shoulder_joint, elbow, .049)
        link(lower, elbow, wrist, .041)
        joint.location, joint.scale = elbow, (.045,)*3
        link(sleeve, shoulder_joint, shoulder_joint.lerp(elbow, .50), .072)
        link(trim, shoulder_joint.lerp(elbow,.47),
             shoulder_joint.lerp(elbow,.52), .067)
        leg_start = hip + Vector((0, sign*.097, 0))
        ankle = heel_axis + Vector((0, sign*.120, 0))
        knee_position = leg_start.lerp(ankle, .51) + Vector((0, 0, .017))
        if is_knees:
            ankle = Vector((-.048, sign*.12, .12))
            knee_position = heel_axis + Vector((0, sign*.137, 0))
        thigh, shorts, shin, knee, sock = legs[sign]
        link(thigh, leg_start, knee_position, .066)
        link(shorts, leg_start, leg_start.lerp(knee_position,.65), .083)
        link(shin, knee_position, ankle, .053)
        knee.location, knee.scale = knee_position, (.056,)*3
        link(sock, ankle, ankle.lerp(knee_position,.22), .046)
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
    export_nla_strips_merged_animation_name=("KneePushUp" if is_knees
                                             else "WallPushUp" if is_wall
                                             else "InclinePushUp"),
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
    target = (.66, 0, .35) if is_knees else (.66, 0, .88) if is_wall else (.96, 0, .47)
    look_at(scene.camera, (-1.4, -4.1, 2.1) if is_wall else (2.65, -4, 2.55), target)
    scene.camera.data.type = "ORTHO"
    scene.camera.data.ortho_scale = 3.45 if is_wall else 2.75
    for pos, energy, size in [((0,-3,4), 450, 4), ((2.3,1.1,3), 520, 3)]:
        bpy.ops.object.light_add(type="AREA")
        light = bpy.context.object
        look_at(light, pos, target)
        light.data.energy = energy
        light.data.shape = "DISK"
        light.data.size = size
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 24
    scene.cycles.use_denoising = False
    scene.render.resolution_x, scene.render.resolution_y = 720, 480
    scene.render.resolution_percentage = 100
    scene.render.threads_mode, scene.render.threads = "FIXED", 2
    scene.render.image_settings.file_format = "PNG"
    scene.render.filepath = str(Path(args[1]).resolve())
    scene.frame_set(31)
    bpy.ops.render.render(write_still=True)
