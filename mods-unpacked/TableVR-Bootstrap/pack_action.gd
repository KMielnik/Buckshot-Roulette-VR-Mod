extends Node3D

# Optional second-hand interaction for the Full style. The side holding
# the box owns the inventory preview. Nothing below consumes a game item.
const DRAW_DISTANCE := .175
const MOUTH := Vector3(0,-.116,-.16)
const OPEN_SECONDS := .14
const LIFT_SECONDS := .185
const CLIP := &"player use cigarettes"
# Compensate for the game's filmic exposure. A mottled surface reads
# through the stepped colour filter without a light or a screen overlay.
const EMBER_SHADER := """
shader_type spatial;
render_mode unshaded;
uniform float heat;
void fragment() {
	vec2 cell = floor(UV * vec2(24.,12.));
	float fleck = fract(sin(dot(cell,vec2(34.84,8.28))) * 715.3);
	float edge = clamp(dot(normalize(NORMAL),VIEW),0.,1.);
	float glow = (0.32 + 0.68 * edge + 0.49 * fleck) * heat;
	ALBEDO = vec3(2.94, .036 + .135*fleck*fleck, .002) * glow;
}
"""
var lid: MeshInstance3D
var stick: MeshInstance3D
var carton: MeshInstance3D
var closed: Transform3D
var tucked: Transform3D
var neutral: Transform3D
var start: Transform3D
var holding: XRController3D
var units := 1.0
var active := false
var opened := false
var opening := 0.0
var drawn := false
var picked := 0.0
var off_armed := false
var trigger_armed := false
var dwell := 0.0
var side := -1
var committed := false
var at_mouth := false
var arrived := false
var smoking := false
var put_away := 0.
var carton_rest: Transform3D
var retreat := Transform3D.IDENTITY
var released := false
var initial_palm := Vector3.ZERO
var ember: MeshInstance3D
var smoke: GPUParticles3D
var clip_time := 0.0
var masks := {}
var actor: AnimationPlayer
var hook_from := Transform3D.IDENTITY
var hook_blend := 0.0

func start_pack(prop: Node3D, source_hand: int) -> void:
	clear()
	lid = prop.display_part("cigarette box_lid")
	stick = prop.display_part("cigarette box_cigarette")
	if not lid or not stick or prop.copies.size() != 3: return
	carton = prop.copies[0]
	carton_rest = carton.transform
	closed = lid.transform
	tucked = stick.transform
	side = source_hand
	units = prop.units
	active = true
	show()

func _flip(grip: Transform3D, close: bool, feedback: Node) -> void:
	if opened: return
	var rotated := neutral.basis.z.dot(grip.basis.z) < .914
	var lifted := grip.origin.y - neutral.origin.y > .108*units
	if close or rotated or lifted:
		opened = true
		feedback.hand_cue(side,&"paper")

# Free-hand grip can open and draw in the same motion. Opening by wrist
# is optional. Reacquiring a tracker with its grip held never draws.
func preview(delta: float, prop: Node3D, hands: Array[XRController3D], other_palm: Vector3,
		eye: Transform3D, rules: RefCounted, feedback: Node) -> bool:
	var other := hands[1-side]
	var box := hands[side]
	var top := prop.to_global(tucked.origin + Vector3.FORWARD*.63)
	var dt := minf(.035,delta)
	var close := false
	var press := false
	if other.get_has_tracking_data():
		var grip := other.get_float(&"grip")
		press = off_armed and grip >= .65
		if grip <= .30: off_armed = true
		elif press: off_armed = false
		close = other_palm.distance_to(top) <= DRAW_DISTANCE*units
	else:
		off_armed = false
	if not arrived:
		arrived = true
		neutral = box.global_transform.orthonormalized()
	_flip(box.global_transform.orthonormalized(),close,feedback)
	if opened:
		opening = minf(1.0,opening + dt/OPEN_SECONDS)
		lid.transform = closed.rotated_local(Vector3.RIGHT,-2.79*smoothstep(0,1,opening))
	if not drawn:
		stick.transform = tucked.translated_local(Vector3.UP*.38*smoothstep(.35,1,opening))
		if close and press:
			drawn = true
			holding = other
			holding.hold_curl = .66
			holding.pinch(true)
			start = stick.global_transform
			initial_palm = other_palm
			feedback.hand_cue(1-side,&"pluck")
			rules.dwell = 0.
			rules.trigger_armed = false
	if not drawn:
		if rules.progress <= 0 and not rules.prompt.begins_with("OR "):
			if opened:
				rules.prompt = "TAKE ONE WITH " + ("LEFT GRIP" if side else "RIGHT GRIP")
			elif other.get_has_tracking_data():
				rules.prompt = "FLICK OPEN OR LIFT TO FACE"
		return false
	# Drawing the single piece changes ownership of the gesture, including
	# cancellation. A relaxed pack hand is now allowed.
	if not other.get_has_tracking_data() or other.get_float(&"grip") <= .30:
		return true
	picked = minf(1.0,picked+dt/LIFT_SECONDS)
	if box.get_float(&"grip") <= .30:
		released = true
		box.hold_curl = -1.
	if released: _put_away(dt,prop)
	var trigger := other.is_button_pressed(&"trigger_click") or other.get_float(&"trigger") >= .78
	var pressed := trigger and trigger_armed
	trigger_armed = not trigger
	var away := other_palm.distance_to(initial_palm) > .052*units
	var face := (eye.affine_inverse() * other_palm)/units
	var near := picked >= 1. and away and face.z < -.05 and face.distance_to(MOUTH) < .147
	dwell = clampf(dwell + dt*(1. if near else -2.),0,.18)
	rules.target = Vector3.INF
	rules.beat = false
	rules.prompt = "LIFT TO YOUR FACE" if not near else "TAKING A DRAG"
	rules.progress = dwell / .18
	rules.ready = dwell >= .18 or (pressed and picked >= 1.)
	rules.confirmed = rules.ready
	return false

