extends ScenarioBase
## «Всё ставится и всё снимается» — проверка ввода после ребейза на 32e4533.
##
## Каждый предмет, у которого есть место в мире (DB.item_place), ставится обычным
## вводом и возвращается в рюкзак тем путём, который назван игроку:
##   машина  — ПКМ, потом [X]; ещё раз ПКМ и удержание E пустой рукой (разбор;
##             у сундука и ядра E — своё действие, снимает только [X]);
##   блок    — ПКМ, потом копка ЛКМ, выпавший предмет подбирается;
##   обшивка — ПКМ, потом ЛКМ пустой рукой по воздуху;
##   решётка — только на клетку вентиляции, мимо — отказ;
##   заряд   — у лагеря ПКМ его не ставит и говорит почему (динамиту мешает Большое дерево;
##             у широкой воронки бомбы — первая причина из Blast.refusal_pack, ADR-035),
##             а в стороне — ставит, и [X] забирает: E у заряда поджигает фитиль, держать E
##             его не разберёт.
## Цель E — объект под курсором, если до него дотянуться, иначе ближайший.
## Телефон: тап по ячейке хотбара включает стройку, тап по клетке ставит,
## тап по плашке «Забрать» возвращает машину в руку.
## Только шов ввода героя и сенсорный слой: прямых place_machine / dismantle нет.

## Ожидаемая цель E у только что поставленной машины, пустая рука.
const E_KIND: Dictionary = {
	"Burner": "burner",
	"Accumulator": "accumulator",
	"Siren": "siren",
	"RainbowCore": "beacon",
	"Chest": "chest",   # сундук по E открывается всегда, и пустой (#374)
	"Storage": "storage",   # доска склада: E — окно склада (котолёт)
	# Логика на лучах: E — переключить (цвет, режим, рычаг, кнопка); держать E — разобрать.
	"Ember": "logic",
	"ColorGlass": "logic",
	"Shutter": "logic",
	"Mirror": "logic",   # E — раздвоитель
	"Lever": "logic",
	"Button": "logic",
	# Канатка: E — позвать гондолу (с тросом — натянуть канат); держать E — разобрать.
	"Pylon": "logic",
	# Логика, пакет 2: плитка, датчик, лампа, пианино, салютница — E по-своему, держать E — разобрать.
	"Plate": "logic",
	"Sensor": "logic",
	"SignalLamp": "logic",
	"Piano": "logic",
	"Launcher": "logic",
	# Логика, пакет 3: защёлка, задержка, мигалка, раздатчик — E по-своему, держать E — разобрать.
	"Latch": "logic",
	"Delay": "logic",
	"Blinker": "logic",
	"Dispenser": "logic",
	# Логика, пакет 4: нейрон — E открывает окно весов и уроков; снимает только [X].
	"Neuron": "neuron",
	# Экран: E открывает окно букв и точек; снимает только [X].
	"Screen": "neuron",
	# Памятник: E — отлить за рыбки или потереть нос; снимает только [X].
	"Statue": "statue",
	# Логика, набор 5: счётчик — E обнуляет, держать E — разобрать.
	"Counter": "logic",
	# Заводной котик: E у пульта открывает окно ленты; снимает только [X].
	"Clockwork": "console",
	# Цветок света: E говорит, что с ростком (раскрылся — срывает лепестки); держать E — разобрать.
	"LightBud": "logic",
	"FlowerLamp": "logic",
	# Прокат курорта: E — взять санки, лыжи или доску за рыбок; снимает только [X].
	"SkiRental": "rental",
	# Ручной червь: нора и кормушка — E по-своему, держать E — разобрать (пустую нору);
	# ящик червя — сундук: E открывает, снимает только [X].
	"WormBurrow": "logic",
	"WormFeeder": "logic",
	"RequestBox": "chest",
	# Хозяйство: корзина и тележка — E гладит работника и говорит, чем он занят; копилка —
	# E кладёт рыбки. Снимает их только [X].
	"Basket": "workplace",
	"Cart": "workplace",
	"Bench": "workplace",
	"Guard": "workplace",
	"Lumber": "workplace",
	"Pail": "pail",
	# Прилавок: E — отдать покупателю товар из рюкзака; снимает только [X].
	"Stall": "stall",
	# Удочка: E — закинуть и тянуть (или погладить рыбака); снимает только [X].
	"Rod": "workplace",
	# Дождевая бочка: E — набрать ведро воды; держать E — разобрать.
	"Barrel": "logic",
	# Почтовая площадка: E — забрать рыбки и узнать заказы; снимает только [X].
	"Mail": "stall",
	# Печка: E — заложить припасы пирога; держать E — разобрать.
	"Oven": "logic",
	# Ящик заказа — сундук с числами: E открывает, снимает только [X].
	"OrderBox": "chest",
	# Ворота для мячика: E — обнулить счёт; держать E — разобрать.
	"Goal": "logic",
	# Баскетбольное кольцо: E — обнулить счёт; держать E — разобрать.
	"Hoop": "logic",
	# Котёл: E — положить дар из лапы или забрать последний; держать E — разобрать.
	"Cauldron": "logic",
	# Заряды (ADR-035): E — поджечь фитиль, ещё раз E — потушить; снимает только [X].
	"Dynamite": "logic",
	"AtomBomb": "logic",
}

