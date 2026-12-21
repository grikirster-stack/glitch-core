extends ScenarioBase
## Сундук соседа закрыт (docs/adr/0009-living-universe.md, § 21; задача #908): запас сосед
## добывал сам, как игрок, — унести его из открытого сундука было халявой.
##  * сундук соседа — тот, что мир поставил справа от таблички: он заперт для всех, забрать его
##    нельзя, меткой базы он не становится, плашка говорит о замке раньше, чем его открыли;
##    сундук, который игрок поставил у таблички сам, остаётся обычным, и сосед его своим не
##    считает;
##  * E у сундука: окно открывается, герою сказано, что тут можно; заголовок «СУНДУК СОСЕДА»,
##    кнопка — «Забрать своё»; взять стопку в лапу, переложить, бросить из сундука и обменять
##    на лежащую в нём нельзя; «Забрать своё» без своего ничего не забирает и говорит почему;
##  * положить можно. Положенное числится за героем: «Забрать своё» вернёт его — и только его;
##    положил и сразу закрыл окно — числится тоже; что в сундук привезла постройка, пока окно
##    героя открыто, за ним не числится;
##  * рюкзак полон — своё ждёт в сундуке;
##  * сундук — для запаса соседа: что герой положил, а соседу не пригодится (цветы), сосед через
##    двадцать секунд выставляет у таблички — вещь ждёт героя там, ему об этом сказано; нужное
##    соседу (стекло) остаётся в сундуке и числится за героем; герой стоит у таблички — вещь
##    сразу в рюкзаке, и строка говорит «вернулось тебе в рюкзак», а не «лежит у таблички»;
##  * что сосед пустил в дело — уже не твоё: положил три резины, две ушли на батут — вернётся одна,
##    и герою сказано, что сосед пустил в дело его резину;
##  * блок героя на постройке соседа: сосед снял его и унёс в сундук — блок числится за героем,
##    герою сказано; сосед его бережёт: камень на починку копает сам, а этот не трогает; блок,
##    которым сосед не строит (доски), он кладёт у таблички — тот ждёт героя там;
##  * постройка игрока из сундука соседа не берёт (огонёк) — хозяину сказано один раз; машине
##    своей же постройки сундук отдаёт; рабочее место игрока рядом с ним не работает — добыча
##    в него не ляжет; кабинка канатки и склад котолёта его не видят; тени его не ломают;
##  * сохранение помнит счёт; клиентам он не идёт;
##  * окно на трёх экранах (ПК, телефон лёжа и стоя): подписи кнопок «Забрать своё» и метки базы
##    не обрезаны «…» — где полная не входит, стоит короткая; длинный список своего кончается
##    одной точкой («… и ещё 4 шт.»);
##  * в мастерской замка нет.

const FILE: String = "res://worlds/keeper_glade.json"
const SLOT: String = "keeper_chest_test"
const WAIT: float = 25.0
const LOCKED: String = "Это запас соседа: положить можно, взять — нет. Своё вернёт кнопка «Забрать своё»."
const NOT_MINE: String = "Твоего тут нет: это запас соседа. Положить можно, взять — только своё."
const HINT: String = "Сундук соседа: взять — только своё · [E] — открыть"

var _seed0: int = 0
var _post: KeeperPost = null
var _box: Chest = null


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	var plain_hash: int = hash(World.tiles)
	var src: String = FileAccess.get_file_as_string(FILE)
	ok("файл мира с соседом применён", WorldPack.apply_text(src) == "" and WorldPack.has_keeper())
	_make()
	await wait(0.4)
	_post = World.keeper_post()
	_box = _post.chest() if _post != null else null
	if _post == null or _box == null:
		ok("табличка соседа и его сундук стоят", false)
		_restore(plain_hash)
		finish()
		return
	_whose()
	await _hint()
	await _window()
	await _mine_back()
	await _bag_full()
	await _junk()
	await _used()
	await _block_back()
	await _takers()
	await _saving()
	await _screens()
	_creative()
	_restore(plain_hash)
	clear_input()
	finish()


# ------------------------------------------------------------------ ЧЕЙ СУНДУК

func _whose() -> void:
	ok("сундук соседа — справа от таблички, его поставил мир: заперт для всех, забрать нельзя, срока у замка нет",
			_box.cell == _post.cell + Vector2i(1, 0) and _box.permanent and _box.neighbour() == _post
			and _box.locked_to(player) and _box.pickup_denied() == "Это сундук соседа: забрать его нельзя."
			and _box.days_to_free() == 0, _box.pickup_denied())
	# Тени его не ломают — значит, и меткой базы ему не быть: налёт бил бы в пустоту.
	var mark0: Vector2i = Game.base_mark_cell()
	ok("меткой базы сундук соседа не становится", not Game.base_mark_move(_box.cell, player)
			and Game.base_mark_cell() == mark0)
	# Свой сундук игрока слева от таблички: сосед его своим не считает и из него не берёт.
	var own: Chest = put_machine("Chest", _post.cell + Vector2i(-1, 0), 0) as Chest
	player._stamp_placed("Chest", own.cell)
	own.receive_item(IDs.I.COAL, 3)
	ok("сундук, который игрок поставил у таблички сам, — его сундук: не заперт, в запас соседа не идёт",
			own.neighbour() == null and not own.locked_to(player) and _post.chest() == _box
			and int(_post.own_stock().get(IDs.I.COAL, 0)) == 0)
	remove_machine(own.cell)


