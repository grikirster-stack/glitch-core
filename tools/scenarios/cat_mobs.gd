extends ScenarioBase
## Котики-ниндзя и Большой Мур (хотелка детей, docs/cats.md «Враги-котики»). Шов ввода.
##  * ночью у героя появляется отряд котиков-ниндзя (в дымке), они встают на землю;
##  * ниндзя замахивается (блик) и бросает звёздочку — она ранит героя на SHURIKEN_DMG;
##  * взмах рядом со звёздочкой отбивает её — она летит в бросившего и расколдовывает его;
##  * взмах по ниндзя ранит его, и он «дымовым шагом» уходит в сторону; второй — расколдован;
##  * чары видно и слышно: отряд пришёл — герою говорят, чем расколдовать; у плашки HUD
##    своя строка; первый удар гасит одну искорку чар («Чары треснули»);
##  * ниндзя не злой: заигрался во сне и забыл своё имя (docs/adr/0039-answer-me.md) — об этом говорят
##    приход отряда и «спасибо», на шести языках и целиком в ленте;
##  * телефон: свежий тап куда угодно по миру отбивает звёздочку (и в режиме «строить» —
##    блок при этом не ставится), а палец, который давно держит экран, — нет;
##  * на рассвете отряд исчезает;
##  * Большой Мур живёт на лугу: подсказка «погладить», E — сердечки и +здоровье;
##  * взмах по Муру — «ШШШ!», он идёт за героем медленнее героя и бьёт лапой;
##  * яблоко в руке и E — Мур простил, идёт домой.


func run() -> void:
	Game.mobs_in_scenario = true
	Game.fish_in_scenario = false
	await wait(0.3)
	await _ninjas()
	_forgotten_names()
	await _touch_parry()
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


## Открытая площадка для бросков в обе стороны, включая места появления отряда. Не на улице
## Мурграда: житель рядом перехватывает E, и плашка зовёт «поговорить», а не говорит про
## звёздочку (сид 7777: деревня на траве — в 80 клетках слева от лагеря).
func _ninja_clearing() -> Vector2:
	var x: int = World.beacon_cell.x - 55
	var vc: Vector2i = World.village_cell
	if vc.x >= 0 and absi(x - vc.x) <= World.VILLAGE_HALF + 40:
		x = World.beacon_cell.x + 55
	var row: int = World.surface[x]
	for c in range(x - 26, x + 27):
		World.set_tile(c, row, IDs.T.STONE)
		for y in range(row - 4, row):
			World.set_tile(c, y, IDs.T.AIR)
	return Vector2(World.cell_to_world(Vector2i(x, row)).x, row * World.TILE - Player.SIZE.y * 0.5)


# ------------------------------------------------------------------ НИНДЗЯ