var _down: Dictionary = {}
## Площадка зарядов: клетка героя в каменном зале в стороне от лагеря (_field_cell).
var _field: Vector2i = Vector2i(-1, -1)
## Полуширина ряда зала, где ставят заряды: 9 клеток, герой посередине.
const FIELD_HALF: int = 4


func run() -> void:
	await wait(0.3)
	var items: Array = _placeables()
	ok("ставящихся предметов найдено", items.size() >= 15, str(items.size()))
	for id in items:
		await _desktop_item(int(id))
	await _e_priority()
	await _touch_all(items)
	clear_input()
	finish()


# ------------------------------------------------------------------ ПК

func _desktop_item(id: int) -> void:
	Game.time_of_day = 0.3
	var name: String = DB.item_name(id)
	var place: String = DB.item_place(id)
	if place == "tile:%d" % IDs.T.VENT_GRATE:
		await _grate(id)
		return
	if _is_charge(id):
		await _charge_at_camp(id)
	# Две клетки от героя: E достаёт на 40 px (E_MACHINE), ПКМ — на REACH.
	var cell: Vector2i = _spot(id, 2)
	_give(id)
	await _rmb(cell)
	if place.begins_with("machine:"):
		var kind: String = place.substr(8)
		var m = World.machines.get(cell)
		ok("ПКМ: %s стоит" % name, m != null and String(m.kind) == kind
				and player.inv.count_of(id) == 0, "%s %s" % [str(cell), str(m)])
		if m == null:
			return
		await _machine_e(id, kind, cell)
		await _machine_x(id, cell)
		# Второй путь снятия — удержание E пустой рукой (ядро: E — запуск, сундук: E —
		# открыть, прокат: E — взять напрокат, нейрон, экран и пульт: E — окно, копилка: E — положить рыбки,
		# корзина и тележка: E — погладить работника; у них снимает только [X]). Заряд: E —
		# поджечь фитиль, а горящий не разобрать — его тоже снимает только [X].
		if _is_charge(id):
			return
		if kind == "RainbowCore" or kind == "Chest" or kind == "Storage" or kind == "SkiRental" \
				or kind == "Neuron" or kind == "RequestBox" or kind == "Pail" or kind == "Basket" or kind == "Cart" or kind == "Bench" or kind == "Guard" \
				or kind == "Stall" or kind == "Rod" or kind == "Mail" or kind == "OrderBox" or kind == "Lumber" \
				or kind == "Clockwork" or kind == "Screen" or kind == "Statue":
			return
		_give(id)
		await _rmb(cell)
		await _machine_hold_e(id, cell)
	elif place.begins_with("tile:"):
		var tid: int = int(place.substr(5))
		ok("ПКМ: %s стоит" % name, World.get_tile_v(cell) == tid and player.inv.count_of(id) == 0,
				"плитка %d" % World.get_tile_v(cell))
		if tid == IDs.T.DOOR:
			await _door_e(cell)
		await _dig_back(id, cell)
	elif place.begins_with("sheath:"):
		ok("ПКМ: %s на фоне" % name, World.sheath_at(cell) != World.SHEATH_NONE
				and player.inv.count_of(id) == 0)
		select_empty_slot()
		aim(World.cell_to_world(cell))
		await wait(0.1)
		press_mouse(MOUSE_BUTTON_LEFT)
		await wait(0.2)
		release_mouse(MOUSE_BUTTON_LEFT)
		var back: bool = await wait_until(func() -> bool:
			return World.sheath_at(cell) == World.SHEATH_NONE and player.inv.count_of(id) >= 1, 3.0)
		ok("ЛКМ пустой рукой: %s снята и в рюкзаке" % name, back,
				"фон %d, в рюкзаке %d" % [World.sheath_at(cell), player.inv.count_of(id)])
	else:
		ok("%s: известный способ постановки" % name, false, place)


