extends ScenarioBase
## Большой червь (хотелка детей, docs/cats.md «Враги-котики»). Шов ввода.
##  * появляется, когда герой глубже WORM_DEPTH клеток, — в мягкой породе, с предупреждением;
##  * тихого героя дальше WORM_HEAR_NEAR не слышит; шумного (копает) — ползёт к нему;
##  * прогрызает глину (тоннель), а камень и руду — нет;
##  * кусает с замахом на WORM_BITE;
##  * взмах по голове ранит и отгоняет его, а каждый WORM_SNAP_HITS-й — злит (огрызается);
##  * свет ярче WORM_LIGHT_FEAR — уползает;
##  * побеждённый уползает в глубину, оставляет рудный клубок; до рассвета не возвращается;
##  * в настоящей шахте героя (#418) появляется в глиняном пласте или пещере и доползает;
##  * не трясётся на месте: после удара и от света отползает в одну сторону, между укусами
##    ждёт вплотную, без пути упирается в стену и ждёт, без опоры падает к полу;
##  * испугался света — ищет дорогу в обход по темноте; обхода нет — свет его не пускает, и
##    в первую очередь червь появляется там, откуда путь к герою весь в темноте;
##  * плашка HUD говорит, чем спастись (#1516): есть фонарь — светом, нет — бить; фонарь,
##    поставленный по ней правой кнопкой, останавливает укусы — и на самом краю света. О приручении — когда опасность позади.

var _hero_cell: Vector2i = Vector2i.ZERO


