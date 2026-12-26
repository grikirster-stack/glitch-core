extends ScenarioBase
## Карточка «Сейчас» ведёт к схемам автоматики (SchemeGoal; docs/workers.md § 4, docs/logic.md, «Схемы
## хозяйства», #1516). Игра ребёнка 23.12.2026: три удочки, корзина, копилки — и ни одного огонька за вечер.
##  * груз стоит пять минут, рыбы в пруду мало — «Схема «Пруд дышит»»: издали — «Иди к постройке», у
##    удочки — «Открой схему», тап открывает её страницу; каждую схему карточка предлагает один раз;
##  * «Построить по схеме» — карточка ведёт за деталями сразу: сырьё со счётом на все детали, сундук двора,
##    рецепт, призрак, и потом снова груз;
##  * готовая деталь и сырьё в своём сундуке — «Возьми из сундука»; груз со склада и чужой сундук не в счёт;
##    ничей сундук — только найденный: тайник руины, где котик ещё не был, карточка не выдаёт;
##  * занятая клетка — «Освободи место»; закрытый рецепт — где его открыть;
##  * призрак стоит без дела пять минут — снова груз; дело сдвинулось — снова он; мастерская молчит.

const FLOOR_W: int = 60
const ROD_X: int = 16
const POND_W: int = 8
const FAR_X: int = 50

var _v: Voyage = null
var _hud: HUD = null
var _o: Vector2i = Vector2i.ZERO
var _board: Vector2i = Vector2i.ZERO
var _had: Dictionary = {}
var _seen_items: Dictionary = {}
var _time0: float = 0.0


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_v = Game.voyage
	_hud = UI.hud
	_time0 = Game.game_time
	_seen_items = player.inv.seen_items.duplicate()
	for id: int in [IDs.I.LOG, IDs.I.STONE, IDs.I.COAL, IDs.I.SAND, IDs.I.GLASS, IDs.I.COPPER_ORE, IDs.I.COPPER_INGOT,
			IDs.I.EMBER, IDs.I.SENSOR, IDs.I.WORK_ROD]:
		_had[id] = player.inv.count_of(id)
	_empty_bag()
	var row: int = stand_in_corridor(2) - 1
	_board = Vector2i(World.beacon_cell.x + 3, row)
	var stood: bool = MachineBase.place_machine("Storage", _board) \
			and MachineBase.place_machine("Chest", _board + Vector2i.RIGHT)
	_v._recount()
	_v._cargo_cheer()
	ok("склад стоит, груз — для «Снега»", stood and _v.board_cell == _board and not _v.cargo_need.is_empty())
	_o = Vector2i(World.W / 2 - 70, 14)
	_clear_yard()
	Game.workers_waiting.clear()
	Game.farm.clear()
	Game.waters_key = ""
	Fishery.ensure()
	SchemeAdvice.reset()
	FarmGoal.reset()
	for id: int in [IDs.I.FISH_PAIL, IDs.I.EMBER, IDs.I.SENSOR, IDs.I.COPPER_INGOT, IDs.I.GLASS]:
		player.inv.mark_seen(id)
	var rod: WorkRod = _rod()
	_put("Chest", ROD_X - 12)
	_put("Pail", ROD_X - 14)
	await _offer(rod)
	await _build(rod)
	_chests(rod)
	_busy(rod)
	_rest(rod)
	_words()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ПРЕДЛОЖИТЬ