func _hint() -> void:
	stand_beside(_box.cell)
	select_empty_slot()
	aim(_box.global_position)
	await wait(0.3)
	ok("плашка у сундука говорит, что он соседа, раньше, чем его открыли", String(UI.hud.hint_text) == HINT
			and _box.locked_hint() == HINT, "«%s»" % UI.hud.hint_text)


# ------------------------------------------------------------------ ОКНО: ВЗЯТЬ НЕЛЬЗЯ

func _window() -> void:
	var panel: InventoryPanel = UI.panel
	UI.hud.clear_notes()
	await _open()
	ok("E у сундука: окно открылось, герою сказано, что тут можно", panel.visible and panel.chest == _box
			and note_has("Сундук соседа: положить можно, взять — только своё."), _notes())
	ok("окно: заголовок «СУНДУК СОСЕДА», отказ — теми же словами, что у хоста", panel._chest_locked()
			and panel._chest_caption().begins_with("СУНДУК СОСЕДА") and panel._chest_caption().contains("взять — только своё")
			and panel._locked_line() == LOCKED, "«%s» | «%s»" % [panel._chest_caption(), panel._locked_line()])
	ok("кнопка метки базы в его окне выключена и говорит почему", not panel._mark_enabled()
			and panel._mark_label() == "Сундук соседа меткой не становится" and not panel.mark_base(), panel._mark_label())
	var stock0: Dictionary = KeeperPost.stock_of(_box)
	var full: int = _slot_with(true)
	panel.last_feedback = ""
	panel._click_chest(full, false)
	var no_hand: bool = panel.held.is_empty() and panel.last_feedback == LOCKED
	panel.last_feedback = ""
	var quick: int = panel.quick_move_chest(full)
	var no_quick: bool = quick == 0 and panel.last_feedback == LOCKED
	panel.last_feedback = ""
	var thrown: int = panel.drop_slot("chest", full, 1)
	ok("взять стопку в лапу, переложить её и бросить из сундука нельзя — запас соседа на месте", no_hand and no_quick
			and thrown == 0 and panel.last_feedback == LOCKED and KeeperPost.stock_of(_box) == stock0,
			"в лапе пусто %s, переложено %d, брошено %d" % [no_hand, quick, thrown])
	panel.last_feedback = ""
	var taken: int = panel.take_all()
	ok("«Забрать своё», когда своего в сундуке нет, ничего не забирает и говорит почему", taken == 0
			and panel.last_feedback == NOT_MINE and KeeperPost.stock_of(_box) == stock0,
			"забрано %d, «%s»" % [taken, panel.last_feedback])
	# Положить можно: цветы из рюкзака — в пустую ячейку; обменять на лежащую стопку — нельзя.
	_strip(IDs.I.FLOWER)
	player.inv.add(IDs.I.FLOWER, 5)
	panel._click_inv(slot_of(IDs.I.FLOWER), false)
	var holding: bool = not panel.held.is_empty() and panel.held.id == IDs.I.FLOWER
	panel.last_feedback = ""
	panel._click_chest(full, false)
	var no_swap: bool = panel.held.id == IDs.I.FLOWER and panel.held.count == 5 and panel.last_feedback == LOCKED
	panel._click_chest(_slot_with(false), false)
	ok("положить в сундук соседа можно, обменять стопку на лежащую в нём — нельзя", holding and no_swap
			and panel.held.is_empty() and chest_count(_box, IDs.I.FLOWER) == 5 and player.inv.count_of(IDs.I.FLOWER) == 0,
			"цветов в сундуке %d" % chest_count(_box, IDs.I.FLOWER))


# ------------------------------------------------------------------ СВОЁ — НАЗАД

