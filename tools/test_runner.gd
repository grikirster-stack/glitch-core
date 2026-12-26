extends Node
## Автотест игровой логики: копание, подбор, крафт, сундук, горелка, фантомы, релей.
## Плюс секция «== Анимации ==» — общий код из tools/anim_test.gd (issue #6).
## Индекс питания снят вместе с ТЭЦ (#170).
## секции «== Данные ==» и «== Сутки ==» — согласованность IDs/DB/Balance и цикл смены (#24),
## секция «== Лор ==» — общий код из tools/lore_test.gd (issue #26),
## секция «== Звук ==» — общий код из tools/sfx_test.gd (issue #36),
## секция «== Тайники руин ==» — сундуки и таблички руин (issue #35),
## секция «== Сохранение ==» — общий код из tools/save_test.gd (issue #37),
## секция «== Небесный тайник ==» — обломок в небе (issue #60),
## секция «== Размер интерфейса ==» — tools/ui_scale_test.gd (#159),
## секция «== Хотбар ==» — tools/hotbar_test.gd (#161),
## секция «== Меню и профиль ==» — общий код из tools/menu_test.gd (ADR-002, MP-B, #87).
## секция «== Обновления ==» — тоже оттуда (#300): разбор релиза без сети.
## Запускается из main.gd флагом `--test`.
##
## Все паузы отсчитываются по реальному времени, а не по кадрам: в headless-режиме
## частота кадров не гарантирована, а симуляция машин идёт по delta.

## Общий код проверок анимаций: тот же самый, что и в отдельном
## tools/anim_test.gd (issue #6). Дублирования нет — файл подключается один раз.
const AnimTestScript = preload("res://tools/anim_test.gd")
## Общий код проверок генеративного лора: tools/lore_test.gd (issue #26).
const LoreTestScript = preload("res://tools/lore_test.gd")
## Общий код проверок процедурного звука: tools/sfx_test.gd (issue #36).
const SfxTestScript = preload("res://tools/sfx_test.gd")
## Общий код проверок сохранения: tools/save_test.gd (issue #37).
const SaveTestScript = preload("res://tools/save_test.gd")
## Общий код проверок профиля и меню: tools/menu_test.gd (ADR-002, MP-B, #87).
const MenuTestScript = preload("res://tools/menu_test.gd")
## Размер интерфейса: tools/ui_scale_test.gd (#159).
const UiScaleTestScript = preload("res://tools/ui_scale_test.gd")
## Хотбар 6/10: tools/hotbar_test.gd (#161).
const HotbarTestScript = preload("res://tools/hotbar_test.gd")

var scene: Node = null
var step: int = 0
var player: Node = null
var fails: int = 0
var checks: int = 0
var anim: Node = null
var power: Node = null
var lore: Node = null
var sfx_t: Node = null
var save_t: Node = null
var menu_t: Node = null   ## меню и профиль (MP-B, #87)
var ui_scale_t: Node = null   ## размер интерфейса (#159)
var hotbar_t: Node = null     ## хотбар 6/10 (#161)

var _wait_until_ms: int = 0

# Замер времени кадра (только предупреждение, провалом не считаем).
var _frame_us: int = 0
var _frame_n: int = 0
var _frame_sum_ms: float = 0.0
var _frame_max_ms: float = 0.0
var _frame_slow: int = 0

var mine_cell: Vector2i = Vector2i.ZERO
var chest_cell: Vector2i = Vector2i.ZERO
var gen_cell: Vector2i = Vector2i.ZERO
var water_hole: Vector2i = Vector2i(-1, -1)
var water_src: Vector2i = Vector2i(-1, -1)
var _anim_wait_ms: int = 0
## Кадров, прожитых в ожидании секции анимаций (шаг 18 зовётся каждый кадр).
var _anim_wait_frames: int = 0
## Секция анимаций зависла, если прошло и столько мс по часам стены, и столько кадров. Одни
## часы стены роняли прогон на занятой машине: кадр там идёт секундами, а сама секция
## (tools/anim_test.gd) проходит 96/96 — ей просто не хватало кадров.
const ANIM_WAIT_MS: int = 20000
const ANIM_WAIT_FRAMES: int = 1200

var _day0: int = 0            ## смена на момент проверки суток
var _day_signals: int = 0     ## сколько раз пришёл Game.day_started


func start(main_scene: Node) -> void:
	scene = main_scene
	_next(1, 0.5)


func _process(_delta: float) -> void:
	# Замер времени кадра: между кадрами считаем разницу Time.get_ticks_usec.
	# Это предупреждение, а не провал (см. секцию «== Производительность ==»).
	var now_us: int = Time.get_ticks_usec()
	if _frame_us > 0:
		var ms: float = float(now_us - _frame_us) / 1000.0
		_frame_n += 1
		_frame_sum_ms += ms
		if ms > _frame_max_ms:
			_frame_max_ms = ms
		if ms > 100.0:
			_frame_slow += 1
	_frame_us = now_us

	if step == 0:
		return
	if Time.get_ticks_msec() < _wait_until_ms:
		return
	match step:
		1: _t_world()
		2: _t_mine()
		3: _t_pickup()
		4: _t_craft()
		5: _t_machines()
		10: _t_phantom()
		11: _t_day_noon()
		12: _t_day_dawn()
		13: _t_day_result()
		14: _t_relay()
		34: _t_relay_done()
		15: _t_water_dig()
		16: _t_water_check()
		17: _t_anim_start()
		18: _t_anim_wait()
		21: _t_lore_start()
		22: _t_lore_wait()
		23: _t_sfx_start()
		24: _t_sfx_wait()
		25: _t_save_start()
		26: _t_save_wait()
		27: _t_menu_start()   # меню и профиль (MP-B, #87)
		28: _t_menu_wait()
		29: _t_finish()
		30: _t_ui_scale_start()   # размер интерфейса (#159)
		31: _t_ui_scale_wait()
		32: _t_hotbar_start()     # хотбар 6/10 (#161)
		33: _t_hotbar_wait()


func _ok(label: String, cond: bool, extra: String = "") -> void:
	checks += 1
	if cond:
		print("  OK   %s %s" % [label, extra])
	else:
		fails += 1
		print("  FAIL %s %s" % [label, extra])


## Переход к следующему шагу с паузой в реальные секунды.
func _next(s: int, secs: float = 0.1) -> void:
	step = s
	_wait_until_ms = Time.get_ticks_msec() + int(secs * 1000.0)


# ------------------------------------------------------------------ тесты

func _t_world() -> void:
	print("== Мир ==")
	player = scene.get("player")
	_ok("игрок создан", player != null)
	_ok("мир сгенерирован", World.tiles.size() == World.W * World.H)
	_ok("терминалы есть", World.terminals.size() > 0, "n=%d" % World.terminals.size())
	_ok("центр лагеря пуст — ядро в сундуке", World.get_tile_v(World.beacon_cell) == IDs.T.AIR
			and World.machines.get(World.camp_chest_cell) is Chest)
	_ok("игрок не в стене", not World.rect_solid(Rect2(player.global_position - Vector2(6, 11), Vector2(12, 22))))
	_ok("задачи назначены", Game.tasks_total == World.terminals.size())
	_check_floating_trees()
	print("   инвентарь: ", _inv_dump())
	_check_data()
	_check_ruin_caches()
	_check_sky_cache()
	_check_defense()   # оборона (#31)
	_next(2)


## Деревья — только новые (отзыв: «старые деревья не вписываются»): свечников из
## тайлов в мире нет, зато сакур, яблонь и пальм-растений хватает; ничего не висит.
func _check_floating_trees() -> void:
	var bad: Array = World.floating_tree_cells()
	_ok("деревья не висят в воздухе", bad.is_empty(), str(bad.slice(0, 6)))
	var st: Dictionary = _tree_stats()
	_ok("свечников из тайлов нет — только новые деревья", int(st["trees"]) == 0,
			"стволов-тайлов %d" % int(st["trees"]))
	# Нижнюю границу держит сам генератор (World._fill_trees, #925): на сидах, где ровной травы
	# мало, он досаживает сакуры и яблони. Подробно и на бедных сидах — сценарий trees_min.
	var grown: int = World.fruit_trees()
	_ok("деревьев в мире достаточно", grown >= World.TREES_MIN, "сакур, яблонь и пальм %d из %d" % [grown, World.TREES_MIN])


