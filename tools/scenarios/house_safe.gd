extends ScenarioBase
## В гостях безопасно (#949, жалоба игроков: «когда котик в доме, его могут атаковать — жизнь не
## меняется, а звук удара идёт»). Карта домика лежит поверх мира, и герой ходит по ней в мировых
## координатах: для мира он был «на улице у домика».
##  * снаружи у двери двойник за спиной бьёт героя (контроль: враг настоящий);
##  * вошёл — герой не цель: двойник у него «за спиной» не гонится и не замахивается — ни
##    урона, ни звука удара;
##  * запись мира в гостях кладёт в файл место у двери на улице;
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


func _dismiss(foe: Phantom) -> void:
	if foe != null and is_instance_valid(foe):
		foe.take_damage(100000.0, player.global_position)


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.2)
