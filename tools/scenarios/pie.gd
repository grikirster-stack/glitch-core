extends ScenarioBase
## Пирог своими лапами (docs/cats.md). Дети: «чтоб можно было испечь пирог: надо из чего-то
## сделать муку, раздобыть яйцо, ну и как-то испечь пирог». Владелец: «у нас же есть Пух и
## Пых — они типа рептилии и в теории могут нести яйца».
##  * мир: колоски и гнёзда пыхтунов есть в каждом краю, первые — недалеко от лагеря, в списке
##    растений они после всех прежних; мир старше пирога получает их только на свободном месте;
##    срезали почти все колоски — рассвет сажает новые;
##  * колоски: E срезает все колосья в рюкзак, они отрастают; ЛКМ — под корень; колосок
##    сажается и вырастает; три колоска лапками — мука;
##  * гнездо: E берёт яйца, пыхтуны несут новые; гнездо не рубят; яйцо — ещё и еда; у гнезда
##    сидит сторож-пыхтун: вылезает, когда герой поодаль, ныряет, когда герой рядом и ночью;
##    у спрятанного съёмкой гнезда сторожа нет, в сценариях он сам не приходит;
##  * печка: рецепт открывается с первым колоском; E закладывает из рюкзака припасы на один
##    пирог, без чего-то — ничего не берёт и говорит, чего не хватает; пирог печётся
##    OVEN_BAKE_TIME секунд и падает у печки, а с сундуком рядом — ложится в него; запас — на
##    OVEN_SETS пирогов; припасы возит тележка; сняли печку — всё падает на землю; в Снегу в
##    пирог идёт шишка; сохранение и запись сети читаются обратно;
##  * пекарня Города печёт по тому же рецепту; пирог у прилавка — товар «с полки».

## Площадка в небе: каменный пол в ряду P от клетки bx.
const P: int = 30
const TILE: float = 16.0
const W: int = 16

var bx: int = 0
var top: float = float(P) * TILE


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_data()
	await _world()
	await _wheat()
	await _nest()
	await _sitter()
	_build()
	await _oven()
	await _oven_stock()
	_oven_save_net()
	_trade()
	await _biomes()
	clear_input()
	finish()


# ------------------------------------------------------------------ ДАННЫЕ

func _data() -> void:
	ok("колосок, мука, яйцо и печка — предметы: печка ставится, яйцо — еда, колосок — семечко",
			DB.item_place(IDs.I.OVEN) == "machine:Oven" and DB.item_food(IDs.I.EGG) > 0.0
			and World.seed_kind(IDs.I.WHEAT) == "wheat" and World.seed_kind(IDs.I.EGG) == ""
			and DB.item_place(IDs.I.FLOUR) == "" and DB.item_food(IDs.I.FLOUR) <= 0.0)
	var flour: Dictionary = DB.find_recipe_for(IDs.I.FLOUR)
	var oven: Dictionary = DB.find_recipe_for(IDs.I.OVEN)
	ok("мука — %d колоска лапками; печка — глина и камень" % Balance.FLOUR_WHEAT, not flour.is_empty()
			and int(flour["in"].get(IDs.I.WHEAT, 0)) == Balance.FLOUR_WHEAT and flour["in"].size() == 1
			and int(flour["amount"]) == 1 and not oven.is_empty() and int(oven["in"].get(IDs.I.CLAY, 0)) > 0
			and int(oven["in"].get(IDs.I.STONE, 0)) > 0)
	ok("рецепты муки и печки закрыты, пока в рюкзаке не побывал колосок", not DB.recipe_unlocked(flour, player)
			and not DB.recipe_unlocked(oven, player))
	ok("на пирог идут мука, яйцо, вишни и уголь: «%s»" % Oven.needs_text(), Oven.recipe().size() == 4
			and Oven.needs_text() == "мука, яйцо, вишня × %d и уголь" % Balance.PIE_CHERRIES
			and Oven.fruits() == [IDs.I.CHERRY], Oven.needs_text())
	var noted: bool = true
	for id in [IDs.I.WHEAT, IDs.I.FLOUR, IDs.I.EGG, IDs.I.OVEN]:
		noted = noted and ItemNotes.about(int(id)) != ""
	ok("у новых предметов есть описания; у печки — шаги «как пользоваться», у колоска и яйца — «где взять»", noted
			and ItemNotes.howto(IDs.I.OVEN).size() >= 3 and ItemNotes.how_to_get(IDs.I.WHEAT).contains("колоски")
			and ItemNotes.how_to_get(IDs.I.EGG).contains("пыхтунов") and ItemNotes.how_to_get(IDs.I.PIE).contains("печке"),
			ItemNotes.how_to_get(IDs.I.EGG))
	ok("пирог дороже прежнего, но остаётся едой: сытнее яйца и всех плодов", DB.item_food(IDs.I.PIE) > DB.item_food(IDs.I.EGG) * 4.0
			and Balance.PIE_FLOUR >= 1 and Balance.PIE_EGGS >= 1 and Balance.PIE_CHERRIES >= 1 and Balance.PIE_COAL >= 1)


