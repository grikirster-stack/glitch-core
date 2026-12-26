extends ScenarioBase
## Груз сдаётся одной кнопкой у доски склада (StoragePanel, Voyage.put_cargo, #1516). Прогон начала игры
## 23.12.2026: брёвна, камень, уголь и яблоки копятся в быстром ряду, «Сложить всё» его не трогает — на
## склад груз носили по стопке, до семи перетаскиваний за раз.
##  * в рюкзаке груз из списка — кнопка окна «СЛОЖИТЬ ГРУЗ!», подсказка говорит, что ляжет;
##  * нажал — из быстрого ряда и рюкзака ушло ровно недостающее, лишнее и чужое списку осталось;
##  * сундук полон — легло, что влезло, и сказано про ещё один сундук; груз не пропал;
##  * сундук с замочком и ящик заказа не тронуты, пока есть обычный;
##  * нет сундуков, далеко от доски, нечего нести — ничего не взято;
##  * из своего сундука вдали от склада: кнопка «Груз на склад» увозит недостающее из него и рюкзака, лишнее
##    на месте; чужой, ничейный, с замочком, ящик заказа и сундук самого склада такой кнопки не дают;
##  * последняя строка сдана — кнопка «ПОСТРОИТЬ КОТОЛЁТ!», второй щелчок подряд её не нажимает.

const EXTRA: int = 5

var _v: Voyage = null
var _panel: StoragePanel = null
var _board: Vector2i = Vector2i.ZERO
var _bag: Array = []


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_v = Game.voyage
	_panel = UI.storage
	var row: int = stand_in_corridor(2) - 1
	_board = Vector2i(World.beacon_cell.x + 3, row)
	for s in player.inv.slots:
		_bag.append([s.id, s.count, s.dna])
		s.take(s.count)
	ok("доска склада стоит", MachineBase.place_machine("Storage", _board))
	player.global_position = World.cell_to_world(_board)
	_v._recount()
	_no_chest()
	_one_press()
	_full_chest()
	_reach()
	_from_chest()
	_last_line()
	_cleanup()
	finish()


func _need(id: int) -> int:
	return int(_v.cargo_need[id])


func _button() -> Array:
	return StoragePanel.button_texts(_v, false)


func _chest(dx: int) -> Chest:
	var c: Vector2i = _board + Vector2i(dx, 0)
	if not World.machines.has(c):
		MachineBase.place_machine("Chest", c)
	return World.machines.get(c) as Chest


func _in(chest: Chest, id: int) -> int:
	var n: int = 0
	for s in chest.slots:
		if s.id == id:
			n += s.count
	return n


func _empty(chest: Chest) -> void:
	for s in chest.slots:
		s.take(s.count)


func _no_chest() -> void:
	player.inv.add(IDs.I.LOG, 4)
	var b: Array = _button()
	ok("сундуков нет — кнопка молчит и просит сундук", not bool(b[2]) and String(b[1]).begins_with("Поставь сундуки"), str(b))
	ok("и сдать некуда: брёвна в рюкзаке", String(_v.put_cargo(player)).begins_with("Поставь сундуки")
			and player.inv.count_of(IDs.I.LOG) == 4)
	player.inv.remove_id(IDs.I.LOG, 4)


