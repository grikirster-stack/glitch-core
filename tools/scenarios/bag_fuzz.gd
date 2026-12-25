extends ScenarioBase
## «Вещи не пропадают»: случайные действия игрока с рюкзаком и сундуком при ограниченном
## рюкзаке — как в настоящей игре без навыка «Большой рюкзак»: открыто 18 ячеек из 36, за
## замком лежат стопки старого сохранения. После каждого действия — пересчёт всех предметов
## мира: рюкзак, рука окна, сундуки, предметы на земле. Счёт изменился — проверка падает и
## печатает последние действия и что где лежит.
##
## Зачем (#760): жалоба игроков «рюкзак переполнен, сложили всё в сундук, забрали — части
## добычи нет». Остальные сценарии и тесты держат рюкзак открытым целиком, и ветки запертых ячеек
## (класть нельзя, забрать можно; «Забрать всё» кладёт только в открытые) никто не гонял.
##
## Действия — настоящими событиями мыши в окно (как inventory_transfer): ЛКМ, ПКМ и
## Shift+ЛКМ по ячейкам сундука и рюкзака (и запертым), «Забрать всё», «Сложить всё», Q над
## ячейкой и со стопкой в руке, клик мимо окна, закрыть окно со стопкой в руке (I, Esc),
## открыть рюкзак без сундука, новая добыча на земле (подбор, полный рюкзак), смена хотбара
## 10 ⇄ 6, сохранение и загрузка. На телефоне (--touch) — ещё кнопки «переложить»,
## «осмотр» / «бросить» и «закрыть».
##
## В общем прогоне — STEPS шагов. Долгая проба руками:
##   godot --headless --fixed-fps 60 --path . -- --scenario=bag_fuzz --seed=7 --fuzz-ops=4000
##   … --touch --fuzz-canvas=1600x720 (телефон лёжа) или --fuzz-canvas=1280x2844 (стоя);
##   … --fuzz-open=24 — рюкзак с одним уровнем навыка.
## Декабрь 2026: 28 000 шагов (ПК, телефон лёжа и стоя, четыре сида) — без единой потери.
## Срок жизни лежащих предметов проба выключает (age = 0): он проверяется отдельно
## (item_cleanup, bag_full_loot), здесь ищем потерю в перекладывании.

## Шагов в общем прогоне.
const STEPS: int = 300
const SLOT: String = "bag_fuzz"

const ITEMS: Array = [
	IDs.I.COPPER_ORE, IDs.I.IRON_ORE, IDs.I.CRYSTAL, IDs.I.COAL, IDs.I.SCRAP, IDs.I.SAND,
	IDs.I.LOG, IDs.I.STONE, IDs.I.COPPER_INGOT, IDs.I.GLASS, IDs.I.LAMP, IDs.I.CHEST,
	IDs.I.BURNER, IDs.I.PHAROS, IDs.I.LENS, IDs.I.CLAW_PICK, IDs.I.APPLE, IDs.I.CLAY,
]

var panel: InventoryPanel = null
var ch: Chest = null
var chest_cell: Vector2i = Vector2i.ZERO
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var want: Dictionary = {}
var trail: Array = []
var steps: int = STEPS
var bag_open: int = Skills.BAG_BASE
var broke: bool = false
var stuck: int = 0   ## сколько раз Esc не вывел со страницы навыков


