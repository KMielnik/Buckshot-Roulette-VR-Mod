extends Node

# Controller stand-in for the private offline picker. Desktop keys only feed
# trackers. The normal interaction adapters still make every game decision.
var mouse := Vector2(480,270)
var extension := .29
var look := Vector2.ZERO
var routing := false

func _ready() -> void:
	process_mode = PROCESS_MODE_ALWAYS

func reset() -> void:
	extension = .29
	look = Vector2.ZERO
	mouse = Vector2(480,270)

func _input(event: InputEvent) -> void:
	if not routing and event is InputEventMouseMotion and event.device != -1:
		mouse = event.position
	if event is InputEventKey and event.keycode == KEY_F10 and event.pressed:
		get_tree().quit()

func update(mod: Node, tracks: Array[XRPositionalTracker], delta: float) -> void:
	var head: XRCamera3D = mod.rig.get_node("Head")
	var units := XRServer.world_scale
	var dt := clampf(delta,.003,.035)
	look.x += (float(Input.is_key_pressed(KEY_LEFT))-float(Input.is_key_pressed(KEY_RIGHT))) * 1.65 * dt
	look.y = clampf(look.y + (float(Input.is_key_pressed(KEY_UP))-float(Input.is_key_pressed(KEY_DOWN))) * 1.45 * dt,-1.3,1.3)
	head.basis = Basis(Vector3.UP,look.x) * Basis(Vector3.RIGHT,look.y)
	extension = clampf(extension + (float(Input.is_key_pressed(KEY_X))-float(Input.is_key_pressed(KEY_Z))) * dt * .55,.15,.87)
	var ray: Vector3 = mod.rig.global_transform.basis.inverse() * head.project_ray_normal(mouse)
	var pressing := Input.is_key_pressed(KEY_F)
	var left_active := Input.is_key_pressed(KEY_TAB)
	routing = true
	for side in 2:
		var glove: Node = mod.rig.get_node("RightGlove" if side else "LeftGlove")
		var active := side == 0 if left_active else side == 1
		var m := 1. if side else -1.
		var at := head.basis * Vector3(.135*m,-.12,-.29)
		var aim := ray if active else head.basis * Vector3(-m*.35,-.73,-.84)
		if active:
			at = at.lerp(aim * extension,clampf(inverse_lerp(.29,.83,extension),0,1))
		else: at.y -= .26
		var tip := Transform3D(Basis.IDENTITY,at * units)
		var direction := aim * 1.10 - at
		if absf(direction.normalized().y) > .999: direction.z -= .04
		tip = tip.looking_at(tip.origin + direction)
		var roll := m * (.47 * PI + (1.4 if active and Input.is_key_pressed(KEY_T) else 0.))
		var pose: Transform3D = tip.rotated_local(Vector3.BACK,roll) * glove.index_ray.affine_inverse()
		pose.origin /= units
		for action in [&"grip",&"aim"]:
			tracks[side].set_pose(action,pose,Vector3.ZERO,Vector3.ZERO,XRPose.XR_TRACKING_CONFIDENCE_HIGH)
		tracks[side].set_input(&"grip",float(active and Input.is_key_pressed(KEY_G)))
		tracks[side].set_input(&"trigger_click",active and pressing)
		tracks[side].set_input(&"trigger",float(active and pressing))
	tracks[0].set_input(&"menu_button",Input.is_key_pressed(KEY_P))
	tracks[0].set_input(&"primary",Vector2(float(Input.is_key_pressed(KEY_D))-float(Input.is_key_pressed(KEY_A)),float(Input.is_key_pressed(KEY_W))-float(Input.is_key_pressed(KEY_S))).limit_length())
	tracks[1].set_input(&"primary",Vector2(float(Input.is_key_pressed(KEY_E))-float(Input.is_key_pressed(KEY_Q)),0))
	routing = false
