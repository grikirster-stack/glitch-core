extends ScenarioBase
## Налёт можно отбить (ADR-006 § 4, игра ребёнка 21.12.2026: семь налётов из семи кончились
## поломкой через секунду после выхода тени). Дошедшая тень грызёт постройку Balance.RAID_GNAW
## секунд и только потом ломает: герой успевает добежать и рассеять её обычными взмахами,
## сирена и сторож — прогнать. Хозяина нет — постройка ломается, как раньше.
## Награда — за отбитый налёт и тому, кто был у двора: поломка и чужой край мира её не дают.

const STEP: float = 0.05
## Столько секунд ребёнок замечает плашку и добегает от другого края двора.
const REACTION: float = 4.0
## За столько секунд от первого укуса тень успевает затормозить с бега; дальше стоит как вкопанная.
const SETTLE: float = 0.5

var _day: int = 2
var _chest: Chest = null
var _home: Vector2i = Vector2i.ZERO


func run() -> void:
	_home = World.beacon_cell + Vector2i(6, -3)
	_yard()
	MachineBase.place_machine("Chest", _home)
	_chest = World.machines.get(_home) as Chest
	ok("сундук у метки базы стоит", _chest != null, str(_home))
	if _chest == null:
		finish()
		return
	player.invuln = 1.0e9
	Game.fish_in_scenario = true
	await _alone()
	await _fights()
	await _scared()
	await _siren()
	_full_bag()
	await _saved()
	Game.fish_in_scenario = false
	clear_input()
	finish()


## Хозяин далеко: тень догрызает и ломает одну постройку — не раньше RAID_GNAW.
func _alone() -> void:
	player.global_position = World.cell_to_world(_home) + Vector2(-60.0 * World.TILE, 0.0)
	var ph: Phantom = await _until_gnaw()
	ok("тень дошла и грызёт", ph != null, "фаза %d" % Game.raid_phase)
	if ph == null:
		return
	ok("плашка зовёт отбить", RaidCommon.plate().contains("грызёт"), "«%s»" % RaidCommon.plate())
	var target: MachineBase = World.machines.get(Game.raid_target) as MachineBase
	ok("пока грызёт, постройка работает", target != null and not target.raid_stopped)
	var before: Array = _purse()
	var x0: float = INF
	var drift: float = 0.0
	var took: float = 0.0
	while Game.raid_phase == 2 and took < Balance.RAID_GNAW + 6.0:
		took += await _step()
		if is_instance_valid(ph) and took >= SETTLE:
			if x0 == INF:
				x0 = ph.global_position.x
			drift = maxf(drift, absf(ph.global_position.x - x0))
	print("ЗАМЕР хозяина нет: грызла %.1f с, сдвиг %.1f px, итог «%s»" % [took, drift, Game.raid_damage])
	ok("ломает не раньше, чем догрызёт", took >= Balance.RAID_GNAW - 0.3 and took <= Balance.RAID_GNAW + 1.0, "%.2f" % took)
	ok("грызёт на месте, не мечется", x0 != INF and drift <= 1.0, "%.1f" % drift)
	ok("хозяина нет — постройка сломана", Game.raid_damage == "device" and _broken() == 1, "%s, %d" % [Game.raid_damage, _broken()])
	ok("за поломку награды нет, плашка зовёт чинить", _purse() == before and RaidCommon.plate().contains("чини"),
			"%s → %s, «%s»" % [str(before), str(_purse()), RaidCommon.plate()])
	_mend()