# ------------------------------------------------------------------ МИР

func _plants_of(kind: String) -> Array:
	var out: Array = []
	for p in World.plants:
		if is_instance_valid(p) and String(p.kind) == kind and float(p.born) < 0.0 and bool(p.alive):
			out.append(p)
	return out


## Перепись колосков и гнёзд этого мира: сколько, сколько у лагеря, все ли стоят на траве под
## открытым небом и после прежних растений. Деревья, досаженные позже (World._fill_trees,
## #925, флаг late), — не прежние: они встают в конец списка, как и колоски, и на части сидов
## идут за ними (так в мире и задумано: номера прежних растений не съезжают).
func _census(kind: String) -> Dictionary:
	var mid: int = World.W / 2
	var near: int = 0
	var bad: Array = []
	var first: int = 1 << 30
	var last_old: int = -1
	for i in World.plants.size():
		var k: String = String(World.plants[i].kind)
		if k == kind:
			first = mini(first, i)
		elif not Plant.LATE_KINDS.has(k) and not bool(World.plants[i].late):
			last_old = i
	var all: Array = _plants_of(kind)
	for p in all:
		var c: Vector2i = World.world_to_cell(p.global_position)
		# У лагеря — в полосе near или, где в ней нет места, сразу за ней (World.PIE_PLANT_FAR).
		if absi(c.x - mid) <= int(World.PIE_PLANTS[kind]["near"].y) + World.PIE_PLANT_FAR:
			near += 1
		if World.get_tile(c.x, c.y) != IDs.T.GRASS or World.get_tile(c.x, c.y - 1) != IDs.T.AIR \
				or World.get_tile(c.x, c.y - 2) != IDs.T.AIR or absi(c.x - mid) <= 26:
			bad.append(c)
	return {"n": all.size(), "near": near, "bad": bad, "after": first > last_old}


func _world() -> void:
	for kind in ["wheat", "nest"]:
		var c: Dictionary = _census(kind)
		var want: int = int(World.PIE_PLANTS[kind]["count"])
		ok("%s: в мире %d, у лагеря есть, стоят на траве под открытым небом" % [String(Plant.info(kind)["name"]), want],
				int(c["n"]) == want and int(c["near"]) >= 1 and (c["bad"] as Array).is_empty(),
				"всего %d, у лагеря %d, не на месте %s" % [int(c["n"]), int(c["near"]), str(c["bad"])])
		ok("%s — в списке растений после всех прежних: номера не съехали" % String(Plant.info(kind)["name"]), bool(c["after"]))
	# Мир старше пирога: колосков и гнёзд в файле нет — встают только на свободном месте.
	var wheat: Array = _plants_of("wheat")
	var nests: Array = _plants_of("nest")
	if wheat.size() < 3 or nests.size() < 2:
		ok("для проверки старого мира нужны колоски и гнёзда", false)
		return
	var specs: Array = []
	for s in World.plant_specs():
		if not ["wheat", "nest"].has(String(s[0])):
			specs.append(s)
	var built: Array = [wheat[0], nests[0]]
	for p in built:
		var c2: Vector2i = World.world_to_cell(p.global_position)
		World.set_tile(c2.x, c2.y - 1, IDs.T.STONE)
	World.apply_plant_specs(specs)
	var rest: bool = true
	for p in wheat + nests:
		if not built.has(p):
			rest = rest and bool(p.alive)
	ok("мир старше пирога: на застроенном месте колоски и гнездо не встают, остальные стоят",
			not wheat[0].alive and not nests[0].alive and rest)
	for p in built:
		var c3: Vector2i = World.world_to_cell(p.global_position)
		World.set_tile(c3.x, c3.y - 1, IDs.T.AIR)
		p.alive = true
	await wait(0.1)


# ------------------------------------------------------------------ КОЛОСКИ

## Поставить героя у растения и навести курсор на него.
func _come_to(p: Plant, dx: float = -14.0) -> void:
	release_all()
	player.global_position = p.global_position + Vector2(dx, -12.0)
	player.vel = Vector2.ZERO
	select_empty_slot()
	aim(p.reach_point())
	await wait(0.35)


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.25)