func _mine_back() -> void:
	var panel: InventoryPanel = UI.panel
	var stock0: Dictionary = KeeperPost.stock_of(_box)
	stock0.erase(IDs.I.FLOWER)
	# Пока окно героя открыто, в сундук привезли уголь (чужая тележка): это не его.
	_box.receive_item(IDs.I.COAL, 2)
	await wait(0.7)   # сосед сверяет сундук раз в полсекунды — счёт от этого не меняется
	ok("положенное героем числится за ним; что в ту же минуту привезла постройка — нет",
			_post.mine_of(player) == {IDs.I.FLOWER: 5}, str(_post.mine_of(player)))
	ok("в окне своё отмечено лапкой: ячейка с цветами — его, у остальных — замочки", _marks_of(IDs.I.FLOWER) == 5
			and _marks_total() == 5, "цветов %d, всего отмечено %d" % [_marks_of(IDs.I.FLOWER), _marks_total()])
	_take_n(_box, IDs.I.COAL, 2)
	panel.last_feedback = ""
	var back: int = panel.take_all()
	ok("«Забрать своё» вернуло цветы — и только их: запас соседа цел", back == 5 and player.inv.count_of(IDs.I.FLOWER) == 5
			and KeeperPost.stock_of(_box) == stock0 and _post.mine_of(player).is_empty()
			and panel.last_feedback == "Твоё из сундука соседа: %s ×5." % DB.item_name(IDs.I.FLOWER),
			"вернулось %d, «%s»" % [back, panel.last_feedback])
	# Положил и в том же кадре закрыл окно: сверка идёт, пока окно ещё на сундуке.
	_strip(IDs.I.GLASS)
	player.inv.add(IDs.I.GLASS, 3)
	var glass0: int = chest_count(_box, IDs.I.GLASS)
	panel.quick_move_inv(slot_of(IDs.I.GLASS))
	panel.close()
	ok("положил стекло и сразу закрыл окно — оно всё равно числится за героем", _post.mine_of(player) == {IDs.I.GLASS: 3}
			and chest_count(_box, IDs.I.GLASS) == glass0 + 3, str(_post.mine_of(player)))
	UI.hud.clear_notes()
	await _open()
	ok("открыл снова — герою сказано, что тут лежит его", note_has("В сундуке соседа лежит твоё: %s ×3." % DB.item_name(IDs.I.GLASS)),
			_notes())
	var glass_slot: int = -1
	for i in _box.slots.size():
		if not _box.slots[i].is_empty() and _box.slots[i].id == IDs.I.GLASS:
			glass_slot = i
			break
	var tip: Array = panel._tooltip_for({"kind": "chest", "i": glass_slot}) if glass_slot >= 0 else []
	var tip_text: String = ""
	for row in tip:
		tip_text += String(row.get("t", "")) + " | "
	ok("три своих стекла в общей стопке соседа: на ячейке лапка и число 3, подсказка говорит, как вернуть",
			glass_slot >= 0 and int(panel.chest_mine_marks()[glass_slot]) == 3 and _box.slots[glass_slot].count > 3
			and tip_text.contains("Твоё: 3 шт. Вернёт кнопка «Забрать своё»."), tip_text)
	back = panel.take_all()
	ok("и «Забрать своё» вернуло три стекла — из сундука, где стекла соседа в восемь раз больше", back == 3
			and player.inv.count_of(IDs.I.GLASS) == 3 and chest_count(_box, IDs.I.GLASS) == glass0,
			"вернулось %d, в сундуке %d" % [back, chest_count(_box, IDs.I.GLASS)])
	_strip(IDs.I.GLASS)


# ------------------------------------------------------------------ РЮКЗАК ПОЛОН

func _bag_full() -> void:
	var panel: InventoryPanel = UI.panel
	panel.quick_move_inv(slot_of(IDs.I.FLOWER))
	# Свободные ячейки рюкзака забиты досками: цветам лечь некуда.
	var filled: Array = []
	for i in player.inv.slots.size():
		if player.inv.slots[i].is_empty():
			player.inv.slots[i] = ItemStack.new(IDs.I.PLANKS, DB.item_max_stack(IDs.I.PLANKS))
			filled.append(i)
	panel.last_feedback = ""
	var none: int = panel.take_all()
	ok("рюкзак полон — своё ждёт в сундуке, и окно говорит об этом", none == 0 and chest_count(_box, IDs.I.FLOWER) == 5
			and _post.mine_of(player) == {IDs.I.FLOWER: 5}
			and panel.last_feedback == "Рюкзак полон: твоё подождёт в сундуке соседа.", "«%s»" % panel.last_feedback)
	for i in filled:
		player.inv.slots[i] = ItemStack.new()
	var back: int = panel.take_all()
	ok("освободил место — забрал", back == 5 and chest_count(_box, IDs.I.FLOWER) == 0 and player.inv.count_of(IDs.I.FLOWER) == 5)
	panel.close()
	_strip(IDs.I.FLOWER)


# ------------------------------------------------------------------ НЕНУЖНОЕ — К ТАБЛИЧКЕ

