extends ScenarioBase
## Набеги диких червей на ящик запроса (docs/worms.md, этап 4; WormRaids).
##  * жребий ночи: шанс PET_RAID_CHANCE на хозяина; пустой ящик и ящик без червя не трогают;
##    план ночи ставится с наступлением ночи, один раз;
##  * без защиты: земля дрожит, через PET_RAID_WARN с у ящика вылезает дикий червь, жуёт
##    PET_RAID_TIME с — съедает половину и опрокидывает ящик: он сам и остаток на земле;
##  * фонарь у ящика — дикий уходит ни с чем; стена со всех сторон — тоже; сытый пирогом
##    червь сторожит сам;
##  * уже вылезшего можно прогнать: ударить, посветить или угостить.

var _room: Vector2i = Vector2i.ZERO
var _home: WormBurrow = null
var _box_cell: Vector2i = Vector2i.ZERO


func run() -> void:
	Game.fish_in_scenario = false
	# Набеги считает Game._tick_mobs: мобы в сценарии включены, а дикий червь «уже
	# побеждён сегодня» — сам к герою в глубине не придёт.
	Game.mobs_in_scenario = true
	Game._worm_rest_day = Game.day_number
	player.invuln = 1.0e9
	await wait(0.3)
	_dig_room()
	await wait(0.3)
	_home = put_machine("WormBurrow", _room + Vector2i(-3, 0), 0) as WormBurrow
	_home.adopt(player, 3)
	put_machine("WormFeeder", _room + Vector2i(-5, 0), 0)
	_box_cell = _room + Vector2i(0, 0)
	player.global_position = World.cell_to_world(_room + Vector2i(4, 0))
	player.vel = Vector2.ZERO
	_plan()
	await _eaten()
	await _light()
	await _wall()
	await _guard()
	await _chased()
	await _treated()
	await _lit_late()
	await _owner_gone()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ЖРЕБИЙ

func _plan() -> void:
	var raids = Game.raids()
	var uid: int = WormPets.uid_of(player)
	var hits: int = 0
	var day_yes: int = -1
	var day_no: int = -1
	for d in range(1, 401):
		if WormRaids.rolls(World.world_seed, d, uid):
			hits += 1
			if day_yes < 0:
				day_yes = d
		elif day_no < 0:
			day_no = d
	var share: float = float(hits) / 400.0
	ok("набег выпадает примерно в %d %% ночей" % roundi(Balance.PET_RAID_CHANCE * 100.0),
			absf(share - Balance.PET_RAID_CHANCE) < 0.08, "%.0f %% из 400 ночей" % (share * 100.0))
	ok("жребий от сида и смены один и тот же", WormRaids.rolls(World.world_seed, day_yes, uid)
			and not WormRaids.rolls(World.world_seed, day_no, uid))
	var day0: int = Game.day_number
	var box: RequestBox = _box(0)
	Game.day_number = day_yes
	ok("пустой ящик дикому не нужен", raids.plan_night().is_empty())
	box.put(IDs.I.COAL, 10)
	var plan: Array = raids.plan_night()
	ok("ночь набега: в плане — ящик героя, через %d–%d с" % [int(Balance.PET_RAID_DELAY.x), int(Balance.PET_RAID_DELAY.y)],
			plan.size() == 1 and plan[0]["cell"] == box.cell and float(plan[0]["t"]) >= Balance.PET_RAID_DELAY.x
			and float(plan[0]["t"]) <= Balance.PET_RAID_DELAY.y, str(plan))
	Game.day_number = day_no
	ok("ночь без набега: план пуст", raids.plan_night().is_empty())
	Game.day_number = day_yes
	_home.has_worm = false
	ok("в ящик никто не носит — его не трогают", raids.plan_night().is_empty())
	_home.has_worm = true
	# План ставится с наступлением ночи — и один раз за ночь.
	var t0: float = Game.time_of_day
	raids.night = -1
	raids.plan = []
	Game.time_of_day = Balance.NIGHT_START - 0.05
	raids.tick(0.016)
	var by_day: bool = raids.plan.is_empty() and raids.night != day_yes
	Game.time_of_day = Balance.NIGHT_START + 0.01
	raids.tick(0.016)
	var by_night: bool = raids.plan.size() == 1 and raids.night == day_yes
	raids.plan = []
	raids.tick(0.016)
	ok("план ставится с наступлением ночи, один раз", by_day and by_night and raids.plan.is_empty())
	Game.time_of_day = t0
	Game.day_number = day0
	raids.night = Game.day_number   # дальше — только набеги, которые зовёт сценарий
	remove_machine(box.cell)


# ------------------------------------------------------------------ НАБЕГ