func _wheat() -> void:
	var all: Array = _plants_of("wheat")
	if all.size() < 3:
		ok("для проверки колосков нужны три куртинки", false, str(all.size()))
		return
	var a: Plant = all[0]
	var b: Plant = all[1]
	var most: int = int(Plant.info("wheat")["max"])
	_pack({})
	ok("на новых колосках все колосья налились", Game.flora_at(a.index) == most and a.grown() and Plant.picks_all("wheat")
			and not Plant.is_fixed("wheat"))
	UI.hud.clear_notes()
	await _come_to(a)
	var tg: Dictionary = player.interact_target()
	ok("подсказка у колосков: E — срезать, ЛКМ — срубить", String(tg.get("kind", "")) == "plant"
			and UI.hud.hint_text == "[E] — срезать колоски · ЛКМ — срубить", "«%s»" % UI.hud.hint_text)
	var w0: int = player.inv.count_of(IDs.I.WHEAT)
	await _press_e()
	ok("E у колосков — все колосья сразу в рюкзаке", player.inv.count_of(IDs.I.WHEAT) == w0 + most
			and Game.flora_at(a.index) == 0 and note_has("Собрано: колосок × %d" % most) and note_has("выйдет мука"),
			"колосков %d, осталось %d" % [player.inv.count_of(IDs.I.WHEAT), Game.flora_at(a.index)])
	# Колоски легли в лапу — подсказка зовёт их посадить; с пустой лапой видно, что тут зреет.
	await wait(0.2)
	var in_paw: String = UI.hud.hint_text
	select_empty_slot()
	await wait(0.2)
	ok("срезанные колоски: в лапе колосок — «посадить», с пустой лапой — «ещё зреют»", in_paw == HUD.HINT_PLANT
			and Tr.shown(Game.plant_pick(player, a.index)) == "Колоски: колоски ещё зреют"
			and UI.hud.hint_text == "Колоски: колоски ещё зреют · ЛКМ — срубить", "«%s», «%s»" % [in_paw, UI.hud.hint_text])
	Game._tick_flora(float(Plant.info("wheat")["regrow"]) + 1.0)
	ok("колос отрастает", Game.flora_at(a.index) == 1)
	for k in 2:
		Game._tick_flora(float(Plant.info("wheat")["regrow"]) + 1.0)
	var got: Array = Game.plant_take(a.index)
	ok("работник корзины срезает все колосья разом", int(got[0]) == IDs.I.WHEAT and int(got[1]) == most
			and Game.flora_at(a.index) == 0, str(got))
	# Мука: колосок в рюкзаке открыл рецепты муки и печки.
	var rec: Dictionary = DB.find_recipe_for(IDs.I.FLOUR)
	ok("колосок в рюкзаке — открылись рецепты муки и печки", DB.recipe_unlocked(rec, player)
			and DB.recipe_unlocked(DB.find_recipe_for(IDs.I.OVEN), player)
			and String(InvOps.craft_check(player, rec)["code"]) == "ok")
	InvOps.do_craft(player, rec, null)
	ok("%d колоска лапками — мука" % Balance.FLOUR_WHEAT, player.inv.count_of(IDs.I.FLOUR) == 1
			and player.inv.count_of(IDs.I.WHEAT) == w0 + most - Balance.FLOUR_WHEAT)
	ok("мастер у верстака мелет муку по образцу", not WorkBench.recipe_for(IDs.I.FLOUR, null).is_empty())
	# Срезать под корень: колоски падают предметами (семечко и урожай — одно и то же).
	var before: int = player.inv.count_of(IDs.I.WHEAT)
	await _come_to(b)
	var said: String = Tr.shown(Game.chop_plant(player, b.index))
	var picked: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.WHEAT) >= before + most + 1, 4.0)
	ok("срезал под корень — колоски в рюкзаке, куртинки нет", picked and not b.alive and said.contains("срезаны под корень")
			and not said.contains("Срублено"), "«%s», колосков %d → %d" % [said, before, player.inv.count_of(IDs.I.WHEAT)])
	# Посадить: ПКМ колоском по траве — росток, через время — колоски.
	var spot: Vector2i = World.world_to_cell(b.global_position) + Vector2i(0, -1)
	var n0: int = World.plants.size()
	UI.hud.clear_notes()
	player.global_position = b.global_position + Vector2(-24.0, -12.0)
	player.vel = Vector2.ZERO
	player.inv.selected = slot_of(IDs.I.WHEAT)
	aim(World.cell_to_world(spot))
	await wait(0.3)
	ok("с колоском в лапе подсказка — посадить", UI.hud.hint_text == HUD.HINT_PLANT, "«%s»" % UI.hud.hint_text)
	var seeds0: int = player.inv.count_of(IDs.I.WHEAT)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	ok("ПКМ колоском по траве — посажено: росток колосков", World.plants.size() == n0 + 1
			and player.inv.count_of(IDs.I.WHEAT) == seeds0 - 1 and note_has("вырастут колоски"),
			"растений %d → %d" % [n0, World.plants.size()])
	if World.plants.size() == n0 + 1:
		var young: Plant = World.plants[n0]
		ok("росток растёт, колосьев ещё нет", String(young.kind) == "wheat" and not young.grown()
				and Game.flora_at(young.index) == 0)
		Game.game_time += float(Plant.info("wheat")["grow"]) + 1.0
		for k in most:
			Game._tick_flora(float(Plant.info("wheat")["regrow"]) + 1.0)
		ok("вырос — и колосья налились", young.grown() and Game.flora_at(young.index) == most,
				"колосьев %d" % Game.flora_at(young.index))
	# Срезали почти все — рассвет сажает новые (вдали от героя), пока куртинок мало.
	var alive: Array = []
	for p in World.plants:
		if is_instance_valid(p) and String(p.kind) == "wheat" and bool(p.alive):
			alive.append(p)
	ok("пока колосков хватает, рассвет новых не сажает", alive.size() >= World.WHEAT_KEEP and World.regrow_wheat(3) == 0)
	var felled: Array = []
	while alive.size() > World.WHEAT_KEEP - 1:
		var gone: Plant = alive.pop_back()
		gone.alive = false
		felled.append(gone)
	var size0: int = World.plants.size()
	var grew: int = World.regrow_wheat(3)
	var sprout: Plant = World.plants[World.plants.size() - 1]
	ok("колосков осталось мало — рассвет посадил куртинку вдали от героя", grew == 1 and World.plants.size() == size0 + 1
			and String(sprout.kind) == "wheat" and float(sprout.born) >= 0.0
			and absf(sprout.global_position.x - player.global_position.x) >= float(Balance.TREE_REGROW_HERO_GAP) * TILE,
			"посажено %d" % grew)
	for p in felled:
		p.alive = true