## Цель E у поставленной машины: под курсором — она, и HUD подсказывает именно её.
func _machine_e(id: int, kind: String, cell: Vector2i) -> void:
	select_empty_slot()
	aim(World.cell_to_world(cell))
	await wait(0.3)
	var tg: Dictionary = player.interact_target()
	var want: String = String(E_KIND.get(kind, "dismantle"))
	ok("E: цель — %s под курсором (%s)" % [DB.item_name(id), want],
			tg.get("cell", Vector2i(-1, -1)) == cell and String(tg.get("kind", "")) == want,
			"%s %s" % [String(tg.get("kind", "")), str(tg.get("cell", ""))])
	var hint: String = String(UI.hud.hint_text) if UI.hud != null else ""
	ok("E: подсказка HUD у %s не пустая" % DB.item_name(id), hint != "", "«%s»" % hint)


## [X] забирает свою машину и выбирает её в хотбаре.
func _machine_x(id: int, cell: Vector2i) -> void:
	aim(World.cell_to_world(cell))
	await wait(0.1)
	hold(KEY_X)
	await wait(0.15)
	release(KEY_X)
	var back: bool = await wait_until(func() -> bool:
		return not World.machines.has(cell) and player.inv.count_of(id) == 1, 1.5)
	ok("[X]: %s забрана, в руке" % DB.item_name(id), back
			and player.inv.selected_stack().id == id,
			"стоит %s, в рюкзаке %d, в руке %d" % [str(World.machines.has(cell)),
					player.inv.count_of(id), player.inv.selected_stack().id])


## Удержание E пустой рукой разбирает машину (DISMANTLE_HOLD) и возвращает предмет.
func _machine_hold_e(id: int, cell: Vector2i) -> void:
	ok("ПКМ: %s снова стоит" % DB.item_name(id), World.machines.has(cell))
	select_empty_slot()
	aim(World.cell_to_world(cell))
	await wait(0.15)
	hold(KEY_E)
	var back: bool = await wait_until(func() -> bool:
		return not World.machines.has(cell) and player.inv.count_of(id) == 1, 2.5)
	release(KEY_E)
	await wait(0.1)
	ok("держать E: %s разобрана и в рюкзаке" % DB.item_name(id), back,
			"стоит %s, в рюкзаке %d" % [str(World.machines.has(cell)), player.inv.count_of(id)])


## Дверь: E открывает и закрывает.
func _door_e(cell: Vector2i) -> void:
	select_empty_slot()
	aim(World.cell_to_world(cell))
	await wait(0.2)
	var tg: Dictionary = player.interact_target()
	ok("E: цель — дверь под курсором", String(tg.get("kind", "")) == "door"
			and tg.get("cell", Vector2i(-1, -1)) == cell, str(tg))
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.15)
	ok("E открыл дверь", World.get_tile_v(cell) == IDs.T.DOOR_OPEN, str(World.get_tile_v(cell)))
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.15)
	ok("E закрыл дверь", World.get_tile_v(cell) == IDs.T.DOOR, str(World.get_tile_v(cell)))