func run() -> void:
	player.invuln = 1.0e9
	panel = UI.panel
	rng.seed = int(scene.get("seed_value")) * 7919 + 17
	# Игра бросает предметы своим общим ГСЧ: на время пробы он тоже от сида — провал
	# повторяется тем же запуском.
	seed(rng.seed)
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--fuzz-ops="):
			steps = int(a.get_slice("=", 1))
		elif a.begins_with("--fuzz-open="):
			bag_open = int(a.get_slice("=", 1))
		elif a.begins_with("--fuzz-canvas="):
			# Холст телефона: 1600x720 — лёжа, 1280x2844 — стоя (окно раскладывается под него).
			var wh: PackedStringArray = a.get_slice("=", 1).split("x")
			UI.force_canvas = Vector2(float(wh[0]), float(wh[1]))
			UI.hud._lay_sig = -1
	var base: int = stand_in_corridor(1)
	chest_cell = Vector2i(World.beacon_cell.x + 4, base - 1)
	ch = put_machine("Chest", chest_cell, 0) as Chest
	ok("сундук поставлен", ch != null)
	if ch == null:
		finish()
		return
	# Рюкзак — как в настоящей игре: открыто 18 ячеек. Вещи за замком — как в старом
	# сохранении, записанном до навыка «Большой рюкзак».
	for i in player.inv.size:
		player.inv.slots[i] = ItemStack.new()
	player.inv.set_open(bag_open)
	_fill_start()
	await wait(0.3)
	UI.open_chest(ch)
	await wait(0.2)
	want = _totals()
	ok("в мире есть вещи", _sum(want) > 0, "%d шт." % _sum(want))
	print("  старт: открыто %d, хотбар %d, вещей %d, раскладка %d, палец %s, окно %s" % [
			player.inv.open, player.inv.hotbar_size, _sum(want), panel.lay(), UI.touch_on, panel._pr])

	for step in steps:
		var what: String = await _one_step()
		trail.append(what)
		if trail.size() > 14:
			trail.pop_front()
		await get_tree().process_frame
		await get_tree().process_frame
		_keep_ground_young()
		var now: Dictionary = _totals()
		if not _same(now, want):
			broke = true
			ok("шаг %d: число вещей не изменилось" % step, false, _diff(now, want))
			print("  последние действия:")
			for line in trail:
				print("    ", line)
			_dump()
			break
	ok("за %d шагов ни одна вещь не пропала и не появилась" % steps, not broke)
	if UI.pause.visible:
		await _leave_skills()
	ok("со страницы навыков Esc возвращает в игру", stuck == 0, str(stuck))
	if panel.visible:
		panel.close()
	await wait(0.1)
	ok("после закрытия окна вещей столько же", _same(_totals(), want), _diff(_totals(), want))
	# За собой: рюкзак снова открыт целиком, файл пробы стёрт, ГСЧ игры — снова случайный.
	UI.force_canvas = Vector2.ZERO
	UI.hud._lay_sig = -1
	player.inv.set_open(player.inv.size)
	Save.remove(SLOT)
	randomize()
	finish()


# ------------------------------------------------------------------ СТАРТ

func _fill_start() -> void:
	# Хотбар и открытая часть рюкзака — почти полны.
	for i in player.inv.open:
		if rng.randf() < 0.8:
			player.inv.slots[i] = _rand_stack()
	# За замком — несколько стопок (старое сохранение).
	for i in range(player.inv.open, player.inv.size):
		if rng.randf() < 0.25:
			player.inv.slots[i] = _rand_stack()
	for i in Chest.CAP:
		if rng.randf() < 0.5:
			ch.slots[i] = _rand_stack()
	player.inv.changed.emit()


func _rand_stack() -> ItemStack:
	var id: int = int(ITEMS[rng.randi_range(0, ITEMS.size() - 1)])
	var mx: int = DB.item_max_stack(id)
	var n: int = mx if rng.randf() < 0.35 else rng.randi_range(1, mx)
	return ItemStack.new(id, n)


# ------------------------------------------------------------------ ШАГ

func _one_step() -> String:
	if UI.pause.visible:
		return await _leave_skills()
	if not panel.visible:
		return await _reopen()
	if UI.touch_on and rng.randf() < 0.12:
		return await _touch_button()
	if not UI.touch_on and not panel.held.is_empty() and rng.randf() < 0.05 and not panel._pr.has_point(Vector2(2, 2)):
		var thrown: String = str(panel.held)
		await _click(Vector2(2, 2), MOUSE_BUTTON_RIGHT if rng.randf() < 0.5 else MOUSE_BUTTON_LEFT, false)
		return "клик мимо окна со стопкой %s → в руке %s" % [thrown, str(panel.held)]
	var r: float = rng.randf()
	if r < 0.20:
		return await _slot_click("chest", MOUSE_BUTTON_LEFT, false)
	if r < 0.28:
		return await _slot_click("chest", MOUSE_BUTTON_RIGHT, false)
	if r < 0.36:
		return await _slot_click("chest", MOUSE_BUTTON_LEFT, true)
	if r < 0.56:
		return await _slot_click("inv", MOUSE_BUTTON_LEFT, false)
	if r < 0.64:
		return await _slot_click("inv", MOUSE_BUTTON_RIGHT, false)
	if r < 0.72:
		return await _slot_click("inv", MOUSE_BUTTON_LEFT, true)
	if r < 0.78:
		if panel.chest == null:
			return "нет сундука — пропуск"
		await _click(panel._take_all_rect().get_center(), MOUSE_BUTTON_LEFT, false)
		return "«Забрать всё»: %s" % panel.last_feedback
	if r < 0.84:
		if panel.chest == null:
			return "нет сундука — пропуск"
		await _click(panel._put_all_rect().get_center(), MOUSE_BUTTON_LEFT, false)
		return "«Сложить всё»: %s" % panel.last_feedback
	if r < 0.88:
		key_event(KEY_Q)
		await get_tree().process_frame
		return "Q (бросить): %s" % panel.last_feedback
	if r < 0.92:
		var hand: String = str(panel.held)
		key_event(KEY_ESCAPE if rng.randf() < 0.5 else KEY_I)
		await get_tree().process_frame
		return "закрыть окно, в руке было %s" % hand
	if r < 0.95:
		return _new_loot()
	if r < 0.975:
		return await _switch_hotbar()
	return await _save_and_load()


