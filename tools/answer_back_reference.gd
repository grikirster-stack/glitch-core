extends SceneTree
## Разговоры через телескоп: снимаем настоящий AnswerBack, а не повторяем правила в стенде.
## Звук пишется вместо воспроизведения. У игрока нет окна, его профиль не читаем и не трогаем.

const OUTPUT := "res://engine/target/answer_back.bin"
const ORDER: Array[int] = [1, 2, 4, 3, 6, 5, 7]
var _box: GDScript
var _roll: GDScript
var _pages: GDScript
var _game: Node
var _tech: Node
var _ears: Node
var _rng := RandomNumberGenerator.new()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	_box = load("res://scripts/ui/answer_back.gd")
	_roll = load("res://scripts/world/roll_call.gd")
	_pages = load("res://scripts/core/seven_letters.gd")
	_game = root.get_node("Game")
	_tech = root.get_node("Tech")
	_ears = load("res://engine/tools/sound_spy.gd").install(self, null)
	_rng.seed = 7381
	var cases: Array = []
	for i in 20:
		cases.append(_case(i))
	var output := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if output == null:
		quit(1)
		return
	output.store_buffer(var_to_bytes(cases))
	var ok := output.get_error() == OK
	output.close()
	print("Записано разговоров через линзу: ", cases.size())
	quit(0 if ok else 1)


func _case(i: int) -> Dictionary:
	var song = _game.star_song
	song.load_state({"color": 1, "beats": 2 + i % 2, "worked": 510} if i > 0 else {}, false)
	var places := mini(i, 6)
	for seat in range(1, places + 1):
		var second := _rng.randi_range(0, seat - 1)
		var notes: Array[int] = song.compose(ORDER[seat], ORDER[second], _rng.randi_range(2, 3))
		assert(song.learn(seat, ORDER[seat], notes))
	var letters := _rng.randi_range(0, 127) if i < 10 else 127
	var heard := letters & _rng.randi_range(0, 127) if i < 10 else 127
	_tech.read_chapters.clear()
	for seat in 7:
		if (letters >> seat) & 1:
			for part in 3:
				_tech.read_chapters.append(_pages.page(_roll.land_at(seat), part))
	_game.signal_sends = 1
	_game.signal_heard = heard | (128 if i >= 15 else 0)
	var dialog = _box.new()
	var actions: Array = []
	for seat in 7:
		_step(dialog, 0, seat, actions)
	for j in 60:
		var action := _rng.randi_range(0, 6)
		var value: float = _rng.randi_range(0, 6) if action != 1 else _rng.randf_range(0.01, 1.0)
		_step(dialog, action, value, actions)
	# Проходим все известные имена, в том числе сразу повторяем первый слог.
	for seat in 7:
		if not (heard >> seat) & 1:
			continue
		var tune: Array = song.tune(ORDER[seat])
		if tune.is_empty():
			continue
		# Если предыдущий автор ждёт нашу первую ноту, начнём с другой.
		if dialog.expected == seat:
			_step(dialog, 0, (seat + 1) % 7, actions)
		for mask in tune:
			_step(dialog, 0, ORDER.find(mask), actions)
		for j in 5:
			_step(dialog, 1, 0.7, actions)
	return {"letters": letters, "heard": heard, "together": _roll.heard_song(),
			"song": song.save_state(), "actions": actions}


func _step(dialog, action: int, value: float, actions: Array) -> void:
	_ears.take()
	match action:
		0: dialog.press(int(value))
		1: dialog.tick(value)
		2: dialog.key(KEY_LEFT)
		3: dialog.key(KEY_RIGHT)
		4: dialog.key(KEY_ENTER)
		5: dialog.focus_first()
		6: dialog.key(KEY_1 + int(value))
	var sound: PackedFloat64Array = _ears.take()
	var cue: Array = []
	if not sound.is_empty():
		assert(sound.size() == 5)
		cue = [str(_ears.names[int(sound[0])]), sound[3], sound[4]]
	var state: Array = [dialog.selected, dialog.cursor, dialog.expected, dialog.completed, dialog.shape,
			dialog.waving, dialog.sky.sounding, dialog.sky.pulse, dialog._notes.slice(0, dialog._played)]
	actions.append([action, value, state, cue])
