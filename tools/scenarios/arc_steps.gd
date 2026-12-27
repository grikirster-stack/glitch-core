extends ScenarioBase
## Карточка ведёт к дугам ядра по шагам (ArcGoal, docs/rocket.md). Прогон 23.12.2026: ядро у котолёта, и
## карточка сразу «Зажги красную дугу · луч горелки с углём» — а горелки у котика нет.
##  * котик с пустым рюкзаком делает только то, что сказала карточка: шесть дуг горят, горелок — две,
##    смеситель не понадобился, на месте карточка не стоит;
##  * горелка лагеря и горелка ростка света не в счёт; горелка не в ряд с ядром или перед ней другая постройка —
##    «Переставь»; на пути луча блок — «Убери блоки»;
##  * горелка или топливо лежат в сундуке рядом — «Возьми из сундука», стрелка к нему;
##  * подсказка поворота на телефоне — без слов мыши.

const ITEMS: Array = [IDs.I.STONE, IDs.I.CLAY, IDs.I.BURNER, IDs.I.COAL, IDs.I.COPPER_ORE, IDs.I.CRYSTAL]
const DIG: Dictionary = {"Накопай 4 камня": [IDs.I.STONE, 4], "Накопай 2 глины": [IDs.I.CLAY, 2], "Накопай уголь": [IDs.I.COAL, 1],
		"Накопай медную руду": [IDs.I.COPPER_ORE, 1], "Накопай кристалл в глубине": [IDs.I.CRYSTAL, 1]}
const LIMIT: int = 120
## Сколько секунд горят горелки, пока котик копает или мастерит — и пока делает дело у ядра.
const DIG_SEC: int = 40
const HAND_SEC: int = 4

var _core: Vector2i = Vector2i.ZERO
var _spots: Array = []
var _made: Array = []
var _had: Array = []


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	var arcs0: int = Game.core_arcs
	var core0: Vector2i = Game.core_cell
	var row: int = stand_in_corridor(2) - 1
	_core = Vector2i(World.beacon_cell.x + 9, row)
	_spots = [_core + Vector2i(-3, 0), _core + Vector2i(3, 0)]
	for x in range(_core.x - 6, _core.x + 7):
		for y in range(row - 4, row + 1):
			World.set_tile(x, y, IDs.T.AIR)
	for id in ITEMS:
		_had.append([id, player.inv.count_of(id)])
		player.inv.remove_id(id, player.inv.count_of(id))
	ok("ядро стоит, дуги не горят", MachineBase.place_machine("RainbowCore", _core) and Game.core_cell == _core)
	Game.core_arcs = 0
	await _follow()
	Game.core_arcs = 0
	await _aim()
	_chest()
	_phone()
	for c in _made + [_core]:
		_drop(c)
	for pair in _had:
		player.inv.remove_id(pair[0], player.inv.count_of(pair[0]))
		if int(pair[1]) > 0:
			player.inv.add(pair[0], pair[1])
	Game.core_arcs = arcs0
	Game.core_cell = core0
	player.invuln = 0.0
	finish()


func _step() -> Dictionary:
	return ArcGoal.step(player, Game.core_next_arc())


func _drop(c: Vector2i) -> void:
	var m = World.machines.get(c)
	if m != null and is_instance_valid(m):
		m.set("fuel", [])
		m.dismantle()


func _burner_at(at: Vector2) -> Burner:
	return World.machines.get(World.world_to_cell(at)) as Burner


## Взять предмет в лапу (NONE — пустая лапа) и нажать E у горелки.
func _use(b: Burner, item: int) -> void:
	for i in player.inv.slots.size():
		var st: ItemStack = player.inv.slots[i]
		if (item == IDs.I.NONE and st.is_empty()) or (item != IDs.I.NONE and st.id == item and st.count > 0):
			player.inv.selected = i
			b._on_interact(player)
			return


