extends SceneTree
## The big move buttons each play their own short sound when tapped: ROLYO, DAGIT
## (fishing), RAGASA, DAPA (running), SARIWA and IBALIK (Palengke). The sound is on
## the Master bus, so the pause panel's Tunog: Sarado silences it.
## Run from the project folder:
##   godot --headless --path . -s res://tests/move_sounds.gd

var _failures: Array[String] = []
var _checks := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var move_button: GDScript = load("res://scripts/ui/move_button.gd")
	var market_look: GDScript = load("res://scripts/core/market_look.gd")
	var texts: GDScript = load("res://scripts/ui/texts.gd")
	var sfx: GDScript = load("res://scripts/ui/sfx.gd")
	var buttons := {
		"rolyo": move_button.for_move(texts.GAME_FISHING, "r"),
		"dagit": move_button.for_move(texts.GAME_FISHING, "d"),
		"ragasa": move_button.for_move(texts.GAME_RUNNING, "r"),
		"dapa": move_button.for_move(texts.GAME_RUNNING, "d"),
		"sariwa": market_look.button(market_look.KEEP),
		"ibalik": market_look.button(market_look.THROW),
	}
	for sound: String in buttons:
		var b: Button = buttons[sound]
		root.add_child(b)
		var before := _players()
		b.pressed.emit()
		var after := _players()
		var new_ones := after.filter(func(p: AudioStreamPlayer) -> bool: return not before.has(p))
		check(new_ones.size() == 1, "%s plays one sound when tapped" % b.text)
		if new_ones.size() == 1:
			var player: AudioStreamPlayer = new_ones[0]
			check(player.stream == sfx.SOUNDS[sound], "%s plays its own sound (%s)" % [b.text, sound])
			check(player.bus == &"Master", "%s sound is on the Master bus (Tunog mutes it)" % b.text)
			check(player.volume_db < sfx.VOLUME.correct, "%s is quieter than the right-answer sound" % b.text)
			var stream: AudioStreamWAV = player.stream
			check(stream.get_length() <= 0.5, "%s sound is short (%.2f s)" % [b.text, stream.get_length()])
	var unique := {}
	for sound: String in buttons:
		unique[sfx.SOUNDS[sound]] = true
	check(unique.size() == 6, "all six sounds are different")
	await process_frame
	for b: Button in buttons.values():
		b.queue_free()
	await process_frame
	print("move sounds: %d checks, %d failed" % [_checks, _failures.size()])
	for failure in _failures:
		print("  FAILED: " + failure)
	quit(1 if not _failures.is_empty() else 0)


func _players() -> Array:
	return root.get_children().filter(func(n: Node) -> bool: return n is AudioStreamPlayer)


func check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(what)
