extends ScenarioBase
## Фонтан желаний Мурграда (хотелка детей: «что можно делать с фонтаном — придумать
## прикольное»). Только шов ввода.
##  * у фонтана подсказка «попить · с цветком — желание»;
##  * E — попить: бодрость и здоровье, раз за смену; второй раз — брызги, без пользы;
##  * с цветком в руке подсказка «желание»; E — цветок плывёт в чаше, подарок крылатой
##    кошки (предмет или рыбки), радуга, житель радуется; второе желание за смену — нет;
##  * назавтра — снова можно; цветы в чаше переживают сохранение мира.


func run() -> void:
	player.invuln = 1.0e9
	Game.fatigue_in_scenario = true
	await wait(0.3)
	var f: VillageFountain = World.fountain()
	ok("в Мурграде стоит фонтан", f != null)
	if f == null:
		finish()
		return
	World.fountain_flowers = 0
	f.flowers = 0
	var c: Vector2i = World.world_to_cell(f.pool_center())
	stand_at_cell(Vector2i(c.x + 1, World.village_cell.y - 1))
	_select_empty()
	await wait(0.4)
	ok("у фонтана подсказка — попить и желание", UI.hud.hint_text == HUD.HINT_FOUNTAIN, "«%s»" % UI.hud.hint_text)
	# Попить.
	player.fatigue = 60.0
	player.hp = 50.0
	player.fountain_drink_day = -1
	await _tap(KEY_E)
	ok("попил: усталость −%d, здоровье +%d" % [int(Balance.FOUNTAIN_DRINK_FATIGUE), int(Balance.FOUNTAIN_DRINK_HEAL)],
			absf(player.fatigue - (60.0 - Balance.FOUNTAIN_DRINK_FATIGUE)) < 1.0
			and absf(player.hp - (50.0 + Balance.FOUNTAIN_DRINK_HEAL)) < 1.0,
			"усталость %.1f, здоровье %.0f" % [player.fatigue, player.hp])
	ok("попил — струя бьёт выше", f._jet_t > 0.0)
	var f1: float = player.fatigue
	await _tap(KEY_E)
	ok("второй раз за смену — только брызги", absf(player.fatigue - f1) < 0.5 and f._splash_t > 0.0
			and _note_has("брызги"), _last_note())
	# Желание с цветком.
	player.inv.add(IDs.I.FLOWER, 2)
	player.inv.selected = _slot_of(IDs.I.FLOWER)
	await wait(0.4)
	ok("с цветком — подсказка «желание»", UI.hud.hint_text == HUD.HINT_FOUNTAIN_WISH, "«%s»" % UI.hud.hint_text)
	var flowers0: int = player.inv.count_of(IDs.I.FLOWER)
	var gift: Array = VillageFountain.wish_gift(int(World.world_seed), Game.day_number,
			hash(player.nick) if player.nick != "" else int(player.peer_id), World.biome)
	var have0: int = player.inv.count_of(int(gift[0])) if int(gift[0]) != 0 else 0
	player.fountain_wish_day = -1
	await _tap(KEY_E)
	ok("цветок брошен: в руке на один меньше, в чаше плавает", player.inv.count_of(IDs.I.FLOWER) == flowers0 - 1
			and World.fountain_flowers == 1 and f.flowers == 1)
	ok("над крылатой кошкой радуга", f._rainbow_t > 0.0)
	if int(gift[0]) != 0:
		ok("подарок крылатой кошки: %s ×%d" % [DB.item_name(int(gift[0])), int(gift[1])],
				player.inv.count_of(int(gift[0])) >= have0 + int(gift[1]) - (1 if int(gift[0]) == IDs.I.FLOWER else 0),
				"%d → %d" % [have0, player.inv.count_of(int(gift[0]))])
	else:
		ok("подарок крылатой кошки: рыбки ×%d" % int(gift[1]), _note_has("рыбки"), _last_note())
	ok("желание — уведомление", _note_has("Желание сбудется") or _note_has("желание сбылось"), _last_note())
	await _tap(KEY_E)
	ok("второе желание за смену — нельзя, цветок цел", player.inv.count_of(IDs.I.FLOWER) == flowers0 - 1
			and _note_has("уже загадал"), _last_note())
	# Назавтра снова можно.
	Game.day_number += 1
	await _tap(KEY_E)
	ok("назавтра — новое желание, второй цветок в чаше", World.fountain_flowers == 2
			and player.inv.count_of(IDs.I.FLOWER) == flowers0 - 2)
	Game.day_number -= 1
	# Цветы в чаше — в сохранении мира.
	var d: Dictionary = World.save_state()
	World.fountain_flowers = 0
	World.load_state(d)
	ok("цветы в чаше переживают сохранение", World.fountain_flowers == 2 and f.flowers == 2)
	var ps: Dictionary = player.save_state()
	ok("смены «пил» и «желание» — в сохранении героя", int(ps["fountain_drink"]) == player.fountain_drink_day
			and int(ps["fountain_wish"]) == player.fountain_wish_day)
	Game.fatigue_in_scenario = false
	player.fatigue = 0.0
	clear_input()
	finish()


func _tap(code: int) -> void:
	hold(code)
	await wait(0.08)
	release(code)
	await wait(0.15)


func _slot_of(id: int) -> int:
	for i in player.inv.slots.size():
		var st: ItemStack = player.inv.slots[i]
		if not st.is_empty() and st.id == id:
			return i
	return -1


func _select_empty() -> void:
	for i in player.inv.hotbar_size:
		if player.inv.slots[i].is_empty():
			player.inv.selected = i
			return


func _note_has(part: String) -> bool:
	for n in UI.hud.notes:
		if String(n.get("text", "")).contains(part):
			return true
	return false


func _last_note() -> String:
	if UI.hud.notes.is_empty():
		return ""
	return String(UI.hud.notes.back().get("text", ""))