## Хозяин во дворе: заметил, добежал, взмахи обычные — тень рассеяна, всё цело, награда одна.
func _fights() -> void:
	var ph: Phantom = await _until_gnaw()
	ok("вторая ночь: тень снова грызёт", ph != null, "фаза %d" % Game.raid_phase)
	if ph == null:
		return
	var before: Array = _purse()
	var took: float = 0.0
	while took < REACTION:
		took += await _step()
	ok("пока бежал — ещё не сломала", Game.raid_phase == 2 and Game.raid_damage == "", Game.raid_damage)
	select_empty_slot()
	player.global_position = World.cell_to_world(Game.raid_target) + Vector2(-18.0, 0.0)
	player.vel = Vector2.ZERO
	press_mouse(MOUSE_BUTTON_LEFT)
	while Game.raid_phase == 2 and took < REACTION + Balance.RAID_GNAW + 6.0:
		if is_instance_valid(ph) and ph.alive:
			aim(ph.global_position)
		took += await _step()
	clear_input()
	print("ЗАМЕР хозяин дома: отбил через %.1f с от первого укуса, из них бой %.1f с" % [took, took - REACTION])
	ok("взмахами отбил до поломки", Game.raid_phase == 3 and Game.raid_damage == "" and took < Balance.RAID_GNAW,
			"фаза %d, «%s», %.1f с" % [Game.raid_phase, Game.raid_damage, took])
	ok("все постройки целы", _broken() == 0, str(_broken()))
	ok("плашка: отбит", RaidCommon.plate().contains("отбит"), "«%s»" % RaidCommon.plate())
	var for_kill: int = int(Balance.PHANTOM_FISH["echo"])   # рыбка за саму тень — как за любую
	ok("награда: хлам и рыбки, один раз", _purse() == [before[0] + Balance.RAID_SCRAP, before[1] + Balance.RAID_FISH + for_kill],
			"%s → %s" % [str(before), str(_purse())])
	# Загрузил сохранение перед боем и отбил тот же налёт снова: рюкзак прежний, кошелёк общий.
	var fish: int = int(_purse()[1])
	Game.raid_reward_id -= 1
	Threat._raid_finish(true)
	ok("тот же налёт после загрузки рыбок второй раз не даёт", int(_purse()[1]) == fish, "%d → %d" % [fish, int(_purse()[1])])


## Сторож прозвонил без хозяина: тень убегает и за окно не возвращается — отбит, но награждать некого.
func _scared() -> void:
	player.global_position = World.cell_to_world(_home) + Vector2(-60.0 * World.TILE, 0.0)
	var ph: Phantom = await _until_gnaw()
	ok("третья ночь: тень грызёт", ph != null, "фаза %d" % Game.raid_phase)
	if ph == null:
		return
	var before: Array = _purse()
	ph.force_flee(Balance.GUARD_FLEE, World.cell_to_world(Game.raid_target))
	var took: float = 0.0
	while Game.raid_phase == 2 and took < 20.0:
		took += await _step()
	print("ЗАМЕР сторож прозвонил: налёт кончился через %.1f с, итог «%s»" % [took, Game.raid_damage])
	ok("сторож прогнал — отбит, всё цело", Game.raid_phase == 3 and Game.raid_damage == "" and _broken() == 0
			and RaidCommon.plate().contains("отбит"), "%s, «%s»" % [Game.raid_damage, RaidCommon.plate()])
	ok("героя у двора не было — награды нет", _purse() == before, "%s → %s" % [str(before), str(_purse())])


## Хозяин у двора прогнал грызущую тень сиреной, лапой не тронув, — это тоже отбитый налёт.
func _siren() -> void:
	player.global_position = World.cell_to_world(_home) + Vector2(-60.0 * World.TILE, 0.0)
	var ph: Phantom = await _until_gnaw()
	ok("ночь сирены: тень грызёт", ph != null, "фаза %d" % Game.raid_phase)
	if ph == null:
		return
	var before: Array = _purse()
	ph.force_flee(Balance.SIREN_TIME, World.cell_to_world(Game.raid_target))
	var took: float = 0.0
	while Game.raid_phase == 2 and took < 20.0:
		player.global_position = World.cell_to_world(_home) + Vector2(-12.0 * World.TILE, -40.0)
		player.vel = Vector2.ZERO
		took += await _step()
	ok("прогнал сиреной — отбит, награда та же, что за взмахи", Game.raid_phase == 3 and Game.raid_damage == ""
			and _purse() == [before[0] + Balance.RAID_SCRAP, before[1] + Balance.RAID_FISH],
			"%s → %s, %.1f с" % [str(before), str(_purse()), took])