func _put_away(delta: float, prop: Node3D) -> void:
	if put_away >= 1.: return
	if put_away == 0.: retreat = prop.global_transform
	put_away = minf(1., put_away+delta/.18)
	var weight := smoothstep(0,1,put_away)
	var frame := Transform3D(retreat.basis.scaled(Vector3.ONE*maxf(.015,1.-weight)), retreat.origin-Vector3.UP*.098*units*weight)
	carton.global_transform = frame * carton_rest
	lid.global_transform = frame * closed.rotated_local(Vector3.RIGHT,-2.79*opening*(1.-weight))
	if put_away >= 1.:
		carton.hide()
		lid.hide()

func _between_fingers() -> Transform3D:
	var grip := holding.global_transform.orthonormalized()
	var out := (-grip.basis.y - grip.basis.z*.26 - grip.basis.x*(-1.32 if side else 1.32)).normalized()
	var span := grip.basis.x.slide(out).normalized()
	var basis_tip := Basis(span,-out,span.cross(-out))
	# Model +Y ends at the filter. Carry it a little beyond the two joints.
	var scalar := units*.048
	return Transform3D(basis_tip.scaled(Vector3.ONE*scalar),holding.finger_gap() + out*.012*units)

func _face_frame(head: XRCamera3D) -> Transform3D:
	var pose := head.global_transform.orthonormalized()
	var tilt := Basis(Vector3.UP,.46 if side else -.46) * Basis(Vector3.RIGHT,1.46)
	return Transform3D((pose.basis * tilt).scaled(Vector3.ONE * units*.046),
		pose * (Vector3(.034 if side == 0 else -.034,-.142,-.131)*units))

func present(head: XRCamera3D) -> void:
	if not active or not stick: return
	if at_mouth:
		var frame := _face_frame(head)
		stick.global_transform = hook_from.interpolate_with(frame,smoothstep(0,1,hook_blend))
	elif drawn and is_instance_valid(holding) and holding.get_has_tracking_data():
		var frame := start.interpolate_with(_between_fingers(),smoothstep(0,1,picked))
		frame.origin.y += sin(PI*picked)*.052*units
		stick.global_transform = frame
	if committed and ember.visible:
		var end := stick.to_global(Vector3(0,-1.548,0))
		ember.global_position = end
		if smoke:
			var yaw := head.global_transform.basis.z
			smoke.global_transform = Transform3D(Basis(Vector3.UP,atan2(yaw.x,yaw.z)+(.49 if side else -.49)),end)

func _release_to_mouth() -> void:
	hook_from = stick.global_transform
	hook_blend = 0.
	at_mouth = true
	if drawn and is_instance_valid(holding):
		holding.pinch(false)
		holding.hold_curl = -1.

# The stock clip still drives its own audio, health and permissions. Hide
# only the duplicate props while the tracked copy is in use, including
# the loose piece that lives beside (not under) the native carton.
func commit(origin: AnimationPlayer, head: XRCamera3D, hands: Array[XRController3D]) -> void:
	actor = origin
	if not actor or not actor.has_animation(CLIP): return
	var holder := actor.get_parent()
	var loose := holder.get_node_or_null("cigarette box pivot parent/cigarette box_cigarette unparented")
	var lighter := holder.get_node_or_null("zippo lighter parent2")
	var source := holder.get_node_or_null("particle_smoke muzzle2") as GPUParticles3D
	if not (loose is MeshInstance3D and lighter is MeshInstance3D and source): return
	committed = true
	_make_effects(source)
	for item in [loose,source,lighter] + lighter.find_children("*","VisualInstance3D",true,false):
		if item is Light3D: continue
		masks[item.get_instance_id()] = item.layers
		item.layers = 0
	present(head)
	if not drawn: _release_to_mouth()
	hands[side].hold_curl = -1. if released else .54

