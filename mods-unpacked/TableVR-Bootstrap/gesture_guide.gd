extends Node3D

# The small receipt stays in the room. No head-locked HUD or per-frame
# viewport capture. The progress underline is measured in world space.
const FONT := "res://fonts/fake receipt.otf"
const AMBER := Color("#ffc67d")
const READY := Color("#9ff0d1")
var title := Label3D.new()
var detail := Label3D.new()
var backing := MeshInstance3D.new()
var fill := MeshInstance3D.new()
var glow := MeshInstance3D.new()
var other_ring := MeshInstance3D.new()
var left_beam := MeshInstance3D.new()
var text_scale := 1.0
var units := 1.0
var font: Font

func mount(scale_factor: float) -> void:
	top_level = true
	units = scale_factor
	_board(backing,Vector2(.570,.111),Color(.035,.035,.026,.92),0)
	_board(fill,Vector2(.525,.0045),AMBER,2)
	fill.position.y = -.046 * units
	if ResourceLoader.exists(FONT): font = load(FONT)
	for label in [title,detail]:
		label.font_size = 42
		label.modulate = AMBER if label == title else Color("#f1e7d2")
		if font: label.font = font
		label.pixel_size = (.00070 if label == title else .00062) * units
		label.position = Vector3(0,.019 if label == title else -.017,.002)*units
		label.outline_size = 3
		label.no_depth_test = true
		label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		label.render_priority = 6
		label.outline_render_priority = 5
		add_child(label)
	var ring := TorusMesh.new()
	ring.inner_radius = .023 * units
	ring.outer_radius = .026 * units
	ring.rings = 24
	ring.ring_segments = 5
	ring.material = _ink(AMBER,2)
	glow.mesh = ring
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(glow)
	glow.top_level = true
	other_ring.mesh = ring
	other_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	other_ring.material_override = _ink(READY,2)
	add_child(other_ring)
	other_ring.top_level = true
	var beam := BoxMesh.new()
	beam.size = Vector3(.0018,.0018,.115) * units
	beam.material = _ink(Color(.48,.64,.62,.75),0)
	left_beam.mesh = beam
	left_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(left_beam)
	left_beam.top_level = true
	clear_second()
	hide()

func clear_second() -> void:
	other_ring.hide()
	left_beam.hide()

func second(at: Vector3, ray: Transform3D, beam_enabled: bool) -> void:
	other_ring.visible = at.is_finite()
	if other_ring.visible: other_ring.global_position = at
	left_beam.visible = beam_enabled
	if beam_enabled:
		left_beam.global_transform = Transform3D(ray.basis,ray.origin - .0575 * units * ray.basis.z)

func _ink(color: Color, priority: int) -> StandardMaterial3D:
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ink.no_depth_test = true
	ink.render_priority = priority + 3
	ink.albedo_color = color
	return ink

func _board(node: MeshInstance3D, size: Vector2, color: Color, layer: int) -> void:
	var panel := QuadMesh.new()
	panel.size = size * units
	panel.material = _ink(color,layer)
	node.mesh = panel
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)

func present(desk: Transform3D, head: Vector3, name_text: String, hint: String, amount: float, good: bool, show_card: bool, target := Vector3.INF) -> void:
	show()
	clear_second()
	var color := READY if good else AMBER
	var anchor := desk * (Vector3(0,-.304,-1.16) * units)
	if anchor.distance_to(head) > .05 * units:
		global_transform = Transform3D(Basis.IDENTITY,anchor).looking_at(anchor + (anchor - head))
	# The card scales with the text preference. The markers are top-level,
	# so they always indicate the actual contact point in the room.
	scale = Vector3.ONE * text_scale
	title.visible = show_card
	detail.visible = show_card
	backing.visible = show_card
	if title.text != name_text: title.text = name_text
	if title.modulate != color: title.modulate = color
	if detail.text != hint: detail.text = hint
	fill.visible = show_card and amount > 0
	if fill.visible:
		fill.scale.x = clampf(amount,.01,1)
		fill.position.x = -.2625 * units * (1.0 - fill.scale.x)
		if fill.mesh.material.albedo_color != color: fill.mesh.material.albedo_color = color
	glow.visible = target.is_finite()
	if glow.visible:
		glow.global_position = target
		if glow.mesh.material.albedo_color != color: glow.mesh.material.albedo_color = color
		glow.scale = Vector3.ONE * (1.0 if amount < 0 else 1.62)