## Блок копается ЛКМ, выпавший предмет подбирается в рюкзак.
func _dig_back(id: int, cell: Vector2i) -> void:
	select_empty_slot()
	var tid: int = World.get_tile_v(cell)
	aim(World.cell_to_world(cell))
	await wait(0.1)
	ok("ЛКМ: %s — цель копки" % DB.item_name(id), player.dig_target(World.cell_to_world(cell)) == cell,
			str(player.dig_target(World.cell_to_world(cell))))
	press_mouse(MOUSE_BUTTON_LEFT)
	var broke: bool = await wait_until(func() -> bool:
		return World.get_tile_v(cell) != tid, DB.tile_hard(tid) * 1.5 + 2.0)
	release_mouse(MOUSE_BUTTON_LEFT)
	var back: bool = await wait_until(func() -> bool: return player.inv.count_of(id) >= 1, 3.0)
	ok("ЛКМ: %s выкопан и подобран" % DB.item_name(id), broke and back,
			"плитка %d, в рюкзаке %d, выпадает %d" % [World.get_tile_v(cell), player.inv.count_of(id),
					DB.tile_drop(tid)])


## Решётка: мимо вентиляции — отказ, на вентиляции — встаёт и снимается копкой.
func _grate(id: int) -> void:
	var cell: Vector2i = _corridor_cell(3)
	_give(id)
	await _rmb(cell)
	ok("решётка мимо вентиляции не встаёт", World.get_tile_v(cell) == IDs.T.AIR
			and player.inv.count_of(id) == 1)
	var vent: Vector2i = _reachable_vent()
	ok("есть вентиляция, до которой можно дотянуться", vent.x >= 0, str(vent))
	if vent.x < 0:
		return
	_give(id)
	await _rmb(vent)
	ok("ПКМ: решётка на вентиляции", World.get_tile_v(vent) == IDs.T.VENT_GRATE
			and player.inv.count_of(id) == 0, "плитка %d" % World.get_tile_v(vent))
	await _dig_back(id, vent)


## Клетка вентиляции, рядом с которой можно встать (пол под ногами, голова в воздухе).
func _reachable_vent() -> Vector2i:
	var vents: Array = Array(World.vents)
	vents.sort_custom(func(a, b) -> bool:
		return absi(a.x - World.beacon_cell.x) + absi(a.y - World.beacon_cell.y) \
				< absi(b.x - World.beacon_cell.x) + absi(b.y - World.beacon_cell.y))
	for v in vents:
		var vc: Vector2i = v
		if World.get_tile_v(vc) != IDs.T.AIR or World.machines.has(vc):
			continue
		for dx in [2, -2, 3, -3]:
			var s: Vector2i = vc + Vector2i(int(dx), 0)
			for dy in [0, -1, 1]:
				var st: Vector2i = s + Vector2i(0, int(dy))
				if World.is_solid_cell(st) or World.is_solid_cell(st + Vector2i(0, -1)):
					continue
				if not World.is_solid_cell(st + Vector2i(0, 1)):
					continue
				stand_at_cell(st)
				if World.cell_to_world(vc).distance_to(player.global_position) <= Player.REACH - 4.0:
					return vc
	return Vector2i(-1, -1)


# ------------------------------------------------------------ ЦЕЛЬ E