func _junk() -> void:
	var panel: InventoryPanel = UI.panel
	ok("соседу пригодится стекло (из него беседка), а цветы и доски — нет", _post.wanted().has(IDs.I.GLASS)
			and not _post.wanted().has(IDs.I.FLOWER) and not _post.wanted().has(IDs.I.PLANKS), str(_post.wanted().keys()))
	_strip(IDs.I.FLOWER)
	_strip(IDs.I.GLASS)
	player.inv.add(IDs.I.FLOWER, 5)
	player.inv.add(IDs.I.GLASS, 3)
	var glass0: int = chest_count(_box, IDs.I.GLASS)
	await _open()
	panel.quick_move_inv(slot_of(IDs.I.FLOWER))
	panel.quick_move_inv(slot_of(IDs.I.GLASS))
	panel.close()
	ok("цветы и стекло героя лежат в сундуке соседа и числятся за ним",
			_post.mine_of(player) == {IDs.I.FLOWER: 5, IDs.I.GLASS: 3}, str(_post.mine_of(player)))
	# Герой уходит к лагерю: вещь у таблички не должна сама прыгнуть ему в рюкзак.
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	UI.hud.clear_notes()
	var out: bool = await wait_until(func() -> bool: return chest_count(_box, IDs.I.FLOWER) == 0, KeeperPost.JUNK_WAIT + 6.0)
	await wait(0.3)
	var lying: ItemEntity = _on_ground(IDs.I.FLOWER)
	ok("цветы соседу не пригодятся: через двадцать секунд он выставил их у таблички, герою сказано где", out
			and lying != null and lying.count == 5 and lying.global_position.distance_to(_post.global_position) < 48.0
			and note_has("Соседу это не пригодится — лежит у его таблички: %s ×5." % DB.item_name(IDs.I.FLOWER)),
			"на земле %s | %s" % [str(lying.count) if lying != null else "нет", _notes()])
	ok("цветы ждут героя: по сроку уборки не рассыплются; стекло осталось в сундуке и числится за героем",
			lying != null and not lying.despawn and chest_count(_box, IDs.I.GLASS) == glass0 + 3
			and _post.mine_of(player) == {IDs.I.GLASS: 3}, str(_post.mine_of(player)))
	stand_beside(_box.cell)
	var picked: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.FLOWER) == 5, 6.0)
	ok("герой вернулся к табличке — цветы снова в рюкзаке", picked and _on_ground(IDs.I.FLOWER) == null)
	await _open()
	var back: int = panel.take_all()
	panel.close()
	ok("а стекло вернула кнопка «Забрать своё»", back == 3 and chest_count(_box, IDs.I.GLASS) == glass0)
	# Герой стоит у таблички, когда сосед выставляет ненужное: вещи тут же прыгают в лапы, и строка
	# говорит об этом, а не «лежит у его таблички» (#908, прогон сундука соседа, п. 3).
	await _open()
	panel.quick_move_inv(slot_of(IDs.I.FLOWER))
	panel.close()
	stand_beside(_box.cell)
	UI.hud.clear_notes()
	_post._junk_t = 0.2
	await wait_until(func() -> bool: return chest_count(_box, IDs.I.FLOWER) == 0, 6.0)
	var near_back: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.FLOWER) == 5, 6.0)
	ok("герой у таблички — цветы сразу в рюкзаке, и строка о том же, а не «лежит у таблички»", near_back
			and _on_ground(IDs.I.FLOWER) == null
			and note_has("Соседу это не пригодится — вернулось тебе в рюкзак: %s ×5." % DB.item_name(IDs.I.FLOWER))
			and not note_has("лежит у его таблички"), _notes())
	# На выделенном сервере выставленная вещь ждёт именно того, кто её положил (как вещи ушедшего
	# хозяина, NetLapse): другой игрок её не подберёт.
	var uid0: int = int(player.net_uid)
	NetLapse.forced = true
	player.net_uid = 7102
	await _open()
	panel.quick_move_inv(slot_of(IDs.I.FLOWER))
	panel.close()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	_post._junk_t = 0.2
	await wait_until(func() -> bool: return chest_count(_box, IDs.I.FLOWER) == 0, 6.0)
	await wait(0.2)
	lying = _on_ground(IDs.I.FLOWER)
	ok("на выделенном сервере выставленная вещь ждёт того, кто её положил", lying != null and lying.kept_for == 7102
			and not lying.despawn, "ждёт %s" % (str(lying.kept_for) if lying != null else "—"))
	if lying != null:
		lying.queue_free()
	player.net_uid = uid0
	NetLapse.forced = false
	_strip(IDs.I.FLOWER)
	_strip(IDs.I.GLASS)


# ------------------------------------------------------------------ ПУСТИЛ В ДЕЛО — УЖЕ НЕ ТВОЁ