func _offer(rod: WorkRod) -> void:
	stand_at_cell(_o + Vector2i(FAR_X, 0))
	FarmGoal._offer_turn = FarmGoal.START.find(FarmGoal.SCHEME)
	ok("совет есть, но груз ещё не простоял своё — карточка о грузе", _cargo()
			and SchemeAdvice.picks(player).any(func(e) -> bool: return e["title"] == SchemeAdvice.POND), _seen())
	_pass(FarmGoal.KEEP_SEC + 1.0)
	_look()
	ok("груз стоит — карточка о схеме, а котик далеко: «Иди к постройке»", _hud.card_text == "Схема «Пруд дышит»"
			and _hud.tracker_title == "Автоматика двора" and _hud.tracker_detail.contains("Иди к постройке: ") and _hud._card_scheme < 0
			and _aims(rod.cell), _seen())
	stand_at_cell(_o + Vector2i(ROD_X - 6, 0))
	_look()
	ok("у удочки — «Открой схему на карточке» и почему", _hud.tracker_detail.contains("Открой схему на карточке")
			and _hud.tracker_detail.contains("Рыбы в пруду мало") and _hud._guide_card_action() == "Схема", _seen())
	_tap()
	ok("тап открывает страницу «Пруд дышит»", UI.schemes.visible
			and UI.schemes.page == SchemeAdvice.page_of(SchemeAdvice.POND), str(UI.schemes.page))
	UI.schemes.close()
	_pass(FarmGoal.KEEP_SEC + 1.0)
	ok("не заинтересовала — снова груз", _cargo(), _seen())
	FarmGoal._offer_turn = FarmGoal.START.find(FarmGoal.SCHEME)
	_pass(FarmGoal.KEEP_SEC + 1.0)
	_look()
	ok("второй раз ту же схему карточка не предлагает", not _hud.card_text.begins_with("Схема"), _seen())
	await wait(0.1)


# ------------------------------------------------------------------ СОБРАТЬ

func _build(rod: WorkRod) -> void:
	FarmGoal.reset()
	_empty_bag()
	var g: GhostPlan = _ghost(rod)
	ok("призрак встал к удочке, двух блоков нет", g.pending() == 2 and g.cells.size() == 3, str(g.pending()))
	_look()
	ok("груз не ждёт пяти минут — карточка о деталях, счёт блоков", _hud.card_text.begins_with("Деталь схемы · ")
			and _hud.card_have == 1 and _hud.card_need == 3 and _hud.tracker_title == "Схема «Пруд дышит»", _seen())
	var sum: Dictionary = {}
	for id: int in [IDs.I.EMBER, IDs.I.SENSOR]:
		_sum(id, 1, sum)
	var wants: Dictionary = SchemeGoal._wants(player, SchemeGoal._lack(g, player.inv))["raws"]
	var same: bool = wants.size() == sum.size()
	for id in sum:
		same = same and wants.has(id) and int(wants[id]["need"]) == int(sum[id])
	ok("сырьё посчитано на обе детали сразу", same, "%s | %s" % [wants, sum])
	# Как ребёнок: карточка назвала сырьё — принёс, назвала рецепт — сделал.
	var steps: PackedStringArray = []
	for i in 24:
		_look()
		if _hud.card_text == "Нажми на призрак":
			break
		steps.append(_hud.card_text + " | " + _hud.tracker_detail)
		if _hud._card_make > 0:
			_craft(_hud._card_make)
			continue
		wants = SchemeGoal._wants(player, SchemeGoal._lack(g, player.inv))["raws"]
		var named: int = 0
		for id in wants:
			if _hud.tracker_detail.contains("%s %d/%d" % [DB.item_name(id), int(wants[id]["have"]), int(wants[id]["need"])]):
				named = id
		if named == 0:
			break
		player.inv.add(named, int(wants[named]["need"]) - int(wants[named]["have"]))
	_look()
	ok("по карточке собраны обе детали до первого призрака или первая — и сразу на место",
			_hud.card_text == "Нажми на призрак" and _hud.tracker_detail.contains("Сюда встанет"), "%s || %s" % [_seen(), "; ".join(steps)])
	var raws: int = 0
	for line in steps:
		raws += int(line.contains("/"))
	ok("за каждым сырьём — один раз", raws <= sum.size(), "; ".join(steps))
	for i in 12:
		_look()
		if g.pending() == 0:
			break
		if _hud._card_make > 0:
			_craft(_hud._card_make)
			continue
		var at: Vector2i = World.world_to_cell(_hud.card_at)
		var e = g._by_cell.get(at)
		if _hud.card_text != "Нажми на призрак" or e == null:
			break
		player.inv.remove_id(int(e["item"]), 1)
		MachineBase.place_machine(String(e["kind"]), at)
		g._check()
	ok("стрелка вела к клеткам призрака — схема собрана", g.pending() == 0, _seen())
	ok("собрано — снова груз", _cargo(), _seen())
	await wait(0.1)
	_strip(rod)