# ------------------------------------------------------------------ ГНЕЗДО

func _nest() -> void:
	var all: Array = _plants_of("nest")
	if all.is_empty():
		ok("для проверки нужно гнездо пыхтунов", false)
		return
	var n: Plant = all[0]
	var most: int = int(Plant.info("nest")["max"])
	_pack({})
	ok("в новом гнезде лежат яйца", Game.flora_at(n.index) == most and n.grown() and Plant.is_fixed("nest"))
	UI.hud.clear_notes()
	await _come_to(n)
	ok("подсказка у гнезда: E — взять яйца, про «срубить» ни слова", UI.hud.hint_text == "[E] — взять яйца",
			"«%s»" % UI.hud.hint_text)
	var e0: int = player.inv.count_of(IDs.I.EGG)
	await _press_e()
	ok("E у гнезда — яйца в рюкзаке", player.inv.count_of(IDs.I.EGG) == e0 + most and Game.flora_at(n.index) == 0
			and note_has("Собрано: яйцо × %d" % most) and note_has("выйдет пирог"), "яиц %d" % player.inv.count_of(IDs.I.EGG))
	select_empty_slot()
	await wait(0.3)
	ok("пустое гнездо: пыхтуны ещё не снесли яйцо", Tr.shown(Game.plant_pick(player, n.index)).contains("ещё не снесли")
			and UI.hud.hint_text == "Гнездо пыхтунов: пыхтуны ещё не снесли яйцо", "«%s»" % UI.hud.hint_text)
	Game._tick_flora(float(Plant.info("nest")["regrow"]) + 1.0)
	ok("пыхтуны несут новое яйцо", Game.flora_at(n.index) == 1)
	var said: String = Tr.shown(Game.chop_plant(player, n.index))
	ok("гнездо не рубят: ни ЛКМ, ни срубить — яйцо на месте", n.alive and said.contains("не трогают")
			and Game.flora_at(n.index) == 1, "«%s»" % said)
	ok("яйцо не сажают", Game.plant_seed(player, IDs.I.EGG, World.world_to_cell(n.global_position) + Vector2i(4, -1)) != "")
	# Яйцо — ещё и еда: ПКМ с яйцом в лапе лечит.
	player.hp = 50.0
	player.inv.selected = slot_of(IDs.I.EGG)
	aim(player.global_position + Vector2(60.0, -40.0))
	await wait(0.1)
	var eggs: int = player.inv.count_of(IDs.I.EGG)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	ok("ПКМ с яйцом в лапе — съел: здоровье +%d" % int(DB.item_food(IDs.I.EGG)), player.inv.count_of(IDs.I.EGG) == eggs - 1
			and is_equal_approx(player.hp, 50.0 + DB.item_food(IDs.I.EGG)), "здоровье %.0f" % player.hp)
	player.hp = player.max_hp()


## Клетки вокруг гнезда в клетке c: на две клетки в стороны и вверх, клетка под ним.
func _cells_around(c: Vector2i) -> Array:
	var out: Array = []
	for dy in range(-2, 1):
		for dx in range(-2, 3):
			out.append(World.get_tile(c.x + dx, c.y + dy))
	return out