## Статистика по деревьям: сколько деревьев, какая минимальная высота ствола
## и какая ширина кроны у самого скромного дерева.
## Крона считается в пределах ±2 клеток от ствола: иначе листва соседних
## деревьев слипается и ширина получается завышенной.
func _tree_stats() -> Dictionary:
	var trees: int = 0
	var min_trunk: int = 999
	var min_crown: int = 999
	for x in range(World.W):
		var ground: int = World.surface[x]
		var h: int = 0
		for y in range(ground - 1, maxi(ground - 12, 0), -1):
			if World.get_tile(x, y) != IDs.T.TREE:
				break
			h += 1
		if h == 0:
			continue
		trees += 1
		min_trunk = mini(min_trunk, h)
		var crown: int = 0
		for row in range(ground - h - 8, ground - h):
			var w: int = 0
			for c in range(x - 2, x + 3):
				if World.get_tile(c, row) == IDs.T.LEAVES:
					w += 1
			crown = maxi(crown, w)
		min_crown = mini(min_crown, crown)
	return {"trees": trees, "min_trunk": min_trunk, "min_crown": min_crown}


func _inv_dump() -> String:
	var parts: Array = []
	for i in range(player.inv.slots.size()):
		var s: ItemStack = player.inv.slots[i]
		if not s.is_empty():
			parts.append("%s x%d" % [DB.item_name(s.id), s.count])
	return ", ".join(parts)


func _t_mine() -> void:
	print("== Добыча ==")
	var pc: Vector2i = World.world_to_cell(player.global_position)
	mine_cell = Vector2i(-1, -1)
	for dx in range(-6, 7):
		for dy in range(0, 3):
			var c: Vector2i = pc + Vector2i(dx, dy)
			var t: int = World.get_tile_v(c)
			if t == IDs.T.AIR:
				continue
			if DB.tile_hard(t) > 100.0:
				continue
			if DB.tile_drop(t) == IDs.I.NONE:
				continue
			mine_cell = c
			break
		if mine_cell.x >= 0:
			break
	_ok("найден тайл для добычи", mine_cell.x >= 0, str(mine_cell))
	if mine_cell.x < 0:
		_next(3)
		return
	var before: int = World.get_tile_v(mine_cell)
	var guard: int = 0
	while World.get_tile_v(mine_cell) == before and guard < 300:
		player._do_mining(mine_cell, 0.25)
		guard += 1
	_ok("тайл сломан", World.get_tile_v(mine_cell) == IDs.T.AIR, "вызовов %d" % guard)
	# Подходим к дропу, чтобы он подобрался
	player.global_position = World.cell_to_world(mine_cell) - Vector2(0, 12)
	_next(3, 2.0)


func _t_pickup() -> void:
	print("== Подбор ==")
	var total: int = 0
	for i in range(player.inv.slots.size()):
		var s: ItemStack = player.inv.slots[i]
		if not s.is_empty():
			total += s.count
	_ok("предметы в инвентаре", total > 0, "всего %d" % total)
	_next(4)


func _t_craft() -> void:
	print("== Крафт ==")
	# Регресс: id предметов не должны «съезжать» относительно enum.
	_ok("названия предметов на месте",
			DB.item_name(IDs.I.COPPER_ORE) == "Медная руда"
			and DB.item_name(IDs.I.LAMP) == "Фонарь"
			and DB.item_name(IDs.I.BURNER) == "Горелка")
	_ok("стак руды больше 1", DB.item_max_stack(IDs.I.COPPER_ORE) > 1)
	_ok("бур снят, горелка ставится", DB.item_place(IDs.I.DRILL) == ""
			and DB.item_place(IDs.I.BURNER) == "machine:Burner")
	var ore_before: int = player.inv.count_of(IDs.I.COPPER_ORE)
	player.inv.add(IDs.I.COPPER_ORE, 5)
	var recipes: Array = DB.recipes_for("hand")
	var found: Dictionary = {}
	for r in recipes:
		if int(r["out"]) == IDs.I.COPPER_INGOT:
			found = r
	_ok("есть рецепт медного слитка", not found.is_empty())
	if not found.is_empty():
		var panel: InventoryPanel = UI.panel
		panel.open(player)
		panel._craft(found)
		var ing: int = player.inv.count_of(IDs.I.COPPER_INGOT)
		_ok("слиток получен", ing > 0, "count=%d" % ing)
		var ore_after: int = player.inv.count_of(IDs.I.COPPER_ORE)
		_ok("руда списана", ore_after < ore_before + 5,
				"было %d, стало %d" % [ore_before, ore_after])
		# Регресс: клик мышью по рецепту (не прямой вызов) не должен падать.
		# Раньше прямоугольник слота считался тернарником внутри вызова Rect2,
		# и без сундука получалось Rect2(Rect2, Vector2) — «Nonexistent 'Rect2'
		# constructor»: выплавка меди на клик не работала.
		var ing_before: int = player.inv.count_of(IDs.I.COPPER_INGOT)
		panel.scroll = 0
		panel._click(panel._recipe_row_rect(0).position + Vector2(10, 10), false)
		var ing_after: int = player.inv.count_of(IDs.I.COPPER_INGOT)
		_ok("клик по рецепту крафтит и не падает", ing_after > ing_before,
				"до %d, после %d" % [ing_before, ing_after])
		panel.close()
	_next(5)


func _t_machines() -> void:
	print("== Постройки ==")
	var bx: int = World.beacon_cell.x
	var base: int = World.beacon_cell.y
	chest_cell = Vector2i(bx - 30, base + 6)
	gen_cell = Vector2i(bx - 32, base + 6)
	for i in 4:
		for dy in range(-1, 2):
			World.set_tile(gen_cell.x + i, gen_cell.y + dy, IDs.T.AIR)
			World.set_tile(chest_cell.x + i, chest_cell.y + dy, IDs.T.AIR)
	_ok("сундук поставлен", MachineBase.place_machine("Chest", chest_cell))
	_ok("горелка поставлена", MachineBase.place_machine("Burner", gen_cell))
	_ok("бур больше не ставится", not MachineBase.place_machine("Drill", chest_cell + Vector2i(2, 0)))
	var burner = World.machines.get(gen_cell)
	if burner != null and burner.has_method("add_fuel"):
		burner.add_fuel(IDs.I.COAL, 2)
	var chest: Chest = World.machines.get(chest_cell)
	var took: bool = chest != null and chest.receive_item(IDs.I.STONE, 3) == 0
	_ok("сундук принял камень", took)
	_next(10, 0.3)


func _t_phantom() -> void:
	print("== Фантомы ==")
	var before: int = get_tree().get_nodes_in_group("phantom").size()
	Threat.spawn_in_cave("echo")   # спавн ведёт директор угрозы (#27)
	var after: int = get_tree().get_nodes_in_group("phantom").size()
	_ok("фантом заспавнен", after > before, "%d -> %d" % [before, after])
	var phs: Array = get_tree().get_nodes_in_group("phantom")
	if phs.size() > 0:
		var ph: Node = phs[0]
		var hp0: float = ph.hp
		ph.take_damage(50.0, Vector2.ZERO)
		_ok("фантом получает урон", ph.hp < hp0, "hp=%d" % int(ph.hp))
	_next(11)


# ------------------------------------------------------------ данные (ADR-001, #24)

