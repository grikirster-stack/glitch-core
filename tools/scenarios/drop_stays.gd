extends ScenarioBase
## Выброшенное не возвращается (#948, просьба игроков: «возможность выбросить из инвентаря
## предметы, но чтоб они сразу не возвращались»). Раньше вещь, брошенная у стены, через
## полторы секунды снова была в рюкзаке.
##  * бросок в стену: вещь падает у ног; герой стоит десять секунд — вещь лежит;
##  * герой ходит по ней — не подбирает; обычная вещь рядом подбирается как раньше;
##  * вторая штука в ту же кучку — кучка тоже ждёт;
##  * сохранение и загрузка: выброшенное у ног в рюкзак не летит;
##  * подошёл вплотную, не отходя, — не подобрал; отошёл дальше десяти клеток и вернулся —
##    подобрал;
##  * запись сети несёт признак «выброшена».

const HERO_X: int = 30      ## столбец героя на площадке; стена — в двух клетках правее
const FLOOR_W: int = 40


var _origin: Vector2i = Vector2i.ZERO


func run() -> void:
	clear_input()
	await wait(0.2)
	Game.time_of_day = 0.3
	for e in _items():
		e.queue_free()
	_origin = _build_arena()
	await _stand(HERO_X)
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.changed.emit()
	var slot: int = player.inv.hotbar_size
	player.inv.slots[slot] = ItemStack.new(IDs.I.STONE, 3)
	player.inv.changed.emit()
	UI.hud.clear_notes()

	# --- 1. Бросок в стену: вещь у ног, в рюкзак не возвращается.
	await _drop_one(slot)
	ok("Q над ячейкой — одна штука на земле, сказано, как взять обратно", player.inv.count_of(IDs.I.STONE) == 2
			and _stone() != null and UI.panel.last_feedback == InvOps.drop_text(IDs.I.STONE, 1),
			"«%s»" % UI.panel.last_feedback)
	UI.panel.close()
	var landed: bool = await wait_until(func() -> bool: return _stone() != null and _stone().grounded, 3.0)
	var stone: ItemEntity = _stone()
	var near: float = stone.global_position.distance_to(player.global_position) if stone != null else -1.0
	ok("бросок в стену: вещь упала у ног, ближе радиуса притяжения", landed and near >= 0.0
			and near < ItemEntity.MAGNET_DIST, "до вещи %.0f px, притяжение %.0f px" % [near, ItemEntity.MAGNET_DIST])
	ok("вещь помнит, кто её выбросил", stone != null and stone.held_from(player))
	await wait(10.0)
	ok("герой стоит рядом десять секунд — вещь лежит, в рюкзак не вернулась", _stone() != null
			and _stone().grounded and not _stone().magnet and player.inv.count_of(IDs.I.STONE) == 2,
			"в рюкзаке %d" % player.inv.count_of(IDs.I.STONE))

	# --- 2. Прошёлся по вещи — не подобрал; обычная вещь рядом — в лапы.
	hold(KEY_D)
	await wait(0.7)
	release(KEY_D)
	hold(KEY_A)
	await wait(0.7)
	release(KEY_A)
	await wait(0.4)
	ok("прошёлся по выброшенному туда и обратно — не подобрал", _stone() != null
			and player.inv.count_of(IDs.I.STONE) == 2)
	var coal: ItemEntity = ItemEntity.drop(IDs.I.COAL, 1, player.global_position + Vector2(-24.0, -6.0))
	coal.vel = Vector2.ZERO
	ok("обычная вещь рядом подбирается как раньше", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.COAL) == 1, 3.0))

	# --- 3. Вторая штука — в ту же кучку: кучка тоже ждёт.
	await _stand(HERO_X)
	await _drop_one(slot)
	UI.panel.close()
	var merged: bool = await wait_until(func() -> bool: return _stone() != null and _stone().count == 2, 4.0)
	await wait(Balance.DROP_PICKUP_DELAY + 1.0)
	ok("вторая штука влилась в кучку, кучка в лапы не идёт", merged and _stones() == 1
			and _stone().held_from(player) and player.inv.count_of(IDs.I.STONE) == 1,
			"кучек %d, в кучке %d, в рюкзаке %d" % [_stones(), _stone().count if _stone() != null else 0,
			player.inv.count_of(IDs.I.STONE)])

	# --- 4. Сохранение и загрузка: выброшенное у ног в рюкзак не летит.
	var applied: bool = Save.apply(Save.decode(Save.encode(Save.gather())))
	await wait(Balance.DROP_PICKUP_DELAY + 1.5)
	ok("после загрузки выброшенное лежит у ног и в рюкзак не летит", applied and _stone() != null
			and _stone().count == 2 and _stone().dropped_by == ItemEntity.DROPPED_ANY
			and player.inv.count_of(IDs.I.STONE) == 1, "применено %s, кучек %d, в кучке %d, бросил %d, в рюкзаке %d" % [
			str(applied), _stones(), _stone().count if _stone() != null else 0,
			_stone().dropped_by if _stone() != null else 0, player.inv.count_of(IDs.I.STONE)])

	# --- 5. Вплотную, не отходя, — нет; отошёл дальше десяти клеток и вернулся — да.
	stone = _stone()
	if stone != null:
		player.global_position = Vector2(stone.global_position.x - 12.0, player.global_position.y)
		player.vel = Vector2.ZERO
	await wait(1.0)
	ok("подошёл вплотную, не отходя, — не подобрал", _stone() != null and player.inv.count_of(IDs.I.STONE) == 1)
	await _stand(HERO_X - Balance.DROP_LEAVE_CELLS + 2)
	ok("отошёл на восемь клеток — мало, вещь ещё ждёт", _stone() != null and _stone().dropped_by != 0)
	await _stand(HERO_X - Balance.DROP_LEAVE_CELLS - 3)
	ok("отошёл дальше десяти клеток — вещь снова берёт любой", _stone() != null and _stone().dropped_by == 0
			and player.inv.count_of(IDs.I.STONE) == 1)
	await _stand(HERO_X)
	ok("вернулся — подобрал", await wait_until(func() -> bool: return player.inv.count_of(IDs.I.STONE) == 3, 4.0),
			"в рюкзаке %d" % player.inv.count_of(IDs.I.STONE))

	# --- 6. Запись сети: признак «выброшена» доходит, клиент такую вещь «на глаз» не тянет.
	var sent: ItemEntity = ItemEntity.drop(IDs.I.STONE, 1, player.global_position + Vector2(-200.0, -8.0))
	sent.mark_dropped(player)
	var got: ItemEntity = ItemEntity.new()
	var read: bool = got.net_apply(sent.net_record(), [])
	sent.dropped_by = 0
	var plain: ItemEntity = ItemEntity.new()
	plain.net_apply(sent.net_record(), [])
	ok("запись сети несёт «выброшена»: клиент узнаёт её и не притягивает сам", read
			and got.dropped_by == ItemEntity.DROPPED_ANY and plain.dropped_by == 0
			and (sent.net_record()[11] & ItemEntity.NIF_HELD) == 0)
	got.free()
	plain.free()
	sent.queue_free()

	for e in _items():
		e.queue_free()
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	player.inv.changed.emit()
	clear_input()
	finish()