## Без защиты: дрожит земля, вылезает дикий червь, съедает половину, опрокидывает ящик.
func _eaten() -> void:
	var box: RequestBox = _box(10)
	box.put(IDs.I.COPPER_ORE, 5)
	ok("ящик в темноте и не обнесён стеной — беззащитен", WormPets.box_guard(box) == "")
	Game.raids().raid_box(box.cell)
	var warned: bool = await wait_until(func() -> bool: return note_has("Земля дрожит"), 1.0)
	ok("сначала дрожит земля: хозяину сказано", warned and _raiders().is_empty())
	await wait(1.0)
	ok("до конца предупреждения червя нет", _raiders().is_empty() and World.machines.has(box.cell))
	Game.raids().plan[0]["t"] = 0.05
	var came: bool = await wait_until(func() -> bool: return _raiders().size() == 1, 1.0)
	var w: GiantWorm = _raiders()[0] if came else null
	ok("через %d с у ящика вылезает дикий червь и жуёт" % int(Balance.PET_RAID_WARN), came
			and w.state == GiantWorm.St.RAID and w.global_position.distance_to(box.global_position) < 24.0)
	if w == null:
		return
	w._update_flags()
	ok("клиенту — «жуёт»: оба флага", (w.flags & CatMob.F_WINDUP) != 0 and (w.flags & CatMob.F_ANGRY) != 0)
	var hp0: float = player.hp
	player.invuln = 0.0
	player.global_position = World.cell_to_world(box.cell + Vector2i(2, 0))
	await wait(1.5)
	ok("жуёт %d с и героя не кусает" % int(Balance.PET_RAID_TIME), w.state == GiantWorm.St.RAID
			and is_equal_approx(player.hp, hp0) and World.machines.has(box.cell), "%.0f → %.0f" % [hp0, player.hp])
	player.invuln = 1.0e9
	w._raid_t = 0.1
	var at: Vector2 = box.global_position
	var cell: Vector2i = box.cell
	var gone: bool = await wait_until(func() -> bool: return not World.machines.has(cell), 1.5)
	await wait(0.3)
	ok("дожевал: ящик опрокинут — лежит на земле", gone and _on_ground(IDs.I.REQUEST_BOX, at) == 1,
			"ящиков на земле %d" % _on_ground(IDs.I.REQUEST_BOX, at))
	ok("половина съедена (нечётная стопка — в его пользу), остаток — на земле",
			_on_ground(IDs.I.COAL, at) == 5 and _on_ground(IDs.I.COPPER_ORE, at) == 2,
			"угля %d из 10, меди %d из 5" % [_on_ground(IDs.I.COAL, at), _on_ground(IDs.I.COPPER_ORE, at)])
	ok("хозяину сказано, сколько съедено и чем защититься", note_has("съел из ящика запроса 8") and note_has("фонарь"))
	ok("остаток и ящик не пропадут со временем", _all_keep(at))
	var id: int = w.get_instance_id()
	ok("червь уполз в глубину", await wait_until(func() -> bool: return not is_instance_id_valid(id), 3.0))
	_sweep()


## Фонарь у ящика: дикий уходит ни с чем, земля не дрожит.
func _light() -> void:
	var box: RequestBox = _box(10)
	var lamp: Vector2i = box.cell + Vector2i(1, -2)
	World.set_tile(lamp.x, lamp.y, IDs.T.LIGHT_CRYSTAL)
	await wait(0.3)
	UI.hud.notes.clear()
	ok("фонарь у ящика — защита «свет»", WormPets.box_guard(box) == "light", "свет %.2f" % World.light_at(box.cell))
	Game.raids().raid_box(box.cell)
	var said: bool = await wait_until(func() -> bool: return note_has("испугался света"), 1.0)
	await wait(0.3)
	ok("дикий червь испугался света: ящик цел, груз на месте", said and _raiders().is_empty()
			and World.machines.get(box.cell) == box and chest_count(box, IDs.I.COAL) == 10 and not note_has("Земля дрожит"))
	World.set_tile(lamp.x, lamp.y, IDs.T.AIR)
	await wait(0.3)
	remove_machine(box.cell)


