extends MultiMeshInstance3D

const RECOIL := &"dealer fly away"
# Two depth-tested world batches. Distance, spread and fall are in units
# of the visible head's width. Both eyes see exactly the same motion.
const COUNT := 242
const CLOUDS := 30
const DURATION := .615
const FLUID_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform float age;
uniform float variant;
uniform vec3 down;
varying float value;

void vertex() {
	float id = float(INSTANCE_ID);
	float seed = INSTANCE_CUSTOM.w;
	float t = max(0., age - 0.021 * fract(19.73 * seed));
	float travel = t / (1. + 2.85 * t);
	float life = .31 + .30 * fract(id * .713 + seed);
	float fade = 1. - smoothstep(.40 * life, life, t);
	vec3 velocity = INSTANCE_CUSTOM.xyz;
	velocity.z += .51 * sin(variant + id * .81);
	velocity.y += .44 * cos(variant - id * .58);
	// A broad impact fan with a few longer filaments and a fine outer spray.
	float size = mix(.005,.030,seed*seed);
	float stretch = mix(.028,.432,seed*seed) * (.49+.67*fract(id*.38)) * (1.-.73*smoothstep(.04,.31,t));
	vec3 forward = normalize(velocity + down * 13. * t);
	vec3 side = normalize(cross(forward,vec3(1.,.017,0.)));
	vec3 normal = cross(forward,side);
	float u = VERTEX.y;
	float tear = .7 + .30 * sin(12.*u + id*5.);
	vec3 bend = side * (u*u * .37 * stretch * sin(id * 1.38));
	vec3 section = (side * VERTEX.x + normal * VERTEX.z) * size * tear;
	NORMAL = side * NORMAL.x + normal * NORMAL.z;
	VERTEX = (section + bend + forward * u * stretch) * fade;
	VERTEX += velocity * travel + down * (6.6 * t*t);
	value = .52 + .66 * fract(id * .16 + seed) + .22 * tear;
}
void fragment() {
	// Narrow wet glints. Never use the full white material response from
	// the game's exposure spike, which turns bright red spheres pink.
	float glint = pow(max(dot(normalize(NORMAL),normalize(vec3(-.4,.74,.5))),0.),14.);
	vec3 wine = mix(vec3(.044,.001,.002),vec3(.324,.006,.003),clamp(value-.4,0.,1.));
	ALBEDO = (wine + vec3(.25,.048,.024)*glint) * (1.40 - .55*smoothstep(.08,.27,age));
}
"""

const MIST_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never;
uniform float age;
uniform float variant;
uniform vec3 down;
varying float seed;
varying float density;
float hash(vec2 p) {
	vec3 v = fract(vec3(p.xyx)*vec3(.1031,.103,.0973));
	v += dot(v,v.yzx + 33.33);
	return fract((v.x+v.y)*v.z);
}
float noise(vec2 p) {
	vec2 f = fract(p);
	vec2 i = floor(p);
	f = f*f*(3.-2.*f);
	return mix(mix(hash(i),hash(i+vec2(1.,0.)),f.x),mix(hash(i+vec2(0.,1.)),hash(i+vec2(1.)),f.x),f.y);
}
void vertex() {
	seed = INSTANCE_CUSTOM.w;
	float t = max(.0,age-.02*seed);
	float grow = 1.-exp(-22.*t);
	float travel = t/(1.+5.3*t);
	float angle = seed*29.1 + variant + t*1.14;
	vec3 velocity = INSTANCE_CUSTOM.xyz;
	velocity.y += sin(variant)*.35;
	vec2 p = VERTEX.xy * vec2(.85,1.15) * (.22 + .65*seed) * (.245+grow);
	VERTEX = vec3(.0,p.x*sin(angle)+p.y*cos(angle),p.x*cos(angle)-p.y*sin(angle));
	VERTEX += velocity * travel + down * (1.62 * t*t);
	density = (1.-smoothstep(.080,.22+.181*seed,t)) * (.66+.32*seed);
}
void fragment() {
	vec2 uv = UV - .5;
	vec2 p = uv * 6.7 + seed * 103. + vec2(.76*age,age);
	float n = noise(p)*.49 + noise(p*2.8)*.29 + noise(p*7.9)*.15 + noise(p*23.)*.07;
	float shape = 1.-smoothstep(.06,.5,length(uv) + (.5-n)*.34);
	float ink = smoothstep(.27,.64,n);
	ALBEDO = mix(vec3(.043,.0011,.0013),vec3(.27,.0021,.0029),ink*seed) * (1.31-.7*smoothstep(.10,.29,age));
	ALPHA = density * shape * (.04+.67*ink);
}
"""