## Согласованность данных: id предметов совпадают с IDs.I, рецепты ссылаются
## на существующие предметы и узлы технологий, у каждого тайла и предмета есть
## текстура, константы Balance положительные.
func _check_data() -> void:
	print("== Данные ==")
	# IDs.I ↔ DB.item_defs: каждый id описан, лишних нет.
	var missing: Array = []
	for v in IDs.I.values():
		if not DB.item_defs.has(int(v)):
			missing.append(int(v))
	_ok("все IDs.I описаны в DB", missing.is_empty() and DB.item_defs.size() == IDs.I.size(),
			"нет %s, в DB %d, в IDs %d" % [str(missing), DB.item_defs.size(), IDs.I.size()])
	# Рецепты: выход и входы существуют. Поле tech снято (#169): выход из
	# BLUEPRINT_ORDER без чертежа скрыт, остальные открыты.
	var bad: Array = []
	for r in DB.recipes:
		if not DB.item_defs.has(int(r["out"])):
			bad.append(String(r["name"]) + ":out")
		for k in r["in"].keys():
			if not DB.item_defs.has(int(k)):
				bad.append(String(r["name"]) + ":in")
		if r.has("tech"):
			bad.append(String(r["name"]) + ":tech")
	_ok("рецепты ссылаются на существующие предметы", bad.is_empty(), str(bad))
	_ok("стальная стена без чертежа закрыта", not DB.recipe_unlocked({"out": IDs.I.STEEL_WALL}))
	_ok("маяк без чертежа закрыт", not DB.recipe_unlocked({"out": IDs.I.PHAROS}))
	_ok("сирена без чертежа закрыта", not DB.recipe_unlocked({"out": IDs.I.SIREN}))
	_ok("линза без чертежа закрыта", not DB.recipe_unlocked({"out": IDs.I.LENS}))
	_ok("смеситель без чертежа закрыт", not DB.recipe_unlocked({"out": IDs.I.MIXER}))
	_ok("накопитель без чертежа закрыт", not DB.recipe_unlocked({"out": IDs.I.ACCUMULATOR}))
	_ok("коллектор без чертежа закрыт", not DB.recipe_unlocked({"out": IDs.I.COLLECTOR}))
	var first: int = Game.give_next_blueprint()
	# BLUEPRINT_ORDER: первый доступный — смеситель (#165), маяк — следующий.
	_ok("первый чертёж — смеситель, маяк и стена закрыты", first == IDs.I.MIXER
			and Game.has_blueprint(IDs.I.MIXER) and DB.recipe_unlocked({"out": IDs.I.MIXER})
			and not DB.recipe_unlocked({"out": IDs.I.PHAROS})
			and not DB.recipe_unlocked({"out": IDs.I.STEEL_WALL}),
			"выдан %s" % DB.item_name(first))
	_ok("рецептов достаточно", DB.recipes.size() >= 12, "n=%d" % DB.recipes.size())
	# Релей: только существующие предметы, количества положительные.
	var bad_relay: bool = false
	for id in DB.relay_req.keys():
		if not DB.item_defs.has(int(id)) or int(DB.relay_req[id]) <= 0:
			bad_relay = true
	_ok("требования релея корректны", not bad_relay and DB.relay_req.size() >= 4, str(DB.relay_req))
	# Текстуры предметов: у каждого есть непрозрачные пиксели — ловит забытую форму.
	var blank_items: Array = []
	for id in DB.item_defs.keys():
		if int(id) == IDs.I.NONE:
			continue
		if _opaque_pixels(DB.item_texture(int(id)).get_image(), Vector2i.ZERO) == 0:
			blank_items.append(DB.item_name(int(id)))
	_ok("у каждого предмета есть текстура", blank_items.is_empty(), str(blank_items))
	# Атлас: каждый тайл, кроме воздуха, нарисован.
	var atlas: Image = DB.atlas_texture.get_image()
	var blank_tiles: Array = []
	for id in range(1, IDs.TILE_COUNT):
		var a: Vector2i = DB.atlas_of_tile[id]
		if _opaque_pixels(atlas, a * DB.TILE_SIZE) == 0:
			blank_tiles.append(DB.tile_name(id))
	_ok("каждый тайл нарисован", blank_tiles.is_empty(), str(blank_tiles))
	# Сверка блоков: что игрок ставит, то при копке и возвращается (глина, стекло, панель…).
	var no_return: Array = []
	for id in DB.item_defs.keys():
		var pl: String = DB.item_place(int(id))
		if pl.begins_with("tile:") and not DB.item_legacy(int(id)):
			var tid: int = int(pl.substr(5))
			if DB.tile_drop(tid) != int(id):
				no_return.append("%s → %s → %s" % [DB.item_name(int(id)), DB.tile_name(tid), DB.item_name(DB.tile_drop(tid))])
	_ok("поставленный блок копается обратно тем же предметом", no_return.is_empty(), str(no_return))
	# Сверка предметов (декабрь 2026): у каждого действующего предмета есть строка «что это
	# и зачем» и источник — раньше у предмета было только имя, а дверь и обшивка лежали
	# лишь в стартовом наборе. Справочник docs/blocks.md собран из этих же данных.
	var guide: GDScript = load("res://tools/item_guide_lib.gd")
	var item_problems: Array = guide.problems()
	_ok("у каждого предмета есть описание и источник", item_problems.is_empty(),
			"; ".join(PackedStringArray(item_problems.slice(0, 4))))
	# Разделы крафта (CraftCats): рецепт без раздела молча осел бы в «Основе».
	var craft_problems: Array = guide.craft_problems()
	_ok("каждый рецепт записан в раздел крафта", craft_problems.is_empty(),
			"; ".join(PackedStringArray(craft_problems.slice(0, 4))))
	# Подсказка рецепта под входом, которого не хватает, говорит, как его добыть: строка есть
	# у каждого входа и не длиннее строки «где взять».
	var no_how: Array = []
	for r in DB.recipes:
		for id in r["in"].keys():
			var how: String = ItemNotes.how_to_get(int(id))
			if (how == "" or how.length() > ItemNotes.SOURCE_MAX) and not no_how.has(DB.item_name(int(id))):
				no_how.append(DB.item_name(int(id)))
	_ok("у каждого входа рецепта есть строка «как добыть» не длиннее %d знаков" % ItemNotes.SOURCE_MAX, no_how.is_empty(),
			", ".join(PackedStringArray(no_how)))
	# Слова о глубине жил — как в генерации мира: уголь и медь сразу под землёй, железо
	# глубже меди, кристалл — с середины.
	_ok("подсказки о глубине жил не расходятся с миром", float(World.REGROW_DEPTH[IDs.T.COAL_ORE]) < 0.1
			and float(World.REGROW_DEPTH[IDs.T.COPPER_ORE]) < 0.1
			and float(World.REGROW_DEPTH[IDs.T.IRON_ORE]) > float(World.REGROW_DEPTH[IDs.T.COPPER_ORE]) + 0.1
			and float(World.REGROW_DEPTH[IDs.T.CRYSTAL_ORE]) >= 0.4
			and String(ItemNotes.VEINS[IDs.I.IRON_ORE]).contains("поглубже")
			and String(ItemNotes.VEINS[IDs.I.CRYSTAL]).contains("глубоко"), str(World.REGROW_DEPTH))
	_ok("дверь и обшивка делаются лапками", not guide.recipe_of(IDs.I.DOOR).is_empty()
			and not guide.recipe_of(IDs.I.SHEATH).is_empty())
	_ok("строка первой находки: имя, тире, описание со строчной — а «E» остаётся клавишей",
			ItemNotes.first_line(IDs.I.SCRAP).begins_with("Хлам — чинит")
			and ItemNotes.first_line(IDs.I.CAT_BED).begins_with("Лежанка — E — ")
			and ItemNotes.first_line(IDs.I.DRILL) == "", ItemNotes.first_line(IDs.I.SCRAP))
	_ok("справочник docs/blocks.md собран из игры (после правки — tools/item_guide.gd)",
			guide.table_in_doc() == guide.table()
			and guide.table_in_doc(guide.BLOCKS_BEGIN, guide.BLOCKS_END) == guide.blocks_table()
			and guide.table_in_doc(guide.CRAFTS_BEGIN, guide.CRAFTS_END) == guide.crafts_table())
	# Указатель документов: каждый docs/*.md назван в docs/README.md — новый документ
	# не теряется (раньше про червя и работников не знал даже README игры).
	var index: String = FileAccess.get_file_as_string("res://docs/README.md")
	var lost: Array = []
	for f in DirAccess.get_files_at("res://docs"):
		if f.ends_with(".md") and f != "README.md" and not index.contains("(%s)" % f):
			lost.append(f)
	_ok("каждый документ назван в указателе docs/README.md", index != "" and lost.is_empty(), str(lost))
	# Политика данных ссылается на код (таблица «Сверено с кодом»): переименовали функцию или
	# файл — политика не должна молча обещать то, чего в игре уже нет.
	var privacy_refs: Array = []
	var privacy_stale: Array = _stale_code_refs(FileAccess.get_file_as_string("res://docs/privacy.md"),
			"## Сверено с кодом", privacy_refs)
	_ok("политика данных ссылается на код, который есть", privacy_refs.size() >= 8 and privacy_stale.is_empty(),
			"ссылок %d, пропало: %s" % [privacy_refs.size(), str(privacy_stale)])
	# Английская политика (docs/en/privacy.md) — перевод русской: та же таблица, те же ссылки на код.
	var privacy_en_refs: Array = []
	var privacy_en_stale: Array = _stale_code_refs(FileAccess.get_file_as_string("res://docs/en/privacy.md"),
			"## Checked against the code", privacy_en_refs)
	_ok("английская политика данных ссылается на тот же код, что русская", privacy_en_stale.is_empty()
			and privacy_en_refs == privacy_refs, "пропало: %s; по-английски %s, по-русски %s" % [str(privacy_en_stale),
			str(privacy_en_refs), str(privacy_refs)])
	# Земля и трава дают глину, а не хлам (хлам — жилы хлама и руины).
	_ok("земля, трава и кочки дают глину", DB.tile_drop(IDs.T.DIRT) == IDs.I.CLAY
			and DB.tile_drop(IDs.T.GRASS) == IDs.I.CLAY and DB.tile_drop(IDs.T.MOSS) == IDs.I.CLAY
			and DB.tile_drop(IDs.T.SCRAP_ORE) == IDs.I.SCRAP)
	# Копаемость для копателя (§ 4.4): порода — да, построенное — нет.
	_ok("копатель роет породу, но не постройки",
			DB.tile_diggable(IDs.T.STONE) and DB.tile_diggable(IDs.T.DIRT)
			and not DB.tile_diggable(IDs.T.IRON_BLOCK) and not DB.tile_diggable(IDs.T.STEEL_WALL))
	# Balance: все числа положительные (INF — «никогда» — тоже положительное).
	var consts: Dictionary = load("res://scripts/core/balance.gd").get_script_constant_map()
	var nonpos: Array = []
	for k in consts.keys():
		_collect_nonpositive(consts[k], String(k), nonpos)
	_ok("константы Balance положительные", consts.size() >= 30 and nonpos.is_empty(),
			"констант %d, плохих %s" % [consts.size(), str(nonpos)])
	_check_style_v1(atlas)