## Стена со всех сторон из породы, которую червь не грызёт.
func _wall() -> void:
	var box: RequestBox = _box(10)
	var c: Vector2i = box.cell
	World.set_tile(c.x - 1, c.y, IDs.T.STONE)
	World.set_tile(c.x + 1, c.y, IDs.T.STONE)
	ok("три стороны из камня — ещё не стена", WormPets.box_guard(box) == "")
	World.set_tile(c.x, c.y - 1, IDs.T.STONE)
	ok("камень со всех сторон — защита «стена»", WormPets.box_guard(box) == "wall")
	World.set_tile(c.x, c.y - 1, IDs.T.DIRT)
	ok("глина — не стена: её червь прогрызёт", WormPets.box_guard(box) == "")
	World.set_tile(c.x, c.y - 1, IDs.T.STONE)
	UI.hud.notes.clear()
	Game.raids().raid_box(box.cell)
	var said: bool = await wait_until(func() -> bool: return note_has("не смог прогрызть"), 1.0)
	ok("дикий червь не прогрыз стену: ящик цел", said and _raiders().is_empty() and chest_count(box, IDs.I.COAL) == 10)
	for o in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1)]:
		World.set_tile(c.x + o.x, c.y + o.y, IDs.T.AIR)
	remove_machine(box.cell)


## Сытый пирогом червь сторожит ящик сам.
func _guard() -> void:
	var box: RequestBox = _box(10)
	_home.boost = 2
	UI.hud.notes.clear()
	Game.raids().raid_box(box.cell)
	var said: bool = await wait_until(func() -> bool: return note_has("твой червь его прогнал"), 1.0)
	ok("сытый пирогом червь прогнал дикого: ящик цел", said and _raiders().is_empty()
			and chest_count(box, IDs.I.COAL) == 10)
	_home.boost = 0
	remove_machine(box.cell)


## Вылезшего червя прогоняет один удар.
func _chased() -> void:
	var box: RequestBox = _box(10)
	var w: GiantWorm = await _raid(box)
	if w == null:
		ok("дикий червь вылез у ящика", false)
		return
	UI.hud.notes.clear()
	player.global_position = w.global_position + Vector2(20.0, 0.0)
	player.vel = Vector2.ZERO
	select_empty_slot()
	aim(w.global_position)
	await wait(0.15)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.08)
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.3)
	ok("взмах по червю: бросил ящик и уползает", w.state == GiantWorm.St.SINK and note_has("прогнал дикого червя"),
			"состояние %d" % w.state)
	await wait(1.5)
	ok("ящик цел, груз на месте, клубка руды за набег нет", World.machines.get(box.cell) == box
			and chest_count(box, IDs.I.COAL) == 10 and _on_ground(IDs.I.IRON_ORE, box.global_position) == 0)
	remove_machine(box.cell)


## Угощение вместо груза.
func _treated() -> void:
	var box: RequestBox = _box(10)
	var w: GiantWorm = await _raid(box)
	if w == null:
		ok("дикий червь вылез у ящика", false)
		return
	UI.hud.notes.clear()
	player.inv.slots[0] = ItemStack.new(IDs.I.MUSHROOM, 2)
	player.inv.selected = 0
	player.inv.changed.emit()
	player.global_position = w.global_position + Vector2(20.0, 0.0)
	player.vel = Vector2.ZERO
	aim(w.global_position)
	await wait(0.25)
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.3)
	ok("E с лакомством: червь берёт его вместо груза и уползает", w.state == GiantWorm.St.SINK
			and player.inv.count_of(IDs.I.MUSHROOM) == 1 and note_has("взял угощение") and w.hearts == 0,
			"состояние %d, грибов %d" % [w.state, player.inv.count_of(IDs.I.MUSHROOM)])
	await wait(1.5)
	ok("ящик цел", World.machines.get(box.cell) == box and chest_count(box, IDs.I.COAL) == 10)
	player.inv.slots[0] = ItemStack.new()
	player.inv.changed.emit()
	remove_machine(box.cell)


## Фонарь, поставленный, пока червь жуёт.
func _lit_late() -> void:
	var box: RequestBox = _box(10)
	var w: GiantWorm = await _raid(box)
	if w == null:
		ok("дикий червь вылез у ящика", false)
		return
	UI.hud.notes.clear()
	var lamp: Vector2i = box.cell + Vector2i(1, -2)
	World.set_tile(lamp.x, lamp.y, IDs.T.LIGHT_CRYSTAL)
	var fled: bool = await wait_until(func() -> bool: return w.state == GiantWorm.St.SINK, 1.5)
	ok("фонарь, пока червь жуёт: пугается и уползает, ящик цел", fled and note_has("испугался света")
			and World.machines.get(box.cell) == box and chest_count(box, IDs.I.COAL) == 10)
	World.set_tile(lamp.x, lamp.y, IDs.T.AIR)
	await wait(1.4)
	remove_machine(box.cell)