func _ninjas() -> void:
	player.global_position = _ninja_clearing()
	player.vel = Vector2.ZERO
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	Game.time_of_day = Balance.NIGHT_START + 0.02
	await wait(0.2)
	var squad: Array = Game.spawn_ninja_squad(321)
	ok("ночью пришёл отряд котиков-ниндзя", squad.size() >= Balance.NINJA_SQUAD, "%d" % squad.size())
	if squad.is_empty():
		return
	ok("герою сказали, чем расколдовать: нажать на летящую звёздочку", note_has("Нажми на летящую звёздочку")
			and note_has("клана %s" % String(BiomeStyle.ninja(World.biome)["clan"])))
	ok("ниндзя встали на землю рядом с героем", await wait_until(func() -> bool:
		for n in squad:
			if not is_instance_valid(n) or not n.on_ground:
				return false
		return true, 3.0))
	# Плашка HUD: рядом заколдованный котик, рука пуста, цели E нет — чем его расколдовать.
	select_empty_slot()
	aim(player.global_position + Vector2(0.0, -60.0))
	ok("плашка HUD говорит, как расколдовать ниндзя", await wait_until(func() -> bool:
		return UI.hud.hint_text == HUD.HINT_NINJA, 3.0), "«%s»" % UI.hud.hint_text)
	ok("на телефоне — своя короткая строка про тап", String(UI.hud._touch_hint(HUD.HINT_NINJA)) == HUD.TOUCH_NINJA
			and HUD.TOUCH_NINJA.to_lower().contains("тап"))
	clear_input()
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
	# Отбить: ждём звёздочку у героя и машем.
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	var freed0: int = Game.ninjas_freed
	var deflected: bool = false
	var t0: float = now()
	while now() - t0 < 14.0 and not deflected:
		for s in get_tree().get_nodes_in_group("shuriken"):
			var sh: Shuriken = s as Shuriken
			if sh != null and not sh.reflected and sh.stuck <= 0.0 \
					and sh.global_position.distance_to(player.global_position) < 24.0:
				aim(sh.global_position)
				press_mouse(MOUSE_BUTTON_LEFT)
				await wait(0.05)
				release_mouse(MOUSE_BUTTON_LEFT)
				deflected = sh.reflected
				break
		await wait(0.02)
	ok("взмах отбил звёздочку", deflected)
	ok("отражённая звёздочка расколдовала ниндзя", await wait_until(func() -> bool:
		return Game.ninjas_freed > freed0, 4.0), "%d" % (Game.ninjas_freed - freed0))
	ok("расколдованный котик говорит «Мяу, спасибо!»", note_has("Мяу, спасибо"))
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
		target._update_flags()
		ok("чары треснули: осталась одна искорка (клиенту — флагом), герою сказали — нужен ещё удар",
				target.cracked() and (target.flags & NinjaCat.F_CRACKED) != 0 and note_has("Чары треснули"))
		ok("раненый ниндзя ушёл дымовым шагом", target.global_position.distance_to(was) > 60.0,
				"%.0f px" % target.global_position.distance_to(was))
		target.take_damage(38.0, target.global_position, player)
		ok("второй удар — расколдован", not target.alive and target.state == NinjaCat.St.FREED)
		target._update_flags()
		ok("свободного рабочего места нет — котик не нанят и убегает", target.hired < 0
				and (target.flags & NinjaCat.F_HIRED) == 0)
		target.set_physics_process(true)
	# Рассвет: отряд уходит.
	Game.time_of_day = 0.3
	ok("на рассвете ниндзя ушли в дым", await wait_until(func() -> bool:
		return _ninjas_left() == 0, 4.0), "%d" % _ninjas_left())
	clear_input()


## Кто такие ниндзя в истории: котики, которые забыли свои имена. Слова берём из ленты — такими их
## читает герой, — и на каждом языке.
func _forgotten_names() -> void:
	player.global_position = _ninja_clearing()
	player.vel = Vector2.ZERO
	var language: String = Tr.language()
	var told: Dictionary = {}
	var bad: PackedStringArray = []
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		UI.hud.clear_notes()
		var squad: Array = Game.spawn_ninja_squad(321)
		var came: Array = note_texts()
		UI.hud.clear_notes()
		if not squad.is_empty():
			(squad[0] as NinjaCat)._free_cat(player)
		var thanks: Array = note_texts()
		for n in squad:
			n.queue_free()
		told[lang] = [" ".join(PackedStringArray(came)), " ".join(PackedStringArray(thanks))]
		if came.is_empty() or thanks.is_empty():
			bad.append("%s: лента молчит" % lang)
		# Длинное лента делит по предложениям (HUD.note_parts) — влезать должно каждое.
		for line: String in came + thanks:
			for sentence in HUD.sentences(line):
				if not fits_feed(sentence) or (lang != "ru" and has_cyrillic(sentence)):
					bad.append("%s: %s" % [lang, sentence])
	Tr.set_language(language, false)
	UI.hud.clear_notes()
	var words: Array = told.get("ru", ["", ""])
	ok("пришли — забыли свои имена, расколдовали — котик своё вспомнил", String(words[0]).contains("забыли свои имена")
			and String(words[1]).contains("вспомнил своё имя"), str(words))
	ok("эти слова переведены и влезают в ленту на шести языках", bad.is_empty(), " | ".join(bad))


