extends ScenarioBase
## Котики-ниндзя и Большой Мур (хотелка детей, docs/cats.md «Враги-котики»). Шов ввода.
##  * ночью у героя появляется отряд котиков-ниндзя (в дымке), они встают на землю;
##  * ниндзя замахивается (блик) и бросает звёздочку — она ранит героя на SHURIKEN_DMG;
##  * взмах рядом со звёздочкой отбивает её — она летит в бросившего и расколдовывает его;
##  * взмах по ниндзя ранит его, и он «дымовым шагом» уходит в сторону; второй — расколдован;
##  * на рассвете отряд исчезает;
##  * Большой Мур живёт на лугу: подсказка «погладить», E — сердечки и +здоровье;
##  * взмах по Муру — «ШШШ!», он идёт за героем медленнее героя и бьёт лапой;
##  * яблоко в руке и E — Мур простил, идёт домой.


func run() -> void:
	Game.mobs_in_scenario = true
	Game.fish_in_scenario = false
	await wait(0.3)
	await _ninjas()
	await _giant()
	_cleanup()
	clear_input()
	Game.mobs_in_scenario = false
	finish()


func _cleanup() -> void:
	for g in ["cat_mob", "shuriken"]:
		for n in get_tree().get_nodes_in_group(g):
			n.queue_free()
	Game._giant = null
	Game._giant_seed = -1
	Game.time_of_day = 0.3


## Ровное место на поверхности: герой стоит, справа и слева земля.
func _flat_spot() -> Vector2:
	var sx: int = World.world_to_cell(World.spawn_point).x
	for dx in range(10, 200):
		for side in [1, -1]:
			var x: int = sx + side * dx
			var g: int = World.surface[x]
			var flat: bool = true
			for c in range(x - 14, x + 15):
				if absi(World.surface[clampi(c, 0, World.W - 1)] - g) > 1:
					flat = false
					break
			if flat:
				return Vector2(float(x * World.TILE) + 8.0, float(g * World.TILE) - 11.5)
	return World.spawn_point


# ------------------------------------------------------------------ НИНДЗЯ

func _ninjas() -> void:
	player.global_position = _flat_spot()
	player.vel = Vector2.ZERO
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	Game.time_of_day = Balance.NIGHT_START + 0.02
	await wait(0.2)
	var squad: Array = Game.spawn_ninja_squad(321)
	ok("ночью пришёл отряд котиков-ниндзя", squad.size() >= Balance.NINJA_SQUAD, "%d" % squad.size())
	if squad.is_empty():
		return
	ok("ниндзя встали на землю рядом с героем", await wait_until(func() -> bool:
		for n in squad:
			if not is_instance_valid(n) or not n.on_ground:
				return false
		return true, 3.0))
	# Бросок: замах, потом звёздочка; стоящего героя она ранит.
	var saw_windup: bool = await wait_until(func() -> bool:
		for n in get_tree().get_nodes_in_group("ninja"):
			if int(n.state) == NinjaCat.St.WINDUP:
				return true
		return false, 8.0)
	ok("ниндзя замахивается перед броском (блик на лапке)", saw_windup)
	ok("звёздочка полетела", await wait_until(func() -> bool:
		return not get_tree().get_nodes_in_group("shuriken").is_empty(), 3.0))
	var hp0: float = player.hp
	ok("звёздочка ранила героя на %d" % int(Balance.SHURIKEN_DMG), await wait_until(func() -> bool:
		return player.hp <= hp0 - Balance.SHURIKEN_DMG + 0.01, 6.0), "%.0f → %.0f" % [hp0, player.hp])
	# Для проверки возврата берём звёздочку с открытой траекторией до бросившего.
	# На время полёта он стоит, чтобы прыжок или уход за уступ не менял результат.
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	var freed0: int = Game.ninjas_freed
	var deflected: bool = false
	var thrower: NinjaCat = null
	var t0: float = now()
	while now() - t0 < 14.0 and not deflected:
		for s in get_tree().get_nodes_in_group("shuriken"):
			var sh: Shuriken = s as Shuriken
			if sh != null and not sh.reflected and sh.stuck <= 0.0 \
					and sh.global_position.distance_to(player.global_position) < 24.0:
				var candidate: NinjaCat = sh.thrower as NinjaCat
				if not is_instance_valid(candidate) or not candidate.alive \
						or not NinjaCat._clear_line(sh.global_position, candidate.global_position):
					continue
				candidate.set_physics_process(false)
				aim(sh.global_position)
				press_mouse(MOUSE_BUTTON_LEFT)
				await wait(0.05)
				release_mouse(MOUSE_BUTTON_LEFT)
				deflected = is_instance_valid(sh) and sh.reflected
				if deflected:
					thrower = candidate
				else:
					candidate.set_physics_process(true)
				break
		await wait(0.02)
	ok("взмах отбил звёздочку", deflected)
	ok("отражённая звёздочка расколдовала ниндзя", await wait_until(func() -> bool:
		return Game.ninjas_freed > freed0, 4.0), "%d" % (Game.ninjas_freed - freed0))
	if is_instance_valid(thrower):
		thrower.set_physics_process(true)
	ok("расколдованный котик говорит «Мяу, спасибо!»", _note_has("Мяу, спасибо"))
	# Взмах по ниндзя: ранен и ушёл дымовым шагом.
	var target: NinjaCat = null
	for n in get_tree().get_nodes_in_group("ninja"):
		if bool(n.alive):
			target = n
	ok("в отряде ещё есть ниндзя", target != null)
	if target != null:
		target.set_physics_process(false)
		player.global_position = target.global_position + Vector2(-30.0, 0.0)
		player.vel = Vector2.ZERO
		await wait(0.1)
		var was: Vector2 = target.global_position
		var hp_n: float = target.hp
		aim(target.global_position)
		press_mouse(MOUSE_BUTTON_LEFT)
		await wait(0.08)
		release_mouse(MOUSE_BUTTON_LEFT)
		await wait(0.1)
		ok("взмах ранил ниндзя", target.hp < hp_n, "%.0f → %.0f" % [hp_n, target.hp])
		ok("раненый ниндзя ушёл дымовым шагом", target.global_position.distance_to(was) > 60.0,
				"%.0f px" % target.global_position.distance_to(was))
		target.take_damage(38.0, target.global_position, player)
		ok("второй удар — расколдован", not target.alive and target.state == NinjaCat.St.FREED)
		target.set_physics_process(true)
	# Рассвет: отряд уходит.
	Game.time_of_day = 0.3
	ok("на рассвете ниндзя ушли в дым", await wait_until(func() -> bool:
		return _ninjas_left() == 0, 4.0), "%d" % _ninjas_left())
	clear_input()