func _used() -> void:
	var panel: InventoryPanel = UI.panel
	# Резины у соседа нет (вынута мимо окна): батут ему чинить нечем. Герой кладёт три.
	_take_n(_box, IDs.I.RUBBER, chest_count(_box, IDs.I.RUBBER))
	_strip(IDs.I.RUBBER)
	player.inv.add(IDs.I.RUBBER, 3)
	await _open()
	panel.quick_move_inv(slot_of(IDs.I.RUBBER))
	panel.close()
	ok("три резины героя — в сундуке и числятся за ним", _post.mine_of(player) == {IDs.I.RUBBER: 3}, str(_post.mine_of(player)))
	var pad: Vector2i = _rect(1).position
	var holes: Array = [pad + Vector2i(2, 1), pad + Vector2i(3, 1)]
	UI.hud.clear_notes()
	for c in holes:
		World.set_tile(c.x, c.y, IDs.T.AIR)
	# Строку о деле сосед говорит, когда берёт резину из сундука, — ловим её, пока он ходит.
	var told: Array = []
	var fixed: bool = await wait_until(func() -> bool:
		for s in note_texts():
			if String(s).contains("пустил в дело твоё") and not told.has(String(s)):
				told.append(String(s))
		return World.get_tile_v(holes[0]) == IDs.T.RUBBER and World.get_tile_v(holes[1]) == IDs.T.RUBBER, WAIT)
	var home: bool = await wait_until(_calm, WAIT)
	ok("батут пробит в двух местах: сосед пустил две резины в дело — за героем осталась одна", fixed and home
			and chest_count(_box, IDs.I.RUBBER) == 1 and _post.mine_of(player) == {IDs.I.RUBBER: 1},
			"в сундуке %d, за героем %s" % [chest_count(_box, IDs.I.RUBBER), str(_post.mine_of(player))])
	# Куда делось положенное, герою сказано сразу, а не только подсказкой кнопки и хроникой (#908).
	ok("герою сказано, что сосед пустил в дело его резину, и спасибо", not told.is_empty()
			and String(told[0]).begins_with(_post.keeper_name() + " пустил в дело твоё: " + DB.item_name(IDs.I.RUBBER))
			and String(told[0]).ends_with("Спасибо за помощь!") and fits_feed(String(told[0])), str(told))
	await _open()
	var back: int = panel.take_all()
	panel.close()
	ok("«Забрать своё» вернуло одну резину: что ушло на батут — уже помощь", back == 1
			and player.inv.count_of(IDs.I.RUBBER) == 1 and chest_count(_box, IDs.I.RUBBER) == 0, "вернулось %d" % back)
	_strip(IDs.I.RUBBER)


# ------------------------------------------------------------------ БЛОК ГЕРОЯ НА ПОСТРОЙКЕ СОСЕДА