## Рюкзак полон, хламу лечь некуда: награда за отбитый налёт лежит у лап, а раньше пропадала молча.
func _full_bag() -> void:
	player.inv.remove_id(IDs.I.SCRAP, player.inv.count_of(IDs.I.SCRAP))
	var stone: Array[int] = []   # ячейки, которые занял сценарий
	for i in player.inv.open:
		if player.inv.get_slot(i).is_empty():
			player.inv.slots[i] = ItemStack.new(IDs.I.STONE, 99)
			stone.append(i)
	Game.raid_reward_id -= 1
	Threat._raid_finish(true)
	var heap: ItemEntity = ItemEntity.near(player, IDs.I.SCRAP, 3)
	ok("рюкзак полон — хлам за отбитый налёт ждёт у лап", player.inv.count_of(IDs.I.SCRAP) == 0
			and heap != null and heap.count == Balance.RAID_SCRAP, "занято сценарием %d, у лап %s" % [stone.size(),
			str(heap.count) if heap != null else "пусто"])
	if heap != null:
		heap.queue_free()
	for i in stone:
		player.inv.slots[i] = ItemStack.new()


## Хлам в рюкзаке и рыбки за смену.
func _purse() -> Array:
	return [player.inv.count_of(IDs.I.SCRAP), Game.shift_fish]


## Удар сбивает тень, но надгрызенное не заживает; сохранение помнит, сколько она уже грызла.
func _saved() -> void:
	var ph: Phantom = await _until_gnaw()
	ok("четвёртая ночь: тень грызёт", ph != null, "фаза %d" % Game.raid_phase)
	if ph == null:
		return
	for _i in 40:
		await _step()
	var before: float = ph.raid_gnaw
	ph.take_damage(10.0, ph.global_position + Vector2(-20.0, 0.0))
	await _step()
	ok("удар сбил, надгрызенное осталось", is_instance_valid(ph) and ph.raid_gnaw >= before, "%.2f" % before)
	before = ph.raid_gnaw
	Threat.load_state(Threat.save_state())
	var list: Array = RaidCommon.raid_phantoms()
	ok("загрузка вернула одну тень и сколько она грызла", list.size() == 1 and is_equal_approx(list[0].raid_gnaw, before),
			"%d, %.2f" % [list.size(), before])
	# Сохранение прежней версии: тень уже у постройки, а поля нет — грызёт с начала.
	var old: Dictionary = Threat.save_state()
	(old["raid_unit"] as Dictionary).erase("gnaw")
	Threat.load_state(old)
	list = RaidCommon.raid_phantoms()
	ok("прежнее сохранение открывается", list.size() == 1 and list[0].raid_gnaw == 0.0)
	Threat._raid_finish(false)


## Ночь налёта до первого укуса. null — тень не дошла.
func _until_gnaw() -> Phantom:
	RaidCommon.tick(Game.raid_remain + 0.3)   # итог прошлого налёта сошёл с плашки
	_day += 1
	RaidCommon.arm(_day)
	Threat.tick(STEP)
	RaidCommon.tick(Game.raid_remain + 0.1)
	var t: float = 0.0
	while t < Balance.RAID_CONTACT_MAX and Game.raid_phase == 2:
		t += await _step()
		for ph in RaidCommon.raid_phantoms():
			if ph.raid_gnawing:
				print("  первый укус через %.1f с после начала налёта" % t)
				return ph
	return null


## Кадр налёта: директор в сценарии молчит, тикаем сами — ровно на столько, сколько прошло у
## физики (она меряет, сколько тень уже грызла). Отдаёт прошедшие секунды.
func _step() -> float:
	Game.time_of_day = 0.70
	var t0: float = now()
	await wait(STEP)
	var dt: float = now() - t0
	Threat.tick(dt)
	return dt


func _broken() -> int:
	var n: int = 0
	for m in World.machines.values():
		n += int(is_instance_valid(m) and m is MachineBase and m.raid_stopped)
	return n


func _mend() -> void:
	for m in World.machines.values():
		if is_instance_valid(m) and m is MachineBase and m.raid_stopped:
			m.raid_restart()


## Ровный двор вокруг сундука: пол под лапами, воздух над ним.
func _yard() -> void:
	for x in range(-8, 9):
		for y in range(-4, 1):
			var c: Vector2i = _home + Vector2i(x, y)
			if not World.machines.has(c):
				World.set_tile(c.x, c.y, IDs.T.AIR)
		World.set_tile(_home.x + x, _home.y + 1, IDs.T.STONE)
