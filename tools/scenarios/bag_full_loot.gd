extends ScenarioBase
## Полный рюкзак: что не влезло, ждёт на земле и не рассыпается (#760).
##
## Жалоба игроков: «рюкзак переполнен, всё сложили в сундук, вернулись — части добычи нет».
## Перекладывание рюкзак ↔ сундук вещей не теряет (проба bag_fuzz); терялась добыча, которая
## в полный рюкзак не влезла: она лежала у ног и через пять минут рассыпалась, как любой
## несобранный предмет, — даже пока герой стоял над ней. Рюкзак в настоящей игре конечен
## (18 ячеек без навыка «Большой рюкзак»), а сценарии и тесты держат его открытым целиком,
## поэтому здесь он ограничен так же, как в игре.
##
## Проверки:
##  * герой тянет добычу, рюкзак полон — добыча цела, срок жизни с неё снят, строка говорит,
##    что она подождёт; пять минут и больше — лежит и не мигает;
##  * ушёл (разгрузиться), вернулся с местом — добыча вся в рюкзаке;
##  * влезла только часть — остаток ждёт;
##  * уже мигавшая добыча, которую герой не смог взять, мигать перестаёт;
##  * добыча, к которой герой не подходил, рассыпается в срок, как раньше (уборка, #7);
##  * сохранение и загрузка: кучка по-прежнему ждёт;
##  * забрал постройку с полным рюкзаком — предмет у ног, ждёт;
##  * сундук снесли — содержимое на земле и не рассыпается;
##  * ждущих кучек в мире не больше ItemEntity.KEEP_MAX: сверх того самая старая снова живёт
##    обычный срок;
##  * «Сложить всё» и «Забрать всё» при 18 открытых ячейках: ничего не теряется, за замок
##    ничего не ложится, лишнее остаётся в сундуке.

const LOOT: int = IDs.I.CRYSTAL
const FILL: int = IDs.I.SAND
const SLOT: String = "bag_full_loot"

var base: int = 0
var bx: int = 0


func run() -> void:
	player.invuln = 1.0e9
	clear_input()
	bx = World.beacon_cell.x
	base = stand_in_corridor(8)
	_fill_bag()
	await wait(0.3)
	ok("рюкзак как в игре: открыто 18 ячеек, все заняты",
			player.inv.open == Skills.BAG_BASE and player.inv.is_full(), "открыто %d" % player.inv.open)
	await _loot_waits()
	await _part_fits()
	await _was_blinking()
	await _far_loot_expires()
	await _save_keeps()
	await _pickup_machine()
	await _chest_broken()
	await _keep_cap()
	await _put_all_take_all()
	finish()


## Открыто 18 ячеек, как без навыка; каждая занята полной стопкой песка.
func _fill_bag() -> void:
	for i in player.inv.size:
		player.inv.slots[i] = ItemStack.new()
	player.inv.set_open(Skills.BAG_BASE)
	for i in player.inv.open:
		player.inv.slots[i] = ItemStack.new(FILL, DB.item_max_stack(FILL))
	player.inv.selected = 0
	player.inv.changed.emit()


# ------------------------------------------------------------------ ДОБЫЧА ЖДЁТ

func _loot_waits() -> void:
	UI.hud.notes = []
	ItemEntity.drop(LOOT, 5, player.global_position + Vector2(34.0, -4.0))
	var said: bool = await wait_until(func() -> bool: return note_has("Рюкзак полон"), 4.0)
	ok("герой потянул добычу к себе и сказал, что рюкзак полон", said)
	ok("строка обещает, что добыча подождёт на земле", note_has("подождёт на земле"), _last_note())
	var pile: ItemEntity = _one(LOOT)
	ok("добыча цела и лежит на земле", pile != null and pile.count == 5 and player.inv.count_of(LOOT) == 0,
			"на земле %d, в рюкзаке %d" % [_ground(LOOT), player.inv.count_of(LOOT)])
	if pile == null:
		return
	ok("с не влезшей добычи срок жизни снят", not pile.despawn and pile.time_left() == INF,
			"despawn %s" % pile.despawn)
	# Пять минут и ещё одна: герой стоит рядом, добыча раз в секунду прыгает к нему.
	pile.age = ItemEntity.LIFETIME + 60.0
	await wait(2.5)
	pile = _one(LOOT)
	ok("прошло больше пяти минут — добыча лежит и не мигает",
			pile != null and pile.count == 5 and not pile.is_warning() and pile.modulate.a >= 0.99,
			"на земле %d" % _ground(LOOT))
	if pile == null:
		return
	# Герой уходит разгружаться: дальше радиуса притяжения.
	hold(KEY_A)
	var away: bool = await wait_until(func() -> bool:
		var e: ItemEntity = _one(LOOT)
		return e != null and e.global_position.distance_to(player.global_position) > ItemEntity.MAGNET_DIST + 30.0, 5.0)
	release_all()
	ok("герой ушёл от добычи", away)
	pile = _one(LOOT)
	if pile != null:
		pile.age += ItemEntity.LIFETIME * 2.0
	await wait(1.0)
	ok("героя нет ещё десять минут — добыча ждёт", _ground(LOOT) == 5, "на земле %d" % _ground(LOOT))
	# Разгрузился: в рюкзаке появилась ячейка. Возвращается.
	player.inv.slots[12] = ItemStack.new()
	player.inv.changed.emit()
	hold(KEY_D)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(LOOT) == 5, 6.0)
	release_all()
	ok("вернулся с местом в рюкзаке — добыча вся у героя", got, "в рюкзаке %d" % player.inv.count_of(LOOT))
	await wait(0.2)
	ok("на земле её больше нет", _ground(LOOT) == 0, "на земле %d" % _ground(LOOT))