func _one_press() -> void:
	var chest: Chest = _chest(1)
	var locked: Chest = _chest(2)
	locked.stash = true
	_v._recount()
	ok("нести нечего — кнопка прежняя", not bool(_button()[2]) and String(_button()[0]) == "ПОСТРОИТЬ КОТОЛЁТ!", str(_button()))
	# Груз — в быстром ряду, как в игре: первые ячейки заполняются первыми.
	player.inv.add(IDs.I.LOG, _need(IDs.I.LOG) + EXTRA)
	player.inv.add(IDs.I.COAL, 12)
	player.inv.add(IDs.I.CLAY, 7)
	player.inv.add(IDs.I.APPLE, _need(IDs.I.APPLE))
	ok("груз — в быстром ряду", player.inv.in_hotbar(IDs.I.LOG) and player.inv.in_hotbar(IDs.I.COAL))
	var old: Dictionary = InvOps.put_all(player.inv, chest)
	print("  ЗАМЕР «Сложить всё» в сундуке: груза сложено %d" % int(old["n"]))
	var b: Array = _button()
	ok("в рюкзаке груз — «СЛОЖИТЬ ГРУЗ!»", bool(b[2]) and String(b[0]) == "СЛОЖИТЬ ГРУЗ!"
			and String(b[1]).contains("Бревно ×%d" % _need(IDs.I.LOG)), str(b))
	_fits()
	_panel.open(player)
	_panel.click(_panel.build_rect().get_center())
	print("  ЗАМЕР одно нажатие: сложено брёвен %d, угля %d, яблок %d" % [_in(chest, IDs.I.LOG), _in(chest, IDs.I.COAL),
			_in(chest, IDs.I.APPLE)])
	ok("одно нажатие — весь груз в сундуке", _in(chest, IDs.I.LOG) == _need(IDs.I.LOG) and _in(chest, IDs.I.COAL) == 12
			and _in(chest, IDs.I.APPLE) == _need(IDs.I.APPLE))
	ok("лишние брёвна и глина остались", player.inv.count_of(IDs.I.LOG) == EXTRA and player.inv.count_of(IDs.I.CLAY) == 7
			and player.inv.count_of(IDs.I.COAL) == 0)
	ok("сундук с замочком пуст", locked.is_empty())
	ok("окно говорит, что сложено", _panel.note.contains("Бревно ×%d" % _need(IDs.I.LOG))
			and _panel.note.contains("Груз 2/%d" % _v.cargo_need.size()), _panel.note)
	_panel.close()


## Надпись — в самую узкую кнопку, подсказка — в четыре строки, на всех языках.
func _fits() -> void:
	var font: Font = ThemeDB.fallback_font
	var language: String = Tr.language()
	var width: float = floorf((StoragePanel.MIN_DESK.x - 56.0) * 0.42)
	var wide: PackedStringArray = PackedStringArray()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var b: Array = _button()
		var rows: float = font.get_multiline_string_size(String(b[1]), HORIZONTAL_ALIGNMENT_LEFT, width,
				UI.FONT["small"]).y / font.get_height(UI.FONT["small"])
		if rows > 4.1:
			wide.append("%s: «%s», строк %.0f" % [lang, b[1], rows])
		for caption: String in [String(b[0]), Tr.s("ПОСТРОИТЬ КОТОЛЁТ!"), Tr.s("ЗАГРУЗИТЬ КОТОЛЁТ!"), Tr.s("ГРУЗ В ТРЮМЕ")]:
			var w: float = font.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, StoragePanel.caption_size(font, caption, width)).x
			if w > width - 8.0:
				wide.append("%s: «%s» %.0f px" % [lang, caption, w])
	Tr.set_language(language, false)
	ok("надписи помещаются на кнопку (%.0f px) на всех языках" % width, wide.is_empty(), " | ".join(wide))


func _full_chest() -> void:
	var chest: Chest = _chest(1)
	_empty(chest)
	Inventory.stack_into(chest.slots, IDs.I.CLAY, 100000)
	for s in chest.slots:
		if s.id == IDs.I.CLAY:
			s.take(s.count)
			break
	player.inv.add(IDs.I.LOG, _need(IDs.I.LOG) - EXTRA)
	player.inv.add(IDs.I.COAL, 12)
	var said: String = Tr.shown(_v.put_cargo(player))
	ok("место на одну стопку — легло, что влезло", _in(chest, IDs.I.LOG) == _need(IDs.I.LOG)
			and _in(chest, IDs.I.COAL) == 0 and player.inv.count_of(IDs.I.COAL) == 12, said)
	ok("и сказано про ещё один сундук", said.contains("Больше не влезло"), said)
	said = Tr.shown(_v.put_cargo(player))
	ok("сундук полон — уголь не пропал", said.begins_with("Сундуки склада полны") and player.inv.count_of(IDs.I.COAL) == 12, said)
	_empty(chest)
	_v._recount()


