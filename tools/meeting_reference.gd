extends SceneTree
## Воспроизводим живую MeetingPlace с теми же кнопками, что получает игрок. Для команды мира подаём
## подтверждённый ответ посадки: её допуск и доставку проверяют отдельно через GameWorld и клиент.
const OUTPUT := "res://engine/target/meeting.bin"
const ORDER := [1, 2, 4, 3, 6, 5, 7]
var _place: GDScript
var _ears: Node
var _game: Node


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_place = load("res://scripts/ui/meeting_place.gd")
	_game = root.get_node("Game")
	_ears = load("res://engine/tools/sound_spy.gd").install(self, null)
	var cases := []
	for seat in 7:
		for repeat_visit in [false, true]:
			cases.append(_visit(seat, repeat_visit))
	var out := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if out == null:
		quit(1)
		return
	out.store_buffer(var_to_bytes(cases))
	var ok := out.get_error() == OK
	out.close()
	print("Записано посещений поляны: ", cases.size())
	quit(0 if ok else 1)


func _visit(seat: int, again: bool) -> Dictionary:
	var song = _game.star_song
	song.load_state({"color": 1, "beats": 2 + seat % 2, "worked": 510}, false)
	for i in range(1, 7):
		var mask: int = ORDER[i]
		var accepted: bool = song.learn(i, mask, song.compose(mask, ORDER[i-1], 2 + i % 2))
		assert(accepted)
	if again:
		var planted: bool = song.plant(ORDER[seat])
		assert(planted)
	var initial: Dictionary = song.save_state().duplicate(true)
	var calm := seat % 2 == 1
	load("res://scripts/ui/glitch_calm.gd").calm = calm
	_ears.take()
	var m = _place.new()
	var steps := []
	_record(m, "open", 0., steps)
	_step(m, "key", seat, steps) # в полёте не выбираем
	_ticks(m, 46, 0.05, steps)
	_step(m, "key", (seat + 4) % 7, steps)
	_ticks(m, 5, 0.03, steps)
	_step(m, "key", seat, steps)
	_ticks(m, 31, 0.05, steps)
	_step(m, "act", 0., steps)
	_ticks(m, 31, 0.05, steps)
	if not again:
		_step(m, "sow", 0., steps)
	_ticks(m, 103, 0.1, steps)
	_step(m, "act", 0., steps) # спеть вместе
	_ticks(m, 63, 0.08, steps)
	_step(m, "key", (seat + 1) % 7, steps)
	return {"song": initial, "calm": calm, "steps": steps}


func _ticks(m, n: int, dt: float, steps: Array) -> void:
	for i in n:
		_step(m, "tick", dt, steps)


func _step(m, op: String, value: float, steps: Array) -> void:
	match op:
		"tick": m.tick(value)
		"key": m.key(KEY_1 + int(value))
		"act": m.key(KEY_ENTER)
		"sow": m._sown(_game.star_song.plant(m._mask()))
	_record(m, op, value, steps)


func _record(m, op: String, value: float, steps: Array) -> void:
	var raw: PackedFloat64Array = _ears.take()
	var sounds := []
	for i in range(0, raw.size(), 5):
		sounds.append([str(_ears.names[int(raw[i])]), raw[i+3], raw[i+4]])
	steps.append([op, value, [m.spot, m.chosen, m._arrived, m._duet, m.knocks, m._answered,
			_game.star_song.gift], [m.hero_x, m.landing, m.bloom, m.clearing.voice, m.clearing.reply], sounds])