## В стопке кристаллов место на две штуки: две берёт, остальное ждёт.
func _part_fits() -> void:
	base = stand_in_corridor(8)
	_fill_bag()
	var mx: int = DB.item_max_stack(LOOT)
	player.inv.slots[12] = ItemStack.new(LOOT, mx - 2)
	player.inv.changed.emit()
	ItemEntity.drop(LOOT, 6, player.global_position + Vector2(34.0, -4.0))
	var took: bool = await wait_until(func() -> bool: return player.inv.count_of(LOOT) == mx, 4.0)
	await wait(0.3)
	var rest: ItemEntity = _one(LOOT)
	ok("влезла только часть: две штуки в рюкзаке, четыре на земле",
			took and rest != null and rest.count == 4, "в рюкзаке %d, на земле %d" % [player.inv.count_of(LOOT), _ground(LOOT)])
	ok("остаток ждёт героя: срок снят", rest != null and not rest.despawn)
	_clear_ground()


## Добыча уже мигала (до конца срока 20 с): герой не смог её взять — мигать перестала.
func _was_blinking() -> void:
	base = stand_in_corridor(8)
	_fill_bag()
	var e: ItemEntity = ItemEntity.drop(IDs.I.COAL, 2, player.global_position + Vector2(120.0, -4.0))
	e.age = ItemEntity.LIFETIME - 20.0
	await wait(0.8)
	ok("старая добыча вдали от героя мигает", is_instance_valid(e) and e.is_warning())
	if not is_instance_valid(e):
		return
	# Герой подходит: добыча тянется к нему, в рюкзак не лезет.
	e.global_position = player.global_position + Vector2(30.0, -4.0)
	e.grounded = false
	var kept: bool = await wait_until(func() -> bool: return is_instance_valid(e) and not e.despawn, 4.0)
	await wait(0.3)
	ok("герой не смог её взять — добыча ждёт и больше не мигает",
			kept and is_instance_valid(e) and not e.is_warning() and e.modulate.a >= 0.99,
			"прозрачность %.2f" % (e.modulate.a if is_instance_valid(e) else -1.0))
	_clear_ground()


## Уборка осталась (#7): добыча, к которой герой не подходил, рассыпается в срок.
func _far_loot_expires() -> void:
	base = stand_in_corridor(2)
	_fill_bag()
	var e: ItemEntity = ItemEntity.drop(IDs.I.CLAY, 3, player.global_position + Vector2(200.0, -4.0))
	await wait(1.0)
	ok("добыча вдали от героя — с обычным сроком", is_instance_valid(e) and e.despawn and e.time_left() < INF)
	if not is_instance_valid(e):
		return
	e.age = ItemEntity.LIFETIME - 0.2
	var gone: bool = await wait_until(func() -> bool: return _ground(IDs.I.CLAY) == 0, 2.0)
	ok("её срок вышел — рассыпалась, как раньше", gone)


## Кучка, которая ждёт героя, ждёт его и после загрузки сохранения.
func _save_keeps() -> void:
	base = stand_in_corridor(8)
	_fill_bag()
	ItemEntity.drop(LOOT, 3, player.global_position + Vector2(30.0, -4.0))
	var kept: bool = await wait_until(func() -> bool:
		var e: ItemEntity = _one(LOOT)
		return e != null and not e.despawn and e.grounded, 4.0)
	ok("добыча ждёт героя", kept)
	var slot0: String = Save.slot
	Save.slot = SLOT
	Save.remove(SLOT)
	var saved: bool = Save.save_game(SLOT)
	_clear_ground()
	var loaded: bool = saved and Save.load_game(SLOT)
	await wait(0.2)
	var pile: ItemEntity = _one(LOOT)
	ok("после сохранения и загрузки кучка на месте и по-прежнему ждёт",
			loaded and pile != null and pile.count == 3 and not pile.despawn,
			"записано %s, загружено %s, на земле %d" % [saved, loaded, _ground(LOOT)])
	Save.remove(SLOT)
	Save.slot = slot0
	player.invuln = 1.0e9
	_clear_ground()