func _block_back() -> void:
	var panel: InventoryPanel = UI.panel
	var hut: Rect2i = _rect(0)
	var c: Vector2i = hut.position + Vector2i(4, 3)
	_strip(IDs.I.STONE)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.STONE, 1)
	player.inv.selected = slot
	stand_at_cell(hut.position + Vector2i(2, 4))
	await wait(0.3)
	UI.hud.clear_notes()
	var stone0: int = chest_count(_box, IDs.I.STONE)
	var tidied0: int = _post.tidied
	aim(World.cell_to_world(c))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("герой поставил свой камень посреди беседки соседа", World.get_tile_v(c) == IDs.T.STONE
			and player.inv.count_of(IDs.I.STONE) == 0, "тайл %d" % World.get_tile_v(c))
	var gone: bool = await wait_until(func() -> bool: return World.get_tile_v(c) == IDs.T.AIR, WAIT)
	var home: bool = await wait_until(_calm, WAIT)
	await wait(0.2)
	ok("сосед снял блок героя и унёс в сундук: камень числится за героем, герою сказано", gone and home
			and _post.tidied == tidied0 + 1 and chest_count(_box, IDs.I.STONE) == stone0 + 1
			and _post.mine_of(player) == {IDs.I.STONE: 1}
			and note_has("Твои блоки с постройки соседа — в его сундуке: %s ×1." % DB.item_name(IDs.I.STONE)),
			"камня %d → %d, за героем %s | %s" % [stone0, chest_count(_box, IDs.I.STONE), str(_post.mine_of(player)), _notes()])
	ok("свой запас сосед считает без камня героя", int(_post.own_stock().get(IDs.I.STONE, 0)) == stone0)
	# Своего камня у соседа нет — в сундуке один, героя. Сосед его не тратит: копает сам.
	stand_beside(_box.cell)
	_take_n(_box, IDs.I.STONE, stone0)
	var floor_cell: Vector2i = hut.position + Vector2i(4, 5)
	var dug0: int = _post.dug
	World.set_tile(floor_cell.x, floor_cell.y, IDs.T.AIR)
	var digs: bool = await wait_until(func() -> bool:
		return _post.job == KeeperPost.Job.DIG and _post.state != KeeperPost.St.HOME, 8.0)
	ok("пол беседки пробит, своего камня у соседа нет: камень героя он не берёт — идёт копать сам", digs
			and chest_count(_box, IDs.I.STONE) == 1, "в сундуке %d, занятие %d" % [chest_count(_box, IDs.I.STONE), _post.job])
	var fixed: bool = await wait_until(func() -> bool: return World.get_tile_v(floor_cell) == IDs.T.STONE, 60.0)
	home = await wait_until(_calm, WAIT)
	ok("пол починен выкопанным камнем; камень героя лежит в сундуке, как лежал", fixed and home and _post.dug > dug0
			and chest_count(_box, IDs.I.STONE) == 1 and _post.mine_of(player) == {IDs.I.STONE: 1},
			"выкопано %d, в сундуке %d" % [_post.dug - dug0, chest_count(_box, IDs.I.STONE)])
	await _open()
	var back: int = panel.take_all()
	panel.close()
	ok("«Забрать своё» вернуло герою его камень", back == 1 and player.inv.count_of(IDs.I.STONE) == 1
			and chest_count(_box, IDs.I.STONE) == 0 and _post.mine_of(player).is_empty(), "вернулось %d" % back)
	_strip(IDs.I.STONE)
	# Досками сосед не строит: такой блок героя он кладёт не в сундук, а у таблички.
	_strip(IDs.I.PLANKS)
	slot = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.PLANKS, 1)
	player.inv.selected = slot
	stand_at_cell(hut.position + Vector2i(2, 4))
	await wait(0.3)
	UI.hud.clear_notes()
	aim(World.cell_to_world(c))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	var planked: bool = World.get_tile_v(c) == IDs.T.PLANKS
	gone = await wait_until(func() -> bool: return World.get_tile_v(c) == IDs.T.AIR, WAIT)
	home = await wait_until(_calm, WAIT)
	await wait(0.3)
	var plank: ItemEntity = _on_ground(IDs.I.PLANKS)
	ok("доску героя с беседки сосед положил у таблички: в сундуке её нет, она ждёт героя, герою сказано", planked and gone
			and home and plank != null and plank.count == 1 and not plank.despawn and chest_count(_box, IDs.I.PLANKS) == 0
			and _post.mine_of(player).is_empty()
			and note_has("Твои блоки с постройки соседа лежат у его таблички: %s ×1." % DB.item_name(IDs.I.PLANKS)), _notes())
	stand_beside(_box.cell)
	await wait_until(func() -> bool: return player.inv.count_of(IDs.I.PLANKS) == 1, 6.0)
	_strip(IDs.I.PLANKS)


# ------------------------------------------------------------------ ЗАМОК НЕ ОБОЙТИ