## Сторож-пыхтун у гнезда: только рисунок (StrangeFolk), считается от точки героя.
func _sitter() -> void:
	var folk: StrangeFolk = StrangeFolk.live
	var all: Array = _plants_of("nest")
	if folk == null or all.is_empty():
		ok("для проверки сторожа нужны узел существ и гнездо", false)
		return
	# Гнездо, рядом с которым пыхтуну есть где сесть.
	var n: Plant = null
	for p in all:
		if folk._sitter_side(p.global_position, int(p.index)) != 0.0:
			n = p
			break
	ok("у гнезда есть ровное место для сторожа", n != null)
	if n == null:
		return
	var at: Vector2 = n.global_position
	# Клетки вокруг гнезда — до сторожа: рядом бывает кочка или ствол (сид 8888), сравниваем с ними.
	var around: Array = _cells_around(World.world_to_cell(at))
	Game.time_of_day = 0.3
	folk.tick_sitters(at + Vector2(-140.0, -12.0))
	var b = folk.sitter(int(n.index))
	ok("герой поодаль — у гнезда вылезает сторож-пыхтун и смотрит на кладку", b != null and float(b.out_to) == 1.0
			and StrangeFolk.PUFFERS.has(String(b.kind)) and is_equal_approx(absf(b.pos.x - at.x), StrangeFolk.NEST_SIDE)
			and is_equal_approx(b.pos.y, at.y) and b.look.distance_to(at) < 12.0 and not bool(b.ambient))
	folk.tick_sitters(at + Vector2(-30.0, -12.0))
	ok("герой подошёл — сторож ныряет в землю", b != null and float(b.out_to) == 0.0 and folk.sitter(int(n.index)) == b)
	folk.tick_sitters(at + Vector2(-140.0, -12.0))
	ok("отошёл — вылезает снова", b != null and float(b.out_to) == 1.0)
	Game.time_of_day = 0.85
	folk.tick_sitters(at + Vector2(-140.0, -12.0))
	ok("ночью сторож спит под землёй", b != null and Game.is_night() and float(b.out_to) == 0.0)
	Game.time_of_day = 0.3
	folk.tick_sitters(at + Vector2(-(StrangeFolk.NEST_VIEW + 200.0), 0.0))
	ok("гнездо ушло из вида — сторожа нет", folk.sitter(int(n.index)) == null)
	# Съёмка прячет растения в кадре (llm_play, setup "hide"): у спрятанного гнезда сторожа нет.
	n.visible = false
	folk.tick_sitters(at + Vector2(-140.0, -12.0))
	var hidden_ok: bool = folk.sitter(int(n.index)) == null
	n.visible = true
	folk.tick_sitters(at + Vector2(-140.0, -12.0))
	ok("у спрятанного гнезда сторожа нет, показали — вернулся", hidden_ok and folk.sitter(int(n.index)) != null)
	# Сам по себе сторож в сценариях не появляется (как и наблюдатели): его зовёт проверка.
	folk.drop_sitters()
	await wait(0.3)
	ok("в сценариях сторожа сами не приходят", TestEnv.active() and folk.sitter(int(n.index)) == null)
	# Сторож ничего не меняет в мире и в сети не ездит: клетки вокруг гнезда те же.
	var now_cells: Array = _cells_around(World.world_to_cell(at))
	ok("сторож клеток мира не меняет", now_cells == around, "было %s, стало %s" % [str(around), str(now_cells)])
	folk.drop_sitters()
	await wait(0.1)


# ------------------------------------------------------------------ ПЕЧКА

func _build() -> void:
	bx = World.beacon_cell.x + 30
	if World.village_cell.x >= 0 and absi(World.village_cell.x - (bx + W / 2)) < 90:
		bx = World.beacon_cell.x - 60
	clear_box(Vector2i(bx - 6, 0), W + 13, P + 6)
	for x in range(bx, bx + W + 1):
		World.set_tile(x, P, IDs.T.STONE)


func _cell(col: int) -> Vector2i:
	return Vector2i(bx + col, P - 1)


