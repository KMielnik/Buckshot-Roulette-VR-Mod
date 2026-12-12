extends RefCounted

# Loading a complete room with a large number of parallel image uploads
# can stall a Vulkan frame. Warm a small number first while the transition
# plays, then let Godot resolve the remaining dependencies on its workers.
const BUDGET_MS := 780
const LIMIT := 10
var path := ""
var owner := ""
var started := 0
var active := false
var room: PackedScene
var pending := PackedStringArray()
var in_flight := PackedStringArray()
var loaded: Array[Resource] = []
var requested := false

func start(destination: String, source: String) -> void:
	if active or destination.is_empty(): return
	owner = source
	room = null
	started = Time.get_ticks_msec()
	active = true
	path = destination
	if ResourceLoader.has_cached(path): return
	for entry in ResourceLoader.get_dependencies(path):
		var url := entry.get_slice("::",entry.get_slice_count("::")-1)
		if url.get_extension() in ["png","ogg","wav","tscn","tres"] and not ResourceLoader.has_cached(url):
			pending.append(url)

func tick(scene: String) -> void:
	var wanted := owner == scene
	if not wanted: room = null
	if not active: return
	var elapsed := Time.get_ticks_msec()-started
	for i in range(in_flight.size()-1,-1,-1):
		var url := in_flight[i]
		var status := ResourceLoader.load_threaded_get_status(url)
		if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS: continue
		in_flight.remove_at(i)
		if status != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			var resource := ResourceLoader.load_threaded_get(url)
			if resource: loaded.append(resource)
	if not wanted: pending.clear()
	if not requested:
		if elapsed < BUDGET_MS and not pending.is_empty():
			while in_flight.size() < LIMIT and not pending.is_empty():
				var url := pending[pending.size()-1]
				pending.remove_at(pending.size()-1)
				if ResourceLoader.load_threaded_request(url) == OK:
					in_flight.append(url)
			return
		if not in_flight.is_empty(): return
		pending.clear()
		requested = wanted and ResourceLoader.load_threaded_request(path,"PackedScene",true) == OK
		if not requested:
			active = false
			loaded.clear()
		return
	var status := ResourceLoader.load_threaded_get_status(path)
	if status == ResourceLoader.THREAD_LOAD_IN_PROGRESS: return
	if status != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
		room = ResourceLoader.load_threaded_get(path) as PackedScene
	loaded.clear()
	active = false
	requested = false
	print("[TableVR] ",path.get_file()," preload ", "ready" if room != null else "failed", " in ", elapsed, " ms")
	if not wanted: room = null

func finish() -> void:
	# Join outstanding requests only during engine shutdown.
	if requested: in_flight.append(path)
	for url in in_flight:
		if ResourceLoader.load_threaded_get_status(url) != ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
			ResourceLoader.load_threaded_get(url)
	room = null
	loaded.clear()
	pending.clear()
	in_flight.clear()
	active = false
	requested = false