# --- ADR-003 V1 (#103): палитра, варианты атласа, биомы по глубине -----------
func _check_style_v1(atlas: Image) -> void:
	# Каждый вариант атласа нарисован и твёрдые тайлы непрозрачны целиком («всё квадратное»).
	var holes: Array = []
	for id in range(1, IDs.TILE_COUNT):
		for v in DB.VARIANTS:
			var c: Vector2i = DB.atlas_var[id * DB.VARIANTS + v]
			var n: int = _opaque_pixels(atlas, c * DB.TILE_SIZE) if c.x >= 0 else 0
			# Стекло и фонарь твёрдые, но сквозь них видно фон; снежные горки и полублок —
			# треугольник и полоса (docs/ski.md): над склоном пусто.
			var see_through: bool = id == IDs.T.GLASS or id == IDs.T.LIGHT_CRYSTAL or DB.tile_slope(id) != 0
			var need: int = DB.TILE_SIZE * DB.TILE_SIZE if DB.tile_solid(id) and not see_through else 1
			if n < need:
				holes.append("%s/%d" % [DB.tile_name(id), v])
				break
	_ok("V1: все варианты атласа нарисованы, твёрдые — сплошной квадрат", holes.is_empty(), str(holes))
	# Руды различимы при дейтеранопии (ADR-003 § 5): ΔE (CIE76) между любыми двумя ≥ 20.
	var ores: Array = DB.ORE_PAL.keys()
	var worst: float = 999.0
	var pair: String = ""
	for i in ores.size():
		for j in range(i + 1, ores.size()):
			var a: Color = DB.deutan(DB.PAL[DB.ORE_PAL[ores[i]]])
			var b: Color = DB.deutan(DB.PAL[DB.ORE_PAL[ores[j]]])
			var de: float = DB.delta_e(a, b)
			if de < worst:
				worst = de
				pair = "%s/%s" % [DB.ORE_PAL[ores[i]], DB.ORE_PAL[ores[j]]]
	_ok("V1: руды различимы при дейтеранопии (мин. ΔE ≥ 20)", worst >= 20.0, "мин. ΔE %.1f (%s)" % [worst, pair])
	# Биомы по глубине: у поверхности — поверхность, у дна — глубина; камень в разных
	# биомах — разные клетки атласа, а тайл (id) тот же.
	var bx: int = World.beacon_cell.x
	var top: int = int(World.surface[bx])
	_ok("V1: биомы по глубине (поверхность → пещеры → глубина)",
			World.biome_at(bx, top + 2) == 0 and World.biome_at(bx, top + int((World.H - top) * 0.4)) == 1
			and World.biome_at(bx, World.H - 5) == 2,
			"%d/%d/%d" % [World.biome_at(bx, top + 2), World.biome_at(bx, top + int((World.H - top) * 0.4)),
			World.biome_at(bx, World.H - 5)])
	var s0: Vector2i = DB.atlas_var[IDs.T.STONE * DB.VARIANTS + DB.variant_index(0, 0, 0)]
	var s2: Vector2i = DB.atlas_var[IDs.T.STONE * DB.VARIANTS + DB.variant_index(2, 0, 0)]
	_ok("V1: камень на поверхности и в глубине — разные клетки атласа", s0 != s2, "%s / %s" % [s0, s2])


## Число непрозрачных пикселей в квадрате TILE_SIZE от origin.
func _opaque_pixels(img: Image, origin: Vector2i) -> int:
	if img == null:
		return 0
	var n: int = 0
	for y in DB.TILE_SIZE:
		for x in DB.TILE_SIZE:
			if img.get_pixel(origin.x + x, origin.y + y).a > 0.05:
				n += 1
	return n


## Ссылки документа на код после заголовка heading — «`файл.gd` (`имя`, `имя`)»: каких уже
## нет. Файла нет — в ответе его путь, в файле нет функции с таким именем — «путь: имя».
## Все найденные ссылки складывает в found.
func _stale_code_refs(doc: String, heading: String, found: Array) -> Array:
	var stale: Array = []
	var at: int = doc.find(heading)
	if at < 0:
		return ["нет раздела «%s»" % heading]
	var file_re: RegEx = RegEx.create_from_string("`([^`]+\\.(?:gd|py))`(?:\\s*\\(([^)]*)\\))?")
	var name_re: RegEx = RegEx.create_from_string("`(\\w+)`")
	for m in file_re.search_all(doc.substr(at)):
		var leaf: String = m.get_string(1)
		found.append(leaf)
		if not FileAccess.file_exists("res://" + leaf):
			stale.append(leaf)
			continue
		var code: String = FileAccess.get_file_as_string("res://" + leaf)
		for n in name_re.search_all(m.get_string(2)):
			var fn: String = n.get_string(1)
			if not code.contains("func %s(" % fn) and not code.contains("def %s(" % fn):
				stale.append("%s: %s" % [leaf, fn])
	return stale


## Собирает пути к неположительным числам внутри константы (словари — рекурсивно).
func _collect_nonpositive(v, path: String, out: Array) -> void:
	if v is Dictionary:
		for k in v.keys():
			_collect_nonpositive(v[k], "%s.%s" % [path, str(k)], out)
	elif v is Array:
		for i in v.size():
			_collect_nonpositive(v[i], "%s[%d]" % [path, i], out)
	elif v is int or v is float:
		if not (float(v) > 0.0):
			out.append(path)
	elif v is String:
		pass


