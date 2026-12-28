extends ScenarioBase
## Починка с телефона (#316): тап по виртуальной E, камень в руке.
## Клавиатурный hold(KEY_E) здесь не жмём. Плашка — «[E] — починить» или «Тап — починить».
## Палец по самой постройке, по облачку над ней и по значку «E» чинит так же — в режимах «копать» и
## «строить»: камень в быстром ряду сам включает «строить», и тап по помятой раньше ничего не чинил.
## Отдельно: «помят» и «починен» у построек всех видов доходят до друга по сети.


var tc: TouchControls = null
var _down: Dictionary = {}


func run() -> void:
	_told_to_friend()
	var origin: Vector2i = World.beacon_cell + Vector2i(4, -2)
	for y in range(-1, 3):
		for x in range(-1, 4):
			var c: Vector2i = origin + Vector2i(x, y)
			if World.in_bounds(c.x, c.y):
				World.set_tile(c.x, c.y, IDs.T.AIR)
	var bed: SporeBed = RaidCommon.place_bed(origin, false)
	ok("грядка без панелей", bed != null)
	player.inv.add(IDs.I.STONE, 4)
	RaidCommon.arm(3)
	Threat.tick(0.05)
	RaidCommon.tick(Game.raid_remain + 0.2)
	RaidCommon.tick(Balance.VENT_TELEGRAPH + 0.2)
	var ph: Node = _one()
	if ph != null:
		ph.global_position = World.cell_to_world(origin)
		ph.approach_at = ph.global_position
		ph.approach_t = 4.0
		ph.raid_gnaw = Balance.RAID_GNAW   # догрызла: здесь проверяют, что после поломки
		ph.state = ph.St.CHASE
	for _i in 8:
		RaidCommon.step_frame(self, 0.05)
	ok("устройство встало", bed.raid_stopped and Game.raid_damage == "device", Game.raid_damage)
	# Строка налёта забивает плашку. Следующая ночь может начать новое предупреждение
	# в том же тике, что сбрасывает фазу 3 — гасим фазу, строку не подменяем руками.
	RaidCommon.tick(Game.raid_remain + 0.3)
	Game.raid_phase = 0
	Game.raid_active = false
	if UI.hud != null:
		UI.hud.raid_line = ""
	tc = get_tree().get_first_node_in_group("touch_controls")
	ok("кнопка E на телефоне есть", tc != null)
	if tc == null:
		finish()
		return
	tc.set_enabled(true)
	await wait(0.05)
	player.inv.slots[0] = ItemStack.new(IDs.I.STONE, 4)
	player.inv.selected = 0
	player.global_position = World.cell_to_world(origin) + Vector2(18.0, 0.0)
	player.vel = Vector2.ZERO
	aim(bed.global_position)
	await wait(0.15)
	var plate: String = RaidCommon.plate()
	ok("плашка зовёт починить тапом или кнопкой E",
			plate == "[E] — починить" or plate == "Тап — починить" \
					or plate.begins_with("[E] — починить") or plate.begins_with("Тап — починить"),
			"«%s»" % plate)
	ok("плашка без ЛКМ, ПКМ и [X]", not plate.contains("ЛКМ") and not plate.contains("ПКМ") and not plate.contains("[X]"),
			"«%s»" % plate)
	var stone0: int = player.inv.count_of(IDs.I.STONE)
	# Тап по виртуальной E держит клавишу, пока палец на кнопке.
	touch_event(2, tc.btn_center["e"], true)
	var held_e: bool = false
	for _i in 20:
		await wait(0.05)
		if bool(player.touch_input.get("keys", {}).get(KEY_E, false)):
			held_e = true
		if not bed.raid_stopped:
			break
	touch_event(2, tc.btn_center["e"], false)
	ok("тап по E дошёл до героя", held_e)
	ok("камень запустил устройство", not bed.raid_stopped and player.inv.count_of(IDs.I.STONE) < stone0,
			"стоп %s, камень %d → %d" % [str(bed.raid_stopped), stone0, player.inv.count_of(IDs.I.STONE)])
	await _taps(bed)
	tc.set_enabled(false)
	finish()


func _taps(bed: SporeBed) -> void:
	clear_input()   # дальше целится палец, а не aim()
	player.inv.slots[0] = ItemStack.new(IDs.I.STONE, 20)
	var at: Vector2 = Vector2.ZERO
	for building: bool in [false, true]:
		for spot: String in ["по постройке", "по облачку", "по значку «E»"]:
			bed.raid_stop()
			bed.hp = bed.max_hp - 10.0   # хватит одного камня
			tc.build_mode = building
			await wait(MachineBase.PLATES_EVERY + 0.3)
			var stones: int = player.inv.count_of(IDs.I.STONE)
			at = get_viewport().get_canvas_transform() * _spot(bed, spot)
			await _tap(at)
			ok("«%s», тап %s — один камень, и починено" % ["строить" if building else "копать", spot],
					not bed.raid_stopped and player.inv.count_of(IDs.I.STONE) == stones - 1,
					"стоп %s, камень %d → %d" % [str(bed.raid_stopped), stones, player.inv.count_of(IDs.I.STONE)])
			await _tap(at)
			ok("лишний тап туда же камень не ставит", player.inv.count_of(IDs.I.STONE) == stones - 1,
					"камень %d → %d" % [stones, player.inv.count_of(IDs.I.STONE)])
			await wait(1.1)   # дольше Player.MEND_KEEP: следующий тап — сам по себе
	# Последними тапали по значку «E» в режиме «строить». Камень туда встаёт — значит, лишний тап
	# выше удержала память о починке, а не занятая клетка.
	var before: int = player.inv.count_of(IDs.I.STONE)
	await _tap(at)
	ok("контроль: спустя секунду тап туда же ставит камень", player.inv.count_of(IDs.I.STONE) == before - 1,
			"камень %d → %d" % [before, player.inv.count_of(IDs.I.STONE)])


func _tap(at: Vector2) -> void:
	touch_event(4, at, true)
	await get_tree().physics_frame
	await get_tree().physics_frame
	touch_event(4, at, false)
	await wait(0.5)


## Точка мира, куда тапнуть.
func _spot(bed: SporeBed, spot: String) -> Vector2:
	match spot:
		"по облачку":
			return bed.global_position + MachineBase.MEND_PLATE.get_center()
		"по значку «E»":
			var zoom: float = get_viewport().get_canvas_transform().get_scale().x
			return UI.hud.mark_key_rect(UI.hud._hint_target.grow(HUD.MARK_GROW / zoom), zoom).get_center()
	return bed.global_position


## Отметку налёта несёт общая запись постройки (MachineBase.NF_RAIDED). Без неё починенное хостом у
## друга просило починить до конца игры, а помятое при нём не говорило, почему стоит.
func _told_to_friend() -> void:
	var deaf: Array = []
	for kind in HintCatalog.KINDS:
		var here: MachineBase = MachineBase.create(String(kind))
		var there: MachineBase = MachineBase.create(String(kind))
		here.raid_stopped = true
		there.apply_net_state(here.net_state())
		var dented: bool = there.raid_stopped
		here.raid_stopped = false
		there.apply_net_state(here.net_state())
		if not dented or there.raid_stopped:
			deaf.append(kind)
		here.free()
		there.free()
	ok("«помят» и «починен» доходят до друга по сети — у построек всех видов", deaf.is_empty(), str(deaf))


func _one() -> Node:
	var list: Array = RaidCommon.raid_phantoms()
	return list[0] if not list.is_empty() else null