func run() -> void:
	Game.mobs_in_scenario = true
	player.hold_buried = true   # тоннели червя — в одну клетку, герой в них стоит нарочно
	# Пока сценарий не позвал червя сам, дикий не приходит: иначе проверка раз в 2 с
	# могла попасть между «герой в глубине» и spawn_worm_near — и червей становилось два
	# (взмах доставался не тому).
	Game._worm_rest_day = Game.day_number
	Game.fish_in_scenario = false
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	await wait(0.3)
	_dig_room()
	await wait(0.3)
	ok("герой глубоко — глубже %d клеток" % Balance.WORM_DEPTH, Game._deep_hero() == player)
	Game._worm_rest_day = -1
	var w: GiantWorm = Game.spawn_worm_near(player, 11) as GiantWorm
	ok("рядом появился Большой червь — в мягкой породе", w != null)
	ok("охотник один — здоровье %d (вдвоём +%d%%)" % [int(Balance.WORM_HP), int(Balance.WORM_PARTY_HP * 100.0)],
			w != null and is_equal_approx(w.hp, Balance.WORM_HP))
	if w == null:
		_cleanup()
		finish()
		return
	ok("земля дрожит — предупреждение с подсказками", note_has("Большой червь"))
	ok("о приручении пока молчит: предупреждение не вытеснено", not note_has("можно приручить"))
	await wait(0.2)
	# Тихий герой: не слышит.
	player.noise = 0.0
	ok("тихого героя издалека не слышит", w._hear() == null,
			"%.0f px" % w.global_position.distance_to(player.global_position))
	ok("камень и руду не грызёт, глину — грызёт", not w._passable(_stone_cell()) and GiantWorm._soft(IDs.T.DIRT)
			and not GiantWorm._soft(IDs.T.STONE) and not GiantWorm._soft(IDs.T.COPPER_ORE))
	# Шумный герой (копает): ползёт к нему и прорывает тоннель.
	var d0: float = w.global_position.distance_to(player.global_position)
	var air0: int = _air_count()
	var hp0: float = player.hp
	var bitten: bool = false
	var t0: float = now()
	while now() - t0 < 16.0:
		player.noise = 46.0
		if player.hp <= hp0 - Balance.WORM_BITE + 0.01:
			bitten = true
			break
		await wait(0.1)
	var d1: float = w.global_position.distance_to(player.global_position)
	ok("на шум копки червь ползёт к герою", d1 < d0 - 100.0, "%.0f → %.0f px" % [d0, d1])
	ok("и прогрызает тоннель в глине", _air_count() > air0, "%d → %d клеток воздуха" % [air0, _air_count()])
	ok("подполз — кусает на %d" % int(Balance.WORM_BITE), bitten, "%.0f → %.0f" % [hp0, player.hp])
	# Между укусами ждёт вплотную: не проскакивает героя туда-сюда.
	var close: Array = await _watch(w, 1.0)
	ok("между укусами не трясётся на герое", int(close[0]) <= 2, "разворотов %d за 1 с" % int(close[0]))
	# Взмах по голове: ранен и пятится.
	player.invuln = 1.0e9
	await wait(0.2)
	var whp: float = w.hp
	aim(w.global_position)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.08)
	release_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.1)
	ok("взмах по голове ранит червя", w.hp < whp, "%.0f → %.0f" % [whp, w.hp])
	ok("и он пятится", w.state == GiantWorm.St.RECOIL)
	# Пятится по-настоящему: отползает от героя, а не дёргается на месте (голова не
	# разворачивается туда-сюда каждый кадр).
	var back0: float = w.global_position.distance_to(player.global_position)
	var shake: Array = await _watch(w, 1.0)
	ok("отполз от героя, а не топчется", w.global_position.distance_to(player.global_position) >= back0 + 20.0,
			"%.0f → %.0f px" % [back0, w.global_position.distance_to(player.global_position)])
	ok("голова не дёргается туда-сюда", int(shake[0]) <= 2, "разворотов %d за 1 с" % int(shake[0]))
	# Свет: уползает.
	await wait(1.8)
	var lc: Vector2i = World.world_to_cell(w.global_position)
	World.set_tile(lc.x, lc.y - 1, IDs.T.LIGHT_CRYSTAL)
	World.set_tile(lc.x + 1, lc.y - 1, IDs.T.LIGHT_CRYSTAL)
	await wait(0.4)
	ok("свет ярче %.1f — червь уползает" % Balance.WORM_LIGHT_FEAR, w.state == GiantWorm.St.RECOIL,
			"свет %.2f, состояние %d" % [World.light_at(lc), w.state])
	ok("и говорит, что боится фонарей", note_has("Фонари его отпугивают"))
	ok("опасность позади — теперь слово о приручении", note_has("можно приручить"))
	# От света уползает, а не стоит под фонарём и трясётся (отзыв: «червь иногда стоит и
	# трясётся»): через пару секунд голова уже в темноте.
	var lamp_at: Vector2 = World.cell_to_world(Vector2i(lc.x, lc.y - 1))
	var lamp0: float = w.global_position.distance_to(lamp_at)
	var lit: Array = await _watch(w, 2.5)
	ok("отползает от фонаря", w.global_position.distance_to(lamp_at) >= lamp0 + 40.0,
			"от фонаря %.0f → %.0f px" % [lamp0, w.global_position.distance_to(lamp_at)])
	ok("и под фонарём не трясётся", int(lit[0]) <= 4, "разворотов %d за 2,5 с" % int(lit[0]))
	var dark: bool = await wait_until(func() -> bool:
		return GiantWorm.scary_light(World.world_to_cell(w.global_position), w.style) <= Balance.WORM_LIGHT_FEAR, 8.0)
	ok("и добирается до темноты", dark, "свет %.2f, от фонаря %.0f px" % [
			GiantWorm.scary_light(World.world_to_cell(w.global_position), w.style), w.global_position.distance_to(lamp_at)])
	World.set_tile(lc.x, lc.y - 1, IDs.T.AIR)
	World.set_tile(lc.x + 1, lc.y - 1, IDs.T.AIR)
	# Побеждён: рудный клубок, уполз; до рассвета не возвращается.
	var items0: int = _items_near(w.global_position)
	var need: int = int(ceil(w.hp / 38.0))
	# Колечки сжаты после удара: второй взмах сразу следом не проходит.
	w._shield_t = 0.0
	w.take_damage(38.0, player.global_position, player)
	var hp_after: float = w.hp
	w.take_damage(38.0, player.global_position, player)
	ok("сразу второй удар не проходит — колечки сжаты %.1f с" % Balance.WORM_HIT_SHIELD, is_equal_approx(w.hp, hp_after),
			"%.0f → %.0f" % [hp_after, w.hp])
	need = int(ceil(w.hp / 38.0))
	var guard: int = 0
	var snapped: bool = false
	while w.alive and guard < 20:
		w._shield_t = 0.0   # взмахи с паузой больше WORM_HIT_SHIELD
		w.take_damage(38.0, player.global_position, player)
		guard += 1
		if w.alive and w._hits_taken == Balance.WORM_SNAP_HITS:
			snapped = w.state == GiantWorm.St.BITE
	ok("каждый %d-й удар злит: огрызается — сразу замах укуса" % Balance.WORM_SNAP_HITS, snapped)
	ok("крепкий: всего %d взмахов (здоровье %d)" % [int(ceil(Balance.WORM_HP / 38.0)), int(Balance.WORM_HP)],
			not w.alive and guard == need, "%d из %d" % [guard, need])
	ok("оставил рудный клубок", _items_near(w.global_position) >= items0 + 3,
			"%d → %d" % [items0, _items_near(w.global_position)])
	# В лямбду — номер объекта, а не сам червь: освобождённый захват движок подменяет
	# на null и пишет в лог ошибку «Lambda capture … was freed».
	var worm_id: int = w.get_instance_id()
	ok("уполз в глубину", await wait_until(func() -> bool: return not is_instance_id_valid(worm_id), 3.0))
	Game._worm_check_t = 0.0
	Game._tick_worm()
	ok("до рассвета не возвращается", Game.worm() == null)
	await _natural_shaft()
	await _stuck_cases()
	await _light_detour()
	await _advice()
	_cleanup()
	finish()