# ------------------------------------------------------------------ ТЕЛЕФОН: ОТБИТЬ ЗВЁЗДОЧКУ

## Отбить звёздочку — главный способ расколдовать котика, а пальцем в летящую не попасть.
## Раньше тап становился взмахом, только если попадал в копаемую клетку или врага.
func _touch_parry() -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	ok("сенсорное управление есть", tc != null)
	if tc == null:
		return
	for g in ["cat_mob", "shuriken"]:
		for n in get_tree().get_nodes_in_group(g):
			n.queue_free()
	player.global_position = _ninja_clearing()
	player.vel = Vector2.ZERO
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	Game.time_of_day = Balance.NIGHT_START + 0.02
	clear_input()
	select_empty_slot()
	tc.set_enabled(true)
	tc.build_mode = false
	_settle_camera()
	await wait(0.3)
	var near: NinjaCat = _ninja(140.0)
	ok("плашка телефона рядом с ниндзя — про тап по звёздочке", await wait_until(func() -> bool:
		return UI.hud._plate_text() == HUD.TOUCH_NINJA, 3.0), "«%s»" % UI.hud._plate_text())
	near.queue_free()
	await wait(0.1)

	# 1. Тап в воздух, в стороне от звёздочки: ни клетки, ни врага под пальцем нет.
	var ninja: NinjaCat = _ninja(150.0)
	var air: Vector2 = _air_point(tc)
	ok("нашлась точка в воздухе у героя: под пальцем ни клетки, ни врага, ни дерева", air.is_finite())
	if not air.is_finite():
		ninja.queue_free()
		tc.set_enabled(false)
		return
	var freed0: int = Game.ninjas_freed
	var star: Shuriken = _star(ninja, 72.0)
	ok("звёздочка далеко от пальца: раньше такой тап ничего не делал",
			tc.dig_target(player, air, true).is_empty() and air.distance_to(star.global_position) > 80.0)
	ok("звёздочка в досягаемости — тап возьмёт её", tc.star_target(player, air).is_finite())
	await _tap(1, _screen(air))
	ok("тап в воздух отбил звёздочку — котик расколдован", await wait_until(func() -> bool:
		return Game.ninjas_freed > freed0, 3.0), "%d" % (Game.ninjas_freed - freed0))
	ok("герой при этом цел", player.hp >= Player.MAX_HP - 0.01, "%.0f" % player.hp)
	ninja.queue_free()
	await wait(0.2)

	# 2. Режим «строить» с блоком в лапе: тап отбивает звёздочку и блок не ставит.
	player.inv.add(IDs.I.STONE, 3)
	player.inv.selected = slot_of(IDs.I.STONE)
	tc.build_mode = true
	var spot: Vector2i = World.world_to_cell(player.global_position) + Vector2i(-2, 0)
	ok("в режиме «строить» под пальцем — свободная клетка для блока",
			not tc.place_target(player, World.cell_to_world(spot)).is_empty(), str(spot))
	ninja = _ninja(150.0)
	freed0 = Game.ninjas_freed
	star = _star(ninja, 72.0)
	var stones: int = player.inv.count_of(IDs.I.STONE)
	await _tap(2, _screen(World.cell_to_world(spot)))
	ok("тап в режиме «строить» тоже отбил звёздочку", await wait_until(func() -> bool:
		return Game.ninjas_freed > freed0, 3.0), "%d" % (Game.ninjas_freed - freed0))
	ok("и блок под пальцем не поставил", World.get_tile_v(spot) == IDs.T.AIR
			and player.inv.count_of(IDs.I.STONE) == stones, "камней %d" % player.inv.count_of(IDs.I.STONE))
	ninja.queue_free()
	tc.build_mode = false
	select_empty_slot()
	await wait(0.2)

	# 3. Палец давно лежит на экране и ни во что не целится: звёздочку сам не отбивает.
	ninja = _ninja(150.0)
	freed0 = Game.ninjas_freed
	touch_event(3, _screen(air), true)
	await wait(float(TouchControls.STAR_TAP_FRAMES) / 60.0 + 0.3)
	star = _star(ninja, 72.0)
	# Звёздочка исчезнет сама — в замыкание идёт её номер, не узел.
	var sid: int = star.get_instance_id()
	var gone: bool = await wait_until(func() -> bool:
		return not is_instance_id_valid(sid) or (instance_from_id(sid) as Shuriken).reflected, 2.0)
	ok("палец, который давно держит экран, звёздочку не отбивает — она ранит героя", gone
			and Game.ninjas_freed == freed0 and player.hp < Player.MAX_HP, "%.0f" % player.hp)
	touch_event(3, _screen(air), false)
	await wait(0.1)
	ninja.queue_free()
	for s in get_tree().get_nodes_in_group("shuriken"):
		s.queue_free()
	tc.set_enabled(false)
	clear_input()
	player.hp = Player.MAX_HP


