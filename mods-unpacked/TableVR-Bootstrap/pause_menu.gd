extends Node3D

signal recenter
signal changed(key: String)
signal tick(press: bool)
const Card := preload("res://mods-unpacked/TableVR-Bootstrap/pause_card.gd")
const WIDTH := 1.056
const HEIGHT := .864
const TITLE_KEYS := ["full", "Controls", "Seat", "Movement", "Haptic feedback", "Display", "Back"]
const PAGES := {
	"": ["Resume", "full", "Options", "Recenter now", "Main menu", "Quit to desktop"],
	"Options": ["volume", "Seat", "Movement", "Haptic feedback", "Display", "Controls", "Back"],
	"Seat": ["height", "reach", "Recenter now", "Reset seat", "Back"],
	"Movement": ["turn", "turn_rate", "speed", "fade", "Back"],
	"Haptic feedback": ["impacts", "actions", "Back"],
	"Display": ["text", "beam", "glow", "Back"],
	"Controls": ["full", "hints", "touch", "assist", "Back"],
	"Main menu": ["Back", "Leave table"],
	"Quit to desktop": ["Back", "Exit game"]
}
const TITLES := {
	"volume":"Volume", "height":"Height", "reach":"Closer", "turn":"Turn style",
	"turn_rate":"Smooth speed", "speed":"Walk speed", "fade":"Comfort fade",
	"impacts":"Impacts", "actions":"Interactions", "text":"Text size", "beam":"Pointer beam",
	"touch":"Near touch", "assist":"Aim assist",
	"glow":"Screen glow", "full":"Play style", "hints":"Gesture hints"
}
const NOTES := {
	"": "RIGHT TRIGGER TO SELECT    /    LEFT MENU TO RESUME",
	"Options": "VOLUME LASTS UNTIL QUIT    /    VR SETTINGS ARE SAVED",
	"Seat": "POSITIVE REACH MOVES YOU CLOSER TO THE TABLE",
	"Movement": "SMOOTH SPEED IS IN DEGREES PER SECOND",
	"Haptic feedback": "IMPACTS INCLUDE DAMAGE, DOORS AND HEARTBEAT",
	"Display": "SCREEN GLOW APPLIES IN MULTIPLAYER",
	"Controls": "FULL ADDS GRIP GESTURES    /    POINTER STAYS AVAILABLE",
	"Main menu": "RETURN TO THE TITLE SCREEN?",
	"Quit to desktop": "CLOSE THE GAME?"
}
var prefs
var page := ""
var save_failed := false
var direction := 1
var press_direction := 1
var opened := false
var pause_tree: SceneTree
var previous_pause := false
var previous_speed := 1.0
var menu_armed := false
var trigger_armed := false
var down := false
var pressed_row := -1
var hovered := -1
var keys: Array = []
var dot: MeshInstance3D
var rig: XROrigin3D
var exit_manager: Node
var at_title := false
var title_manager: Node
var had_focus := false
var surface: SubViewport
var card: Card
var button_sound := AudioStreamPlayer.new()

func mount(origin: XROrigin3D, native_exit: Node) -> void:
	rig = origin
	exit_manager = native_exit
	top_level = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	surface = SubViewport.new()
	surface.size = Card.PIXELS
	surface.disable_3d = true
	surface.gui_disable_input = true
	surface.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(surface)
	card = Card.new()
	surface.add_child(card)
	var mesh_instance := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(WIDTH, HEIGHT)
	var backing := StandardMaterial3D.new()
	backing.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	backing.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	backing.albedo_texture = surface.get_texture()
	backing.no_depth_test = true
	backing.render_priority = 10
	quad.material = backing
	mesh_instance.mesh = quad
	mesh_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mesh_instance)
	dot = MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = .006
	ball.height = .012
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.no_depth_test = true
	mat.render_priority = 13
	mat.albedo_color = Color.BLACK
	ball.material = mat
	dot.mesh = ball
	# Keep a narrow outline around the black centre on dark rows.
	var outline := MeshInstance3D.new()
	var edge := ball.duplicate() as SphereMesh
	edge.height = .016
	edge.radius = .008
	var trim := mat.duplicate() as StandardMaterial3D
	trim.render_priority = 12
	trim.albedo_color = Color("#eed6aa")
	edge.material = trim
	outline.mesh = edge
	outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dot.add_child(outline)
	add_child(dot)
	if ResourceLoader.exists("res://audio/button press3.ogg"):
		button_sound.stream = load("res://audio/button press3.ogg")
		button_sound.volume_db = -12
	add_child(button_sound)
	hide()