## Две машины рядом: под курсором — та, что под курсором; курсор в воздухе — ближайшая.
## Полный сундук под курсором открывается, горелка под курсором щёлкает рубильником.
func _e_priority() -> void:
	Game.time_of_day = 0.3
	var near: Vector2i = _corridor_cell(-1)   # 16 px от героя
	var far: Vector2i = _corridor_cell(2)     # 32 px
	_give(IDs.I.BURNER)
	await _rmb(near)
	_give(IDs.I.CHEST)
	await _rmb(far)
	var box = World.machines.get(far)
	var burner = World.machines.get(near)
	ok("E-пара: горелка и сундук стоят", box is Chest and burner is Burner)
	if not (box is Chest and burner is Burner):
		return
	(box as Chest).slots[0] = ItemStack.new(IDs.I.STONE, 3)
	select_empty_slot()
	aim(World.cell_to_world(far))
	await wait(0.2)
	var tg: Dictionary = player.interact_target()
	ok("E: курсор на дальнем сундуке — цель сундук", String(tg.get("kind", "")) == "chest"
			and tg.get("cell") == far, str(tg.get("kind", "")))
	aim(World.cell_to_world(near))
	await wait(0.2)
	tg = player.interact_target()
	ok("E: курсор на горелке — цель горелка", String(tg.get("kind", "")) == "burner"
			and tg.get("cell") == near, str(tg.get("kind", "")))
	aim(World.cell_to_world(_corridor_cell(0)) + Vector2(0, -48))
	await wait(0.2)
	tg = player.interact_target()
	ok("E: курсор в воздухе — ближайшая (горелка)", tg.get("cell", Vector2i(-1, -1)) == near,
			"%s %s" % [String(tg.get("kind", "")), str(tg.get("cell", ""))])
	# Рубильник горелки — короткое E.
	var was: bool = bool(burner.enabled)
	aim(World.cell_to_world(near))
	await wait(0.1)
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.15)
	ok("короткое E по горелке — рубильник, горелка на месте", bool(burner.enabled) != was
			and World.machines.has(near))
	# Сундук с вещами — E открывает окно.
	aim(World.cell_to_world(far))
	await wait(0.1)
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	var opened: bool = await wait_until(func() -> bool:
		return UI.panel != null and UI.panel.visible and UI.panel.chest == box, 1.0)
	ok("E по сундуку с вещами открывает его", opened)
	if UI.panel != null and UI.panel.visible:
		UI.panel.close()
	await wait(0.1)
	ok("полный сундук [X] не забирает", await _x_refused(far))
	(box as Chest).slots[0] = ItemStack.new()
	aim(World.cell_to_world(far))
	hold(KEY_X)
	await wait(0.15)
	release(KEY_X)
	await wait(0.2)
	aim(World.cell_to_world(near))
	hold(KEY_X)
	await wait(0.15)
	release(KEY_X)
	await wait(0.2)
	ok("пустой сундук и горелка забраны [X]", not World.machines.has(far) and not World.machines.has(near))


func _x_refused(cell: Vector2i) -> bool:
	aim(World.cell_to_world(cell))
	await wait(0.1)
	hold(KEY_X)
	await wait(0.15)
	release(KEY_X)
	await wait(0.2)
	return World.machines.has(cell)


# ------------------------------------------------------------ ТЕЛЕФОН

func _touch_all(items: Array) -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	ok("сенсорный слой есть", tc != null)
	if tc == null:
		return
	clear_input()
	tc.set_enabled(true)
	for id in items:
		var place: String = DB.item_place(int(id))
		if place == "tile:%d" % IDs.T.VENT_GRATE:
			continue
		await _touch_item(tc, int(id), place)
	_lift_all()
	# Забор включает «строить» — следующему сценарию режим не нужен.
	tc.build_mode = false
	tc.aim_cell = TouchControls.NO_CELL
	tc.set_enabled(false)
	clear_input()


func _touch_item(tc: TouchControls, id: int, place: String) -> void:
	Game.time_of_day = 0.3
	var name: String = DB.item_name(id)
	var cell: Vector2i = _spot(id, 2)
	_give(id)
	tc.build_mode = false
	tc.aim_cell = TouchControls.NO_CELL
	_settle_camera()
	await wait(0.3)
	var hud: HUD = UI.hud
	await _tap(1, hud.hotbar_slot_rect(player.inv.selected).get_center())
	await wait(0.1)
	ok("тач: %s в хотбаре включает стройку" % name, tc.build_mode, "слот %d" % player.inv.selected)
	var screen: Vector2 = _screen(World.cell_to_world(cell))
	if hud.covers_screen(screen) or tc.control_at(screen) != "":
		ok("тач: клетка для %s не под HUD" % name, false, str(screen))
		return
	await _tap(2, screen)
	var placed: bool = await wait_until(func() -> bool: return _occupied(cell, place), 1.5)
	ok("тач: тап поставил %s" % name, placed and player.inv.count_of(id) == 0, str(cell))
	tc.build_mode = false
	tc.aim_cell = TouchControls.NO_CELL
	if not placed:
		return
	if not place.begins_with("machine:"):
		# Блоки и обшивку на ПК снимает копка — она уже проверена выше. Убираем без ввода.
		World.set_tile(cell.x, cell.y, IDs.T.AIR)
		World.set_sheath(cell, World.SHEATH_NONE)
		return
	_settle_camera()
	await wait(0.35)
	var plate: Rect2 = hud.layout_screen_rect("hint")
	var can: bool = plate.has_area() and hud.pickup_plate_at(plate.get_center())
	ok("тач: у %s плашка «Забрать»" % name, can, "«%s»" % hud._plate_text())
	if not can:
		World.machines[cell].dismantle()
		return
	await _tap(3, plate.get_center())
	var back: bool = await wait_until(func() -> bool:
		return not World.machines.has(cell) and player.inv.count_of(id) == 1, 1.5)
	ok("тач: тап по плашке забрал %s" % name, back)


