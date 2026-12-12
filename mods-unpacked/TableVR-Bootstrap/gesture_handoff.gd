extends RefCounted

# After the dispatcher accepts an action, keep the same tracked visual while
# the native animation catches up. The original actor still runs all tracks.
const TARGETS := {
	"beer": ["player use beer","beer can pivot parent/beer can parent",3.28],
	"burner phone": ["player use burner phone","burner phone/burner phone parent",6.56],
	"cigarettes": ["player use cigarettes","cigarette box pivot parent/cigarette box_parent",.48],
	"expired medicine": ["player use expired pills","expired medicine parent/expired medicine main parent",.55],
	"inverter": ["player use inverter","inverter parent/inverter main parent",2.9],
	"magnifying glass": ["player use magnifier","magnifying glass parent/magnifying glass normal",.42],
	"adrenaline": ["player use adrenaline","adrenaline/adrenaline main parent",.46],
	"handsaw": ["player use handsaw","handsaw parent",2.62]
}
var side := -1
var kind := ""
var actor: AnimationPlayer
var target: Node3D
var masks := {}
var tracked_parts: Array = []
var animated := false
var clock := 0.0
var blend := 0.0
var started := false
var responded := false
var releasing := false
var from: Transform3D

func begin(manager: Node, item: String, hand: int, prop: Node3D) -> void:
	kind = item
	side = hand
	clock = 0
	blend = 0
	started = false
	responded = false
	releasing = false
	target = null
	actor = manager.itemInteraction.animator_playerHands
	if item == "shotgun":
		actor = manager.shotgun.animator_shotgun
		target = prop.source
	elif TARGETS.has(item):
		target = actor.get_parent().get_node_or_null(TARGETS[item][1]) as Node3D
		if target != null:
			var pieces := target.find_children("*","MeshInstance3D",true,false)
			if target is MeshInstance3D: pieces.push_front(target)
			if item in ["burner phone","beer","inverter"]:
				tracked_parts = pieces.filter(func(n): return n.mesh != null and n.layers != 0)
			for mesh in pieces:
				masks[mesh.get_instance_id()] = mesh.layers
				mesh.layers = 0

func on_feedback(cue: StringName) -> void:
	if side >= 0 and kind == "shotgun" and cue in [&"shot",&"dry_fire",&"hit"]:
		responded = true

func advance(delta: float, prop: Node3D, hands: Array[XRController3D]) -> bool:
	clock += delta
	var hand := hands[side]
	if not is_instance_valid(actor) or not hand.get_has_tracking_data() or clock > 9:
		return true
	var down := hand.get_float(&"grip") > .30
	var complete := false
	if kind == "shotgun":
		# Follow the native response, including the player-hit cue. Releasing
		# a grip cannot cancel a choice that the dispatcher already accepted.
		complete = responded or clock > 4.25
	elif TARGETS.has(kind) and is_instance_valid(target):
		var cue: Array = TARGETS[kind]
		if actor.current_animation == cue[0]:
			started = true
			if not tracked_parts.is_empty() and not releasing and target.is_visible_in_tree():
				if not animated:
					prop.use_actor(tracked_parts,target)
					animated = true
				if kind == "inverter":
					prop.actor_offset = prop.dial_angle*(1.0-smoothstep(0,.70,actor.current_animation_position))
				prop.animate(tracked_parts,target)
			complete = actor.current_animation_position >= cue[2] - .19
		elif started or clock > 1.25:
			return true
		# Early release returns a still-active call to the original actor.
		if not down and (started or kind in ["beer","handsaw"]): complete = true
	else:
		complete = clock > .19
	if not releasing and complete:
		releasing = true
		from = prop.global_transform
		hand.set("hold_curl",-1.0)
	if not releasing:
		if kind != "shotgun": prop.follow(hand,delta)
		return false
	blend = minf(1,blend + delta / .19)
	var t := smoothstep(0,1,blend)
	if kind in ["beer","handsaw","handcuffs"] or (kind == "inverter" and actor.current_animation_position >= 2.71) or not is_instance_valid(target):
		var pos := from.origin
		if kind == "handcuffs":
			pos += -hand.get_parent().global_transform.basis.z * prop.units * .30 * t
		else:
			pos.y -= .09 * prop.units * t
		prop.global_transform = Transform3D(from.basis.scaled(Vector3.ONE * maxf(.01,1.0-t)),pos)
		if blend >= 1:
			prop.hide()
			# Wait for the stock visibility track before restoring the mask.
			if kind in ["beer","handsaw"] and is_instance_valid(target):
				return started and not target.is_visible_in_tree()
	else:
		prop.global_transform = from.interpolate_with(target.global_transform,t)
	return blend >= 1

func clear(prop: Node3D, hands: Array[XRController3D]) -> void:
	if side >= 0:
		if is_instance_valid(hands[side]): hands[side].set("hold_curl",-1.0)
		if is_instance_valid(prop): prop.clear()
	# A native pickup may have freed every source mesh by now. Keep
	# instance IDs as keys so no lookup ever hashes a destroyed Node.
	for id in masks:
		if not is_instance_id_valid(id): continue
		var original := instance_from_id(id) as MeshInstance3D
		if original != null and original.layers == 0: original.layers = masks[id]
	masks.clear()
	tracked_parts.clear()
	animated = false
	actor = null
	target = null
	side = -1
	kind = ""