# ------------------------------------------------------------------ ПЛОЩАДКА

## Ровная стальная площадка в небе над миром: пол, воздух над ним и стенка в двух клетках
## справа от места героя. Угол — левая клетка пола.
func _build_arena() -> Vector2i:
	var x0: int = clampi(World.world_to_cell(World.spawn_point).x + 60, 4, World.W - FLOOR_W - 4)
	var top: int = World.H
	for x in range(x0, x0 + FLOOR_W):
		top = mini(top, World.surface[x])
	var fy: int = maxi(top - 14, 8)
	clear_box(Vector2i(x0 - 1, fy - 7), FLOOR_W + 2, 7)
	for x in range(x0, x0 + FLOOR_W):
		World.set_tile(x, fy, IDs.T.STEEL)
	for dy in range(1, 5):
		World.set_tile(x0 + HERO_X + 2, fy - dy, IDs.T.STEEL)
	return Vector2i(x0, fy)


func _stand(col: int) -> void:
	player.global_position = Vector2(float((_origin.x + col) * World.TILE) + 8.0, float(_origin.y * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	hold(KEY_D)
	await wait(0.05)
	release(KEY_D)
	await wait(0.25)


## Клавиша Q над ячейкой открытого рюкзака — одна штука на землю.
func _drop_one(slot: int) -> void:
	if not UI.panel.visible:
		UI.toggle_inventory()
	await wait(0.2)
	UI.panel.mouse_pos = UI.panel._inv_slot_rect(slot).get_center()
	key_event(KEY_Q)
	await wait(0.15)
	var up: InputEventKey = InputEventKey.new()
	up.keycode = KEY_Q
	up.pressed = false
	Input.parse_input_event(up)
	await wait(0.1)


func _items() -> Array:
	var out: Array = []
	_collect(get_tree().root, out)
	return out


func _collect(node: Node, out: Array) -> void:
	if node is ItemEntity:
		if not node.is_queued_for_deletion():
			out.append(node)
		return
	for c in node.get_children():
		_collect(c, out)


func _stones() -> int:
	var n: int = 0
	for e in _items():
		if int(e.item_id) == IDs.I.STONE:
			n += 1
	return n


func _stone() -> ItemEntity:
	for e in _items():
		if int(e.item_id) == IDs.I.STONE:
			return e
	return null