## Хозяин вышел из мира (сетевой мир, ADR-018 § 3.3): отсутствие ничего не стоит. Набег,
## разыгранный на закате, когда хозяин ещё был тут, до ящика не доходит; червь, который уже
## жуёт, уползает, не съев ничего.
func _owner_gone() -> void:
	var box: RequestBox = _box(10)
	var uid: int = _home.owner_uid
	UI.hud.notes.clear()
	_home.owner_uid = uid + 1000   # хозяин — другой игрок, и в мире его нет
	Game.raids().raid_box(box.cell)
	await wait(0.6)
	ok("хозяина нет в мире — набег до его ящика не доходит: земля не дрожит, червя нет", _home.owner_hero() == null
			and Game.raids().plan.is_empty() and _raiders().is_empty() and not note_has("Земля дрожит")
			and WormPets.box_guard(box) == "" and chest_count(box, IDs.I.COAL) == 10)
	_home.owner_uid = uid
	var w: GiantWorm = await _raid(box)
	if w == null:
		ok("дикий червь вылез у ящика", false)
		return
	_home.owner_uid = uid + 1000   # хозяин вышел, пока дикий жевал
	w._raid_t = 0.1
	var left: bool = await wait_until(func() -> bool: return w.state == GiantWorm.St.SINK, 1.5)
	await wait(0.4)
	ok("хозяин вышел, пока дикий жевал, — тот уползает, не съев ничего: ящик на месте, груз цел", left
			and World.machines.get(box.cell) == box and chest_count(box, IDs.I.COAL) == 10
			and _on_ground(IDs.I.COAL, box.global_position) == 0, "угля в ящике %d" % chest_count(box, IDs.I.COAL))
	_home.owner_uid = uid
	await wait(1.2)
	remove_machine(box.cell)


# ------------------------------------------------------------------ ПОДСОБНОЕ

## Ящик запроса у норы с углём coal штук.
func _box(coal: int) -> RequestBox:
	var box: RequestBox = put_machine("RequestBox", _box_cell, 0) as RequestBox
	if coal > 0:
		box.put(IDs.I.COAL, coal)
	return box


## Набег без защиты до появления червя (предупреждение подкручено).
func _raid(box: RequestBox) -> GiantWorm:
	Game.raids().raid_box(box.cell)
	await wait_until(func() -> bool:
		return not Game.raids().plan.is_empty() and bool(Game.raids().plan[0]["warned"]), 1.0)
	if not Game.raids().plan.is_empty():
		Game.raids().plan[0]["t"] = 0.05
	var came: bool = await wait_until(func() -> bool: return not _raiders().is_empty(), 1.0)
	return _raiders()[0] if came else null


func _raiders() -> Array:
	var out: Array = []
	for n in get_tree().get_nodes_in_group("worm"):
		if is_instance_valid(n) and not n.is_queued_for_deletion() and n.state == GiantWorm.St.RAID:
			out.append(n)
	return out


## Сколько предмета id лежит на земле не дальше четырёх клеток от at.
func _on_ground(id: int, at: Vector2) -> int:
	var n: int = 0
	for e in scene.get_children():
		if e is ItemEntity and not e.is_queued_for_deletion() and int(e.item_id) == id \
				and (e as Node2D).global_position.distance_to(at) < 64.0:
			n += int(e.count)
	return n


## Всё, что лежит у at, со временем не пропадает.
func _all_keep(at: Vector2) -> bool:
	var seen: int = 0
	for e in scene.get_children():
		if e is ItemEntity and not e.is_queued_for_deletion() and (e as Node2D).global_position.distance_to(at) < 64.0:
			seen += 1
			if bool(e.despawn):
				return false
	return seen > 0


func _sweep() -> void:
	for e in scene.get_children():
		if e is ItemEntity:
			e.queue_free()


## Глиняный пласт глубоко под землёй и в нём тёмная комната 15×3 с каменным полом.
func _dig_room() -> void:
	var x0: int = clampi(World.world_to_cell(World.spawn_point).x + 60, 40, World.W - 40)
	var y0: int = World.surface[x0] + Balance.WORM_DEPTH + 10
	for x in range(x0 - 14, x0 + 15):
		for y in range(y0 - 7, y0 + 4):
			World.set_tile(x, y, IDs.T.DIRT)
	for x in range(x0 - 7, x0 + 8):
		for y in range(y0 - 3, y0):
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, y0, IDs.T.STONE)
	_room = Vector2i(x0, y0 - 1)
	player.global_position = World.cell_to_world(_room)
	player.vel = Vector2.ZERO


func _cleanup() -> void:
	for n in get_tree().get_nodes_in_group("cat_mob"):
		n.queue_free()
	_sweep()
	Game._worm = null
	Game._worm_rest_day = -1
	Game.raids().plan = []
	Game.mobs_in_scenario = false
	player.invuln = 0.0
	clear_input()