var recoil: AnimationPlayer
var plane: MeshInstance3D
var original_layers := 0
var normal_head: MeshInstance3D
var crushed_head: MeshInstance3D
var skeleton: Skeleton3D
var root_bone := -1
var rng := RandomNumberGenerator.new()
var fluid := ShaderMaterial.new()
var mist := ShaderMaterial.new()
var cloud: MultiMeshInstance3D
var elapsed := 0.0
var head_width := 0.0


func mount(scene: Node) -> bool:
	if is_instance_valid(recoil):
		return true
	var gun := scene.get_node_or_null("standalone managers/shotgun shooting")
	var death := scene.get_node_or_null("standalone managers/death manager")
	var dealer := scene.get_node_or_null("standalone managers/dealer intelligence")
	if gun == null or death == null or dealer == null:
		return false
	var overlay := gun.get("mat_splatter") as MeshInstance3D
	var anim := death.get("animator_dealer") as AnimationPlayer
	var head := dealer.get("dealermesh_normal") as MeshInstance3D
	var crushed := dealer.get("dealermesh_crushed") as MeshInstance3D
	if overlay == null or overlay != scene.get_node_or_null("Camera/blood splatter plane") or not overlay.mesh is PlaneMesh:
		return false
	if anim == null or not anim.has_animation(RECOIL) or head == null or head.mesh == null:
		return false
	if crushed == null or crushed.mesh == null or not head.is_ancestor_of(crushed):
		return false
	if not anim.get_parent().is_ancestor_of(head) or head.mesh.get_aabb().size.x <= 0 or crushed.mesh.get_aabb().size.x <= 0:
		return false
	skeleton = head.get_node_or_null(head.skeleton) as Skeleton3D
	if skeleton == null or head.skin == null or head.skin.get_bind_count() < 1:
		return false
	root_bone = skeleton.find_bone(head.skin.get_bind_name(0))
	if root_bone < 0 or skeleton.get_bone_parent(root_bone) != -1:
		return false
	normal_head = head
	crushed_head = crushed
	recoil = anim
	plane = overlay
	original_layers = plane.layers
	# The game can still animate transparency/textures and play the splatter sound.
	plane.layers = 0
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rng.seed = 94913
	fluid.shader = Shader.new()
	fluid.shader.code = FLUID_SHADER
	mist.shader = Shader.new()
	mist.shader.code = MIST_SHADER
	multimesh = _batch(COUNT, _filament())
	var wisp := QuadMesh.new()
	wisp.material = mist
	cloud = MultiMeshInstance3D.new()
	cloud.multimesh = _batch(CLOUDS,wisp)
	cloud.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(cloud)
	custom_aabb = AABB(Vector3(-3,-4,-3),Vector3(6,8,6))
	cloud.custom_aabb = custom_aabb
	hide()
	set_process(false)
	recoil.animation_started.connect(_on_recoil)
	return true


