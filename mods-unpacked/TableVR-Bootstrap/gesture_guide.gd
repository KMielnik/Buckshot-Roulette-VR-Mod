extends Node3D

const Card := preload("res://mods-unpacked/TableVR-Bootstrap/item_card.gd")
const AMBER := Color("#ffc67d")
const READY := Color("#f4e3a8")
const PANEL_WIDTH := .645
var card := Card.new()
var surface := SubViewport.new()
var backing := MeshInstance3D.new()
var fill := MeshInstance3D.new()
var glow := MeshInstance3D.new()
var other_ring := MeshInstance3D.new()
var left_beam := MeshInstance3D.new()
var text_scale := 1.0
var units := 1.0
var native_title: Label
var native_detail: Label
var cached_id := 0
var cached_indicator: Node
var localized := ""
var description := ""

func mount(scale_factor: float, manager: Node) -> void:
	top_level = true
	units = scale_factor
	surface.size = Card.PIXELS
	surface.disable_3d = true
	surface.transparent_bg = true
	surface.gui_disable_input = true
	surface.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(surface)
	surface.add_child(card)
	var info := manager.get_node_or_null("../description manager")
	if info and info.uiArray.size() == 4:
		native_title = info.uiArray[1]
		native_detail = info.uiArray[3]
		card.native_font = native_detail.get_theme_font(&"font")
	_board(backing,Vector2(PANEL_WIDTH,PANEL_WIDTH*Card.PIXELS.y/Card.PIXELS.x),Color.WHITE,0)
	backing.mesh.material.albedo_texture = surface.get_texture()
	_board(fill,Vector2(.59,.005),AMBER,2)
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

# Use only the selected branch's own indicator. The right-hand desktop
# hover may still refer to a different object, or to the previous frame.
func read_item(branch: Node, fallback: String) -> void:
	var id := branch.get_instance_id() if is_instance_valid(branch) else 0
	if cached_id != id:
		cached_id = id
		cached_indicator = null
		if id:
			var parent := branch.get_parent()
			for child in parent.get_children():
				if child.has_method("BeginPickup") and child.get("collider") == parent:
					cached_indicator = child
					break
	localized = fallback
	description = ""
	if not is_instance_valid(cached_indicator) or not is_instance_valid(native_title) or not is_instance_valid(native_detail): return
	if cached_indicator.interactionInvalid or not cached_indicator.interactionAllowed: return
	localized = native_title.tr(cached_indicator.itemName).replace("\n"," ").strip_edges()
	description = native_detail.tr(cached_indicator.itemDescription).replace("\n"," ").strip_edges()
	if not localized: localized = fallback
	if description == cached_indicator.itemDescription and description.ends_with(" DESC"): description = ""

func present(desk: Transform3D, head: Vector3, name_text: String, hint: String, amount: float, good: bool, show_card: bool, target := Vector3.INF, info := "") -> void:
	show()
	clear_second()
	var color := READY if good else AMBER
	# Keep the short in-hand prompt below the Dealer's face and leave
	# enough clearance for the separate timed-choice countdown.
	var anchor := desk * (Vector3(0,-.309 if info or amount < 0 else -.262,-1.16) * units)
	if anchor.distance_to(head) > .05 * units:
		global_transform = Transform3D(Basis.IDENTITY,anchor).looking_at(anchor + (anchor - head))
	# The top-level markers continue to point at the exact physical contact.
	scale = Vector3.ONE * text_scale
	backing.visible = show_card
	if show_card and card.typeset(name_text,hint,info,good):
		surface.render_target_update_mode = SubViewport.UPDATE_ONCE
		fill.position.y = -(.5 * card.height_px - 15) * PANEL_WIDTH * units / Card.PIXELS.x
	fill.visible = show_card and amount > 0
	if fill.visible:
		fill.scale.x = clampf(amount,.01,1)
		fill.position.x = -.295 * units * (1.0 - fill.scale.x)
		if fill.mesh.material.albedo_color != color: fill.mesh.material.albedo_color = color
	glow.visible = target.is_finite()
	if glow.visible:
		glow.global_position = target
		if glow.mesh.material.albedo_color != color: glow.mesh.material.albedo_color = color
		glow.scale = Vector3.ONE * (1.0 if amount < 0 else 1.62)