## Заколдованный ниндзя в dx px от героя, на месте (бросает сценарий сам).
func _ninja(dx: float) -> NinjaCat:
	var n: NinjaCat = NinjaCat.create(player.global_position + Vector2(dx, 0.0), 7)
	World.add_world_node(n)
	n.set_physics_process(false)
	return n


## Точка в воздухе слева от героя, где под пальцем нет ни копаемой клетки, ни врага, ни
## дерева (Vector2.INF — не нашлась): тап туда раньше не делал ничего.
func _air_point(tc: TouchControls) -> Vector2:
	for off in [Vector2(-40, -30), Vector2(-56, -30), Vector2(-24, -44), Vector2(-72, -24), Vector2(-8, -46),
			Vector2(-88, -8)]:
		var p: Vector2 = player.global_position + off
		if World.plant_at(p) == null and tc.dig_target(player, p, true).is_empty():
			return p
	return Vector2.INF


## Звёздочка ниндзя, уже летящая в героя с расстояния dist px.
func _star(ninja: NinjaCat, dist: float) -> Shuriken:
	var from: Vector2 = player.global_position + Vector2(dist, -2.0)
	var s: Shuriken = Shuriken.create(from, (player.global_position - from).normalized() * Balance.SHURIKEN_SPEED, ninja)
	World.add_world_node(s)
	s.global_position = from
	return s


func _screen(world: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform() * world


func _settle_camera() -> void:
	if player.camera == null:
		return
	player.camera.reset_smoothing()
	player.camera.global_position = player.global_position
	player.camera.force_update_scroll()


func _tap(index: int, pos: Vector2) -> void:
	touch_event(index, pos, true)
	await get_tree().physics_frame
	touch_event(index, pos, false)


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
	player.global_position = _beside(g, 30.0)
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
	clear_plants(g.global_position)
	aim(g.global_position)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.08)
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.1)
	ok("взмах обидел Мура — «ШШШ!»", g.angry() and g.offender == player)
	ok("обидчику — предупреждение и подсказка угостить", note_has("обиделся"))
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
	player.global_position = _beside(g, 26.0)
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
	# Дорога своя у каждого сида: через уступ Мур пробивается лапой, и двенадцати секунд ему не всегда хватает.
	ok("и идёт домой", await wait_until(func() -> bool:
		return g.state == GiantCat.St.WANDER, 30.0))
	player.invuln = 0.0


## Место героя в dx px от Мура — на той стороне, где луг вровень с его лапами. С уступа
## котик падает, и до Мура уже не дотянуться E (сид 9001: слева от дома Мура луг на две
## клетки ниже — герой оказывался в 52 px от Мура при досягаемости 44).
func _beside(g: GiantCat, dx: float) -> Vector2:
	var feet: int = roundi((g.global_position.y + g.size.y * 0.5) / float(World.TILE))
	var gap: Array = []
	for side in [-1.0, 1.0]:
		var cx: int = World.world_to_cell(g.global_position + Vector2(side * dx, 0.0)).x
		gap.append(absi(World.surface[cx] - feet))
	var side: float = 1.0 if int(gap[1]) < int(gap[0]) else -1.0
	return g.global_position + Vector2(side * dx, 10.0)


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