func _takers() -> void:
	_box.receive_item(IDs.I.COAL, 4)
	await wait(0.7)
	UI.hud.clear_notes()
	var ember: Ember = put_machine("Ember", _box.cell + Vector2i(1, 0), 0) as Ember
	player._stamp_placed("Ember", ember.cell)
	await wait(1.5)
	ok("огонёк игрока у сундука соседа угля не берёт: не горит, уголь на месте; хозяину сказано один раз",
			not _box.gives_to(ember) and ember.coal == 0 and chest_count(_box, IDs.I.COAL) == 4
			and _count_notes("из сундука соседа не берёт") == 1, "угля в огоньке %d | %s" % [ember.coal, _notes()])
	ember.kept = true
	ok("машине своей же постройки сундук соседа отдаёт", _box.gives_to(ember))
	remove_machine(ember.cell)
	# Корзина игрока у самой таблички: сундук соседа ей не свой — яблоки в него не лягут.
	var basket: Workplace = put_machine("Basket", _box.cell + Vector2i(2, 0), 0) as Workplace
	ok("рабочее место игрока у сундука соседа с ним не работает: добыча в него не ляжет",
			Workplace.chests_near(basket.cell).has(_box) and not basket.chests().has(_box) and basket.linked_chest() == null)
	remove_machine(basket.cell)
	ok("кабинка канатки сундук соседа ничьим не считает: груз из него не возит",
			_box.owner_uid < 0 and not Cableway._for_owner(_box, WormPets.uid_of(player)))
	var voyage = Game.voyage
	if voyage != null:
		var board0: Vector2i = voyage.board_cell
		voyage.board_cell = _box.cell + Vector2i(2, 0)
		ok("склад котолёта сундук соседа не видит, даже если доска стоит рядом", not voyage.store_chests().has(_box))
		voyage.board_cell = board0
	var hp0: float = _box.hp
	_box.take_damage(10000.0)
	ok("тени и налёты сундук соседа не ломают", is_instance_valid(_box) and World.machines.get(_box.cell) == _box
			and is_equal_approx(_box.hp, hp0))
	_take_n(_box, IDs.I.COAL, 4)


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saving() -> void:
	var panel: InventoryPanel = UI.panel
	# За героем: пять цветов (положил сам) и камень (его сосед снял со своей постройки).
	_strip(IDs.I.FLOWER)
	player.inv.add(IDs.I.FLOWER, 5)
	await _open()
	panel.quick_move_inv(slot_of(IDs.I.FLOWER))
	panel.close()
	_take_n(_box, IDs.I.STONE, chest_count(_box, IDs.I.STONE))
	_box.receive_item(IDs.I.STONE, 1)
	KeeperPost._owe(_post._back, WormPets.uid_of(player), IDs.I.STONE, 1)
	_post._owes_fit()
	var mine0: Dictionary = _post.mine_of(player)
	ok("за героем в сундуке соседа — цветы и камень", mine0 == {IDs.I.FLOWER: 5, IDs.I.STONE: 1}, str(mine0))
	var rec: Dictionary = _post.save_state()
	var joined: int = 0
	for row in Save.gather_join()["machines"]:
		if row is Dictionary and row.has("owes"):
			joined += 1
	ok("счёт пишется в файл мира, а клиентам не идёт: в нём uid игроков", rec.has("owes")
			and not MachineBase.for_client(rec.duplicate(true)).has("owes") and joined == 0, str(rec.get("owes")))
	ok("сохранение записано", Save.save_game(SLOT))
	_post._back.clear()
	_post._lent.clear()
	ok("загрузка вернула мир", Save.load_game(SLOT))
	await wait(0.3)
	_post = World.keeper_post()
	_box = _post.chest() if _post != null else null
	ok("после загрузки счёт цел: за героем те же цветы и камень", _post != null and _box != null
			and _post.mine_of(player) == mine0, str(_post.mine_of(player)) if _post != null else "поста нет")
	Save.remove(SLOT)
	if _post == null or _box == null:
		return
	stand_beside(_box.cell)
	await wait(0.2)
	await _open()
	var back: int = panel.take_all()
	panel.close()
	ok("и «Забрать своё» возвращает их", back == 6 and _post.mine_of(player).is_empty(), "вернулось %d" % back)
	_strip(IDs.I.FLOWER)


# ------------------------------------------------------------------ ОКНО НА ТЕЛЕФОНЕ

## Экраны: холст, палец ли, имя, что на кнопке «Забрать своё» и что на кнопке метки базы.
const SCREENS: Array = [
	[Vector2(1280, 720), false, "ПК", "Забрать своё", "Сундук соседа меткой не становится"],
	[Vector2(1600, 720), true, "телефон лёжа", "Забрать своё", "Меткой не станет"],
	[Vector2(1280, 2844), true, "телефон стоя", "", ""],
]


## Агентский прогон окна на «телефоне» (#908, декабрь 2026): в шапке окна лёжа кнопка метки
## обрывалась — «Сундук соседа меткой не ста…», а кнопка «Забрать своё» называлась «Своё», хотя
## места в ней на всю подпись; длинный список своего кончался двумя точками — «и ещё 2 шт..».
func _screens() -> void:
	var panel: InventoryPanel = UI.panel
	var touch0: bool = UI.touch_on
	var bad: PackedStringArray = PackedStringArray()
	var seen: PackedStringArray = PackedStringArray()
	for screen in SCREENS:
		UI.touch_on = bool(screen[1])
		UI.force_canvas = screen[0]
		panel.open_chest(player, _box)
		panel.mouse_pos = Vector2(-1, -1)
		panel.text_audit = []
		panel.queue_redraw()
		await runner.get_tree().process_frame
		await runner.get_tree().process_frame
		var entries: Array = panel.text_audit
		panel.text_audit = null
		var take: Dictionary = _label_in(entries, panel._take_all_rect())
		var mark: Dictionary = _label_in(entries, panel._mark_rect())
		seen.append("%s: «%s», «%s»" % [screen[2], take.get("text", "—"), mark.get("text", "—")])
		for e in [take, mark]:
			if e.is_empty() or String(e["text"]) != String(e["full"]) or String(e["text"]).contains("…"):
				bad.append("%s: «%s» из «%s»" % [screen[2], e.get("text", "нет подписи"), e.get("full", "")])
		if String(screen[3]) != "" and (String(take.get("text", "")) != String(screen[3])
				or String(mark.get("text", "")) != String(screen[4])):
			bad.append("%s: ждали «%s» и «%s»" % [screen[2], screen[3], screen[4]])
	# Сундук лагеря в шапке окна телефона лёжа — та же беда и то же лекарство.
	var camp = World.machines.get(World.camp_chest_cell)
	var camp_label: Dictionary = {}
	if camp is Chest:
		UI.touch_on = true
		UI.force_canvas = Vector2(1600, 720)
		panel.open_chest(player, camp)
		panel.mouse_pos = Vector2(-1, -1)
		panel.text_audit = []
		panel.queue_redraw()
		await runner.get_tree().process_frame
		await runner.get_tree().process_frame
		camp_label = _label_in(panel.text_audit, panel._mark_rect())
		panel.text_audit = null
	panel.close()
	UI.force_canvas = Vector2.ZERO
	UI.touch_on = touch0
	ok("окно на ПК и телефоне: «Забрать своё» и кнопка метки не обрезаны, лёжа — «Забрать своё» целиком",
			bad.is_empty(), " | ".join(seen) + ((" ‖ " + " | ".join(bad)) if not bad.is_empty() else ""))
	ok("сундук лагеря на телефоне лёжа: на кнопке метки — «Меткой не станет», без «…»",
			String(camp_label.get("text", "")) == "Меткой не станет" and String(camp_label.get("full", "")) == "Меткой не станет",
			"«%s»" % camp_label.get("text", "сундука лагеря нет"))
	var many: Dictionary = {}
	for id in [IDs.I.STONE, IDs.I.LOG, IDs.I.COAL, IDs.I.GLASS, IDs.I.SAND]:
		many[id] = 2
	var said: String = Tr.shown(Tr.pack("Твоё из сундука соседа: %s.", [KeeperPost.list_pack(many)]))
	ok("длинный список своего кончается одной точкой", said.ends_with(" и ещё %d шт." % (2 * (many.size() - KeeperPost.MINE_SHOWN)))
			and not said.contains(".."), said)