## Сделать ровно то, что говорит карточка. false — слов карточки котик не понял.
func _obey(c: Dictionary) -> bool:
	var text: String = c["text"]
	if DIG.has(text):
		player.inv.add(DIG[text][0], DIG[text][1])
		return true
	var b: Burner = _burner_at(c.get("at", Vector2.ZERO))
	match text:
		"Сделай горелку":
			player.inv.remove_id(IDs.I.STONE, Game.BURNER_STONE)
			player.inv.remove_id(IDs.I.CLAY, Game.BURNER_CLAY)
			player.inv.add(IDs.I.BURNER, 1)
			return true
		"Поставь горелку у ядра":
			if _made.size() >= _spots.size():
				return false
			var spot: Vector2i = _spots[_made.size()]
			_made.append(spot)
			player.inv.remove_id(IDs.I.BURNER, 1)
			return MachineBase.place_machine("Burner", spot)
		"Поверни горелку к ядру":
			if b != null:
				b.turn()
			return b != null
		"Включи горелку", "Выключи лишнюю горелку":
			if b != null:
				_use(b, IDs.I.NONE)
			return b != null
	if text.begins_with("Возьми из сундука · "):
		return _take(World.machines.get(World.world_to_cell(c["at"])) as Chest, int(c["icon"]))
	if text.begins_with("Положи ") and b != null:
		_use(b, int(c["icon"]))
		return true
	return false


## Горелки горят, пока котик занят: топливо не ждёт.
func _burn(seconds: int) -> void:
	for c in _made:
		var b: Burner = World.machines.get(c) as Burner
		for i in seconds if b != null else 0:
			b._process(1.0)


## Одна вещь из сундука — в рюкзак.
func _take(chest: Chest, item: int) -> bool:
	if chest == null:
		return false
	for st in chest.slots:
		if st != null and st.id == item and st.count > 0:
			st.count -= 1
			player.inv.add(item, 1)
			return true
	return false


func _follow() -> void:
	var path: Array = []
	var stuck: int = 0
	var same: int = 0
	var clear: bool = true
	while path.size() < LIMIT and Game.core_next_arc() >= 0:
		var c: Dictionary = _step()
		if c.is_empty():
			await wait(0.1)
			stuck += 1
			if stuck > 20:
				break
			continue
		clear = clear and String(c["detail"]) != "" and int(c["icon"]) > 0
		same = same + 1 if not path.is_empty() and path[-1] == c["text"] else 0
		path.append(c["text"])
		if same > 8 or not _obey(c):
			break
		_burn(DIG_SEC if String(c["text"]).begins_with("Накопай") or String(c["text"]).begins_with("Сделай") else HAND_SEC)
		await wait(0.1)
	ok("котик делал только то, что сказала карточка, — горят все шесть дуг", Game.core_next_arc() < 0,
			"дуг %d/6 за %d шагов, последние: %s" % [Game.core_arc_count(), path.size(), " → ".join(PackedStringArray(path.slice(-6)))])
	# Уголь лежит в сундуке лагеря: карточка о нём помнит.
	ok("начало — камень, глина, горелка, поставить, уголь", path.slice(0, 4) == ["Накопай 4 камня", "Накопай 2 глины", "Сделай горелку",
			"Поставь горелку у ядра"] and path.size() > 5 and path[5] == "Положи уголь в горелку", str(path.slice(0, 6)))
	ok("хватило двух горелок, смеситель не понадобился", _made.size() == 2 and path.count("Сделай горелку") == 2, str(_made))
	ok("у каждого шага есть картинка и слова «как»", clear)
	var turns: int = path.count("Поверни горелку к ядру")
	print("  ЗАМЕР путь: ", " → ".join(PackedStringArray(path)))
	print("  ЗАМЕР дуги: %d шагов по карточке, из них поворотов %d" % [path.size(), turns])