## Забрал свою постройку клавишей X, а рюкзак полон: предмет у ног и ждёт.
func _pickup_machine() -> void:
	base = stand_in_corridor(8)
	_fill_bag()
	var cell: Vector2i = Vector2i(bx + 11, base - 1)
	ok("горелка поставлена", MachineBase.place_machine("Burner", cell))
	UI.hud.notes = []
	aim(World.cell_to_world(cell))
	await wait(0.2)
	hold(KEY_X)
	await wait(0.25)
	release(KEY_X)
	var kept: bool = await wait_until(func() -> bool:
		var e: ItemEntity = _one(IDs.I.BURNER)
		return e != null and not e.despawn, 4.0)
	ok("горелку забрали, в рюкзак она не влезла", not World.machines.has(cell) and player.inv.count_of(IDs.I.BURNER) == 0
			and note_has("у ног"), _last_note())
	ok("горелка у ног ждёт героя и не рассыплется", kept)
	clear_input()
	_clear_ground()


## Сундук снесли, пока героя нет рядом: содержимое на земле не рассыпается.
func _chest_broken() -> void:
	base = stand_in_corridor(2)
	_fill_bag()
	var cell: Vector2i = Vector2i(bx + 15, base - 1)
	var ch: Chest = put_machine("Chest", cell, 0) as Chest
	if ch == null:
		return
	ch.slots[0] = ItemStack.new(IDs.I.IRON_ORE, 7)
	ch.slots[1] = ItemStack.new(LOOT, 4)
	ch.destroy()
	await wait(0.6)
	var ore: ItemEntity = _one(IDs.I.IRON_ORE)
	var cr: ItemEntity = _one(LOOT)
	ok("сундук снесли — содержимое на земле целиком", ore != null and ore.count == 7 and cr != null and cr.count == 4,
			"руды %d, кристаллов %d" % [_ground(IDs.I.IRON_ORE), _ground(LOOT)])
	ok("содержимое снесённого сундука не рассыпается",
			ore != null and not ore.despawn and cr != null and not cr.despawn)
	_clear_ground()
	# Осколок самого сундука (шанс) — не добыча проверки.
	if World.machines.has(cell):
		remove_machine(cell)


## Забытая добыча не копится без конца: ждущих кучек в мире не больше KEEP_MAX — сверх того
## самая старая снова живёт обычный срок.
func _keep_cap() -> void:
	_clear_ground()
	base = stand_in_corridor(2)
	await wait(0.1)
	var hero_x: int = World.world_to_cell(player.global_position).x
	var first: ItemEntity = null
	var made: int = 0
	for kind in [IDs.I.STONE, IDs.I.CLAY, IDs.I.COAL]:
		for x in range(8, World.W - 8, 5):
			if made > ItemEntity.KEEP_MAX or absi(x - hero_x) < 12:
				continue
			var e: ItemEntity = ItemEntity.drop(kind, 1, World.cell_to_world(Vector2i(x, World.surface[x] - 1)))
			e.vel = Vector2.ZERO
			if first == null:
				first = e
				first.age = 1000.0   # лежит дольше всех
			e.keep()
			made += 1
	await wait(0.3)
	var waiting: int = get_tree().get_nodes_in_group(ItemEntity.KEEP_GROUP).size()
	ok("ждущих кучек не больше предела", made == ItemEntity.KEEP_MAX + 1 and waiting == ItemEntity.KEEP_MAX,
			"брошено %d, ждут %d, предел %d" % [made, waiting, ItemEntity.KEEP_MAX])
	ok("самая старая снова живёт обычный срок", is_instance_valid(first) and first.despawn and first.time_left() < INF
			and first.age < 5.0, "despawn %s" % (first.despawn if is_instance_valid(first) else false))
	_clear_ground()


# ------------------------------------------------------------------ СУНДУК ПРИ 18 ЯЧЕЙКАХ