## Настоящая шахта героя сквозь породу края (#418): червь появляется в глиняном пласте
## или пещере и по пути через них доползает до героя, а не упирается в камень.
func _natural_shaft() -> void:
	Game._worm_rest_day = -1
	Game._worm = null
	# Тёмное дно: у фонаря или светящейся руды червь не подползает (боится света).
	# И путь есть, весь в темноте: у дна шахты в кольце, где червь появляется, — глина или пещера,
	# связанная с шахтой. Нет такой — игра ставит червя куда придётся, и он не доползает (сид 2027, #1143).
	var x: int = clampi(World.world_to_cell(World.spawn_point).x - 90, 40, World.W - 40)
	var top: int = World.surface[x]
	var bottom: int = top + Balance.WORM_DEPTH + 9
	for k in 24:
		if _dark_shaft(x, bottom) and _dry_shaft(x, top, bottom) and _shaft_reach(x, top, bottom):
			break
		x = clampi(x - 7, 40, World.W - 40)
		top = World.surface[x]
		bottom = top + Balance.WORM_DEPTH + 9
	for y in range(top - 2, bottom + 1):
		World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x + 1, y, IDs.T.AIR)
	if not World.is_solid_cell(Vector2i(x, bottom + 1)):
		World.set_tile(x, bottom + 1, IDs.T.STONE)
	player.invuln = 1.0e9
	player.global_position = World.cell_to_world(Vector2i(x, bottom))
	player.vel = Vector2.ZERO
	await wait(0.3)
	var w: GiantWorm = Game.spawn_worm_near(player) as GiantWorm
	ok("в настоящей шахте червь появился", w != null)
	if w == null:
		return
	var d0: float = w.global_position.distance_to(player.global_position)
	var came: bool = await wait_until(func() -> bool:
		player.noise = 46.0
		return is_instance_valid(w) and w.global_position.distance_to(player.global_position) < 28.0, 20.0)
	ok("и по глине и пещерам дополз до героя в шахте", came, "%.0f → %.0f px" % [d0,
			w.global_position.distance_to(player.global_position) if is_instance_valid(w) else -1.0])
	if is_instance_valid(w):
		w.queue_free()
	Game._worm = null