func _reach() -> void:
	player.global_position = World.cell_to_world(_board + Vector2i(20, 0))
	var said: String = Tr.shown(_v.put_cargo(player))
	ok("далеко от доски — не берёт", said.begins_with("Подойди") and player.inv.count_of(IDs.I.COAL) == 12, said)
	player.global_position = World.cell_to_world(_board)
	player.inv.remove_id(IDs.I.COAL, 12)
	said = Tr.shown(_v.put_cargo(player))
	ok("груза из списка нет — глина осталась", said.begins_with("В рюкзаке нет") and player.inv.count_of(IDs.I.CLAY) == 7, said)


## Игра ребёнка 24.12.2026: хозяйство в ста клетках от доски, в сундуке 67 камней, в рюкзаке 60 — склад 0 из 7.
func _from_chest() -> void:
	var store: Chest = _chest(1)
	_empty(store)
	var at: Vector2i = Vector2i(_board.x + Voyage.STORE_RADIUS + 12, _board.y)
	clear_cells(at, at)
	var box: Chest = put_machine("Chest", at, 0) as Chest
	player.global_position = World.cell_to_world(at)
	box.receive_item(IDs.I.STONE, 67)
	box.receive_item(IDs.I.CLAY, 9)
	player.inv.add(IDs.I.STONE, 60)
	player.inv.add(IDs.I.COAL, 12)
	_v._recount()
	var inv: InventoryPanel = UI.panel
	inv.open_chest(player, box)
	ok("ничейный сундук — кнопки нет", not inv._cargo_rect().has_area())
	box.owner_uid = 777
	inv.open_chest(player, box)
	ok("чужой — тоже", not inv._cargo_rect().has_area())
	box.owner_uid = WormPets.uid_of(player)
	box.stash = true
	inv.open_chest(player, box)
	ok("с замочком — тоже", not inv._cargo_rect().has_area())
	ok("и груз из него не берут", Tr.shown(_v.put_cargo(player, true)) == InvOps.SORT_NO_HOME and _in(box, IDs.I.STONE) == 67)
	box.stash = false
	store.owner_uid = WormPets.uid_of(player)
	inv.open_chest(player, store)
	ok("сундук склада — тоже: он уже склад", not inv._cargo_rect().has_area())
	inv.open_chest(player, box)
	var need: int = _need(IDs.I.STONE)
	ok("свой сундук — кнопка есть, в подсказке груз", inv._cargo_rect().has_area()
			and inv._cargo_list() == "Камень ×%d, Уголь ×12" % need, inv._cargo_list())
	_apart(inv)
	var press: Vector2 = inv._cargo_rect().get_center()
	inv._click(press, false)
	print("  ЗАМЕР одно нажатие у сундука в %d клетках от доски: камня %d/%d, угля %d" % [at.x - _board.x,
			_in(store, IDs.I.STONE), need, _in(store, IDs.I.COAL)])
	ok("одно нажатие — камень и уголь на складе", _in(store, IDs.I.STONE) == need and _in(store, IDs.I.COAL) == 12
			and int(_v.cargo_have[IDs.I.STONE]) == need)
	ok("сначала из сундука, лишнее — в рюкзаке", _in(box, IDs.I.STONE) == 0 and _in(box, IDs.I.CLAY) == 9
			and player.inv.count_of(IDs.I.STONE) == 127 - need, "%d" % player.inv.count_of(IDs.I.STONE))
	ok("окно говорит, что уехало", inv.last_feedback.begins_with("Сложено на склад: ")
			and inv.last_feedback.contains("Камень ×%d" % need), inv.last_feedback)
	ok("кнопка осталась на месте, но увозить нечего", inv._cargo_rect().has_point(press) and inv._cargo_list() == "")
	inv._click(press, false)
	ok("второй щелчок ничего не берёт", player.inv.count_of(IDs.I.STONE) == 127 - need
			and inv.last_feedback.begins_with("Всё нужное складу"), inv.last_feedback)
	inv.close()
	player.inv.remove_id(IDs.I.STONE, 127 - need)
	remove_machine(at)
	_empty(store)
	store.owner_uid = -1
	player.global_position = World.cell_to_world(_board)
	_v._recount()