func _aim() -> void:
	for c in _made:
		_drop(c)
	_made.clear()
	await wait(0.2)
	for id in ITEMS:
		player.inv.remove_id(id, player.inv.count_of(id))
	# Горелка лагеря в стороне: её луч не про ядро.
	var camp: Vector2i = _core + Vector2i(-ArcGoal.NEAR - 1, 0)
	World.set_tile(camp.x, camp.y, IDs.T.AIR)
	var far: Burner = put_burner(camp, IDs.I.COAL, 2)
	ok("горелку лагеря карточка не трогает", far != null and _step().get("text", "") == "Накопай 4 камня", str(_step()))
	_drop(camp)
	await _bud_burner()
	var off: Vector2i = _core + Vector2i(-4, -2)
	var b: Burner = put_burner(off, IDs.I.COAL, 0)
	await wait(0.2)
	ok("горелка не в ряд с ядром — «Переставь горелку», стрелка к ней", _step().get("text", "") == "Переставь горелку"
			and b != null and _step().get("at") == b.global_position, str(_step()))
	_drop(off)
	await wait(0.1)
	var wall: Vector2i = _core + Vector2i(-2, 0)
	_made = [_core + Vector2i(-4, 0)]
	b = put_burner(_made[0], IDs.I.COAL, 0)
	World.set_tile(wall.x, wall.y, IDs.T.STONE)
	await wait(0.2)
	ok("на пути луча камень — «Убери блоки перед лучом»", _step().get("text", "") == "Убери блоки перед лучом", str(_step()))
	World.set_tile(wall.x, wall.y, IDs.T.AIR)
	put_machine("Chest", wall, 0)
	await wait(0.2)
	ok("на пути луча другая постройка — «Переставь горелку», а не «Убери блоки»", _step().get("text", "") == "Переставь горелку"
			and String(_step().get("detail", "")).contains("другая постройка"), str(_step()))
	_drop(wall)
	b.enabled = false
	ok("горелка выключена — «Включи горелку»", _step().get("text", "") == "Включи горелку", str(_step()))
	b.enabled = true
	World.beams.mark_dirty()
	await wait(0.3)
	ok("путь свободен — красная дуга горит", (Game.core_arcs & 1) != 0, str(Game.core_arcs))


## Росток света посадили у ядра: его горелку карточка к ядру не зовёт — ни горящую, ни погасшую, — и говорит, почему
## нужна ещё одна.
func _bud_burner() -> void:
	var home: Vector2i = _core + Vector2i(-6, 0)
	var at: Vector2i = _core + Vector2i(-4, 0)
	var bud: LightBud = put_machine("LightBud", home, 0) as LightBud
	var b: Burner = put_burner(at, IDs.I.COAL, 2)
	await wait(0.2)
	var said: Array = [_step()]
	var lit: int = bud.lit
	b.fuel = []
	b.burn_left = 0.0
	b.color = 0
	World.beams.mark_dirty()
	await wait(0.2)
	said.append(_step())
	var words: Array = said.map(func(c: Dictionary) -> Array: return [c.get("text"), String(c.get("detail")).contains("растит росток")])
	ok("горелку ростка карточка к ядру не зовёт: «Накопай 4 камня» — ядру нужна своя", lit == Beams.R and bud.lit == 0
			and words == [["Накопай 4 камня", true], ["Накопай 4 камня", true]], str(said))
	b.dir = 0
	ok("отвернулась к ядру — снова его: «Накопай уголь»", _step().get("text", "") == "Накопай уголь"
			or String(_step().get("text", "")).begins_with("Возьми из сундука"), str(_step()))
	_drop(at)
	_drop(home)
	await wait(0.1)


func _chest() -> void:
	var at: Vector2i = _core + Vector2i(5, 0)
	if not MachineBase.place_machine("Chest", at):
		ok("сундук у ядра", false)
		return
	var chest: Chest = World.machines.get(at) as Chest
	chest.receive_item(IDs.I.COPPER_ORE, 3)
	var c: Dictionary = _step()
	ok("медная руда в сундуке рядом — «Возьми из сундука», стрелка к нему", String(c.get("text", "")).begins_with("Возьми из сундука · ")
			and c.get("at") == World.cell_to_world(at) and int(c.get("icon", -1)) == IDs.I.COPPER_ORE, str(c))
	for s in chest.slots:
		s.count = 0
		s.id = IDs.I.NONE
	_drop(at)


func _phone() -> void:
	var words: String = "Щёлкай по горелке правой кнопкой мыши, пока луч не попадёт в ядро"
	var touch0: bool = UI.touch_on
	UI.touch_on = true
	var said: String = HUD.device_words(words)
	UI.touch_on = touch0
	ok("на телефоне поворот — без слов мыши", said.begins_with("Тапай горелку") and not said.contains("мыши"), said)