## Кнопки телефона в шапке окна: «переложить» (защёлка), «осмотр» / «бросить», «закрыть».
func _touch_button() -> String:
	var r: float = rng.randf()
	if r < 0.5 and panel.chest != null:
		await _click(panel._move_rect().get_center(), MOUSE_BUTTON_LEFT, false)
		return "тап «переложить» → защёлка %s" % panel._quick_latch
	if r < 0.85:
		var hand: String = str(panel.held)
		await _click(panel._inspect_rect().get_center(), MOUSE_BUTTON_LEFT, false)
		return "тап «осмотр/бросить», в руке было %s → %s; осмотр %s" % [hand, str(panel.held), panel._inspect]
	await _click(panel._close_rect().get_center(), MOUSE_BUTTON_LEFT, false)
	return "тап «закрыть»"


## Запертая ячейка открывает страницу навыков, и мир встаёт на паузу. Выходим, как игрок, — Esc. Раньше проба
## шла дальше на паузе (добыча с земли не подбиралась), а кончилась на ней — прогон висел (сид 90125).
func _leave_skills() -> String:
	key_event(KEY_ESCAPE)
	await get_tree().process_frame
	await get_tree().process_frame
	if UI.pause.visible or get_tree().paused:
		stuck += 1
		UI.pause.close()
	return "со страницы навыков — Esc, рюкзак %s" % ("открыт" if panel.visible else "закрыт")


func _reopen() -> String:
	if rng.randf() < 0.75:
		UI.open_chest(ch)
		await get_tree().process_frame
		return "открыть сундук"
	key_event(KEY_I)
	await get_tree().process_frame
	return "открыть рюкзак без сундука"


func _slot_click(kind: String, button: int, shift: bool) -> String:
	var i: int = 0
	if kind == "chest":
		if panel.chest == null:
			return "нет сундука — пропуск"
		i = _pick_slot(ch.slots, Chest.CAP)
		await _click(panel._chest_slot_rect(i).get_center(), button, shift)
	else:
		i = _pick_slot(player.inv.slots, player.inv.size)
		if not panel._inv_slot_hit(i):
			return "ячейка %d не видна — пропуск" % i
		await _click(panel._inv_slot_rect(i).get_center(), button, shift)
	return "%s%s по ячейке %s[%d] → в руке %s; «%s»" % ["Shift+" if shift else "",
			"ЛКМ" if button == MOUSE_BUTTON_LEFT else "ПКМ", kind, i, str(panel.held), panel.last_feedback]


## Чаще — занятая ячейка: с пустыми действие ничего не делает.
func _pick_slot(arr: Array, n: int) -> int:
	var full: Array = []
	for i in n:
		if not (arr[i] as ItemStack).is_empty():
			full.append(i)
	if not full.is_empty() and rng.randf() < 0.6:
		return int(full[rng.randi_range(0, full.size() - 1)])
	return rng.randi_range(0, n - 1)


## Новая добыча упала рядом: герой подберёт, что влезет.
func _new_loot() -> String:
	var st: ItemStack = _rand_stack()
	ItemEntity.drop(st.id, st.count, player.global_position + Vector2(rng.randf_range(-24.0, 24.0), -6.0))
	want[st.id] = int(want.get(st.id, 0)) + st.count
	return "новая добыча на земле: %s" % str(st)