# ------------------------------------------------------------ МЕЛОЧИ

## Все предметы с местом в мире, по id.
func _placeables() -> Array:
	var out: Array = []
	for k in DB.item_defs.keys():
		var id: int = int(k)
		if id == IDs.I.NONE:
			continue
		# Шейпер не ставится — он лепит снег (место "shape:", проверяет ski_slope); гондола
		# вешается на канат у опоры ("gondola:", проверяет cableway); ведро черпает и льёт
		# воду ("bucket:", проверяет pond); пустую склянку наполняют у воды ("flask:", проверяет
		# water_flask); звёздочку ниндзя бросают ("throw:", проверяет ninja_star); пером ночной
		# птицы взмахивают ("wave:", проверяет bird_feather).
		var pl: String = DB.item_place(id)
		if pl != "" and not pl.begins_with("shape:") and not pl.begins_with("gondola:") and not pl.begins_with("bucket:") \
				and not pl.begins_with("flask:") and not pl.begins_with("throw:") and not pl.begins_with("wave:"):
			out.append(id)
	out.sort()
	return out


## Клетка коридора у базы (ряд героя) на dx от героя. Расчищена: воздух, без машин и фона.
## Герой — на bx+11: терминал лагеря (bx+2) далеко, E его не берёт.
func _corridor_cell(dx: int) -> Vector2i:
	var base: int = stand_in_corridor(10)
	var hero: Vector2i = World.world_to_cell(player.global_position)
	var c: Vector2i = Vector2i(hero.x + dx, base - 1)
	var m = World.machines.get(c)
	if m != null and is_instance_valid(m):
		m.dismantle()
	World.set_tile(c.x, c.y, IDs.T.AIR)
	World.set_sheath(c, World.SHEATH_NONE)
	return c


## Заряд — динамит или атомная бомба (ADR-035): взрывать можно не везде.
func _is_charge(id: int) -> bool:
	return id == IDs.I.DYNAMITE or id == IDs.I.ATOM_BOMB


## Клетка, куда ставится предмет id, на dx от героя: коридор лагеря, а заряду — площадка в
## стороне (у Большого дерева он не ставится).
func _spot(id: int, dx: int) -> Vector2i:
	return _field_cell(dx) if _is_charge(id) else _corridor_cell(dx)


## Заряд у лагеря: ПКМ его не ставит, предмет остаётся в лапе, причина сказана. Динамиту мешает
## Большое дерево. У широкой воронки бомбы в своём мире (Blast.bomb_radius) запрет на ±86
## клеток, и раньше дерева может сработать ярмарка или дома котиков: ждём ту причину, что
## назовёт Blast.refusal_pack для этой клетки.
func _charge_at_camp(id: int) -> void:
	var cell: Vector2i = _corridor_cell(2)
	_give(id)
	UI.hud.notes.clear()
	var why: String = Tr.shown(Blast.refusal_pack(cell, _charge_radius(id), 0))
	var want: String = "У Большого дерева взрывать нельзя" if id == IDs.I.DYNAMITE else why
	await _rmb(cell)
	ok("ПКМ у лагеря: %s не ставится, причина сказана" % DB.item_name(id), not World.machines.has(cell)
			and player.inv.count_of(id) == 1 and why != "" and note_has(want),
			"стоит %s, в рюкзаке %d, причина «%s»" % [str(World.machines.has(cell)), player.inv.count_of(id), why])