func _make_effects(source: GPUParticles3D) -> void:
	if ember: return
	var tip := SphereMesh.new()
	tip.radius = .005 * units
	tip.height = .010 * units
	tip.radial_segments = 8
	tip.rings = 4
	var coal := ShaderMaterial.new()
	coal.shader = Shader.new()
	coal.shader.code = EMBER_SHADER
	tip.material = coal
	ember = MeshInstance3D.new()
	ember.mesh = tip
	ember.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ember)
	ember.hide()
	if not source.draw_pass_1 or not source.process_material is ParticleProcessMaterial: return
	# A private copy of the owner's material. The original effect drifts
	# along a scene axis. Here the strand rises past the outer cheek.
	var wisps := source.process_material.duplicate() as ParticleProcessMaterial
	wisps.direction = Vector3(0,.8,-1)
	wisps.spread = 27.
	wisps.gravity = Vector3(0,.28,-.16)*units
	wisps.initial_velocity_min = .075*units
	wisps.initial_velocity_max = .23*units
	wisps.scale_min = .04*units
	wisps.scale_max = .115*units
	smoke = GPUParticles3D.new()
	smoke.emitting = false
	var paper: Mesh = source.draw_pass_1.duplicate()
	if paper is QuadMesh and paper.material is StandardMaterial3D:
		var material := paper.material.duplicate() as StandardMaterial3D
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.albedo_color = Color(.69,.66,.57,.20)
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		paper.material = material
	smoke.draw_pass_1 = paper
	smoke.process_material = wisps
	smoke.amount = 29
	smoke.lifetime = .96
	smoke.fixed_fps = 0
	smoke.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	smoke.visibility_aabb = AABB(-Vector3.ONE*units,Vector3.ONE*2.*units)
	add_child(smoke)

func advance(delta: float, session: RefCounted, hands: Array[XRController3D], prop: Node3D, head: XRCamera3D) -> bool:
	session.clock += delta
	if not is_instance_valid(actor) or session.clock > 5.: return true
	if actor.current_animation == CLIP:
		session.started = true
		clip_time = actor.current_animation_position
	elif session.started or session.clock > 1.25:
		return true
	var hand := hands[side]
	if not released and hand.get_has_tracking_data() and hand.get_float(&"grip") > .30:
		prop.follow(hand,delta)
	else: released = true
	if clip_time > .25 or released:
		_put_away(minf(.035,delta),prop)
		hand.hold_curl = -1.
	if not at_mouth and drawn and (not holding.get_has_tracking_data() or holding.get_float(&"grip") <= .30):
		_release_to_mouth()
	hook_blend = minf(1.,hook_blend+minf(.035,delta)/.21)
	ember.visible = clip_time >= 1.59 and clip_time < 2.98
	stick.visible = clip_time < 2.98
	present(head)
	if smoke:
		var burning := clip_time >= 1.66 and clip_time < 2.55
		if smoking != burning:
			smoking = burning
			smoke.emitting = burning
	if ember.visible:
		var glow := 1. + .105*sin(clip_time*17.) + .3*sin((clip_time-1.59)*2.1)
		ember.mesh.material.set_shader_parameter("heat",glow)
	return false

func clear() -> void:
	if is_instance_valid(holding):
		holding.pinch(false)
		holding.hold_curl = -1.
	if is_instance_valid(lid):
		lid.transform = closed
		lid.show()
	if is_instance_valid(carton):
		carton.transform = carton_rest
		carton.show()
	if is_instance_valid(stick):
		stick.transform = tucked
		stick.show()
	if ember: ember.hide()
	if smoke:
		smoke.emitting = false
		# Stop any in-flight particles before a new pack reuses this node.
		if smoke.is_inside_tree() and committed:
			smoke.restart()
			smoke.emitting = false
	for id in masks:
		if not is_instance_id_valid(id): continue
		var original := instance_from_id(id) as VisualInstance3D
		if original != null and original.layers == 0: original.layers = masks[id]
	masks.clear()
	actor = null
	holding = null
	lid = null
	carton = null
	stick = null
	active = false
	committed = false
	at_mouth = false
	arrived = false
	smoking = false
	put_away = 0.
	clip_time = 0.
	picked = 0.
	drawn = false
	opened = false
	opening = 0.
	dwell = 0.
	off_armed = false
	trigger_armed = false
	released = false
	side = -1
	hide()