## Подпись, нарисованная в рамке box (запись text_audit), или {}.
func _label_in(entries: Array, box: Rect2) -> Dictionary:
	for e in entries:
		if box.has_area() and (e["box"] as Rect2).is_equal_approx(box):
			return e
	return {}


# ------------------------------------------------------------------ МАСТЕРСКАЯ

func _creative() -> void:
	if _box == null:
		return
	Game.creative = true
	var open_there: bool = _box.neighbour() == null and not _box.locked_to(player)
	Game.creative = false
	ok("в мастерской замка нет: там мир правят, а не играют", open_there and _box.locked_to(player))


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(pack_seed(_seed0))
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


func _restore(plain_hash: int) -> void:
	UI.panel.close()
	WorldPack.clear()
	_make()
	ok("файл мира снят — обычный мир без соседа", not WorldPack.active() and hash(World.tiles) == plain_hash
			and World.keeper_post() == null)


func _rect(i: int) -> Rect2i:
	return World.pack_structures[i]["rect"]


func _calm() -> bool:
	return _post.state == KeeperPost.St.HOME and KeeperRules.faults(_post.blueprint(), _post.cell, 1).is_empty()


## E у сундука соседа: герой стоит рядом, курсор на сундуке.
func _open() -> void:
	if UI.panel.visible:
		UI.panel.close()
		await wait(0.1)
	stand_beside(_box.cell)
	select_empty_slot()
	aim(_box.global_position)
	await wait(0.2)
	hold(KEY_E)
	await wait_until(func() -> bool: return UI.panel.visible and UI.panel.chest == _box, 1.5)
	release(KEY_E)
	await wait(0.1)


## Ячейка сундука соседа: занятая (full) или пустая.
func _slot_with(full: bool) -> int:
	for i in _box.slots.size():
		if _box.slots[i].is_empty() != full:
			return i
	return 0


## Сколько своего отмечено в окне в ячейках с предметом id и всего (InventoryPanel.chest_mine_marks).
func _marks_of(id: int) -> int:
	var n: int = 0
	var marks: Array = UI.panel.chest_mine_marks()
	for i in _box.slots.size():
		if not _box.slots[i].is_empty() and _box.slots[i].id == id:
			n += int(marks[i])
	return n


func _marks_total() -> int:
	var n: int = 0
	for m in UI.panel.chest_mine_marks():
		n += int(m)
	return n


## Убрать из рюкзака весь предмет id.
func _strip(id: int) -> void:
	player.inv.remove_id(id, player.inv.count_of(id))


## Вынуть из сундука n предметов id (мимо окна сундука: это не игрок берёт).
func _take_n(box: Chest, id: int, n: int) -> void:
	var left: int = n
	for s in box.slots:
		if left <= 0:
			break
		if not s.is_empty() and s.id == id:
			left -= s.take(mini(left, s.count))


## Кучка предмета id, которая лежит на земле (null — такой нет).
func _on_ground(id: int) -> ItemEntity:
	for host in [get_tree().current_scene, World]:
		for c in host.get_children():
			if c is ItemEntity and c.item_id == id and not c.is_queued_for_deletion():
				return c
	return null


func _count_notes(part: String) -> int:
	var n: int = 0
	for e in UI.hud.notes:
		if String(e.get("text", "")).contains(part):
			n += 1
	return n


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