## Готовое лежит в сундуке: ребёнок 23.12.2026 за вечер открывал сундуки десятки раз.
func _chests(rod: WorkRod) -> void:
	_empty_bag()
	var g: GhostPlan = _ghost(rod)
	var box: Chest = World.machines[_o + Vector2i(ROD_X - 12, 0)] as Chest
	box.slots[0] = ItemStack.new(IDs.I.SENSOR, 1)
	_look()
	ok("датчик в своём сундуке — «Возьми из сундука»", _hud.card_text == "Возьми из сундука · " + DB.item_name(IDs.I.SENSOR)
			and _aims(box.cell), _seen())
	box.owner_uid = 777
	_look()
	ok("чужой сундук карточка не трогает", _hud.card_text.begins_with("Деталь схемы"), _seen())
	# Ничей сундук — тайник руины: пока его клетка в тумане, котик о нём не знает.
	box.owner_uid = -1
	var fog: int = box.cell.y * World.W + box.cell.x
	var open: int = World.explored[fog]
	World.explored[fog] = 0
	_look()
	ok("ничей сундук в тумане карточка не выдаёт", _hud.card_text.begins_with("Деталь схемы"), _seen())
	World.explored[fog] = 1
	_look()
	ok("нашёл его — «Возьми из сундука»", _hud.card_text == "Возьми из сундука · " + DB.item_name(IDs.I.SENSOR)
			and _aims(box.cell), _seen())
	World.explored[fog] = open
	box.owner_uid = WormPets.uid_of(player)
	box.slots[0] = ItemStack.new(IDs.I.COPPER_INGOT, 9)
	_look()
	ok("слитки в сундуке — тоже оттуда, а не из-под земли", _hud.card_text == "Возьми из сундука · "
			+ DB.item_name(IDs.I.COPPER_INGOT), _seen())
	box.slots[0] = null
	_look()
	ok("сундук пуст — снова сырьё", _hud.card_text.begins_with("Деталь схемы"), _seen())
	# Склад рядом с двором: груз из него — в котолёт.
	var need: Dictionary = _v.cargo_need
	var board: Vector2i = _v.board_cell
	_v.board_cell = box.cell + Vector2i.LEFT
	_v.cargo_need = {IDs.I.COPPER_INGOT: 5}
	box.slots[0] = ItemStack.new(IDs.I.COPPER_INGOT, 9)
	var cargo_safe: bool = SchemeGoal._in_chest(g, player, {IDs.I.COPPER_INGOT: IDs.I.EMBER}).is_empty()
	box.slots[0] = ItemStack.new(IDs.I.SENSOR, 1)
	var part_ok: bool = SchemeGoal._in_chest(g, player, {IDs.I.SENSOR: IDs.I.SENSOR}).get("cell") == box.cell
	ok("груз со склада на схему не берут, а деталь — можно", cargo_safe and part_ok)
	_v.board_cell = board
	_v.cargo_need = need
	box.slots[0] = null
	var seen: Dictionary = player.inv.seen_items
	player.inv.seen_items = {}
	var shut: Dictionary = SchemeGoal.build(player)
	ok("рецепт закрыт — карточка говорит, где его открыть", String(shut.get("text", "")).begins_with("Деталь схемы · ")
			and String(shut.get("detail", "")) != "" and not shut.has("make"), str(shut))
	player.inv.seen_items = seen
	GhostPlan.stop()