## Червь не трясётся, когда ползти некуда (отзыв детей: «стоит и трясётся»).
##  * тоннель в камне с каменной пробкой: пути к шумному герою нет — упирается в пробку
##    мордой к герою и ждёт;
##  * пустая комната, породу вокруг выкопали: не висит в воздухе, а падает на пол.
func _stuck_cases() -> void:
	Game._worm = null
	player.invuln = 1.0e9
	var x0: int = clampi(_hero_cell.x - 70, 40, World.W - 40)
	var y0: int = World.surface[x0] + Balance.WORM_DEPTH + 12
	for x in range(x0 - 13, x0 + 14):
		for y in range(y0 - 4, y0 + 5):
			World.set_tile(x, y, IDs.T.STONE)
	for x in range(x0 - 11, x0 + 12):
		if x != x0:
			World.set_tile(x, y0, IDs.T.AIR)
	player.global_position = World.cell_to_world(Vector2i(x0 + 4, y0))
	player.vel = Vector2.ZERO
	var w: GiantWorm = GiantWorm.create(World.cell_to_world(Vector2i(x0 - 6, y0)), 5)
	World.add_world_node(w)
	var plug: float = World.cell_to_world(Vector2i(x0, y0)).x
	var came: bool = await wait_until(func() -> bool:
		player.noise = 46.0
		return w.global_position.x > plug - 26.0, 8.0)
	await wait(0.8)   # дополз до самой пробки
	var at0: Vector2 = w.global_position
	var flips: Array = await _watch(w, 1.5)
	ok("пути нет: червь упёрся в каменную пробку", came and w.global_position.x < plug,
			"до пробки %.0f px" % (plug - w.global_position.x))
	ok("и ждёт мордой к герою, не трясётся", int(flips[0]) <= 2 and w.dir.x > 0.5
			and w.global_position.distance_to(at0) < 6.0, "разворотов %d, сдвиг %.1f px" % [int(flips[0]),
			w.global_position.distance_to(at0)])
	w.queue_free()
	# Пустая комната 9 × 9: червь посреди воздуха, до стен далеко.
	var x1: int = clampi(x0 - 40, 40, World.W - 40)
	var y1: int = World.surface[x1] + Balance.WORM_DEPTH + 12
	for x in range(x1 - 7, x1 + 8):
		for y in range(y1 - 7, y1 + 8):
			World.set_tile(x, y, IDs.T.STONE if absi(x - x1) > 4 or absi(y - y1) > 4 else IDs.T.AIR)
	player.global_position = World.cell_to_world(Vector2i(x0 + 4, y0))
	player.noise = 0.0
	var w2: GiantWorm = GiantWorm.create(World.cell_to_world(Vector2i(x1, y1)), 6)
	World.add_world_node(w2)
	ok("посреди пустой комнаты ползти некуда", not w2._passable(Vector2i(x1, y1)))
	var air: Array = await _watch(w2, 2.0)
	var c2: Vector2i = World.world_to_cell(w2.global_position)
	ok("не висит и не трясётся в воздухе: упал к полу", c2.y >= y1 + 3 and w2._passable(c2) and int(air[0]) <= 3,
			"клетка %s, пол на %d, разворотов %d" % [str(c2), y1 + 5, int(air[0])])
	w2.queue_free()
	await wait(0.1)


## Светящаяся жила над прямым тоннелем (сид 8080): короткая дорога к герою — через свет. Раньше
## червь пугался, отползал и лез туда же, туда-сюда, пока герой рядом. Теперь обходит по темноте, а
## без обхода свет его не пускает.
func _light_detour() -> void:
	player.invuln = 1.0e9
	var x0: int = clampi(_hero_cell.x - 70, 40, World.W - 40)
	var y0: int = World.surface[x0] + Balance.WORM_DEPTH + 12
	for x in range(x0 - 16, x0 + 17):
		for y in range(y0 - 8, y0 + 12):
			World.set_tile(x, y, IDs.T.STONE)
	# Прямой тоннель, обход четырьмя рядами ниже и жила 3 × 3 над серединой тоннеля.
	clear_cells(Vector2i(x0 - 9, y0), Vector2i(x0 + 9, y0))
	clear_cells(Vector2i(x0 - 4, y0 + 4), Vector2i(x0 + 4, y0 + 4))
	for side in [-4, 4]:
		clear_cells(Vector2i(x0 + side, y0 + 1), Vector2i(x0 + side, y0 + 3))
	for x in range(x0 - 1, x0 + 2):
		for y in range(y0 - 4, y0 - 1):
			World.set_tile(x, y, IDs.T.CRYSTAL_ORE)
	var start := Vector2i(x0 - 9, y0)
	var goal := Vector2i(x0 + 9, y0)
	var st: Dictionary = BiomeStyle.worm(World.biome)
	var script: GDScript = load("res://scripts/entities/giant_worm.gd")
	var lit: float = GiantWorm.scary_light(Vector2i(x0, y0), st)
	var dark: float = GiantWorm.scary_light(Vector2i(x0, y0 + 4), st)
	ok("под светящейся жилой светло, в обходе — темно", lit > Balance.WORM_LIGHT_FEAR and dark <= Balance.WORM_LIGHT_FEAR,
			"%.2f и %.2f" % [lit, dark])
	ok("есть обход — червь может появиться за жилой: путь весь в темноте", Game._worm_reach(goal, st, script).get(start) == true)
	var past: Array = await _past_light(start, goal, 20.0)
	ok("испугался света — обошёл по темноте и дополз до героя", bool(past[0]) and int(past[1]) >= 1,
			"%.1f с, пугался %d раз" % [float(past[2]), int(past[1])])
	# Раньше в прямом тоннеле полз задом наперёд и от света отползал вперёд, в самый свет.
	ok("ползёт головой вперёд", int(past[4]) == 0, "кадров задом наперёд %d" % int(past[4]))
	World.set_tile(x0, y0 + 4, IDs.T.STONE)
	ok("обход завален — появится там, только если темнее места нет", Game._worm_reach(goal, st, script).get(start) == false)
	var held: Array = await _past_light(start, goal, 7.0)
	ok("обхода нет — свет не пускает: червь остаётся за жилой", not bool(held[0]) and int(held[1]) >= 2
			and int(held[3]) < x0, "дальше всего — клетка %d при жиле на %d, пугался %d раз" % [int(held[3]), x0, int(held[1])])