## Кнопка не наезжает на соседей — на ПК, телефоне лёжа и стоя — и подпись в неё входит.
func _apart(inv: InventoryPanel) -> void:
	var clash: PackedStringArray = PackedStringArray()
	var was: int = inv._lay
	var frame: Rect2 = inv._pr
	var touch: bool = UI.touch_on
	for lay in [InventoryPanel.Lay.DESK, InventoryPanel.Lay.WIDE, InventoryPanel.Lay.TALL]:
		UI.touch_on = lay != InventoryPanel.Lay.DESK
		inv._sync()
		inv._lay = lay
		inv._pr = Rect2(Vector2.ZERO, InventoryPanel.MIN_SIZE[lay])
		var r: Rect2 = inv._cargo_rect()
		var others: Dictionary = {"забрать": inv._take_all_rect(), "сложить": inv._put_all_rect(), "метка": inv._mark_rect(),
				"замочек": inv._stash_rect(), "переложить": inv._move_rect(), "осмотр": inv._inspect_rect()}
		for i in Chest.CAP:
			others["ячейка %d" % i] = inv._chest_slot_rect(i)
		for i in player.inv.size:
			if inv._inv_slot_hit(i):
				others["рюкзак %d" % i] = inv._inv_slot_rect(i)
		for k in others:
			if (others[k] as Rect2).has_area() and r.intersects(others[k]):
				clash.append("%d: %s" % [lay, k])
		if not inv._pr.encloses(r) or r.size.y < (44.0 if UI.touch_on else 20.0):
			clash.append("%d: %s в окне %s" % [lay, r, inv._pr])
		if inv._inv_end_y() > inv._goal_y() and lay == InventoryPanel.Lay.DESK:
			clash.append("рюкзак наехал на строку дуг")
	UI.touch_on = touch
	inv._sync()
	inv._lay = was
	inv._pr = frame
	ok("кнопка ни на что не наезжает на трёх раскладках", clash.is_empty(), " | ".join(clash.slice(0, 6)))


func _last_line() -> void:
	var chest: Chest = _chest(1)
	for id in _v.cargo_need:
		player.inv.add(int(id), _need(int(id)))
	_panel._put_ms = -StoragePanel.PUT_PAUSE_MS   # прошлое нажатие было давно
	_panel.open(player)
	_panel.click(_panel.build_rect().get_center())
	var bare: bool = true
	for id in _v.cargo_need:
		bare = bare and _in(chest, int(id)) == _need(int(id)) and player.inv.count_of(int(id)) == 0
	ok("весь список — одним нажатием, груз готов", bare and _v.cargo_ready, str(_v.cargo_have))
	ok("кнопка — «ПОСТРОИТЬ КОТОЛЁТ!»", bool(_button()[2]) and String(_button()[0]) == "ПОСТРОИТЬ КОТОЛЁТ!", str(_button()))
	_panel.click(_panel.build_rect().get_center())
	ok("второй щелчок подряд котолёт не строит", _v.rocket_cell.x < 0 and _v.cargo_ready)
	_panel.close()


func _cleanup() -> void:
	for i in player.inv.slots.size():
		var s: ItemStack = player.inv.slots[i]
		s.take(s.count)
		if int(_bag[i][1]) > 0:
			player.inv.slots[i] = ItemStack.new(int(_bag[i][0]), int(_bag[i][1]), int(_bag[i][2]))
	player.inv.changed.emit()
	for dx in 3:
		if World.machines.has(_board + Vector2i(dx, 0)):
			remove_machine(_board + Vector2i(dx, 0))
	_v.reset_world()
	player.invuln = 0.0