# Small tapered ribbons with four sides. The vertex shader curves each
# section along its own instantaneous velocity. No per-frame mesh uploads.
func _filament() -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_material(fluid)
	var profile := [Vector2(-.91,.013),Vector2(-.33,.25),Vector2(-.07,1.),Vector2(.065,.61),Vector2(.13,.006)]
	for k in range(profile.size()-1):
		for j in 4:
			for n in [0,1,2,2,1,3]:
				var ring: Vector2 = profile[k+(n>>1)]
				var angle: float = PI*.5*(j+(n&1))
				var radial := Vector3(cos(angle),0,sin(angle))
				surface.set_normal(radial)
				surface.add_vertex(radial*ring.y + Vector3.UP*ring.x)
	return surface.commit()


func _batch(count: int, shape: Mesh) -> MultiMesh:
	var group := MultiMesh.new()
	group.transform_format = MultiMesh.TRANSFORM_3D
	group.use_custom_data = true
	group.mesh = shape
	group.instance_count = count
	for i in count:
		var azimuth := rng.randf_range(-PI,PI)
		var radius := rng.randf_range(.8,10.15)
		var depth := rng.randf_range(-2.2,3.8)
		var vel := Vector3(depth,sin(azimuth)*radius*.76+1.05,cos(azimuth)*radius)
		var thickness := rng.randf()
		if shape is QuadMesh:
			vel *= .86
			vel.z *= 1.36
			vel.y += vel.z*.22
			thickness = lerpf(.32,1.,thickness)
		else:
			# Thin, faster satellite streaks around the heavier central mass.
			if i % 4 == 0:
				vel *= 1.39
				thickness *= .50
			elif i % 3 == 0:
				vel *= .8
				vel.z *= 1.3
				vel.y += vel.z*.22
				thickness = lerpf(.5,1.,thickness)
		var base := Vector3(rng.randf_range(-.10,.10),rng.randf_range(-.145,.145),rng.randf_range(-.21,.21))
		group.set_instance_transform(i,Transform3D(Basis.IDENTITY,base))
		group.set_instance_custom_data(i,Color(vel.x,vel.y,vel.z,thickness))
	return group


func _on_recoil(animation: StringName) -> void:
	if animation != RECOIL or not is_instance_valid(normal_head) or not is_instance_valid(crushed_head):
		return
	# Snapshot the visible head before the recoil animation pulls it away.
	# Its local +X faces the table on the audited retail meshes.
	var head := crushed_head if crushed_head.layers != 0 else normal_head
	var bounds := head.mesh.get_aabb()
	var face := bounds.get_center() + bounds.size * Vector3(0.43, 0.10, 0.0)
	var head_frame := head.global_transform
	if head == normal_head:
		# The rigged mesh's vertices include an inverse-bind offset from the armature.
		head_frame = head_frame * skeleton.get_bone_global_pose(root_bone) * head.skin.get_bind_pose(0)
	var frame := head_frame.basis.orthonormalized()
	head_width = head_frame.basis.x.length() * bounds.size.x
	global_transform = Transform3D(frame.scaled(Vector3.ONE * head_width),head_frame * face)
	var variant := rng.randf_range(-PI,PI)
	for material in [fluid,mist]:
		material.set_shader_parameter("down",frame.inverse()*Vector3.DOWN)
		material.set_shader_parameter("variant",variant)
	elapsed = 0.0
	_update_age()
	show()
	set_process(true)
	print("[TableVR] dealer impact ", head.name, " at ", global_position)


func _process(delta: float) -> void:
	elapsed += delta
	if elapsed >= DURATION:
		hide()
		set_process(false)
		return
	_update_age()


func _update_age() -> void:
	fluid.set_shader_parameter("age",elapsed)
	mist.set_shader_parameter("age",elapsed)
	cloud.visible = elapsed < .43


func unmount() -> void:
	if is_instance_valid(recoil) and recoil.animation_started.is_connected(_on_recoil):
		recoil.animation_started.disconnect(_on_recoil)
	if is_instance_valid(plane):
		plane.layers = original_layers
	recoil = null
	plane = null
	normal_head = null
	crushed_head = null
	hide()
	set_process(false)


func _exit_tree() -> void:
	unmount()