## Червь кусает, а герой копает (#1516, прогон «Снега»: 100 здоровья за 18 с, и ни слова, что делать):
## плашка HUD называет спасение, и оно работает.
func _advice() -> void:
	Game._worm = null
	_dig_room()
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	player.fatigue = 0.0
	var lamps: int = player.inv.count_of(IDs.I.LAMP)
	player.inv.remove_id(IDs.I.LAMP, lamps)
	select_empty_slot()
	aim(player.global_position + Vector2(20.0, -8.0))
	await wait(0.4)
	ok("червя нет — плашка о нём молчит", not UI.hud.hint_text in [HUD.HINT_WORM_LAMP, HUD.HINT_WORM_HIT],
			"«%s»" % UI.hud.hint_text)
	var w: GiantWorm = GiantWorm.create(World.cell_to_world(_hero_cell + Vector2i(-9, 0)), 21)
	World.add_world_node(w)
	var warned: bool = await wait_until(func() -> bool:
		player.noise = 46.0
		return UI.hud.hint_text == HUD.HINT_WORM_HIT, 8.0)
	ok("червь ползёт, фонаря нет — плашка: бей или отойди", warned and player.hp >= Player.MAX_HP,
			"«%s», здоровье %.0f" % [UI.hud.hint_text, player.hp])
	var slot: int = player.inv.selected
	player.inv.slots[slot] = ItemStack.new(IDs.I.LAMP, 1)
	ok("есть фонарь — плашка: светом", await wait_until(func() -> bool:
		player.noise = 46.0
		return UI.hud.hint_text == HUD.HINT_WORM_LAMP, 1.0), "«%s»" % UI.hud.hint_text)
	ok("на телефоне — свои короткие строки", String(UI.hud._touch_hint(HUD.HINT_WORM_LAMP)) == HUD.TOUCH_WORM_LAMP
			and String(UI.hud._touch_hint(HUD.HINT_WORM_HIT)) == HUD.TOUCH_WORM_HIT)
	var bitten: bool = await wait_until(func() -> bool:
		player.noise = 46.0
		return player.hp < Player.MAX_HP, 8.0)
	ok("дополз и укусил", bitten, "здоровье %.0f" % player.hp)
	ok("кусает — плашка всё ещё о черве", await wait_until(func() -> bool:
		return UI.hud.hint_text == HUD.HINT_WORM_LAMP, 1.0), "«%s»" % UI.hud.hint_text)
	# Герой делает, как сказано: фонарь — правой кнопкой в свободную клетку рядом.
	await wait(0.4)   # отлетел от укуса — и встал
	var here: Vector2i = World.world_to_cell(player.global_position)
	var at: Vector2i = here
	for o in [Vector2i(2, 0), Vector2i(-2, 0), Vector2i(1, -2), Vector2i(-1, -2), Vector2i(0, -2)]:
		if player.can_place_at(here + o):
			at = here + o
			break
	aim(World.cell_to_world(at))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("фонарь встал", World.get_tile_v(at) == IDs.T.LIGHT_CRYSTAL, "клетка %s, котик %s" % [at, here])
	await wait(1.5)   # начатый замах ещё может укусить
	var hp0: float = player.hp
	var t0: float = now()
	var said: bool = false
	while now() - t0 < 10.0:
		player.noise = 46.0
		said = said or UI.hud.hint_text in [HUD.HINT_WORM_LAMP, HUD.HINT_WORM_HIT]
		await wait(0.1)
	ok("у фонаря герой шумит 10 с — червь больше не кусает", player.hp >= hp0, "здоровье %.0f → %.0f" % [hp0, player.hp])
	ok("и плашка о нём молчит", not said)
	World.set_tile(at.x, at.y, IDs.T.AIR)
	w.queue_free()
	await _rim()
	if lamps > 0:
		player.inv.add(IDs.I.LAMP, lamps)
	await wait(0.1)