# ------------------------------------------------------------- сутки (ADR-001, #24)

func _t_day_noon() -> void:
	print("== Сутки ==")
	var ns: float = Balance.NIGHT_START
	var ne: float = Balance.NIGHT_END
	_ok("ночь начинается с NIGHT_START", _night_at(ns) and not _night_at(ns - 0.01), "%.2f" % ns)
	_ok("ночь кончается на NIGHT_END", _night_at(ne - 0.01) and not _night_at(ne), "%.2f" % ne)
	var jump: float = _daylight_max_jump()
	_ok("свет без скачков", jump < 0.2, "макс. скачок за сотую цикла %.3f" % jump)
	_ok("солнце гаснет ровно к ночи",
			_daylight_at(ns) <= Balance.COLLECTOR_MIN_DAYLIGHT + 0.001
			and _daylight_at(ns - 0.02) > Balance.COLLECTOR_MIN_DAYLIGHT,
			"daylight(%.2f)=%.2f" % [ns, _daylight_at(ns)])
	_ok("цикл суток 240 с", Game.DAY_LENGTH >= 240.0, "%.0f с" % Game.DAY_LENGTH)
	# Полдень: смена меняться не должна. Регресс: раньше day_number = 1 + int(t * 2)
	# прыгал на t = 0.5 и дважды за цикл слал «Смена N».
	_day0 = Game.day_number
	_day_signals = 0
	Game.day_started.connect(_on_day_started)
	Game.time_of_day = 0.499
	_next(12, 0.6)   # 0.6 с = 0.0025 цикла → t ≈ 0.5015, полдень пройден


func _t_day_dawn() -> void:
	_ok("смена не меняется в полдень", Game.day_number == _day0 and _day_signals == 0,
			"t=%.3f смена %d" % [Game.time_of_day, Game.day_number])
	# Рассвет: ставим время за 0.001 цикла (0.24 с) до конца ночи —
	# через 0.7 с смена должна вырасти ровно на единицу.
	Game.time_of_day = Balance.NIGHT_END - 0.001
	_next(13, 0.7)


func _t_day_result() -> void:
	_ok("смена растёт на рассвете", Game.day_number == _day0 + 1,
			"было %d, стало %d, t=%.3f" % [_day0, Game.day_number, Game.time_of_day])
	_ok("day_started пришёл один раз", _day_signals == 1, "n=%d" % _day_signals)
	Game.day_started.disconnect(_on_day_started)
	# Рассвет оставляет часы в ночи. Дальше релей ставит устройство у метки,
	# и директор начинает налёт. Плашка размера интерфейса тогда видит строку
	# налёта вместо подсказки этапа. День здесь — как до проверки суток.
	Game.time_of_day = 0.5
	_next(14)


func _on_day_started(_day: int) -> void:
	_day_signals += 1


## is_night() в заданный момент цикла, не трогая текущее время.
func _night_at(t: float) -> bool:
	var saved: float = Game.time_of_day
	Game.time_of_day = t
	var r: bool = Game.is_night()
	Game.time_of_day = saved
	return r


func _daylight_at(t: float) -> float:
	var saved: float = Game.time_of_day
	Game.time_of_day = t
	var r: float = Game.daylight()
	Game.time_of_day = saved
	return r


## Максимальный скачок daylight() между соседними сотыми цикла.
func _daylight_max_jump() -> float:
	var worst: float = 0.0
	var prev: float = _daylight_at(0.0)
	for i in range(1, 100):
		var cur: float = _daylight_at(float(i) / 100.0)
		worst = maxf(worst, absf(cur - prev))
		prev = cur
	return worst


func _t_relay() -> void:
	print("== Релей ==")
	var cell: Vector2i = World.beacon_cell + Vector2i(2, 0)
	World.set_tile(cell.x, cell.y, IDs.T.AIR)
	var placed: bool = MachineBase.place_machine("RainbowCore", cell)
	for c in [Beams.R, Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M]:
		Game.core_feed(c)
	Game.tasks_done = 1
	Game.stats_ore = Balance.FREE_ORE_NEED
	Game.nights_survived = Balance.FREE_NIGHTS_NEED
	var ok: bool = placed and Game.try_finish()
	_ok("ядро запущено", ok and Game.core_arcs == Game.CORE_ARCS_FREE)
	_ok("таймер идёт", Game.relay_active and Game.relay_timer > 0.0)
	Game.relay_timer = 0.05
	_next(34, 0.5)


func _t_relay_done() -> void:
	# Свободная игра (ADR-006 § 2, #315): успех не ставит WON и не открывает эвакуацию.
	# Проверяем здесь, до сейв-теста: тот зовёт reset_run и обнуляет счётчик.
	# Кампания и хардкор по-прежнему входят в WON — это сценарии, не этот прогон.
	var es: Node = scene.get("end_screen")
	_ok("сигнал записан, мир не встал", Game.state == Game.State.PLAYING
			and Game.signal_sent and Game.signal_sends >= 1 and not Game.relay_active
			and (es == null or not es.visible),
			"state=%d sends=%d" % [Game.state, Game.signal_sends])
	_next(15, 0.1)


## Вода должна течь. Ставим воду на ровную землю, рядом копаем настоящую яму
## и смотрим, стекла ли вода вниз.
func _t_water_dig() -> void:
	print("== Вода ==")
	var bx: int = World.beacon_cell.x
	# Ищем две соседние колонки с одинаковой высотой земли: на ровном месте
	# вода не растекается по сторонам, а копится в яме.
	var found: bool = false
	for x in range(bx + 8, min(bx + 60, World.W - 2)):
		var g: int = World.surface[x]
		if g != World.surface[x + 1]:
			continue
		if World.get_tile(x, g - 1) != IDs.T.AIR:
			continue
		if World.get_tile(x + 1, g - 1) != IDs.T.AIR:
			continue
		if World.get_tile(x + 1, g) == IDs.T.AIR:
			continue
		water_src = Vector2i(x, g - 1)
		water_hole = Vector2i(x + 1, g)
		found = true
		break
	_ok("нашлась ровная площадка под воду", found,
			"источник %s, яма %s" % [str(water_src), str(water_hole)])
	if not found:
		_next(16, 1.0)
		return
	World.set_tile(water_src.x, water_src.y, IDs.T.WATER)
	# Яма: копаем клетку земли у соседней колонки.
	World.set_tile(water_hole.x, water_hole.y, IDs.T.AIR)
	_ok("вода поставлена", World.get_tile_v(water_src) == IDs.T.WATER)
	_ok("яма выкопана", World.get_tile_v(water_hole) == IDs.T.AIR)
	_next(16, 1.0)


func _t_water_check() -> void:
	var lvl: int = World.fluid_level(water_hole)
	_ok("вода стекла в выкопанную яму", lvl > 0, "уровень %d" % lvl)
	_ok("в яме появилась вода", World.get_tile_v(water_hole) == IDs.T.WATER,
			"тайл %d" % World.get_tile_v(water_hole))
	# По ровной земле вода расползаться не должна: иначе озеро растеклось бы
	# плёнкой по всей площадке.
	var flat: Vector2i = Vector2i(water_src.x - 2, water_src.y)
	_ok("вода не растеклась по ровной земле",
			World.get_tile_v(flat) != IDs.T.WATER and World.fluid_level(flat) == 0,
			"клетка %s тайл %d" % [str(flat), World.get_tile_v(flat)])
	_next(17)


func _t_anim_start() -> void:
	# Секция «== Анимации ==»: те же проверки, что и в tools/anim_test.gd.
	# Общий код — дублирования нет. Шаг 19 раньше звал power_test (#170 снят).
	# Свободный сигнал (ADR-006, #315) экран эвакуации больше не открывает:
	# секция проверяет героя в PLAYING, глушить нечего.
	anim = AnimTestScript.Runner.new(self)
	add_child(anim)
	anim.start(scene)
	_anim_wait_ms = Time.get_ticks_msec()
	_anim_wait_frames = 0
	_next(18, 0.2)


