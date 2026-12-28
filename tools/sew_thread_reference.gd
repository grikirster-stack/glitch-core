extends SceneTree
## Одна серия нажатий с лепестками. Идут только часы Game.game_time,
## подтверждение, рюкзак и выдача нитки — настоящие, из Player._thread_press.

const OUTPUT := "res://engine/target/sew_thread.bin"

var _game: Node
var _hero: Node2D
var _sfx: Node
var _light: GDScript
var _notes: Array = []
var _steps: Array = []
var _ok := true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var profile: GDScript = load("res://scripts/core/profile.gd")
	if not TestEnv.tool_loop(self) or not TestEnv.active() or profile.default_path() != TestEnv.file(profile.PATH):
		printerr("Для проверки ниток света нужен отдельный тестовый профиль")
		quit(1)
		return
	TranslationServer.set_locale("ru")
	_light = load("res://scripts/core/light_threads.gd")
	_game = root.get_node("Game")
	_game.scenario_mode = true
	_sfx = root.get_node("Sfx")
	var world := root.get_node("World")
	world.blind = true
	world.biome = "meadow"
	world.generate(31337)
	_hero = load("res://scripts/entities/player.gd").new()
	root.add_child(_hero)
	_hero.set_physics_process(false)
	_hero.global_position = world.spawn_point
	_hero.quiet_finds = true
	_hero.inv.set_open(_hero.inv.size)
	_game.player = _hero
	_game.local_player = _hero
	var fish: int = profile.read_fish()
	Atelier.write_light(0)
	_hero.threads = Atelier.read_light()
	_game.connect("notification", _hear)
	_play()
	_game.disconnect("notification", _hear)
	_game.player = null
	_game.local_player = null
	_hero.free()
	if not _ok or Atelier.read_light() != 255 or profile.read_fish() != fish:
		printerr("Ошибка при вшивании ниток в тестовом профиле")
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes({"steps": _steps}))
	var saved := file.get_error() == OK
	file.close()
	quit(0 if saved else 1)


func _play() -> void:
	var patch := Atelier.blank()
	patch[2] = 4   # Красный зажжётся, синего на этой нашивке нет.
	patch[3] = 1
	_wear(patch)
	_take(1, 4)
	_press(0.0)
	_hero.inv.slots[17] = ItemStack.new(IDs.I.PETAL_R, 3)
	_press(1.0)
	# Обе стопки переместились. Сначала спишется запас, затем из лапы.
	_hero.inv.swap(0, 4)
	_hero.inv.swap(17, 1)
	_hero.inv.selected = 4
	_press(6.0)   # ровно на границе пяти секунд
	_press(6.25)  # уже вшита, в лапе ещё один красный лепесток
	_press(6.5, true)

	_take(4, 6)
	_press(10.0)
	_press(15.125)  # опоздал — новый вопрос
	_hero.inv.remove_id(IDs.I.PETAL_B, 1)
	_press(15.25)   # теперь не хватает, вопрос снят
	_hero.inv.add(IDs.I.PETAL_B, 1)
	_press(16.0)
	_press(16.5)

	_wear(Atelier.blank())
	_take(3, 6)
	_press(17.0)
	_take(2, 7)
	_press(17.5)   # другой цвет — другое подтверждение
	_press(18.0, true)  # в мастерской не вшивают, даже если только что спросили
	_press(18.125)
	_press(18.5)   # рисунка в профиле пока нет

	_wear(patch)
	for color in [3, 5, 6, 7]:
		_take(color, 6)
		_press(20.0 + color)
		_press(20.5 + color)

	_take(8, 8)
	_press(30.0)
	_hero.inv.slots[31] = ItemStack.new(IDs.I.PETAL_RAINBOW, 1)
	_press(30.5)
	_press(31.0)
	_take(8, 9)
	_press(32.0)   # радужная второй раз


func _wear(patch: PackedByteArray) -> void:
	Atelier.write(patch)
	_ok = _ok and Atelier.read() == patch
	_hero.set_chest(patch, _hero.threads)


func _take(color: int, count: int) -> void:
	for i in _hero.inv.size:
		_hero.inv.slots[i] = ItemStack.new()
	_hero.inv.selected = 0
	_hero.inv.add(_light.petal(color), count)
	_hero.inv.slots[12] = ItemStack.new(IDs.I.STONE, 5)


func _hear(text: String, _color: Color) -> void:
	_notes.append(text)


func _state() -> Dictionary:
	var item: int = _hero.inv.selected_stack().id
	var kind: int = _light.kind_of(item)
	var have: int = _hero.inv.count_of(item)
	return {"inv": _hero.save_state()["inv"], "threads": _hero.threads,
			"ask": _hero._thread_ask, "until": _hero._thread_ask_until,
			"profile": Atelier.read_light(), "sewn": _hero.threads_sewn,
			"hint": _light.hint(kind, _hero.threads, have, false),
			"touch": _light.hint(kind, _hero.threads, have, true)}


func _press(time: float, creative: bool = false) -> void:
	_game.game_time = time
	_game.creative = creative
	var step := {"time": time, "creative": creative, "selected": _hero.inv.selected,
			"chest": Atelier.read(), "before": _state()}
	_notes = []
	var voice: int = _sfx._next
	_hero._thread_press()
	var sounds: Array = []
	if _sfx._next != voice:
		var p: AudioStreamPlayer = _sfx._pool[voice]
		sounds.append([_sfx.sounds.find_key(p.stream), p.volume_db, p.pitch_scale])
	step["after"] = _state()
	step["notes"] = _notes.duplicate()
	step["sounds"] = sounds
	_steps.append(step)
	var sewn: bool = step["after"]["sewn"] > step["before"]["sewn"]
	if _notes.is_empty() or sewn != (not sounds.is_empty()) or step["after"]["profile"] != _hero.threads:
		printerr("Шаг ", _steps.size(), ": ", _notes, ", звуки ", sounds)
		_ok = false
