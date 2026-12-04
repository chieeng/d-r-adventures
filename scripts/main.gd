extends Node
## Entry point. Switches between screens (SDD 2: main.gd).

const HOME_ISLAND := preload("res://scenes/world/home_island.tscn")
const COMING_SOON := "Malapit na!"  # [Coming soon!] placeholder until the screen is built

var _home: Node


func _ready() -> void:
	_home = HOME_ISLAND.instantiate()
	add_child(_home)
	_home.talk_chosen.connect(_on_talk_chosen)


func _on_talk_chosen(talk_id: String) -> void:
	match talk_id:
		"hut":  # opens Isla Ko (REQ-103), not built yet
			_home.show_hint(COMING_SOON + " (Isla Ko)")
		"dock":  # opens the sea (REQ-104), not built yet
			_home.show_hint(COMING_SOON + " (Paglalayag)")
		# "mang_ambo": only explains the goal for now; the boat offer (REQ-201)
		# needs coins and the medal, which come with the fishing island.