# ------------------------------------------------------------------ БОЛЬШОЙ МУР

func _giant() -> void:
	# Мур мог уже появиться сам (директор мобов работает, пока сценарий их разрешил):
	# убираем его — проверяем свежего, у дома.
	for old in get_tree().get_nodes_in_group("giant_cat"):
		old.free()
	Game._giant = null
	Game._giant_seed = -1
	Game._tick_giant()
	var g: GiantCat = Game.giant() as GiantCat
	ok("Большой Мур живёт на лугу у Мурграда", g != null)
	if g == null:
		return
	await wait(0.5)
	ok("Мур стоит на земле", g.on_ground)
	g.state = GiantCat.St.WANDER
	player.global_position = g.global_position + Vector2(-30.0, 10.0)
	player.vel = Vector2.ZERO
	player.hp = 50.0
	player.invuln = 0.0
	await wait(0.4)
	ok("подсказка — погладить Большого Мура", UI.hud.hint_text == HUD.HINT_GIANT_PET, "«%s»" % UI.hud.hint_text)
	await _tap_e()
	# Тут же может капнуть и обычное восстановление (+6) — проверяем «не меньше».
	ok("погладил — +%d здоровья" % int(Balance.GIANT_PET_HEAL), player.hp >= 50.0 + Balance.GIANT_PET_HEAL - 0.01,
			"%.0f" % player.hp)
	var hp_pet: float = player.hp
	await _tap_e()
	ok("второй раз сразу — уже доволен, здоровья не добавил", player.hp < hp_pet + 10.0, "%.0f → %.0f" % [hp_pet, player.hp])
	# Обида: взмах по Муру.
	player.hp = Player.MAX_HP
	aim(g.global_position)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.08)
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.1)
	ok("взмах обидел Мура — «ШШШ!»", g.angry() and g.offender == player)
	ok("обидчику — предупреждение и подсказка угостить", _note_has("обиделся"))
	# Уходим (на ту сторону, где луг ровный) — он идёт следом, медленнее героя.
	var gc: int = World.world_to_cell(g.global_position).x
	var side: float = -1.0
	if absi(World.surface[gc - 9] - World.surface[gc]) > absi(World.surface[gc + 9] - World.surface[gc]):
		side = 1.0
	player.global_position = g.global_position + Vector2(side * 140.0, 0.0)
	player.vel = Vector2.ZERO
	await wait(0.2)
	var d0: float = absf(g.global_position.x - player.global_position.x)
	await wait(1.5)
	var d1: float = absf(g.global_position.x - player.global_position.x)
	ok("сердитый Мур идёт за обидчиком", d1 < d0 - 40.0, "%.0f → %.0f px" % [d0, d1])
	ok("и медленнее героя", absf(g.vel.x) <= Balance.GIANT_CHASE_SPEED + 1.0 and Balance.GIANT_CHASE_SPEED < Player.SPEED,
			"%.0f px/с" % absf(g.vel.x))
	var hp1: float = player.hp
	ok("догнал — бьёт лапой на %d" % int(Balance.GIANT_PAW_DMG), await wait_until(func() -> bool:
		return player.hp <= hp1 - Balance.GIANT_PAW_DMG + 0.01, 6.0), "%.0f → %.0f" % [hp1, player.hp])
	# Мириться — яблоком.
	player.invuln = 1.0e9
	player.global_position = g.global_position + Vector2(-26.0, 10.0)
	player.vel = Vector2.ZERO
	player.inv.add(IDs.I.APPLE, 1)
	for k in player.inv.hotbar_size:
		if not player.inv.slots[k].is_empty() and player.inv.slots[k].id == IDs.I.APPLE:
			player.inv.selected = k
	await wait(0.3)
	ok("подсказка — угостить", UI.hud.hint_text == HUD.HINT_GIANT_FEED, "«%s»" % UI.hud.hint_text)
	var apples: int = player.inv.count_of(IDs.I.APPLE)
	await _tap_e()
	ok("угостил яблоком — Мур простил", not g.angry() and player.inv.count_of(IDs.I.APPLE) == apples - 1)
	ok("и идёт домой", await wait_until(func() -> bool:
		return g.state == GiantCat.St.WANDER, 12.0))
	player.invuln = 0.0


func _ninjas_left() -> int:
	var n: int = 0
	for m in get_tree().get_nodes_in_group("cat_mob"):
		if m is NinjaCat and not m.is_queued_for_deletion():
			n += 1
	return n


func _tap_e() -> void:
	hold(KEY_E)
	await wait(0.15)
	release(KEY_E)
	await wait(0.15)


func _note_has(s: String) -> bool:
	for n in UI.hud.notes:
		if String(n.get("text", "")).contains(s):
			return true
	return false