## Поставить героя на площадку в клетку col и дождаться земли.
func _stand(col: int) -> void:
	release_all()
	player.global_position = Vector2(float(bx + col) * TILE + 8.0, top - 11.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


## Рюкзак пуст; в нём — только то, что дали: {предмет: сколько}.
func _pack(items: Dictionary) -> void:
	for i in player.inv.slots.size():
		player.inv.slots[i] = ItemStack.new()
	for id in items:
		player.inv.add(int(id), int(items[id]))
	player.inv.changed.emit()
	select_empty_slot()


## В рюкзаке ровно столько каждого предмета, сколько названо в items.
func _holds(items: Dictionary) -> bool:
	for id in items:
		if player.inv.count_of(int(id)) != int(items[id]):
			return false
	return true


func _one_pie() -> Dictionary:
	return {IDs.I.FLOUR: Balance.PIE_FLOUR, IDs.I.EGG: Balance.PIE_EGGS, IDs.I.CHERRY: Balance.PIE_CHERRIES,
			IDs.I.COAL: Balance.PIE_COAL}


func _pies_on_ground() -> int:
	var n: int = 0
	for e in get_tree().get_nodes_in_group(ItemEntity.NET_GROUP):
		if is_instance_valid(e) and not e.is_queued_for_deletion() and int(e.item_id) == IDs.I.PIE:
			n += int(e.count)
	return n


func _oven() -> void:
	await _stand(4)
	var oven: Oven = put_machine("Oven", _cell(6), 0) as Oven
	if oven == null:
		return
	_pack({})
	UI.hud.clear_notes()
	aim(oven.global_position)
	await wait(0.35)
	var tg: Dictionary = player.interact_target()
	ok("цель E — печка; подсказка называет припасы пирога", String(tg.get("kind", "")) == "logic" and tg.get("node") == oven
			and UI.hud.hint_text == "[E] — в печку: мука, яйцо, вишня × %d, уголь · [X] — забрать" % Balance.PIE_CHERRIES,
			"«%s»" % UI.hud.hint_text)
	await _press_e()
	ok("E с пустым рюкзаком: печка говорит, чего не хватает и где это взять", not oven.baking and oven.stock.is_empty()
			and note_has("Для пирога нужно: мука, яйцо, вишня × %d и уголь" % Balance.PIE_CHERRIES)
			and note_has("из колосков") and note_has("гнёздах пыхтунов") and note_has("на сакурах"))
	# Не хватает только яйца: печка ничего не берёт.
	var most: Dictionary = _one_pie()
	most.erase(IDs.I.EGG)
	_pack(most)
	UI.hud.clear_notes()
	await _press_e()
	ok("без яйца печка ничего не взяла и назвала именно его", oven.stock.is_empty() and not oven.baking
			and player.inv.count_of(IDs.I.FLOUR) == Balance.PIE_FLOUR and player.inv.count_of(IDs.I.CHERRY) == Balance.PIE_CHERRIES
			and player.inv.count_of(IDs.I.COAL) == Balance.PIE_COAL and note_has("Не хватает: яйцо."))
	# Полный набор: ушёл из рюкзака, пирог печётся и выпадает у печки.
	_pack(_one_pie())
	UI.hud.clear_notes()
	await _press_e()
	var empty: bool = true
	for id in _one_pie():
		empty = empty and player.inv.count_of(int(id)) == 0
	ok("E с припасами: всё нужное ушло из рюкзака, пирог печётся", empty and oven.baking and oven.sets() == 0
			and oven.has_time_animation() and note_has("Заложено!"), "печётся %s, припасов на %d" % [str(oven.baking), oven.sets()])
	await wait(0.3)
	ok("подсказка у печки: пирог печётся, можно заложить ещё", UI.hud.hint_text.begins_with("[E] — заложить ещё. Пирог печётся:"),
			"«%s»" % UI.hud.hint_text)
	var t0: float = now()
	var baked: bool = await wait_until(func() -> bool: return oven.made == 1, Balance.OVEN_BAKE_TIME + 2.0)
	var took: float = now() - t0
	ok("пирог печётся около %d секунд" % int(Balance.OVEN_BAKE_TIME), baked and took > Balance.OVEN_BAKE_TIME - 1.5
			and took < Balance.OVEN_BAKE_TIME + 1.0 and not oven.baking and oven.progress == 0.0, "%.1f с" % took)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.PIE) == 1, 3.0)
	ok("готовый пирог выпал у печки — и уже в рюкзаке", got, "пирогов %d, на земле %d" % [player.inv.count_of(IDs.I.PIE),
			_pies_on_ground()])
	# Сундук рядом: пирог ложится в него.
	var chest: Chest = put_machine("Chest", _cell(8), 0) as Chest
	_pack(_one_pie())
	await _press_e()
	var second: bool = await wait_until(func() -> bool: return oven.made == 2, Balance.OVEN_BAKE_TIME + 2.0)
	await wait(0.3)
	ok("у печки стоит сундук — пирог лёг в него", second and chest != null and chest_count(chest, IDs.I.PIE) == 1
			and player.inv.count_of(IDs.I.PIE) == 0 and _pies_on_ground() == 0, "в сундуке %d" % (chest_count(chest, IDs.I.PIE) if chest != null else -1))
	remove_machine(_cell(8))
	await wait(0.1)