func row_y(row: int) -> float:
	return HEIGHT * .5 - (Card.FIRST + row * Card.STEP) * .001

func _value(key: String) -> String:
	if key == "volume":
		return "%d%%" % roundi(clampf(db_to_linear(AudioServer.get_bus_volume_db(0)),0,1)*100)
	var value = prefs.values[key]
	match key:
		"height", "reach": return "%+d CM" % value
		"turn": return ["SMOOTH", "15 DEG", "30 DEG", "45 DEG"][value]
		"turn_rate": return "%d DEG/S" % value
		"full": return "FULL" if value else "POINTER"
	if value is bool: return "ON" if value else "OFF"
	return str(value) + "%"

func _refresh() -> void:
	keys = PAGES[page].duplicate()
	card.title = page.to_upper() if page else "PAUSED"
	card.footer = "SESSION ONLY    /    SAVE FAILED" if save_failed else NOTES[page]
	if at_title:
		if page.is_empty():
			keys = TITLE_KEYS.duplicate()
			card.title = "VR OPTIONS"
			if not save_failed: card.footer = "FULL ADDS GRIP GESTURES    /    POINTER STAYS AVAILABLE"
		elif page == "Seat":
			keys.erase("Recenter now")
		elif page == "Controls":
			keys.erase("full")
	card.entries = []
	for key in keys:
		if TITLES.has(key): card.entries.append([TITLES[key].to_upper(), _value(key)])
		else: card.entries.append([key.to_upper()])
	_paint()

func _paint() -> void:
	card.hover = hovered
	card.direction = direction
	card.pressed = down and hovered == pressed_row
	card.queue_redraw()
	surface.render_target_update_mode = SubViewport.UPDATE_ONCE

func _place() -> void:
	var head: XRCamera3D = rig.get_node("Head")
	var z := head.global_transform.basis.z
	var yaw := Basis(Vector3.UP, atan2(z.x,z.z))
	var units := XRServer.world_scale
	global_transform = Transform3D(yaw.scaled(Vector3.ONE * units), head.global_position + yaw * Vector3(0,-.045,-1.10) * units)

func show_pause() -> void:
	if opened: return
	if at_title:
		if not _can_open_title(): return
	else:
		pause_tree = get_tree()
		previous_pause = pause_tree.paused
		previous_speed = Engine.time_scale
		get_tree().paused = true
		# Process-always timers also need to stop. Tracking still uses real time.
		Engine.time_scale = 0.0
	opened = true
	page = ""
	_reset_selection()
	_place()
	_refresh()
	show()
	print("[TableVR] pause opened")

func close_pause() -> void:
	if not opened: return
	opened = false
	hide()
	_reset_selection()
	if is_instance_valid(pause_tree):
		Engine.time_scale = previous_speed
		pause_tree.paused = previous_pause
	pause_tree = null
	print("[TableVR] pause closed")

func _reset_selection() -> void:
	trigger_armed = false
	down = false
	hovered = -1
	pressed_row = -1
	dot.hide()

func _can_open_title() -> bool:
	return is_instance_valid(title_manager) and not title_manager.viewing_intro and title_manager.currentScreen in ["main","sub options"] and title_manager.buttons[0].isActive and title_manager.animator_intro.current_animation != "snap"