func _t_anim_wait() -> void:
	if anim == null:
		_next(21)
		return
	if anim.done:
		checks += anim.checks
		fails += anim.fails
		anim.queue_free()
		anim = null
		_next(21, 0.2)
		return
	# Анимации должны закончиться за секунды. Молчаливое ожидание вешало прогон. Зависла —
	# значит, прошли и часы стены, и кадры: на занятой машине кадр идёт секундами.
	_anim_wait_frames += 1
	if Time.get_ticks_msec() - _anim_wait_ms > ANIM_WAIT_MS and _anim_wait_frames > ANIM_WAIT_FRAMES:
		_ok("анимации завершились", false, "шаг %s, %d кадров за %.0f с" % [str(anim.step), _anim_wait_frames,
				float(Time.get_ticks_msec() - _anim_wait_ms) / 1000.0])
		anim.queue_free()
		anim = null
		_next(21, 0.2)


func _t_lore_start() -> void:
	# Секция «== Лор ==»: те же проверки, что и в tools/lore_test.gd.
	# Общий код — дублирования нет. Проверки синхронные, мир не трогают.
	lore = LoreTestScript.Runner.new(self)
	add_child(lore)
	lore.start(scene)
	_next(22, 0.1)


func _t_lore_wait() -> void:
	if lore == null:
		_next(23)
		return
	if lore.done:
		checks += lore.checks
		fails += lore.fails
		lore.queue_free()
		lore = null
		_next(23, 0.1)


# --- Звук (issue #36) ---------------------------------------------------------
func _t_sfx_start() -> void:
	# Секция «== Звук ==»: те же проверки, что и в tools/sfx_test.gd.
	sfx_t = SfxTestScript.Runner.new(self)
	add_child(sfx_t)
	sfx_t.start(scene)
	_next(24, 0.1)


func _t_sfx_wait() -> void:
	if sfx_t == null:
		_next(25)
		return
	if sfx_t.done:
		checks += sfx_t.checks
		fails += sfx_t.fails
		sfx_t.queue_free()
		sfx_t = null
		_next(25, 0.1)


# --- Сохранение (issue #37) ----------------------------------------------------
func _t_save_start() -> void:
	# Секция «== Сохранение ==»: те же проверки, что и в tools/save_test.gd, на сиде прогона.
	save_t = SaveTestScript.Runner.new(self)
	add_child(save_t)
	save_t.start(scene, [int(scene.get("seed_value"))])
	_next(26, 0.1)


func _t_save_wait() -> void:
	if save_t == null:
		_next(30)
		return
	if save_t.done:
		checks += save_t.checks
		fails += save_t.fails
		save_t.queue_free()
		save_t = null
		_next(30, 0.1)


# --- Размер интерфейса (#159) --------------------------------------------------
func _t_ui_scale_start() -> void:
	# Секция «== Размер интерфейса ==»: tools/ui_scale_test.gd. Идёт до меню: меню меняет сцену.
	ui_scale_t = UiScaleTestScript.new()
	add_child(ui_scale_t)
	ui_scale_t.start(scene)
	_next(31, 0.1)


func _t_ui_scale_wait() -> void:
	if ui_scale_t == null or ui_scale_t.done:
		if ui_scale_t != null:
			checks += ui_scale_t.checks
			fails += ui_scale_t.fails
			ui_scale_t.queue_free()
			ui_scale_t = null
		_next(32)


func _t_hotbar_start() -> void:
	hotbar_t = HotbarTestScript.new()
	add_child(hotbar_t)
	hotbar_t.start(scene)
	_next(33, 0.1)


func _t_hotbar_wait() -> void:
	if hotbar_t == null or hotbar_t.done:
		if hotbar_t != null:
			checks += hotbar_t.checks
			fails += hotbar_t.fails
			hotbar_t.queue_free()
			hotbar_t = null
		_next(27, 0.1)


# --- Меню и профиль (ADR-002, MP-B, #87) ---------------------------------------
func _t_menu_start() -> void:
	# Секция «== Меню и профиль ==»: те же проверки, что и в tools/menu_test.gd,
	# без смены сцены и замера (они — только в отдельном запуске).
	menu_t = MenuTestScript.Runner.new(self)
	add_child(menu_t)
	menu_t.start(scene)
	_next(28, 0.1)


func _t_menu_wait() -> void:
	if menu_t == null:
		_next(29)
		return
	if menu_t.done:
		checks += menu_t.checks
		fails += menu_t.fails
		menu_t.queue_free()
		menu_t = null
		_next(29, 0.1)


func _t_finish() -> void:
	print("== Производительность ==")
	var avg_ms: float = _frame_sum_ms / maxf(1.0, float(_frame_n))
	# Это предупреждение, а не провал: fails здесь не растёт.
	print("  ПРЕДУПРЕЖДЕНИЕ  время кадра: среднее %.2f мс, максимум %.2f мс, кадров > 100 мс: %d из %d (не провал)"
			% [avg_ms, _frame_max_ms, _frame_slow, _frame_n])
	print("== Финал ==")
	# Передача проверена на шаге 34, сразу после отсчёта. Здесь мир уже после
	# сейв-теста (reset_run): WON свободная игра больше не ставит (ADR-006, #315).
	_ok("прогон дошёл до финала", Game.state == Game.State.PLAYING, "state=%d" % Game.state)
	print("")
	print("ИТОГ: проверок %d, провалов %d" % [checks, fails])
	get_tree().quit(1 if fails > 0 else 0)


# ------------------------------------------------------------------ тайники руин (#35)

## В каждой руине — сундук с 3–6 предметами по роли хозяина (Lore.ruin_owner)
## и табличка с именем из Lore. Содержимое и имена детерминированы сидом мира.
func _check_ruin_caches() -> void:
	print("== Тайники руин ==")
	var caches: Array = World.ruin_caches
	_ok("у каждой руины есть тайник", caches.size() == Lore.RUIN_COUNT,
			"%d из %d, генерация %.2f мс" % [caches.size(), Lore.RUIN_COUNT, World.ruin_cache_ms])
	var no_chest: Array = []
	var bad_n: Array = []
	var bad_role: Array = []
	var bad_det: Array = []
	var bad_name: Array = []
	var names: Array = []
	for c in caches:
		var i: int = int(c["index"])
		var chest = c["chest"]
		if chest == null or not is_instance_valid(chest) or World.machines.get(c["cell"]) != chest:
			no_chest.append(i)
			continue
		var items: Array = []
		var rare: int = 0
		for s in chest.slots:
			if not s.is_empty():
				items.append([s.id, s.count])
				if World.RUIN_RARE.has(s.id):
					rare += 1
		# Редкая находка (элитры) — сверх 3–6 предметов роли.
		if items.size() - rare < World.RUIN_CACHE_MIN or items.size() - rare > World.RUIN_CACHE_MAX:
			bad_n.append("%d:%d" % [i, items.size()])
		var role: String = String(Lore.ruin_owner(i)["role"])
		var allowed: Array = World.RUIN_RARE.duplicate()
		for e in World.RUIN_LOOT.get(role, []):
			allowed.append(int(e[0]))
		for it in items:
			if c["role"] != role or not allowed.has(int(it[0])):
				bad_role.append("%d:%s:%s" % [i, role, DB.item_name(int(it[0]))])
		if items != World.ruin_cache_loot(i, role):
			bad_det.append(i)
		var nm: String = Lore.place_name("ruin", i)
		if nm == "" or c["name"] != nm or not is_instance_valid(c["sign"]) or c["sign"].title != nm:
			bad_name.append(i)
		names.append(nm)
	_ok("в каждом тайнике сундук", no_chest.is_empty(), str(no_chest))
	_ok("в тайнике 3–6 предметов", bad_n.is_empty(), str(bad_n))
	_ok("предметы по роли хозяина руины", bad_role.is_empty(), str(bad_role))
	_ok("содержимое тайника определено сидом", bad_det.is_empty(), str(bad_det))
	# Элитры в тайнике (5 % на тайник): частота по 4000 тайникам разных миров.
	var rare_hits: int = 0
	for s in 400:
		for k in 10:
			if World.ruin_rare_roll(1000 + s * 7919, k):
				rare_hits += 1
	var rare_rate: float = float(rare_hits) / 4000.0
	_ok("элитры в тайнике руины ≈ 5 %", rare_rate > 0.035 and rare_rate < 0.065,
			"%.1f %%" % (rare_rate * 100.0))
	# Ночные птицы прилетают в ≈ 30 % ночей: бросок по сиду мира и номеру смены.
	var bird_nights: int = 0
	for s in 100:
		for d in range(1, 41):
			if Game.bird_night_roll(2000 + s * 104729, d):
				bird_nights += 1
	var bird_rate: float = float(bird_nights) / 4000.0
	_ok("ночные птицы ≈ 30 % ночей", bird_rate > 0.27 and bird_rate < 0.33,
			"%.1f %%" % (bird_rate * 100.0))
	_ok("бросок ночи определён сидом и сменой",
			Game.bird_night_roll(31337, 5) == Game.bird_night_roll(31337, 5))
	_ok("элитры — предмет в стопку по одному, не ставится",
			DB.item_max_stack(IDs.I.ELYTRA) == 1 and DB.item_place(IDs.I.ELYTRA) == ""
			and DB.item_name(IDs.I.ELYTRA) == "Элитры")
	_ok("табличка с именем места из Lore", bad_name.is_empty(), str(bad_name))
	# Имена по сиду: тот же сид — те же имена, другой сид — другие. Lore после
	# проверки возвращаем к сиду мира.
	var quiet0: bool = Lore.quiet
	Lore.quiet = true
	var other: Array = []
	Lore.generate(World.world_seed + 1)
	for i in Lore.RUIN_COUNT:
		other.append(Lore.place_name("ruin", i))
	Lore.generate(World.world_seed)
	var again: Array = []
	for i in Lore.RUIN_COUNT:
		again.append(Lore.place_name("ruin", i))
	Lore.quiet = quiet0
	_ok("имена мест детерминированы сидом", again == names, str(names))
	_ok("другой сид — другие имена мест", other != names, str(other))
	_check_ruin_terminals()