## Запас, тележка, местный плод и снятие печки.
func _oven_stock() -> void:
	var oven: Oven = World.machines.get(_cell(6)) as Oven
	if oven == null:
		ok("печка стоит", false)
		return
	oven.set_process(false)   # считаем припасы: печь пока не трогает их
	ok("печка берёт припасы пирога, а камень и сам пирог — нет", oven.input_accepts(IDs.I.FLOUR) and oven.input_accepts(IDs.I.EGG)
			and oven.input_accepts(IDs.I.CHERRY) and oven.input_accepts(IDs.I.COAL) and not oven.input_accepts(IDs.I.STONE)
			and not oven.input_accepts(IDs.I.PIE) and not oven.input_accepts(IDs.I.WHEAT))
	var sets: int = Balance.OVEN_SETS
	var left: int = oven.receive_item(IDs.I.FLOUR, sets * Balance.PIE_FLOUR + 5)
	ok("каждого припаса — не больше чем на %d пирога" % sets, left == 5 and not oven.input_accepts(IDs.I.FLOUR)
			and oven.sets() == 0, "не влезло %d" % left)
	oven.receive_item(IDs.I.EGG, sets * Balance.PIE_EGGS)
	oven.receive_item(IDs.I.CHERRY, sets * Balance.PIE_CHERRIES)
	oven.receive_item(IDs.I.COAL, sets * Balance.PIE_COAL)
	ok("припасов на %d пирога" % sets, oven.sets() == sets)
	_pack(_one_pie())
	UI.hud.clear_notes()
	oven.interact(player)
	ok("печка полна: E ничего не берёт", note_has("Печка полна") and player.inv.count_of(IDs.I.FLOUR) == Balance.PIE_FLOUR
			and oven.sets() == sets)
	oven.baking = true
	oven.progress = 0.5
	ok("подсказка полной печки", oven.logic_hint() == "Пирог печётся: 50 %. Печка полна", oven.logic_hint())
	oven.baking = false
	oven.progress = 0.0
	# Тележка: сундук за спиной, печка впереди — возит припасы, а камень и пироги оставляет.
	var chest: Chest = put_machine("Chest", _cell(2), 0) as Chest
	var cart: WorkCart = put_machine("Cart", _cell(3), 0) as WorkCart
	oven.stock = {}
	chest.receive_item(IDs.I.STONE, 5)
	chest.receive_item(IDs.I.PIE, 1)
	chest.receive_item(IDs.I.EGG, 3)
	ok("тележке есть куда везти: впереди печка", cart != null and cart.setup_problem() == "" and cart._has_target())
	ok("тележка берёт из сундука припас пирога, мимо камня и пирога", WorkCart.pick(chest, oven) == IDs.I.EGG
			and WorkCart.accepts(oven, IDs.I.EGG) and not WorkCart.accepts(oven, IDs.I.STONE))
	remove_machine(_cell(3))
	remove_machine(_cell(2))
	# В Снегу сакуры не растут: в пирог идёт шишка, а привозная вишня годится тоже.
	var here: String = World.biome
	World.biome = Biomes.SNOW
	var cone: int = IDs.I.SEED_SPRUCE
	_pack({IDs.I.FLOUR: 1, IDs.I.EGG: 1, cone: 1, IDs.I.CHERRY: 1, IDs.I.COAL: 1})
	var plan: Dictionary = Oven.plan(player.inv)
	ok("в Снегу в пирог идёт шишка: «%s»" % Oven.needs_text(), Oven.fruits() == [cone, IDs.I.CHERRY]
			and Oven.needs_text().contains("шишка × %d" % Balance.PIE_CHERRIES) and (plan["lack"] as Array).is_empty()
			and oven.input_accepts(cone) and oven.input_accepts(IDs.I.CHERRY), str(plan))
	World.biome = here
	ok("в Мурграде шишку печка не берёт", not oven.input_accepts(cone))
	# Сняли печку посреди работы: припасы и набор в печи — на землю, ничего не пропало.
	_pack({})
	oven.stock = {IDs.I.FLOUR: 2, IDs.I.EGG: 1}
	oven._in_work = _one_pie()
	oven.baking = true
	oven.job = 2.0
	await _stand(4)
	var item: int = oven.dismantle()
	var want: Dictionary = {IDs.I.FLOUR: 2 + Balance.PIE_FLOUR, IDs.I.EGG: 1 + Balance.PIE_EGGS,
			IDs.I.CHERRY: Balance.PIE_CHERRIES, IDs.I.COAL: Balance.PIE_COAL}
	var back: bool = await wait_until(func() -> bool: return _holds(want), 4.0)
	ok("сняли печку — припасы и набор из печи упали на землю", item == IDs.I.OVEN and back and not World.machines.has(_cell(6)),
			"мука %d, яйцо %d, вишня %d, уголь %d" % [player.inv.count_of(IDs.I.FLOUR), player.inv.count_of(IDs.I.EGG),
			player.inv.count_of(IDs.I.CHERRY), player.inv.count_of(IDs.I.COAL)])