# One edge even when a runtime reports both actions for the same press.
static func menu_pressed(left: XRController3D) -> bool:
	return left.is_button_pressed(&"menu_button") or left.is_button_pressed(&"primary_click")

func update(focus: bool) -> void:
	if at_title and opened and not _can_open_title(): close_pause()
	var left: XRController3D = rig.get_node("LeftGlove")
	var toggle := menu_pressed(left)
	if not focus or not left.get_has_tracking_data():
		menu_armed = false
	elif not toggle:
		menu_armed = true
	elif menu_armed:
		menu_armed = false
		if opened: close_pause()
		else: show_pause()
	if opened:
		visible = focus
		if focus and not had_focus: _place()
		var glove: XRController3D = rig.get_node("RightGlove")
		var aim: XRController3D = rig.get_node("Right")
		if focus and (glove.get_has_tracking_data() or aim.get_has_tracking_data()):
			var ray: Transform3D = glove.global_transform * glove.get("index_ray") if glove.get_has_tracking_data() else aim.global_transform
			_pointer(ray, glove.is_button_pressed(&"trigger_click"))
		else:
			if hovered >= 0:
				_reset_selection()
				_paint()
			else: _reset_selection()
	had_focus = focus

func _pointer(ray: Transform3D, trigger: bool) -> void:
	var start := to_local(ray.origin)
	var dir := global_transform.basis.inverse() * -ray.basis.z
	var hit := -1
	var old_side := direction
	dot.hide()
	if dir.z < -.00001 and start.z > 0:
		var pos := start + dir * (-start.z / dir.z)
		if absf(pos.x) < WIDTH / 2 and absf(pos.y) < HEIGHT / 2:
			dot.position = Vector3(pos.x,pos.y,.008)
			dot.show()
			if absf(pos.x) < .474:
				for i in keys.size():
					if absf(pos.y - row_y(i)) < .041:
						hit = i
						direction = -1 if TITLES.has(keys[i]) and pos.x < .263 else 1
						break
	if hit != hovered or old_side != direction:
		hovered = hit
		if hit >= 0 and not down: tick.emit(false)
		_paint()
	if not trigger_armed:
		trigger_armed = not trigger
		return
	if trigger and not down:
		down = true
		pressed_row = hit
		press_direction = direction
		_paint()
	elif down and not trigger:
		down = false
		_paint()
		if hit >= 0 and pressed_row == hit and press_direction == direction:
			tick.emit(true)
			if button_sound.stream: button_sound.play()
			_activate(hit)

func _activate(row: int) -> void:
	if row < 0 or row >= keys.size(): return
	var key: String = keys[row]
	match key:
		"Resume": close_pause()
		"Recenter now":
			close_pause()
			recenter.emit()
		"Leave table":
			close_pause()
			exit_manager.ExitGame()
		"Exit game":
			close_pause()
			get_tree().quit()
		"volume":
			var amount := db_to_linear(AudioServer.get_bus_volume_db(0))
			amount = clampf(snappedf(amount + .10 * press_direction, .10), 0, 1)
			AudioServer.set_bus_volume_db(0, linear_to_db(amount))
		"Back":
			if at_title and page.is_empty():
				close_pause()
				return
			page = "" if at_title or page in ["Options","Main menu","Quit to desktop"] else "Options"
			hovered = -1
		_:
			if PAGES.has(key):
				page = key
				hovered = -1
			else:
				if key == "Reset seat":
					prefs.values.height = 0
					prefs.values.reach = 0
				else:
					var value = prefs.values[key]
					var step := 2 if key in ["height", "reach"] else (5 if key in ["speed","turn_rate"] else 10)
					if key == "turn": value = wrapi(value + press_direction, 0, 4)
					elif value is bool: value = press_direction > 0
					else: value += step * press_direction
					prefs.set_option(key, value)
				save_failed = not prefs.save()
				changed.emit(key)
	if opened: _refresh()