## Размер хотбара меняют в настройках: окно при этом закрыто.
func _switch_hotbar() -> String:
	if panel.visible:
		panel.close()
	var to: int = Inventory.HOTBAR_MIN if player.inv.hotbar_size >= Inventory.HOTBAR_MAX else Inventory.HOTBAR_MAX
	player.apply_hotbar_size(to)
	await get_tree().process_frame
	return "хотбар → %d" % to


func _save_and_load() -> String:
	var hand: String = str(panel.held)
	var saved: bool = Save.save_game(SLOT)
	var loaded: bool = saved and Save.load_game(SLOT)
	await get_tree().process_frame
	ch = World.machines.get(chest_cell) as Chest
	if ch == null:
		return "сохранить и загрузить: сундук пропал (сохранено %s, загружено %s: %s)" % [saved, loaded, Save.last_error]
	return "сохранить и загрузить (в руке было %s): %s, %s" % [hand, saved, loaded]


# ------------------------------------------------------------------ МЫШЬ

func _click(pos: Vector2, button: int, shift: bool) -> void:
	var mv: InputEventMouseMotion = InputEventMouseMotion.new()
	mv.position = pos
	mv.global_position = pos
	panel._gui_input(mv)
	for pressed in [true, false]:
		var ev: InputEventMouseButton = InputEventMouseButton.new()
		ev.button_index = button
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		ev.shift_pressed = shift
		if UI.touch_on:
			ev.device = InputEvent.DEVICE_ID_EMULATION   # палец: тап приходит как мышь-эмуляция
		panel._gui_input(ev)
	await get_tree().process_frame


# ------------------------------------------------------------------ СЧЁТ

## Сколько чего во всём мире: id → штук.
func _totals() -> Dictionary:
	var t: Dictionary = {}
	for s in player.inv.slots:
		_count(t, s.id, s.count)
	_count(t, panel.held.id, panel.held.count)
	for c in World.machines.keys():
		var m = World.machines[c]
		if m is Chest and is_instance_valid(m) and not m.is_queued_for_deletion():
			for s in (m as Chest).slots:
				_count(t, s.id, s.count)
	for e in Save._item_nodes():
		if e.bag.is_empty():
			_count(t, e.item_id, e.count)
		else:
			for pair in e.bag:
				_count(t, int(pair[0]), int(pair[1]))
	return t


func _count(t: Dictionary, id: int, n: int) -> void:
	if id == IDs.I.NONE or n <= 0:
		return
	t[id] = int(t.get(id, 0)) + n


func _sum(t: Dictionary) -> int:
	var n: int = 0
	for id in t:
		n += int(t[id])
	return n


func _same(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for id in a:
		if int(a[id]) != int(b.get(id, -1)):
			return false
	return true


func _diff(now: Dictionary, was: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	var ids: Dictionary = {}
	for id in now:
		ids[id] = true
	for id in was:
		ids[id] = true
	for id in ids:
		var d: int = int(now.get(id, 0)) - int(was.get(id, 0))
		if d != 0:
			parts.append("%s %+d (было %d, стало %d)" % [DB.item_name(int(id)), d, int(was.get(id, 0)), int(now.get(id, 0))])
	return ", ".join(parts)


func _keep_ground_young() -> void:
	for e in Save._item_nodes():
		e.age = 0.0


func _dump() -> void:
	var inv: PackedStringArray = PackedStringArray()
	for i in player.inv.size:
		var s: ItemStack = player.inv.slots[i]
		if not s.is_empty():
			inv.append("%d:%s×%d" % [i, DB.item_name(s.id), s.count])
	print("  рюкзак (открыто %d, хотбар %d): %s" % [player.inv.open, player.inv.hotbar_size, ", ".join(inv)])
	var cs: PackedStringArray = PackedStringArray()
	for i in Chest.CAP:
		var s2: ItemStack = ch.slots[i]
		if not s2.is_empty():
			cs.append("%d:%s×%d" % [i, DB.item_name(s2.id), s2.count])
	print("  сундук: %s" % ", ".join(cs))
	print("  рука: %s" % str(panel.held))
	var gr: PackedStringArray = PackedStringArray()
	for e in Save._item_nodes():
		gr.append("%s×%d" % [DB.item_name(e.item_id), e.count])
	print("  на земле: %s" % ", ".join(gr))
