extends SceneTree
## Памятник самому себе. Рыбки настоящие, в отдельном профиле процесса.
## python3 -B tools/engine_check.py statue

const OUTPUT := "res://engine/target/statue.bin"
const SEED := 31337
const OTHER := 424242
const Y := 12

var _game: Node
var _world: Node
var _hero: Node2D
var _profile: GDScript
var _save: GDScript
var _statue: GDScript
var _cell: Vector2i
var _saved: Dictionary
var _draws: Dictionary
var _steps: Array = []
var _said: Array
var _ok := true


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_profile = load("res://scripts/core/profile.gd")
	if not TestEnv.tool_loop(self) or not TestEnv.active() or _profile.default_path() != TestEnv.file(_profile.PATH):
		printerr("Для проверки памятника нужен отдельный тестовый профиль")
		quit(1)
		return
	TranslationServer.set_locale("ru")
	_save = load("res://scripts/core/save.gd")
	_statue = load("res://scripts/machines/cat_statue.gd")
	_game = root.get_node("Game")
	_game.scenario_mode = true
	_game.fish_in_scenario = true
	_game.fish_run = str(SEED)
	_game.connect("notification", _note)
	_world = root.get_node("World")
	_world.blind = true
	_world.biome = "meadow"
	_world.generate(SEED)
	_hero = load("res://scripts/entities/player.gd").new()
	root.add_child(_hero)
	_hero.set_physics_process(false)
	_hero.quiet_finds = true
	_hero.nick = "Рыжая Искра"
	_hero.look = 23
	_game.player = _hero
	_game.local_player = _hero
	var data := {"seed": _world.world_seed, "nick": _hero.nick, "look": _hero.look,
			"rub_lines": _statue.RUB_LINES, "steps": _steps}
	_play()
	_game.player = null
	_game.local_player = null
	_game.fish_in_scenario = false
	_hero.free()
	if not _ok:
		quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(data))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _note(text: String, _color: Color) -> void:
	_said.append(text)


func _play() -> void:
	# Камень над головой мешает поставить постамент. После снятия — ставим слева.
	_step(["place", 20, -24, true])
	_step(["place", 20, -24, false])
	_step(["wallet", _statue.price_of(1) - 1])
	_step(["use"])
	_step(["wallet", _statue.total_price() + 10])
	_step(["use"])
	_step(["use"])
	_step(["wear", 45])
	_step(["tick", 0.125])
	_step(["wear", 3])
	_step(["tick", 0.875])
	_step(["tick", 0.125])
	_step(["tick", 0.25])
	_step(["use"])   # до остывания ещё 0,125 с
	_step(["tick", 0.125])
	_step(["use"])
	for i in 2:
		_step(["tick", _statue.COOL_SEC])
		_step(["use"])
	_step(["use"])   # своему радужному трут нос, счёт гостей не растёт
	_step(["save"])
	_step(["take"])
	_step(["rollback"])   # кошелёк уже получил рыбки
	_step(["take"])
	_step(["place", 28, 24, false])
	_step(["wallet", _statue.price_of(1)])
	_step(["use"])
	_step(["take"])
	# Чужой пустой, чужой отлитый и предел счёта. Время идёт только по tick.
	_load(36, {"owner_uid": OTHER, "owner_nick": "Боря"})
	_step(["use"])
	_step(["take"])
	_load(44, {"owner_uid": OTHER, "owner_nick": "Боря", "level": 1, "dir": 2, "look": 51,
			"statue_paid": _statue.price_of(1), "rubs": 7})
	_step(["use"])
	_step(["use"])
	_step(["tick", _statue.RUB_SEC - 0.125])
	_step(["use"])
	_step(["tick", 0.125])
	_step(["use"])
	_step(["take"])
	_load(52, {"owner_uid": OTHER, "owner_nick": "Очень длинное имя котика в сохранении",
			"level": 99, "look": -1, "rubs": 9998, "statue_paid": 1 << 30})
	_step(["use"])
	_step(["tick", _statue.RUB_SEC])
	_step(["use"])
	# Ничей постамент и ничей памятник — перелить нельзя, снять можно.
	_load(60, {"level": -1, "rubs": -4, "statue_paid": -10})
	_step(["use"])
	_step(["take"])
	_load(68, {"level": 1, "statue_paid": _statue.price_of(1)})
	_step(["use"])
	_step(["take"])


func _load(x: int, state: Dictionary) -> void:
	state.merge({"kind": "Statue", "cell": Vector2i(x, Y)})
	_step(["load", state])


func _step(op: Array) -> void:
	if not _ok:
		return
	_said = []
	var m: Node = _world.machines.get(_cell)
	match op[0]:
		"place":
			_cell = Vector2i(op[1], Y)
			_world.set_tile(_cell.x, Y - 3, IDs.T.STONE if op[3] else IDs.T.AIR)
			_hero.global_position = _world.cell_to_world(_cell) + Vector2(op[2], 0)
			_hero.inv.slots[0] = ItemStack.new(IDs.I.STATUE, 1)
			_hero.inv.selected = 0
			_hero._do_place(_cell, true)
		"wallet":
			_profile.spend_fish(_game.wallet())
			_profile.add_fish(op[1])
		"use":
			if m == null or _hero._target_at(_cell, _hero.global_position).get("kind") != _hero.ET_STATUE:
				_ok = false
			else:
				_hero._statue(m)
				_ok = _said.size() == 1
		"tick":
			m._process(op[1])
		"wear":
			_hero.look = op[1]
		"save":
			_saved = m.save_state()
			_draws = _game.fish_draws.duplicate()
		"take":
			if m.pickup_denied_for(_hero) == "":
				_hero._dismantle(m)
		"rollback":
			_hero.inv.slots[0] = ItemStack.new()
			_save._place_machines([_saved.duplicate(true)])
			_game.restore_cash(_draws)
		"load":
			_cell = op[1]["cell"]
			_hero.global_position = _world.cell_to_world(_cell) + Vector2(24, 0)
			_save._place_machines([op[1].duplicate(true)])
	m = _world.machines.get(_cell)
	if not _ok or (op[0] == "load" and m == null):
		printerr("Ошибка на шаге ", _steps.size(), " ", op, " ", _said)
		_ok = false
		return
	_steps.append({"op": op, "cell": _cell, "wallet": _game.wallet(), "items": _hero.inv.count_of(IDs.I.STATUE),
			"state": m.save_state() if m != null else {}, "hint": m.logic_hint() if m != null else "",
			"price": m.next_price() if m != null else 0, "can_take": m != null and m.pickup_denied_for(_hero) == "",
			"words": _said[0] if op[0] == "use" else ""})
