extends RefCounted

# Every test below is performed in metres. Only a completed gesture requests
# an existing game action. No outcomes, rounds or inventory live here.
const LABELS := {
	"beer":"BEER", "handsaw":"HANDSAW", "handcuffs":"HANDCUFFS",
	"magnifying glass":"MAGNIFYING GLASS", "burner phone":"BURNER PHONE",
	"cigarettes":"CIGARETTES", "expired medicine":"EXPIRED MEDICINE",
	"adrenaline":"ADRENALINE", "inverter":"INVERTER", "shotgun":"SHOTGUN"
}
const PROMPTS := {
	"beer":"LIFT AND TILT TO SIP",
	"handsaw":"SWIPE ACROSS AND BACK",
	"magnifying glass":"HOLD OVER THE RING",
	"handcuffs":"OFFER ACROSS THE TABLE",
	"burner phone":"LIFT BESIDE YOUR EAR",
	"cigarettes":"LIFT TO YOUR FACE",
	"expired medicine":"TURN THE PACK FACE DOWN",
	"adrenaline":"TOUCH THE OTHER WRIST",
	"inverter":"TWIST WRIST OR GRIP THE DIAL",
	"shotgun":"CHOOSE DEALER OR YOU"
}
var label := ""
var prompt := ""
var choice := ""
var confirmed := false
var progress := 0.0
var ready := false
var beat := false
var trigger_armed := false
var dwell := 0.0
var last := Vector3.ZERO
var stroke := 0.0
var phase := 0
var start_up := Vector3.UP
var start_origin := Vector3.ZERO
var target := Vector3.INF
var elapsed := 0.0
var lifted := false

func begin(kind: String, pose: Transform3D, palm: Vector3) -> void:
	label = LABELS[kind]
	prompt = PROMPTS[kind]
	choice = ""
	confirmed = false
	progress = 0.0
	ready = false
	beat = false
	trigger_armed = false
	dwell = 0.0
	elapsed = 0.0
	stroke = 0.0
	phase = 0
	target = Vector3.INF
	lifted = false
	# Measure from the initial grasp, including a fast lift while a distant
	# object is easing into the hand. Dwell starts only once it has arrived.
	start_up = -pose.basis.x if kind == "inverter" else pose.basis.y
	start_origin = palm
	last = palm