## Терминалы и главы журнала (#29): в каждой руине — терминал с главой
## BASE_TERMINALS + i, на базе — два терминала с главами 0–1. Руина погребена:
## терминал ниже поверхности, в комнате с воздухом, над ним порода, не лестница
## от травы. Раньше стены занимали весь нижний ряд, и терминал не ставился.
func _check_ruin_terminals() -> void:
	var no_term: Array = []
	var shallow: Array = []
	var open_sky: Array = []
	var no_air: Array = []
	var shaft: Array = []
	var depths: Array = []
	var ys: Array = []
	var buried: int = 0
	for c in World.ruin_caches:
		var i: int = int(c["index"])
		var term: Vector2i = Vector2i(-1, -1)
		for t in World.terminals:
			if int(World.terminal_chapters.get(t, -1)) == Lore.BASE_TERMINALS + i \
					and World.get_tile_v(t) == IDs.T.TERMINAL and absi(t.x - int(c["cell"].x)) <= 8:
				term = t
				break
		if term.x < 0:
			no_term.append(i)
			continue
		var top: int = int(World.surface[clampi(term.x, 0, World.W - 1)])
		var depth: int = term.y - top
		depths.append(depth)
		ys.append(term.y)
		if depth < 6:
			shallow.append("%d:%s d=%d" % [i, str(term), depth])
		else:
			buried += 1
		# Над комнатой — порода, не воздух до травы.
		var rock: int = 0
		for y in range(top + 1, term.y - 3):
			if DB.tile_solid(World.get_tile(term.x, y)):
				rock += 1
		if rock < 3:
			open_sky.append("%d:%s rock=%d" % [i, str(term), rock])
		# Герой встаёт в комнате: воздух над полом рядом с сундуком. Сундук твёрдый
		# для тел, поэтому rect_solid здесь не годится — смотрим тайлы.
		var stand: Vector2i = Vector2i(-1, -1)
		var chest_c: Vector2i = c["cell"]
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(2, 0), Vector2i(-2, 0)]:
			var s: Vector2i = chest_c + d
			if World.get_tile_v(s) != IDs.T.AIR:
				continue
			if not DB.tile_solid(World.get_tile(s.x, s.y + 1)):
				continue
			if World.get_tile(s.x, s.y - 1) != IDs.T.AIR:
				continue
			stand = s
			break
		if stand.x < 0:
			no_air.append(i)
		# Прямой колодец от поверхности до двери — плюшка снова бесплатная.
		if _ruin_surface_shaft(int(c.get("cx", term.x)), int(c.get("half", 6)), int(c.get("floor", term.y + 1))):
			shaft.append(i)
	_ok("в каждой руине есть терминал", not World.ruin_caches.is_empty() and no_term.is_empty(),
			"без терминала: %s" % str(no_term))
	_ok("руины под землёй, не на траве", shallow.is_empty() and buried >= 5,
			"мелко: %s; глубины %s" % [str(shallow), str(depths)])
	_ok("над станцией порода, не небо", open_sky.is_empty(), str(open_sky))
	_ok("в комнате есть воздух, герой встаёт", no_air.is_empty(), str(no_air))
	_ok("к двери нет колодца от травы", shaft.is_empty(), str(shaft))
	var same_row: bool = ys.size() >= 2
	for y in ys:
		if y != ys[0]:
			same_row = false
	_ok("руины не на одной глубине", not same_row, str(ys))
	var chapters: Array = []
	for t in World.terminals:
		chapters.append(int(World.terminal_chapters.get(t, -1)))
	chapters.sort()
	_ok("у каждого терминала своя глава журнала", chapters == range(Lore.chapter_count()),
			"терминалов %d, главы %s" % [World.terminals.size(), str(chapters)])
	# База остаётся на поверхности: два терминала глав 0–1 над грунтом площадки.
	var base_ok: int = 0
	for t in World.terminals:
		var ch: int = int(World.terminal_chapters.get(t, -1))
		if ch < 0 or ch >= Lore.BASE_TERMINALS:
			continue
		if t.y == int(World.surface[clampi(t.x, 0, World.W - 1)]) - 1:
			base_ok += 1
	_ok("терминалы базы на поверхности", base_ok == Lore.BASE_TERMINALS, "на грунте %d" % base_ok)
	_check_ruin_minimap()


## Неоткрытая руина не рисуется точкой на миникарте. Открыли клетку — точка есть.
func _check_ruin_minimap() -> void:
	var hud: HUD = UI.hud
	if hud == null or World.ruin_caches.is_empty():
		_ok("миникарта прячет терминал руины под туманом", false, "нет HUD или руин")
		return
	var term: Vector2i = Vector2i(-1, -1)
	for t in World.terminals:
		if int(World.terminal_chapters.get(t, -1)) >= Lore.BASE_TERMINALS:
			term = t
			break
	if term.x < 0:
		_ok("миникарта прячет терминал руины под туманом", false, "нет терминала руины")
		return
	# Пиксель миникарты смотрит в центр своей клетки мира — гасим всю колонку,
	# иначе соседняя открытая клетка (старт, база) оставляет точку видимой.
	var saved_col: PackedByteArray = PackedByteArray()
	for y in World.H:
		saved_col.append(World.explored[y * World.W + term.x])
		World.explored[y * World.W + term.x] = 0
	# Список точек берём у HUD напрямую: слой карты вне _draw рисовать нельзя (движок пишет
	# ошибку на каждый вызов — 17 строк шума в логе), а рисует он ровно этот список.
	hud._on_explored_reset()
	var hidden: int = hud.map_ruin_terminals().size()
	var hidden_at: bool = hud.map_explored_at(term)
	World.reveal_around(term, 4)
	hud._on_explored_reset()
	var shown: int = hud.map_ruin_terminals().size()
	_ok("миникарта прячет терминал руины под туманом",
			not hidden_at and hidden == 0 and shown >= 1 and hud.map_explored_at(term),
			"в тумане %d (открыт пиксель %s), после %d" % [hidden, str(hidden_at), shown])
	for y in World.H:
		World.explored[y * World.W + term.x] = saved_col[y]


