extends ScenarioBase
## В гостях безопасно (#949, жалоба игроков: «когда котик в доме, его могут атаковать — жизнь не
## меняется, а звук удара идёт»). Карта домика лежит поверх мира, и герой ходит по ней в мировых
## координатах: для мира он был «на улице у домика».
##  * снаружи у двери двойник за спиной бьёт героя (контроль: враг настоящий);
##  * вошёл — герой не цель: двойник у него «за спиной» не гонится и не замахивается — ни
##    урона, ни звука удара;
##  * запись мира в гостях кладёт в файл место у двери на улице;
##  * вещь, выброшенная в гостях, ложится за дверь и сама в лапы не возвращается (#948);
##  * вещь с улицы к герою в домике не летит;
##  * вышел — снова цель: вещь подбирается, двойник бьёт.

const SMITH: int = 1


func run() -> void:
	await wait(0.3)
	var home: VillageHouse = World.house_of(SMITH)
	ok("у кузнеца есть домик", home != null)
	if home == null:
		finish()
		return
	for i in player.inv.hotbar_size:
		if player.inv.slots[i].is_empty():
			player.inv.selected = i
			break
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	await _stand_at_door(home)
	ok("снаружи герой — цель", player.net_targetable() and not player.indoors())

	# --- Контроль: снаружи двойник за спиной бьёт.
	var strikes0: int = Phantom.strikes
	var hp0: float = player.hp
	var foe: Phantom = _doppel_behind()
	ok("двойник за спиной появился", foe != null)
	var hit: bool = await wait_until(func() -> bool: return player.hp < hp0, 4.0)
	ok("снаружи двойник бьёт героя", hit and Phantom.strikes > strikes0,
			"hp %.0f → %.0f, замахов %d" % [hp0, player.hp, Phantom.strikes - strikes0])
	_dismiss(foe)

	# --- В домике: не цель, удара нет.
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	await _stand_at_door(home)
	await _press_e()
	var it: HouseInterior = home.interior
	ok("E у двери — герой в домике", player.house == home and it != null and player.indoors())
	if it == null:
		finish()
		return
	ok("в гостях герой не цель", not player.net_targetable())
	ok("карта домика накрывает героя и не накрывает улицу вдали",
			it.covers(player.global_position) and not it.covers(player.global_position + Vector2(600.0, 0.0))
			and HouseInterior.may_cover(home.door_pos(), player.global_position))
	strikes0 = Phantom.strikes
	hp0 = player.hp
	foe = _doppel_behind()
	var chased: bool = false
	var t0: float = now()
	while now() - t0 < 3.0:
		if foe != null and is_instance_valid(foe) and foe.state == Phantom.St.CHASE:
			chased = true
		await wait(0.05)
	ok("двойник у домика за героем не гонится", foe != null and not chased)
	ok("в домике удара нет: ни урона, ни замаха со звуком", is_equal_approx(player.hp, hp0)
			and Phantom.strikes == strikes0, "hp %.0f → %.0f, замахов %d" % [hp0, player.hp, Phantom.strikes - strikes0])
	_dismiss(foe)

	# --- Запись мира в гостях: в файл идёт место у двери на улице, а не точка на карте домика.
	var bed: Dictionary = {}
	for x in it.items:
		if String(x["kind"]) == "bed":
			bed = x
	if not bed.is_empty():
		player.global_position = it.item_pos(bed)
		player.vel = Vector2.ZERO
		await wait(0.2)
	var saved_pos: Vector2 = player.save_state()["pos"]
	ok("в гостях в сохранение идёт место у двери на улице", saved_pos.distance_to(home.door_pos()) < 8.0
			and (bed.is_empty() or player.global_position.distance_to(home.door_pos()) > 12.0),
			"до двери %.0f px, герой от двери в %.0f px" % [saved_pos.distance_to(home.door_pos()),
			player.global_position.distance_to(home.door_pos())])
	player.global_position = it.door_spawn()
	player.vel = Vector2.ZERO
	await wait(0.2)

	# --- Вещь, выброшенная в гостях, ложится за дверь, на улицу (#948): место героя на карте
	# домика в мире — воздух над улицей или стена соседнего дома.
	var coal0: int = player.inv.count_of(IDs.I.COAL)
	player.inv.add(IDs.I.COAL, 1)
	UI.toggle_inventory()
	await wait(0.2)
	UI.panel.mouse_pos = UI.panel._inv_slot_rect(slot_of(IDs.I.COAL)).get_center()
	key_event(KEY_Q)
	await wait(0.15)
	var key_up: InputEventKey = InputEventKey.new()
	key_up.keycode = KEY_Q
	key_up.pressed = false
	Input.parse_input_event(key_up)
	await wait(0.1)
	UI.panel.close()
	await wait(0.8)
	var thrown: ItemEntity = _ground(IDs.I.COAL)
	ok("вещь, выброшенная в домике, ложится за дверь — и об этом сказано", thrown != null
			and thrown.global_position.distance_to(home.door_pos()) < 24.0 and player.inv.count_of(IDs.I.COAL) == coal0
			and UI.panel.last_feedback == InvOps.drop_text(IDs.I.COAL, 1, true),
			"до двери %.0f px, «%s»" % [thrown.global_position.distance_to(home.door_pos()) if thrown != null else -1.0,
			UI.panel.last_feedback])

	# --- Вещь с улицы в домик не летит.
	var stone0: int = player.inv.count_of(IDs.I.STONE)
	var thing: ItemEntity = ItemEntity.drop(IDs.I.STONE, 1, home.door_pos() + Vector2(0.0, -6.0))
	thing.vel = Vector2.ZERO
	thing.pickup_delay = 0.0
	await wait(1.5)
	ok("вещь у двери на улице к герою в домике не летит", is_instance_valid(thing) and not thing.magnet
			and player.inv.count_of(IDs.I.STONE) == stone0,
			"до вещи %.0f px" % (thing.global_position.distance_to(player.global_position) if is_instance_valid(thing) else -1.0))

	# --- Вышел: вещь в лапах, герой снова цель.
	player.global_position = it.door_spawn()
	player.vel = Vector2.ZERO
	await wait(0.3)
	await _press_e()
	ok("E у двери изнутри — герой на улице", player.house == null and not player.indoors() and player.net_targetable())
	ok("вышел — вещь с улицы подобрал", await wait_until(func() -> bool:
		return player.inv.count_of(IDs.I.STONE) == stone0 + 1, 4.0))
	await wait(Balance.DROP_PICKUP_DELAY + 0.5)
	ok("а выброшенное за дверь в лапы не идёт, пока герой не отошёл", _ground(IDs.I.COAL) != null
			and player.inv.count_of(IDs.I.COAL) == coal0, "угля %d, было %d" % [player.inv.count_of(IDs.I.COAL), coal0])
	if _ground(IDs.I.COAL) != null:
		_ground(IDs.I.COAL).queue_free()
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	hp0 = player.hp
	hold(KEY_D)
	await wait(0.06)
	release(KEY_D)
	await wait(0.2)
	foe = _doppel_behind()
	ok("вышел — двойник снова бьёт", await wait_until(func() -> bool: return player.hp < hp0, 4.0),
			"hp %.0f → %.0f" % [hp0, player.hp])
	_dismiss(foe)
	player.hp = Player.MAX_HP
	player.inv.remove_id(IDs.I.STONE, 1)
	clear_input()
	finish()


## Встать снаружи у двери, лицом вправо: двойник за спиной не замирает под взглядом.
func _stand_at_door(home: VillageHouse) -> void:
	player.global_position = home.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	hold(KEY_D)
	await wait(0.06)
	release(KEY_D)
	player.global_position = home.door_pos() + Vector2(0.0, 5.0)
	player.vel = Vector2.ZERO
	await wait(0.3)


func _doppel_behind() -> Phantom:
	return spawn_phantom_at(player.global_position + Vector2(-26.0 * float(player.facing), 0.0), "doppel") as Phantom


## Лежащий в мире предмет id (null — такого нет).
func _ground(id: int) -> ItemEntity:
	var found: Array = []
	_collect(get_tree().root, found)
	for e in found:
		if int(e.item_id) == id:
			return e
	return null


func _collect(node: Node, out: Array) -> void:
	if node is ItemEntity:
		if not node.is_queued_for_deletion():
			out.append(node)
		return
	for c in node.get_children():
		_collect(c, out)


func _dismiss(foe: Phantom) -> void:
	if foe != null and is_instance_valid(foe):
		foe.take_damage(100000.0, player.global_position)


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.2)