func step(kind: String, pose: Transform3D, palm: Vector3, eye: Transform3D, other: Vector3, desk: Transform3D, trigger: bool, delta: float) -> void:
	var dt := minf(.035,delta)
	var hand_up := -pose.basis.x if kind == "inverter" else pose.basis.y
	if elapsed == 0: last = palm
	elapsed += dt
	var fresh := trigger and trigger_armed
	trigger_armed = not trigger
	var near_face := eye.affine_inverse() * palm
	var local := desk.affine_inverse() * palm
	var lifted_by := palm.y - start_origin.y
	lifted = lifted or lifted_by > .055 or palm.distance_to(start_origin) > .12
	var valid := false
	var duration := .20
	var turn := acos(clampf(start_up.dot(hand_up),-1.,1.))
	beat = false
	target = Vector3.INF
	prompt = PROMPTS[kind]
	label = LABELS[kind]
	match kind:
		"shotgun":
			_decision(pose, palm, eye, desk, fresh, dt)
			return
		"beer":
			# The top of the held can is 8 cm from the grasp point.
			var rim := eye.affine_inverse() * (palm + pose.basis.y * .08)
			var near := rim.distance_to(Vector3(0,-.10,-.10)) < .157 and near_face.z < -.043
			valid = lifted and near and pose.basis.y.dot(Vector3.UP) < .75
			if near and not valid: prompt = "TIP THE CAN"
			if valid: prompt = "TAKING A SIP"
			duration = .24
		"burner phone":
			var ear := Vector3(.14 if near_face.x >= 0 else -.14,-.045,.0)
			valid = lifted and absf(near_face.x) >= .07 and near_face.distance_to(ear) < .177
			if valid: prompt = "CONNECTING"
			duration = .22
		"magnifying glass":
			target = desk * Vector3(0,-.413,-.525)
			valid = palm.distance_to(target) < .172 and elapsed > .16
			if valid: prompt = "INSPECTING"
			duration = .34
		"handsaw":
			target = desk * Vector3(0,-.403,-.522)
			_swipe(palm,desk)
			if elapsed >= .40 and fresh: confirmed = true
			if elapsed > 2.5 and fmod(elapsed,4.0) > 2.5: prompt = "OR PRESS TRIGGER TO USE"
			return
		"handcuffs":
			target = desk * Vector3(0,-.265,-.565)
			valid = absf(local.x) < .24 and local.z < -.49 and absf(local.y + .265) < .157 and (start_origin - palm).dot(desk.basis.z) > .06
			duration = .22
		"cigarettes":
			valid = lifted and near_face.distance_to(Vector3(0,-.115,-.135)) < .15 and near_face.z < -.065
		"expired medicine":
			valid = lifted and pose.basis.y.dot(Vector3.DOWN) > .48 and turn > .5
		"inverter":
			valid = turn > 1.36 and palm.distance_to(start_origin) > .04
			duration = .16
		"adrenaline":
			if other.is_finite(): target = other
			valid = lifted and other.is_finite() and palm.distance_to(other) < .124
			if not other.is_finite(): prompt = "BRING BOTH HANDS INTO VIEW"
	# One deliberate, fresh trigger press can substitute for travel for a
	# seated player. The game decision above always needs a chosen target.
	if elapsed > 2.5 and not valid and fmod(elapsed,4.0) > 2.5: prompt = "OR PRESS TRIGGER TO USE"
	dwell = minf(duration,dwell + dt) if valid else maxf(0,dwell - 2*dt)
	progress = dwell / duration
	ready = progress >= 1 or (fresh and elapsed > .40)
	confirmed = ready
	last = palm

func _swipe(palm: Vector3, desk: Transform3D) -> void:
	var delta := palm - last
	last = palm
	if palm.distance_to(target) > .205 or delta.length() > .105:
		if palm.distance_to(target) > .28:
			phase = 0
			stroke = 0
			progress = 0
		return
	var dx := delta.dot(desk.basis.x)
	if phase == 0:
		stroke += dx
		progress = .50 * minf(1,absf(stroke) / .083)
		if absf(stroke) >= .083:
			phase = 1 if stroke > 0 else -1
			beat = true
			stroke = 0
	else:
		prompt = "SWIPE BACK"
		stroke = maxf(0,stroke - dx * phase)
		progress = .5 + .50 * minf(1,stroke / .083)
		if stroke >= .083:
			beat = true
			ready = true
			confirmed = true

# The YOU choice is relative to the viewer's seat. Looking down at the
# card must not drag that choice away from the hands. Leave a neutral
# area and use different acquisition/release thresholds near its edge.
static func personal_choice(palm: Vector3, direction: Vector3, eye: Vector3, keep: bool) -> bool:
	var relative := eye + Vector3.DOWN * .15 - palm
	if relative.length() < .095: return false
	return direction.dot(relative.normalized()) > (.57 if keep else .70)

func _decision(pose: Transform3D, palm: Vector3, eye: Transform3D, desk: Transform3D, fresh: bool, dt: float) -> void:
	var dealer := desk * Vector3(0,-.04,-1.96)
	var aim := pose.basis.y
	var next := ""
	confirmed = false
	if aim.dot(palm.direction_to(dealer)) > (.77 if choice == "text dealer" else .85):
		next = "text dealer"
	elif personal_choice(palm,aim,eye.origin,choice == "text you"):
		next = "text you"
	if next != choice:
		ready = false
		choice = next
		dwell = 0.0
	if not choice.is_empty():
		dwell += dt
		label = "DEALER" if choice == "text dealer" else "YOU"
		prompt = "TRIGGER TO CONFIRM"
		var was_ready := ready
		progress = minf(1,dwell / (.09 if choice == "text dealer" else .125))
		ready = progress >= 1
		beat = ready and not was_ready
		confirmed = fresh and ready and was_ready
	else:
		progress = 0
		ready = false