## Котик на самом краю света (фонарь в 6 клетках), червь — в темноте за краем: подползает, но не
## кусает. Раньше дотягивался из темноты: 6 укусов за 16 с, а плашка молчала — котик ведь в свету.
func _rim() -> void:
	_dig_room()
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	var lamp: Vector2i = _hero_cell + Vector2i(6, -1)
	World.set_tile(lamp.x, lamp.y, IDs.T.LIGHT_CRYSTAL)
	await wait(0.3)
	var w: GiantWorm = GiantWorm.create(World.cell_to_world(_hero_cell + Vector2i(-6, 0)), 21)
	World.add_world_node(w)
	ok("котик на краю света, за ним темно",
			GiantWorm.scary_light(_hero_cell, w.style) > Balance.WORM_LIGHT_FEAR
			and GiantWorm.scary_light(_hero_cell + Vector2i(-1, 0), w.style) <= Balance.WORM_LIGHT_FEAR)
	var near: float = INF
	var t0: float = now()
	while now() - t0 < 7.0:
		player.noise = 46.0
		near = minf(near, w.global_position.distance_to(player.global_position))
		await wait(0.05)
	ok("червь подполз вплотную, но из темноты не кусает", near < 32.0 and player.hp >= Player.MAX_HP,
			"ближе всего %.0f px, здоровье %.0f" % [near, player.hp])
	w.queue_free()
	World.set_tile(lamp.x, lamp.y, IDs.T.AIR)


## Новый червь ползёт из клетки from к шумному герою в клетке to, самое большее secs секунд:
## [дополз ли, сколько раз испугался света, за сколько секунд, самая правая клетка головы,
## сколько кадров полз задом наперёд].
func _past_light(from: Vector2i, to: Vector2i, secs: float) -> Array:
	player.global_position = World.cell_to_world(to)
	player.vel = Vector2.ZERO
	var w: GiantWorm = GiantWorm.create(World.cell_to_world(from), 7)
	World.add_world_node(w)
	var scares: int = 0
	var back: int = 0
	var far: int = from.x
	var was: int = w.state
	var came: bool = false
	var t0: float = now()
	while now() - t0 < secs and not came:
		player.noise = 46.0
		var before: Vector2 = w.global_position
		await await_frame()
		if w.state == GiantWorm.St.RECOIL and was != GiantWorm.St.RECOIL:
			scares += 1
		if w.state == GiantWorm.St.HUNT and w.dir.dot((w.global_position - before).normalized()) < -0.5:
			back += 1
		was = w.state
		far = maxi(far, World.world_to_cell(w.global_position).x)
		came = w.global_position.distance_to(player.global_position) < 28.0
	var took: float = now() - t0
	w.queue_free()
	await wait(0.1)
	return [came, scares, took, far, back]