## Радиус, с которым ПКМ проверяет место заряда id (Player: бомба — Blast.bomb_radius).
func _charge_radius(id: int) -> int:
	return Blast.bomb_radius() if id == IDs.I.ATOM_BOMB else Balance.DYNAMITE_RADIUS


## Площадка зарядов: каменный зал в стороне от лагеря и домов котиков, где взрывать можно.
## Герой стоит на полу зала, клетка — на dx от него в его ряду. Расчищена, как коридор.
func _field_cell(dx: int) -> Vector2i:
	if _field.x < 0:
		_field = _find_field()
		# Камень кругом и зал 9 × 3: ни воды, ни пещер, ни построек рядом.
		for y in range(_field.y - 4, _field.y + 4):
			for x in range(_field.x - 7, _field.x + 8):
				var old = World.machines.get(Vector2i(x, y))
				if old != null and is_instance_valid(old):
					old.dismantle()
				World.set_tile(x, y, IDs.T.STONE)
				World.set_sheath(Vector2i(x, y), World.SHEATH_NONE)
		clear_cells(_field + Vector2i(-FIELD_HALF, -2), _field + Vector2i(FIELD_HALF, 0))
	stand_at_cell(_field)
	var c: Vector2i = _field + Vector2i(dx, 0)
	var m = World.machines.get(c)
	if m != null and is_instance_valid(m):
		m.dismantle()
	World.set_tile(c.x, c.y, IDs.T.AIR)
	World.set_sheath(c, World.SHEATH_NONE)
	return c


## Ближайшее к лагерю место под землёй, где атомную бомбу и поставить, и поджечь можно.
func _find_field() -> Vector2i:
	var bx: int = World.beacon_cell.x
	for step in range(30, World.W, 6):
		for side in [1, -1]:
			var x: int = bx + int(side) * step
			if x < 12 or x >= World.W - 12:
				continue
			var c: Vector2i = Vector2i(x, mini(World.surface[x] + 14, World.H - 10))
			if _field_clear(c):
				return c
	ok("есть место в стороне от домов, где заряды ставятся", false)
	return Vector2i(bx + 60, World.H - 10)


## Взрывать можно во всём ряду зала, а не только в его середине: заряд ставят на dx от героя
## (_spot), а граница запрета широкой воронки (±86 клеток) проходит по любой клетке — на
## сидах 31337 и 12345 середина зала была за ней, а клетка заряда в двух шагах — уже нет.
func _field_clear(c: Vector2i) -> bool:
	for dx in range(-FIELD_HALF, FIELD_HALF + 1):
		if Blast.refusal_pack(c + Vector2i(dx, 0), Blast.bomb_radius(), 0) != "":
			return false
	return true


## Рюкзак пуст, в руке — один предмет id.
func _give(id: int) -> void:
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.add(id, 1)
	for i in player.inv.hotbar_size:
		if player.inv.slots[i].id == id:
			player.inv.selected = i
			break
	player.inv.changed.emit()


func _rmb(cell: Vector2i) -> void:
	aim(World.cell_to_world(cell))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.25)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)


func _occupied(cell: Vector2i, place: String) -> bool:
	if place.begins_with("machine:"):
		return World.machines.has(cell)
	if place.begins_with("sheath:"):
		return World.sheath_at(cell) != World.SHEATH_NONE
	return World.get_tile_v(cell) != IDs.T.AIR


func _settle_camera() -> void:
	player.camera.reset_smoothing()
	player.camera.position_smoothing_enabled = false
	player.camera.global_position = player.global_position
	player.camera.position_smoothing_enabled = true


func _screen(world: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * world


func _touch(index: int, pos: Vector2, pressed: bool) -> void:
	var e: InputEventScreenTouch = InputEventScreenTouch.new()
	e.index = index
	e.position = get_viewport().get_final_transform() * pos
	e.pressed = pressed
	Input.parse_input_event(e)
	if pressed:
		_down[index] = pos
	else:
		_down.erase(index)


func _tap(index: int, pos: Vector2) -> void:
	_touch(index, pos, true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_touch(index, pos, false)
	await get_tree().physics_frame


func _lift_all() -> void:
	for i in _down.keys():
		_touch(int(i), Vector2(_down[i]), false)