## В клетке призрака порода: сначала освободить.
func _busy(rod: WorkRod) -> void:
	_empty_bag()
	var g: GhostPlan = _ghost(rod)
	player.inv.add(IDs.I.EMBER, 1)
	player.inv.add(IDs.I.SENSOR, 1)
	var free: Array = g.cells.filter(func(e) -> bool: return not e["done"])
	for e in free:
		World.set_tile(e["c"].x, e["c"].y, IDs.T.STONE)
	_look()
	ok("клетки заняты породой — «Освободи место для схемы»", _hud.card_text == "Освободи место для схемы", _seen())
	World.set_tile(free[0]["c"].x, free[0]["c"].y, IDs.T.AIR)
	_look()
	ok("одна свободна — сначала она", _hud.card_text == "Нажми на призрак" and _aims(free[0]["c"]), _seen())
	World.set_tile(free[1]["c"].x, free[1]["c"].y, IDs.T.AIR)
	stand_at_cell(_o + Vector2i(FAR_X, 0))
	_look()
	ok("всё собрано, а котик ушёл — карточка зовёт к призраку", _hud.card_text == "Нажми на призрак", _seen())
	stand_at_cell(_o + Vector2i(ROD_X - 6, 0))
	GhostPlan.stop()
	ok("призрак убран — снова груз", _cargo(), _seen())


## Призрак забыли: карточка не держится за него.
func _rest(rod: WorkRod) -> void:
	FarmGoal.reset()
	_empty_bag()
	_ghost(rod)
	_look()
	_pass(FarmGoal.KEEP_SEC - 1.0)
	_look()
	ok("почти пять минут — ещё схема", _hud.tracker_title.begins_with("Схема"), _seen())
	_pass(2.0)
	ok("пять минут без дела — снова груз", _cargo(), _seen())
	player.inv.add(IDs.I.COAL, 1)
	_look()
	ok("принёс уголь — снова схема", _hud.tracker_title.begins_with("Схема"), _seen())
	Game.creative = true
	ok("в мастерской карточка молчит", SchemeGoal.build(player).is_empty())
	Game.creative = false
	GhostPlan.stop()


## Все строки карточки — на шести языках, без русских букв и не длиннее шести слов.
func _words() -> void:
	var language: String = Tr.language()
	var bad: PackedStringArray = []
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var lines: Array = [Tr.s("Нажми на призрак"), Tr.s("Освободи место для схемы"), Tr.s("Автоматика двора"),
				Tr.s("Открой схему на карточке"), Tr.s("Убери то, что стоит в красной клетке"), Tr.s("Пригодится для схемы"),
				Tr.s("Иди к постройке: %s"), Tr.s("Сюда встанет: %s")]
		for id: int in [IDs.I.EMBER, IDs.I.SENSOR, IDs.I.COPPER_INGOT]:
			lines.append(SchemeGoal._named("Деталь схемы", id))   # i18n: таблица
			lines.append(SchemeGoal._named("Возьми из сундука", id))   # i18n: таблица
		for title: String in [SchemeAdvice.POND, SchemeAdvice.LOCK, SchemeAdvice.BURN, SchemeAdvice.HAUL]:
			lines.append(Tr.s("Схема «%s»") % GhostPlan.title_shown(title))
		for line: String in lines:
			if lang != "ru" and has_cyrillic(line):
				bad.append("%s: %s" % [lang, line])
	Tr.set_language(language, false)
	ok("слова карточки — на шести языках", bad.is_empty(), " | ".join(bad))


# ------------------------------------------------------------------ ПЛОЩАДКА

func _ghost(rod: WorkRod) -> GhostPlan:
	stand_at_cell(_o + Vector2i(ROD_X - 6, 0))
	var spot: Dictionary = GhostPlan.spot_for(player, SchemeBook.PAGES[SchemeAdvice.page_of(SchemeAdvice.POND)], rod.cell)
	return GhostPlan.start(spot["s"], spot["at"])