func _oven_save_net() -> void:
	var a: Oven = put_machine("Oven", _cell(10), 0) as Oven
	var b: Oven = put_machine("Oven", _cell(12), 0) as Oven
	if a == null or b == null:
		return
	a.set_process(false)
	b.set_process(false)
	a.stock = {IDs.I.FLOUR: 3, IDs.I.EGG: 2, IDs.I.CHERRY: 5, IDs.I.COAL: 2}
	a._in_work = _one_pie()
	a.baking = true
	a.job = 2.5
	a.progress = a.job / Balance.OVEN_BAKE_TIME
	a.made = 7
	var d: Dictionary = a.save_state()
	b.load_state(d)
	ok("сохранение помнит припасы, пирог в печи и счёт", b.stock == a.stock and b.baking and is_equal_approx(b.job, 2.5)
			and b._in_work == a._in_work and b.made == 7 and b.sets() == 2, str(b.stock))
	var junk: Dictionary = d.duplicate(true)
	junk["stock"] = {IDs.I.STONE: 50, IDs.I.FLOUR: 500, 99999: 3}
	junk["baking"] = true
	junk["in_work"] = {}
	b.load_state(junk)
	ok("чужое из файла печка не берёт: только припасы пирога, в разумном числе", not b.stock.has(IDs.I.STONE)
			and int(b.stock.get(IDs.I.FLOUR, 0)) == 99 and not b.stock.has(99999) and not b.baking)
	var bytes: PackedByteArray = a.net_state()
	var c: Oven = MachineBase.create("Oven") as Oven
	var used: int = c.apply_net_state(bytes)
	ok("запись сети: байт после базы — печётся ли пирог и на сколько пирогов припасов", used == bytes.size()
			and bytes.size() == MachineBase.NET_BASE_BYTES + Oven.NET_TAIL and c.baking and c._net_sets == 2
			and absf(c.progress - a.progress) < 0.01, "%d байт" % bytes.size())
	ok("короткая запись сети не читается", c.apply_net_state(bytes.slice(0, bytes.size() - 1)) == -1)
	c.free()
	remove_machine(_cell(10))
	remove_machine(_cell(12))


# ------------------------------------------------------------------ ПЕКАРНЯ И ПРИЛАВОК

func _trade() -> void:
	_pack(_one_pie())
	var said: String = Tr.shown(HouseInterior.bake(player))
	ok("печь пекарни печёт по тому же рецепту — и сразу", player.inv.count_of(IDs.I.PIE) == 1
			and player.inv.count_of(IDs.I.FLOUR) == 0 and said.begins_with("Пирог готов!"), said)
	_pack({IDs.I.CHERRY: 3, IDs.I.COAL: 1})
	said = Tr.shown(HouseInterior.bake(player))
	ok("по старому рецепту (три вишни и уголь) пекарня больше не печёт", player.inv.count_of(IDs.I.PIE) == 0
			and player.inv.count_of(IDs.I.CHERRY) == 3 and said.contains("Не хватает: мука и яйцо"), said)
	_pack({})
	# Прилавок: пирог — товар «с полки» (кроме Города): лежит в сундуках — придут и за ним.
	var order: int = 0
	for g in Farm.GOODS:
		if int(g[0]) == IDs.I.PIE:
			order = int(g[1])
	var asked: int = 0
	var bare: int = 0
	for s in 40:
		for o in Farm.make_plan(1200 + s, Farm.STARS_MAX, Biomes.MEADOW, {IDs.I.PIE: order}):
			if int(o[0]) == IDs.I.PIE:
				asked += 1
		for o in Farm.make_plan(1200 + s, Farm.STARS_MAX, Biomes.MEADOW, {IDs.I.PIE: order - 1}):
			if int(o[0]) == IDs.I.PIE:
				bare += 1
	ok("пироги лежат у прилавка — за ними приходят; запаса меньше заказа — не спрашивают", order > 0 and asked > 0
			and bare == 0, "за 40 дней: с запасом %d, без %d" % [asked, bare])


# ------------------------------------------------------------------ ВСЕ КРАЯ

## Пирог пекут везде: колоски и гнёзда есть в каждом краю.
func _biomes() -> void:
	var seed0: int = World.world_seed
	var rows: Array = []
	var fine: bool = true
	for b in Biomes.ORDER:
		if String(b) == Biomes.MEADOW:
			continue
		make_biome(String(b), seed0)
		await wait(0.1)
		var w: Dictionary = _census("wheat")
		var n: Dictionary = _census("nest")
		rows.append("%s: колосков %d, гнёзд %d" % [Biomes.name_of(String(b)), int(w["n"]), int(n["n"])])
		fine = fine and int(w["n"]) >= 4 and int(n["n"]) >= 3 and int(w["near"]) >= 1 and int(n["near"]) >= 1 \
				and (w["bad"] as Array).is_empty() and (n["bad"] as Array).is_empty() and bool(w["after"]) and bool(n["after"])
	ok("колоски и гнёзда пыхтунов есть в каждом краю, у лагеря и на траве", fine, "; ".join(PackedStringArray(rows)))
	make_biome(Biomes.MEADOW, seed0)
	await wait(0.1)