## Колодец от травы до двери: в колонках комнаты воздух почти до поверхности.
func _ruin_surface_shaft(cx: int, half: int, floor_y: int) -> bool:
	# Только колонки двери и кармана сразу за ней. Дальше — пещеры мира,
	# их воздух до поверхности колодцем руины не считается.
	for x in range(cx - half - 1, cx + half + 2):
		if x < 1 or x >= World.W - 1:
			continue
		var top: int = int(World.surface[x])
		# Непрерывный воздух от травы до двери — лестница. Пещера ниже породы не считается.
		# Колодец — если доходит до комнаты (ближе 6 клеток к потолку): нора разведчика
		# Мурграда над глубокой руиной (сид 1, руина 5: 13 клеток хода, до потолка ещё 40
		# клеток камня) — не колодец к двери.
		var run: int = 0
		for y in range(top + 1, floor_y - 1):
			if World.get_tile(x, y) == IDs.T.AIR:
				run += 1
			else:
				break
		if run < 6 or top + run < floor_y - World.RUIN_ROOM_H - 6:
			continue
		# За стеной — колодец, только если дверь с этой стороны: спуск в спрятанный Мурград бывает
		# вплотную к глухой стене (сид 99), внутрь он не ведёт.
		var wall: int = clampi(x, cx - half, cx + half)
		if wall == x or World.get_tile(wall, floor_y - 2) == IDs.T.AIR:
			return true
	return false


# ------------------------------------------------------- небесный тайник (#60)

## Обломок в небе: есть, каждая его клетка выше прыжка героя (с ростом)
## над рельефом под ней, в пределах мира, миникарта (рельеф World.surface) его не
## видит, в сундуке 3–6 предметов из Balance.SKY_LOOT, всё определено сидом.
func _check_sky_cache() -> void:
	print("== Небесный тайник ==")
	var sc: Dictionary = World.sky_cache
	var chest = sc.get("chest")
	_ok("обломок с тайником есть", not sc.is_empty() and chest != null and is_instance_valid(chest)
			and World.machines.get(sc.get("cell")) == chest,
			"«%s», нос x=%d, пол y=%d, генерация %.2f мс"
			% [String(sc.get("name", "")), int(sc.get("x0", -1)), int(sc.get("floor_y", -1)), World.sky_cache_ms])
	if sc.is_empty():
		return
	# Прыжок с места: v²/2g; достать до клетки — подняться ногами на высоту роста выше неё.
	var jump_px: float = Player.JUMP_VELOCITY * Player.JUMP_VELOCITY / (2.0 * Player.GRAVITY)
	var reach_px: float = jump_px + Player.SIZE.y
	var low: Array = []
	var min_gap: int = 999
	var out_of_world: Array = []
	var on_map: Array = []
	for c in World.sky_cells:
		var gap: int = World.sky_ground(c.x, c.x) - c.y - 1
		min_gap = mini(min_gap, gap)
		if float(gap * World.TILE) <= reach_px:
			low.append(c)
		if c.y < Balance.SKY_TOP_MARGIN or c.x < 0 or c.x >= World.W:
			out_of_world.append(c)
		if World.surface[c.x] <= c.y:
			on_map.append(c)
	_ok("обломок выше прыжка над рельефом под ним", low.is_empty() and min_gap >= Balance.SKY_CLEARANCE_MIN,
			"зазор от %d клеток (%d px) > прыжок %.0f px + рост %.0f px; низко: %s"
			% [min_gap, min_gap * World.TILE, jump_px, Player.SIZE.y, str(low.slice(0, 4))])
	_ok("обломок в пределах мира", out_of_world.is_empty(), str(out_of_world.slice(0, 4)))
	_ok("миникарта (рельеф) обломок не видит", on_map.is_empty(), str(on_map.slice(0, 4)))
	var items: Array = []
	var lens_n: int = 0
	for s in chest.slots:
		if s.is_empty():
			continue
		if s.id == IDs.I.LENS:
			lens_n += s.count
			continue
		items.append([s.id, s.count])
	var foreign: Array = []
	for it in items:
		if not Balance.SKY_LOOT.has(int(it[0])):
			foreign.append(DB.item_name(int(it[0])))
	_ok("в небесном тайнике 3–6 предметов", items.size() >= Balance.SKY_CACHE_MIN
			and items.size() <= Balance.SKY_CACHE_MAX and foreign.is_empty(),
			"%d: %s" % [items.size(), str(items)])
	_ok("линза всегда в небесном тайнике", lens_n >= 1, "линз %d" % lens_n)
	var plan: Dictionary = World.sky_plan()
	var same: bool = not plan.is_empty()
	for k in plan.keys():
		if plan[k] != sc.get(k):
			same = false
	_ok("тайник определён сидом", same and items == World.sky_cache_loot()
			and sc.get("fragment") == World.sky_fragment(), str(plan))
	var frag: String = String(sc.get("fragment", ""))
	_ok("в самописце обрывок журнала", frag != "" and not frag.contains("{"), "«%s»" % frag)
# ------------------------------------------------------------- оборона (#31)

## Вентиляции и оборона (#31): генератор мира ставит Balance.VENTS_RANDOM
## вентиляций на полу пещер (раньше на сиде 31337 выходила одна), флаги тайлов
## dig/phantom_solid, реестры шлюзов и решёток, свет прожектора.
func _check_defense() -> void:
	print("== Оборона ==")
	var bad: Array = []
	for v in World.vents:
		if World.get_tile_v(v) != IDs.T.AIR or not World.is_solid_cell(v + Vector2i(0, 1)):
			bad.append(v)
	_ok("вентиляций в мире достаточно", World.vents.size() >= Balance.VENTS_RANDOM - 2,
			"n=%d (случайных %d + база)" % [World.vents.size(), Balance.VENTS_RANDOM])
	_ok("вентиляции стоят на полу пещер", bad.is_empty(), str(bad))
	_ok("флаги тайлов: шлюз — стена для фантома всегда, для героя — когда закрыт",
			DB.tile_solid(IDs.T.AIRLOCK) and not DB.tile_solid(IDs.T.AIRLOCK_OPEN)
			and World._psolid_tbl[IDs.T.AIRLOCK_OPEN] == 1 and World._psolid_tbl[IDs.T.AIR] == 0)
	_ok("флаг dig: камень — да, стальная стена и шлюз — нет",
			World.is_diggable(IDs.T.STONE) and not World.is_diggable(IDs.T.STEEL_WALL)
			and not World.is_diggable(IDs.T.AIRLOCK))
	# Реестры заполняются через set_tile и чистятся при снятии тайла.
	var c: Vector2i = Vector2i(World.beacon_cell.x - 15, World.beacon_cell.y - 4)
	var t0: int = World.get_tile_v(c)
	World.set_tile(c.x, c.y, IDs.T.AIRLOCK)
	var in_reg: bool = World.airlocks.has(c) and World.astar.is_point_solid(c)
	World.set_tile(c.x, c.y, IDs.T.VENT_GRATE)
	var sealed: bool = World.vents_sealed.has(c) and not World.airlocks.has(c)
	World.set_tile(c.x, c.y, t0)
	_ok("реестры шлюзов и решёток следуют за set_tile", in_reg and sealed
			and not World.airlocks.has(c) and not World.vents_sealed.has(c))
	# Свет машин: публичный источник, light_at его видит, снятие — убирает.
	var p: Vector2 = World.cell_to_world(c)
	var far: Vector2i = c + Vector2i(4, 0)
	var l0: float = World.light_at(far)
	var n0: int = World.lights.size()
	var h: Dictionary = World.add_light_source(p, 6.0 * World.TILE, 1.0)
	var lit: float = World.light_at(far)
	var near: bool = World.get_lights_near(Rect2(p, Vector2(1, 1))).has(h)
	World.remove_light_source(h)
	_ok("add/remove_light_source: свет виден и снимается без следа",
			lit > l0 and near and World.lights.size() == n0
			and is_equal_approx(World.light_at(far), l0),
			"свет в 4 клетках %.2f → %.2f, источников %d → %d" % [l0, lit, n0, World.lights.size()])