## Сырьё предмета id до самого низа рецептов, как его считает человек на бумаге.
func _sum(id: int, n: int, sum: Dictionary) -> void:
	var r: Dictionary = {} if OreGoal.is_ore(id) else ItemNotes.recipe_of(id)
	if r.is_empty():
		sum[id] = int(sum.get(id, 0)) + n
		return
	for part in r["in"]:
		_sum(int(part), int(r["in"][part]) * ceili(float(n) / float(r["amount"])), sum)


func _craft(id: int) -> void:
	var r: Dictionary = ItemNotes.recipe_of(id)
	for part in r["in"]:
		player.inv.remove_id(int(part), int(r["in"][part]))
	player.inv.add(id, int(r["amount"]))


func _clear_yard() -> void:
	for x in range(_o.x - 3, _o.x + FLOOR_W + 3):
		for y in range(_o.y - 8, _o.y + 5):
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), 0)
		for y in range(_o.y + 1, _o.y + 5):
			World.set_tile(x, y, IDs.T.STONE)


func _put(kind: String, x: int) -> MachineBase:
	var m: MachineBase = put_machine(kind, _o + Vector2i(x, 0), 0)
	if m != null and m.has_method("stamp"):
		m.call("stamp", player)
	elif m is Chest:
		(m as Chest).owner_uid = WormPets.uid_of(player)
	return m


## Удочка с рыбаком у пруда, где рыбы меньше трети.
func _rod() -> WorkRod:
	for x in range(_o.x + ROD_X + 1, _o.x + ROD_X + 1 + POND_W):
		for y in [_o.y + 1, _o.y + 2]:
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), World.FLUID_MAX)
	var rod: WorkRod = _put("Rod", ROD_X) as WorkRod
	rod.take_worker(0, Game.day_number, rod.cell)
	rod._look()
	rod.body()["fish"] = float(rod.fish_cap) * 0.3
	rod._look()
	return rod


## Собранную схему убрать, удочку оставить.
func _strip(rod: WorkRod) -> void:
	GhostPlan.stop()
	for c in World.machines.keys():
		if World.machines[c] is Ember or World.machines[c] is BeamSensor:
			var d: Vector2i = ((c as Vector2i) - rod.cell).abs()
			if maxi(d.x, d.y) <= 8:
				remove_machine(c)


func _aims(c: Vector2i) -> bool:
	var goal: Vector2 = _v.card(true).get("at", Vector2.INF)
	return goal != Vector2.INF and World.world_to_cell(goal) == c


func _tap() -> void:
	var press: InputEventMouseButton = InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	_hud._on_card_input(press)


func _cargo() -> bool:
	_look()
	return _hud.card_text.begins_with("Собери груз · ")


func _look() -> void:
	_hud._compute_tracker()


func _pass(sec: float) -> void:
	Game.game_time += sec


func _seen() -> String:
	return "%s %d/%d · %s · %s" % [_hud.card_text, _hud.card_have, _hud.card_need, _hud.tracker_title, _hud.tracker_detail]


func _empty_bag() -> void:
	for id in _had:
		var n: int = player.inv.count_of(id)
		if n > 0:
			player.inv.remove_id(id, n)


func _cleanup() -> void:
	GhostPlan.stop()
	for c in World.machines.keys():
		var at: Vector2i = c
		if at.x >= _o.x - 3 and at.x < _o.x + FLOOR_W + 3 and at.y <= _o.y + 4:
			var m = World.machines[c]
			if m is Workplace:
				(m as Workplace).worker = 0
			remove_machine(at)
	_clear_yard()
	for at: Vector2i in [_board, _board + Vector2i.RIGHT]:
		remove_machine(at)
	_v._recount()
	_empty_bag()
	for id in _had:
		if int(_had[id]) > 0:
			player.inv.add(id, int(_had[id]))
	player.inv.seen_items = _seen_items
	Game.game_time = _time0
	Game.workers_waiting.clear()
	FarmGoal.reset()
	SchemeAdvice.reset()
	_hud._compute_tracker()
	UI.hud.clear_notes()
	player.invuln = 0.0
