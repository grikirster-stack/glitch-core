extends SceneTree
## Настоящий прокат курорта. Снимаем ответы на E, витрину, копии снаряжения
## и напоминания героя. Между командами идут только часы проката.

const OUTPUT := "res://engine/target/rental.bin"
const SEEDS := [31337, 4242, 12345]
const MINUTES := [10, 3, 2]
const NICKS := ["Мурзик", "Рыжая Искра", ""]

var _game: Node
var _world: Node
var _hero: Node2D
var _shop: Node2D
var _said: Array
var _steps: Array


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not TestEnv.tool_loop(self) or not TestEnv.active():
		printerr("Для проверки проката нужен тестовый профиль")
		quit(1)
		return
	TranslationServer.set_locale("ru")
	_game = root.get_node("Game")
	_game.scenario_mode = true
	_game.connect("notification", _note)
	_world = root.get_node("World")
	_world.blind = true
	# Biomes обращается к World, а при разборе --script автозагрузок ещё нет.
	_world.biome = load("res://scripts/world/biomes.gd").SNOW
	var runs: Array = []
	for i in SEEDS.size():
		_game.rent_minutes = MINUTES[i]
		_world.generate(SEEDS[i])
		_shop = null
		for machine in _world.machines.values():
			if machine.kind == "SkiRental":
				_shop = machine
				break
		if _shop == null:
			printerr("На курорте нет проката, сид ", SEEDS[i])
			quit(1)
			return
		_hero = load("res://scripts/entities/player.gd").new()
		root.add_child(_hero)
		_hero.set_physics_process(false)
		_game.player = _hero
		_game.local_player = _hero
		_hero.nick = NICKS[i]
		_hero.quiet_finds = true
		_hero.global_position = _shop.global_position
		_hero.on_ground = true
		_hero.inv.slots[0] = ItemStack.new(IDs.I.STONE, 1)
		_steps = []
		_play(i)
		runs.append({"seed": _world.world_seed, "minutes": _shop.minutes(), "nick": _hero.nick,
				"cell": _shop.cell, "steps": _steps})
		_game.player = null
		_game.local_player = null
		_hero.free()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(runs))
	var ok := file.get_error() == OK
	file.close()
	quit(0 if ok else 1)


func _note(text: String, _color: Color) -> void:
	_said.append(text)


func _play(turns: int) -> void:
	var term: float = _shop.minutes() * 60.0
	var half := term * 0.5
	_step(["open"])
	for i in turns:
		_step(["turn"])
	_step(["use", 0.0])   # занять ничей прокат
	_step(["use", Balance.RENT_REACH])
	_step(["take", IDs.I.STONE])
	_step(["fill", true])
	_step(["use", 0.0])
	_step(["fill", false])
	_step(["use", Balance.RENT_REACH - 0.25])
	_step(["take", _shop.gear()])
	_tick(half - 0.125)
	_step(["use", 0.0])
	_tick(0.125)
	_step(["use", 0.0])   # ровно половина — уже можно
	_tick(term)
	_step(["take", _shop.gear()])
	# Осталась минута. Продление снимает отметку о напоминании.
	# При сроке ровно две минуты напоминаний нет.
	_tick(term + half - 60.25)
	_tick(0.25)
	_tick(0.25)
	_step(["use", 0.0])
	_tick(term - 0.25)
	_tick(59.75)
	# Два разных срока. Прямой rent_take не берёт копию в лапу.
	_step(["turn"])
	_step(["select", 0])
	_step(["take", _shop.gear()])
	_tick(term - 1.0)
	_step(["turn"])
	_step(["use", 0.0])
	_tick(1.0, -61.0)
	_tick(term - 1.0, -61.0)
	_tick(0.25, -60.0)
	# Приземлился в срок или всё ещё летит через двадцать секунд.
	_step(["use", 0.0])
	_tick(term, 0.0, false)
	_tick(19.75, 0.0, false)
	_tick(0.25, 0.0, false)
	_step(["turn"])
	_step(["use", 0.0])
	_tick(term, 0.0, false)
	_tick(1.0)
	# Чужая копия без оплаченного срока исчезает при следующей проверке.
	_step(["found", Balance.RENT_ITEM[_shop.gear()]])
	_tick(0.75)
	_tick(0.25)


func _tick(dt: float, speed := 0.0, grounded := true) -> void:
	_step(["tick", dt, speed, grounded])


func _step(op: Array) -> void:
	_said = []
	match op[0]:
		"turn":
			_shop.turn()
		"use":
			_hero.global_position = _shop.global_position + Vector2(op[1], 0.0)
			_hero._rent(_shop)
			_hero.global_position = _shop.global_position
		"take":
			var why: String = _hero.rent_take(op[1])
			if why != "":
				_game.notify(why)
		"fill":
			for i in range(1, _hero.inv.size):
				_hero.inv.slots[i] = ItemStack.new(IDs.I.STONE, 1) if op[1] else ItemStack.new()
		"select":
			_hero.inv.selected = op[1]
		"found":
			_hero.inv.add(op[1], 1)
		"tick":
			_hero.vel = Vector2(op[2], 0.0)
			_hero.on_ground = op[3]
			_hero._tick_rent(op[1])
	var left: Array = []
	var clocks: Array = []
	for gear in _shop.GEAR:
		var seconds: float = _hero.rent_seconds(gear)
		left.append(seconds)
		clocks.append(_shop.clock(seconds))
	var slots: Array = []
	for slot in _hero.inv.slots:
		slots.append([slot.id, slot.count])
	_steps.append({"op": op, "gear": _shop.gear(), "mine": _shop.mine(_hero),
			"owner": _shop.owner_uid, "nick": _shop.owner_nick, "hint": _shop.hint(),
			"touch": _shop.touch_hint(), "selected": _hero.inv.selected, "slots": slots,
			"left": left, "clocks": clocks, "rent": _hero._rent_saved(), "said": _said})
