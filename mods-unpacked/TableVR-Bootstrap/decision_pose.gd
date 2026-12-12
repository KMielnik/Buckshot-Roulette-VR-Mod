extends RefCounted

# A two-controller frame survives a full turn even when the primary
# wrist continues to face forward. Head and tracker nodes stay live.
const SWAY_METRES := .016
const SWAY_ANGLE := .035
var supported := false
var previous := Basis.IDENTITY
var locked := false
var anchor := Transform3D.IDENTITY
var origin := Vector3.ZERO
var grips: Array[Transform3D] = []
var primary := -1
var secondary := -1

func can_join(axis: Vector3, offset: Vector3, palm: Vector3, viewer: Vector3) -> bool:
	var distance := offset.length()
	if distance < .095 or distance > .52: return false
	if offset.dot(axis) > .085 and offset.slide(axis).length() < .145: return true
	# Allow selecting YOU with the second hand already on the near side.
	var here := viewer + Vector3.DOWN * .15
	return offset.normalized().dot(palm.direction_to(here)) > .62 and (
		palm.distance_to(here) - (palm + offset).distance_to(here) > .07)

func orient(frame: Transform3D, pivot: Vector3, offset: Vector3) -> Transform3D:
	var base := frame.basis.orthonormalized()
	if not supported:
		previous = base
		supported = true
	# Near-coincident controllers have no reliable direction. Hold the
	# previous frame until the hands separate. Transport roll continuously
	# instead of deriving it from a cross product with the first wrist.
	if offset.length_squared() >= .075 * .075:
		var direction := offset.normalized()
		var up := previous.z
		if previous.y.dot(direction) > -.999:
			up = Quaternion(previous.y,direction) * up
		up = up.slide(direction).normalized()
		previous = Basis(direction.cross(up),direction,up)
	var turn := previous * base.transposed()
	return Transform3D(turn * frame.basis,pivot + turn * (frame.origin - pivot))

func capture(prop: Node3D, hands: Array[XRController3D], side: int) -> void:
	primary = side
	secondary = 1-side if supported else -1
	grips.assign([hands[0].global_transform,hands[1].global_transform])
	anchor = prop.global_transform
	origin = prop.contact
	locked = true

# Apply a small bounded delta to the whole confirmed pose. Even a fast
# wrist turn or letting go cannot change the confirmed game choice.
func present(prop: Node3D, hands: Array[XRController3D], release: float) -> void:
	var hand := hands[primary]
	var held := grips[primary]
	var raw := hand.global_transform
	var delta := (raw.origin-held.origin) * .10
	delta = delta.limit_length(SWAY_METRES * prop.units)
	var difference := raw.basis.orthonormalized() * held.basis.orthonormalized().transposed()
	var rotation := difference.get_rotation_quaternion()
	if rotation.w < 0: rotation = -rotation
	var angle := rotation.get_angle()
	var tilt := Basis(Quaternion.IDENTITY.slerp(rotation,minf(.085,SWAY_ANGLE/maxf(angle,.00001))))
	var movement := Transform3D(tilt,origin + delta - tilt * origin)
	if release <= 0.0:
		prop.global_transform = movement * anchor
		prop.contact = origin + delta
	for i in [primary,secondary]:
		if i < 0: continue
		var glove := hands[i]
		if i == secondary and (not glove.get_has_tracking_data() or glove.get_float(&"grip") <= .30):
			glove.release_display()
			secondary = -1
			continue
		var frame: Transform3D = movement * grips[i]
		glove.pose_display(frame.interpolate_with(glove.global_transform,release))

func reset(hands: Array[XRController3D]) -> void:
	if locked:
		for i in [primary,secondary]:
			if i >= 0 and is_instance_valid(hands[i]): hands[i].release_display()
	grips.clear()
	primary = -1
	secondary = -1
	supported = false
	locked = false