## «Сложить всё» и «Забрать всё» настоящими кликами при ограниченном рюкзаке.
func _put_all_take_all() -> void:
	base = stand_in_corridor(4)
	var panel: InventoryPanel = UI.panel
	var cell: Vector2i = Vector2i(bx + 7, base - 1)
	var ch: Chest = put_machine("Chest", cell, 0) as Chest
	if ch == null:
		return
	# Хотбар (10) и рюкзак (8 открытых ячеек) заняты разным; за замком — две стопки старого
	# сохранения; в сундуке уже лежит чужое.
	var kinds: Array = [IDs.I.COPPER_ORE, IDs.I.IRON_ORE, IDs.I.COAL, IDs.I.SCRAP, IDs.I.STONE, IDs.I.LOG,
			IDs.I.GLASS, IDs.I.CLAY, IDs.I.APPLE, IDs.I.COPPER_INGOT]
	for i in player.inv.size:
		player.inv.slots[i] = ItemStack.new()
	player.inv.set_open(Skills.BAG_BASE)
	# Стопки полные: «Забрать всё» не дольёт их одну в другую, и в рюкзак влезет не всё.
	for i in player.inv.open:
		var kind: int = int(kinds[i % kinds.size()])
		player.inv.slots[i] = ItemStack.new(kind, DB.item_max_stack(kind))
	player.inv.slots[25] = ItemStack.new(LOOT, 30)
	player.inv.slots[30] = ItemStack.new(IDs.I.LAMP, 9)
	for i in 6:
		ch.slots[i] = ItemStack.new(IDs.I.SAND, DB.item_max_stack(IDs.I.SAND))
	player.inv.changed.emit()
	var hotbar: int = player.inv.hotbar_size
	var before: Dictionary = _everything(ch)
	UI.open_chest(ch)
	await wait(0.3)
	await _click(panel, panel._put_all_rect().get_center())
	var bag_left: int = 0
	for i in range(hotbar, player.inv.size):
		bag_left += player.inv.slots[i].count
	ok("«Сложить всё»: рюкзак и ячейки за замком ушли в сундук, хотбар не тронут", bag_left == 0
			and _same(_everything(ch), before), "в рюкзаке осталось %d; «%s»" % [bag_left, panel.last_feedback])
	await _click(panel, panel._take_all_rect().get_center())
	var locked: int = 0
	for i in range(player.inv.open, player.inv.size):
		locked += player.inv.slots[i].count
	var in_chest: int = 0
	for s in ch.slots:
		in_chest += s.count
	ok("«Забрать всё»: ни одна вещь не пропала", _same(_everything(ch), before),
			"«%s»" % panel.last_feedback)
	ok("за замок ничего не легло, рюкзак полон", locked == 0 and player.inv.is_full(), "за замком %d" % locked)
	ok("что не влезло, осталось в сундуке — и окно так и говорит", in_chest > 0
			and panel.last_feedback.contains("в сундуке осталось %d" % in_chest),
			"в сундуке %d; «%s»" % [in_chest, panel.last_feedback])
	panel.close()
	await wait(0.2)
	ok("окно закрыто — счёт тот же", _same(_everything(ch), before))
	remove_machine(cell)
	for i in player.inv.size:
		player.inv.slots[i] = ItemStack.new()
	player.inv.set_open(player.inv.size)
	_clear_ground()


func _click(panel: InventoryPanel, pos: Vector2) -> void:
	var mv: InputEventMouseMotion = InputEventMouseMotion.new()
	mv.position = pos
	mv.global_position = pos
	panel._gui_input(mv)
	for pressed in [true, false]:
		var ev: InputEventMouseButton = InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		panel._gui_input(ev)
	await wait(0.15)


# ------------------------------------------------------------------ СЧЁТ

## Все лежащие предметы вида id.
func _all(id: int) -> Array:
	var out: Array = []
	for e in Save._item_nodes():
		if e.item_id == id and e.bag.is_empty():
			out.append(e)
	return out


## Единственная кучка вида id (null — её нет или их несколько).
func _one(id: int) -> ItemEntity:
	var list: Array = _all(id)
	return list[0] if list.size() == 1 else null


## Сколько предмета id лежит на земле.
func _ground(id: int) -> int:
	var n: int = 0
	for e in _all(id):
		n += int(e.count)
	return n


func _clear_ground() -> void:
	for e in Save._item_nodes():
		e.get_parent().remove_child(e)
		e.queue_free()


## Сколько чего у героя, в сундуке, в руке окна и на земле: id → штук.
func _everything(ch: Chest) -> Dictionary:
	var t: Dictionary = {}
	for s in player.inv.slots:
		_count(t, s.id, s.count)
	for s in ch.slots:
		_count(t, s.id, s.count)
	_count(t, UI.panel.held.id, UI.panel.held.count)
	for e in Save._item_nodes():
		_count(t, e.item_id, e.count)
	return t


func _count(t: Dictionary, id: int, n: int) -> void:
	if id == IDs.I.NONE or n <= 0:
		return
	t[id] = int(t.get(id, 0)) + n


func _same(a: Dictionary, b: Dictionary) -> bool:
	if a.size() != b.size():
		return false
	for id in a:
		if int(a[id]) != int(b.get(id, -1)):
			return false
	return true


func _last_note() -> String:
	if UI.hud.notes.is_empty():
		return "строк нет"
	return "«%s»" % String(UI.hud.notes[UI.hud.notes.size() - 1].get("text", ""))