## Доползёт ли червь до героя на дне шахты (x, x + 1): шахту копаем на пробу и смотрим, есть
## ли в кольце появления (Game.WORM_SPAWN_NEAR…WORM_SPAWN_FAR, слышно героя) клетка, откуда путь
## по проходимым червю клеткам ведёт к герою в темноте (Game._worm_reach). Породу кладём обратно.
func _shaft_reach(x: int, top: int, bottom: int) -> bool:
	var kept: Dictionary = {}
	for y in range(top - 2, bottom + 1):
		for dx in 2:
			kept[Vector2i(x + dx, y)] = World.get_tile(x + dx, y)
			World.set_tile(x + dx, y, IDs.T.AIR)
	# Пол под героем — как у настоящей шахты ниже: пещера под ним путь червю не открывает.
	if not World.is_solid_cell(Vector2i(x, bottom + 1)):
		kept[Vector2i(x, bottom + 1)] = World.get_tile(x, bottom + 1)
		World.set_tile(x, bottom + 1, IDs.T.STONE)
	var hc: Vector2i = Vector2i(x, bottom)
	var reach: Dictionary = Game._worm_reach(hc, BiomeStyle.worm(World.biome), load("res://scripts/entities/giant_worm.gd"))
	var found: bool = false
	for c in reach:
		var d: Vector2i = (c as Vector2i) - hc
		if reach[c] and absi(d.x) >= Game.WORM_SPAWN_NEAR and absi(d.x) <= Game.WORM_SPAWN_FAR and absi(d.y) <= Game.WORM_SPAWN_DY + 4 \
				and Vector2(d).length() * float(World.TILE) <= Balance.WORM_HEAR_FAR - 20.0:
			found = true
			break
	for c in kept:
		World.set_tile((c as Vector2i).x, (c as Vector2i).y, int(kept[c]))
	return found


## У шахты (x, x + 1) нет воды по бокам: вскрытая вода стекает в шахту за пару кадров и
## перекрывает червю путь — через воду он не ползёт (сид 2027).
func _dry_shaft(x: int, top: int, bottom: int) -> bool:
	for y in range(top - 2, bottom + 3):
		for dx in range(-2, 4):
			if World.get_tile(x + dx, y) == IDs.T.WATER:
				return false
	return true


## В нижних 8 клетках шахты (x, x + 1) свет не пугает червя.
func _dark_shaft(x: int, bottom: int) -> bool:
	for y in range(bottom - 8, bottom + 1):
		for dx in 2:
			if World.light_at(Vector2i(x + dx, y)) > Balance.WORM_LIGHT_FEAR * 0.5:
				return false
	return true


func _cleanup() -> void:
	for n in get_tree().get_nodes_in_group("cat_mob"):
		n.queue_free()
	Game._worm = null
	Game._worm_rest_day = -1
	Game.mobs_in_scenario = false
	player.invuln = 0.0
	player.hold_buried = false
	clear_input()


## Глиняный пласт глубоко под землёй и в нём комнатка для героя (каменный пол).
func _dig_room() -> void:
	var x0: int = clampi(World.world_to_cell(World.spawn_point).x + 60, 40, World.W - 40)
	var y0: int = World.surface[x0] + Balance.WORM_DEPTH + 10
	for x in range(x0 - 30, x0 + 31):
		for y in range(y0 - 7, y0 + 6):
			World.set_tile(x, y, IDs.T.DIRT)
	for x in range(x0 - 3, x0 + 4):
		for y in range(y0 - 3, y0):
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, y0, IDs.T.STONE)
	_hero_cell = Vector2i(x0, y0 - 1)
	player.global_position = World.cell_to_world(_hero_cell)
	player.vel = Vector2.ZERO


## Следит за червём secs секунд: [сколько раз голова развернулась почти назад].
func _watch(w: GiantWorm, secs: float) -> Array:
	var flips: int = 0
	var last: Vector2 = w.dir
	var t0: float = now()
	while now() - t0 < secs and is_instance_valid(w):
		await await_frame()
		if is_instance_valid(w) and w.dir.dot(last) < -0.5:
			flips += 1
		if is_instance_valid(w):
			last = w.dir
	return [flips]


## Предметов на земле рядом с точкой (рудный клубок).
func _items_near(p: Vector2) -> int:
	var n: int = 0
	for c in scene.get_children():
		if c is ItemEntity and (c as Node2D).global_position.distance_to(p) < 80.0:
			n += 1
	return n


func _stone_cell() -> Vector2i:
	return Vector2i(_hero_cell.x, _hero_cell.y + 1)


func _air_count() -> int:
	var n: int = 0
	for x in range(_hero_cell.x - 30, _hero_cell.x + 31):
		for y in range(_hero_cell.y - 6, _hero_cell.y + 7):
			if World.get_tile(x, y) == IDs.T.AIR:
				n += 1
	return n
