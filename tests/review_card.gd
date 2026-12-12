extends "res://mods-unpacked/TableVR-Bootstrap/pause_menu.gd"

# Used only by the local offline review mod.
signal selected(scene: String)
const SECTIONS := {
	"Debug VR Mod": ["Stocked table", "Try an item", "Table moments", "Story scenes", "Play again", "VR options", "Quit to desktop"],
	"Try an item": ["Beer", "Magnifying glass", "Handsaw", "Handcuffs", "Burner phone", "More items", "Back"],
	"More items": ["Inverter", "Cigarettes", "Expired medicine", "Adrenaline", "Back"],
	"Table moments": ["Target choice", "Player hit", "Cuffs and release", "Dealer hit", "Blank turn", "Draw and place", "Back"],
	"Story scenes": ["Bathroom walk", "Sign the waiver", "More scenes", "Cash case", "Car and score", "Final defeat", "Back"],
	"More scenes": ["Bathroom pills", "Double or Nothing", "Lobby screen", "Back"]
}
# One squeeze-free button per action. All entries remain individually
# available from the picker and there is no timed auto-advance.
const TOUR := [
	"Stocked table","Beer","Magnifying glass","Handsaw","Handcuffs","Burner phone",
	"Inverter","Cigarettes","Expired medicine","Adrenaline","Draw and place","Target choice",
	"Blank turn","Cuffs and release","Player hit","Dealer hit","Bathroom walk",
	"Sign the waiver","Bathroom pills","Double or Nothing","Cash case","Car and score","Final defeat","Lobby screen"
]
var loading := false
var section := ""
var last := "Stocked table"

func update(focus: bool) -> void:
	if loading:
		menu_armed = false
		return
	super.update(focus)

func picker() -> void:
	if not opened: show_pause()
	section = "Debug VR Mod"
	page = ""
	_reset_selection()
	_place()
	_refresh()

func _refresh() -> void:
	if section.is_empty():
		super._refresh()
		if page == "":
			keys.append("Debug VR Mod")
			card.entries.append(["Debug VR Mod"])
			card.footer = "OFFLINE    /    RIGHT STICK CLICK TO CHANGE SCENE"
		return
	keys = SECTIONS[section].duplicate()
	card.entries.clear()
	for key in keys:
		var title_text: String = key
		if key == "Play again": title_text = "Replay   /   " + last
		card.entries.append([title_text.to_upper()])
	card.title = section.to_upper()
	card.footer = "OFFLINE   /   %s   /   X NEXT   /   Y REPLAY" % ("FULL GRIP" if prefs.values.full else "POINTER")
	if OS.get_cmdline_user_args().has("--review-desktop"):
		card.footer = "OFFLINE   /   F SELECT   /   N NEXT   /   B REPLAY"
	_paint()

func _activate(row: int) -> void:
	if row < 0 or row >= keys.size(): return
	var key: String = keys[row]
	if section.is_empty():
		if key == "Debug VR Mod": picker()
		else: super._activate(row)
		return
	hovered = -1
	if key == "Back":
		section = {"More items":"Try an item", "More scenes":"Story scenes"}.get(section,"Debug VR Mod")
	elif key == "VR options" or key == "Quit to desktop":
		section = ""
		page = "Options" if key == "VR options" else "Quit to desktop"
	elif SECTIONS.has(key):
		section = key
	else:
		last = last if key == "Play again" else key
		section = ""
		close_pause()
		selected.emit(last)
		return
	_refresh()

func close_pause() -> void:
	section = ""
	super.close_pause()
