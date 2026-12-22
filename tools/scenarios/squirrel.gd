extends ScenarioBase
## Лесное зелье Ёлочного леса (docs/adr/0029-cauldron.md, § 21, этап К3; #1283): белка.
##  * зелье края: котёл Ёлочного леса варит «Лесное зелье», остальные края — своё, луг — мышиное;
##  * предмет: без рецепта, лавок и прилавка, не еда; описание, «где взять» — котёл леса, шаги;
##  * котёл леса: по рецепту мира — «Лесное зелье» и свои слова; E пустой лапой называет рецепт и
##    зелье; книга рецептов и карточка зелья; старая книжка на полке — про лесное;
##  * выпить: правая кнопка — белка на Balance.POTION_TIME секунд; плашка с зельем в лапе, на
##    телефоне его пьют; лапы работают, тело — котика; плашка считает секунды;
##  * два превращения разом не бывает; мышка, птичка, улитка и мячик белкой не станут;
##  * ствол: котик у ели «вверх» только прыгает (контроль); белка лезет по стволу быстрее котика на
##    лиане, у шпиля стоит, отпустила «вверх» — держится, S — слезла до корней;
##  * лапы ели: со ствола вбок — встала на лапу, котика лапа не держит (контроль); сверху — на
##    верхний ярус, S — на ярус ниже; прыжок от корней — сквозь лапы снизу и назад на лапу; белка
##    прыгает выше котика; с лапы одной ели — на лапу соседней: прыжок с ветки на ветку;
##  * падать не больно (котик с той же высоты ушибается); срок вышел на стволе или на лапе — котик
##    сядет мягко и лапа его не держит;
##  * чутьё: шишки на елях и грибы в круге чутья — замечены, дальше круга — нет, ель без шишек —
##    нет; в кадре — значки над местом, за краем — одна стрелка к грибам; замеченное дважды не
##    считается;
##  * срок вышел — котик, и сказано, сколько мест белка заметила; перед концом рисунок мигает;
##  * байт формы 12 в пакетах сети (10 и 11 — за ящерицей Костяного края), форма из пакета у клиента;
##    сохранение белки.
## Площадка из травы висит над лесом: на ней две ели, котёл и боровики — ни рельеф, ни деревня
## и ни одна ель края не мешают. Шишки и грибы в мире убраны, кроме своих (Game.flora).

## Ширина площадки, клеток.
const PLAT_W: int = 64
## Где стоит герой у котла и где котёл: столбцы от левого края площадки.
const HERO: int = 4
const POT: int = 2
## Ели: столбцы от левого края площадки (пять клеток между стволами — как частокол леса).
const TREE_A: int = 14
const TREE_B: int = 19
## Боровики: в кадре их нет, но белка их видит (FAR_SHROOM клеток от героя); второй — за кругом
## чутья (OUT_SHROOM клеток).
const FAR_SHROOM: int = 34
const OUT_SHROOM: int = 52
## Кадр, с которым сверяем метки: столько px в каждую сторону от героя (зум по умолчанию — 2,2:
## экран 1280 × 720 показывает ±290 × ±165 px мира).
const VIEW_HALF: Vector2 = Vector2(288.0, 160.0)

var _x0: int = 0
var _row: int = 0
var _pot_cell: Vector2i = Vector2i.ZERO
var _pot: Cauldron = null
var _a: Plant = null
var _b: Plant = null
var _m1: Plant = null
var _m2: Plant = null


func run() -> void:
	player.invuln = 1.0e9
	Game.fish_in_scenario = false
	await wait(0.3)
	var home: int = World.world_seed
	make_biome(Biomes.FOREST, Biomes.world_seed(home, Biomes.FOREST))
	Game.time_of_day = 0.3
	await wait(0.3)
	_build()
	Game.brew_state = 0
	_clear_book()
	_take_all()
	_items()
	await _brew()
	await _drink()
	await _two_forms()
	await _climb()
	await _branches()
	await _leap()
	await _falls()
	await _sense()
	await _over()
	await _kept()
	_take_all()
	_clear_book()
	Game.brew_state = 0
	player.squirrel_reset()
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	clear_input()
	make_biome(Biomes.MEADOW, home)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ ПЛОЩАДКА

## Левый край площадки: правее середины мира, где рядом нет ни одного дома Мурграда — иначе котик,
## прыгая у ели, приземлится на уступ дома, а не на траву площадки (мир 6262).
func _site() -> int:
	for shift in [40, 80, 120, 160, 200, -120, -160, -200, -240]:
		var left: int = World.W / 2 + int(shift)
		var from: float = float((left - 4) * World.TILE)
		var till: float = float((left + PLAT_W + 4) * World.TILE)
		var free: bool = true
		for house in World.village_houses:
			var span: Vector2 = house.ledge_span()
			if span.y >= from and span.x <= till:
				free = false
				break
		if free:
			return left
	return World.W / 2 + 40


func _build() -> void:
	_x0 = _site()
	var top: int = World.H
	for x in range(_x0 - 4, _x0 + PLAT_W + 4):
		top = mini(top, int(World.surface[x]))
	_row = maxi(16, top - 28)
	for x in range(_x0 - 2, _x0 + PLAT_W + 2):
		for y in range(_row - 14, _row):
			World.set_tile(x, y, IDs.T.AIR)
		World.set_tile(x, _row, IDs.T.GRASS)
		World.set_tile(x, _row + 1, IDs.T.DIRT)
	_a = World.add_planted("spruce", _x0 + TREE_A, _row, Plant.BORN_GROWN)
	_b = World.add_planted("spruce", _x0 + TREE_B, _row, Plant.BORN_GROWN)
	_m1 = World.add_planted("boletus", _x0 + HERO + FAR_SHROOM, _row, Plant.BORN_GROWN)
	_m2 = World.add_planted("boletus", _x0 + HERO + OUT_SHROOM, _row, Plant.BORN_GROWN)
	_fruit_only([_a, _b, _m1, _m2])


## Плоды — только на растениях keep (полные), у остальных растений мира — ни шишки, ни гриба.
## Часы отрастания — с нуля: за время сценария ни одна шишка края не вырастет.
func _fruit_only(keep: Array) -> void:
	Game.flora_at(0)
	for i in World.plants.size():
		var p: Plant = World.plants[i]
		Game.flora[i] = int(Plant.info(p.kind)["max"]) if keep.has(p) else 0
		Game._flora_t[i] = 0.0


# ------------------------------------------------------------------ ПРЕДМЕТ

func _items() -> void:
	ok("своё зелье края: в Ёлочном лесу — «Лесное», в Городе — «Городское», в Горах — «Горное», на лугу — «Мышиное»",
			Brew.potion_of(Biomes.FOREST) == IDs.I.FOREST_POTION and Brew.potion_of(Biomes.CITY) == IDs.I.CITY_POTION
			and Brew.potion_of(Biomes.MOUNTAINS) == IDs.I.MOUNTAIN_POTION and Brew.potion_of(Biomes.MEADOW) == IDs.I.MOUSE_POTION
			and Brew.is_potion(IDs.I.FOREST_POTION) and Brew.flask_of(IDs.I.FOREST_POTION) == IDs.I.FLASK_FOREST)
	var made: bool = false
	for r in DB.recipes:
		if int(r["out"]) == IDs.I.FOREST_POTION:
			made = true
	var sold: bool = false
	for g in Farm.GOODS:
		if int(g[0]) == IDs.I.FOREST_POTION:
			sold = true
	ok("халявы нет: лесного зелья нет ни в рецептах, ни в лавках города, ни среди товаров прилавка; оно не еда",
			not made and CityShop.deal_of(IDs.I.FOREST_POTION).is_empty() and not sold
			and DB.item_food(IDs.I.FOREST_POTION) <= 0.0 and DB.item_place(IDs.I.FOREST_POTION) == "wave:squirrel")
	var steps: PackedStringArray = ItemNotes.howto(IDs.I.FOREST_POTION)
	ok("у зелья описание про белку, «где взять» — котёл Ёлочного леса, шаги с числом секунд",
			ItemNotes.about(IDs.I.FOREST_POTION).contains("белка") and ItemNotes.how_to_get(IDs.I.FOREST_POTION).contains("Ёлочного леса")
			and steps.size() >= 3 and " ".join(steps).contains("%d секунд" % int(Balance.POTION_TIME)),
			ItemNotes.how_to_get(IDs.I.FOREST_POTION))
	ok("числа белки: по стволу быстрее котика на лиане, прыжок выше, чутьё дальше края экрана",
			Balance.SQUIRREL_CLIMB > Player.CLIMB_SPEED * 1.5 and Balance.SQUIRREL_JUMP_K > 1.0
			and float(Balance.SQUIRREL_SENSE_RADIUS * World.TILE) > VIEW_HALF.x * 2.0 and Balance.SQUIRREL_SENSE_PERIOD > 0.0)


# ------------------------------------------------------------------ КОТЁЛ ЛЕСА

func _brew() -> void:
	_pot_cell = Vector2i(_x0 + POT, _row - 1)
	_pot = put_machine("Cauldron", _pot_cell, 0) as Cauldron
	ok("котёл поставлен в Ёлочном лесу", _pot != null and World.biome == Biomes.FOREST)
	if _pot == null:
		return
	var recipe: Array = Cauldron.world_recipe()
	ok("рецепт котла — три дара из кладовой леса", recipe.size() == Brew.PARTS
			and Brew.hits(Brew.larder(Biomes.FOREST), recipe) == Brew.PARTS, Cauldron.names(recipe))
	UI.hud.clear_notes()
	await _brew_fast(recipe)
	ok("три дара рецепта — «Лесное зелье» тому, кто варил", player.inv.count_of(IDs.I.FOREST_POTION) == 1
			and player.inv.count_of(IDs.I.MOUSE_POTION) == 0 and _pot.potions == 1,
			"лесных %d, мышиных %d" % [player.inv.count_of(IDs.I.FOREST_POTION), player.inv.count_of(IDs.I.MOUSE_POTION)])
	ok("рецепт найден, и сказано, что вышло лесное зелье и что с ним делать", (Game.brew_state & Game.BREW_KNOWN) != 0
			and note_has("Вышло «Лесное зелье»") and note_has("прыгай по ёлкам"), _notes())
	ok("первое зелье леса — запись в книге рецептов, у зелья карточка книги в журнале", RecipeAlbum.has(Biomes.FOREST)
			and note_has("В книге рецептов новый край: %s" % RecipeAlbum.land_name(Biomes.FOREST))
			and str(UI.journal.recipe_album_lines(IDs.I.FOREST_POTION))
				.contains("%s — %s" % [RecipeAlbum.land_name(Biomes.FOREST), Cauldron.names(Cauldron.world_recipe())]), _notes())
	select_empty_slot()
	UI.hud.clear_notes()
	await _tap_e()
	ok("E пустой лапой: котёл называет рецепт края и говорит, что сварит «Лесное зелье»",
			note_has("Секретный рецепт этого края: %s" % Cauldron.names(recipe)) and note_has("котёл сварит «Лесное зелье»"), _notes())
	UI.hud.clear_notes()
	await _brew_fast(recipe)
	ok("по найденному рецепту — ещё одно лесное зелье и своё «Готово»", player.inv.count_of(IDs.I.FOREST_POTION) == 2
			and note_has("Готово: «Лесное зелье»") and note_has("белкой по ёлкам") and not note_has("найден"), _notes())
	remove_machine(_pot_cell)
	_pot = null
	_sweep()
	var house: VillageHouse = Cauldron.book_house()
	if house == null:
		print("  [белка] в этом мире леса книжки с рецептом нет — полку не проверяем")
		return
	player.inv.add(IDs.I.CAULDRON, 1)
	player.inv.remove_id(IDs.I.CAULDRON, 1)
	var it: HouseInterior = house.open_interior()
	var shelf: Dictionary = {}
	for x in it.items:
		if String(x["kind"]) == "shelf":
			shelf = x
			break
	var read: String = it.interact(shelf, player) if not shelf.is_empty() else ""
	house.close_interior()
	ok("старая книжка на полке в лесу — про «Лесное зелье» и второй дар рецепта", read.contains("Лесное зелье")
			and read.contains(Cauldron.names([recipe[1]])), read)


# ------------------------------------------------------------------ ВЫПИТЬ

func _drink() -> void:
	_take_all()
	await _stand(HERO)
	var cat_dig: float = player.dig_k()
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.FOREST_POTION, 3)
	player.inv.selected = slot
	await wait(0.2)
	ok("плашка с лесным зельем в лапе: правая кнопка — выпить, полезешь белкой",
			UI.hud.hint_text.contains("выпить зелье") and UI.hud.hint_text.contains("белкой"), UI.hud.hint_text)
	ok("на телефоне его пьют, а не машут им", player.drinks_in_hand() and player.wave_kind() == "squirrel")
	UI.hud.clear_notes()
	var turns: int = player.squirrel_turns
	aim(player.global_position + Vector2(-60.0, -60.0))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var became: bool = await wait_until(func() -> bool: return player.is_squirrel(), 1.0)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("правая кнопка мыши — и герой белка", became and player.squirrel_turns == turns + 1
			and not player.is_mouse() and not player.is_mole() and not player.is_ball())
	ok("зелье потрачено одно, срок — как в балансе", player.inv.count_of(IDs.I.FOREST_POTION) == 2
			and player.squirrel_t > Balance.POTION_TIME - 1.5 and player.squirrel_t <= Balance.POTION_TIME,
			"зелий %d, осталось %.1f с" % [player.inv.count_of(IDs.I.FOREST_POTION), player.squirrel_t])
	ok("герою сказано, что он белка, как лезть на ёлку и что шишки и грибы видно издалека", note_has("Ты белка")
			and note_has("«Вверх» у ёлки") and note_has("издалека"), _notes())
	ok("лапы у белки работают, тело — как у котика, копает она как котик", not player.is_shaped()
			and player.transformed() and player.land_formed() and player.body == Player.SIZE
			and is_equal_approx(player.dig_k(), cat_dig), "копка %.2f, у котика %.2f" % [player.dig_k(), cat_dig])
	select_empty_slot()
	await wait(0.4)
	ok("когда сказать больше нечего, плашка считает секунды белки и зовёт на ёлку", UI.hud.hint_text.contains("Ты белка")
			and UI.hud.hint_text.contains("у ёлки") and absi(_hint_seconds() - ceili(player.squirrel_t)) <= 1, UI.hud.hint_text)


# ------------------------------------------------------------------ ДВА ПРЕВРАЩЕНИЯ

func _two_forms() -> void:
	_take_all()
	await _squirrel_at(HERO)
	var left: float = player.squirrel_t
	aim(player.global_position + Vector2(-60.0, -60.0))
	for id in [IDs.I.FOREST_POTION, IDs.I.MOUNTAIN_POTION, IDs.I.MOUSE_POTION, IDs.I.FEATHER]:
		_hand(int(id), 1)
		UI.hud.clear_notes()
		await _rmb()
		ok("белка не берёт «%s»: вещь цела, она всё ещё белка, сказано почему" % DB.item_name(int(id)),
				player.inv.count_of(int(id)) == 1 and player.is_squirrel() and not player.is_mole()
				and not player.is_mouse() and not player.is_bird() and player.squirrel_t < left
				and note_has("два превращения разом не бывает"), _notes())
		_take(int(id))
	player.squirrel_reset()
	player.penguin_begin()
	_hand(IDs.I.FOREST_POTION, 1)
	UI.hud.clear_notes()
	await _rmb()
	ok("пингвин лесное зелье не пьёт и слышит почему", player.inv.count_of(IDs.I.FOREST_POTION) == 1
			and player.is_penguin() and not player.is_squirrel() and note_has("два превращения разом не бывает"), _notes())
	player.penguin_reset()
	_take(IDs.I.FOREST_POTION)
	var became: Array = []
	player.mouse_begin()
	player.squirrel_begin()
	became.append(player.is_squirrel())
	player.mouse_reset()
	player.bird_begin()
	player.squirrel_begin()
	became.append(player.is_squirrel())
	player.bird_end()
	player.snail_begin()
	player.squirrel_begin()
	became.append(player.is_squirrel())
	player.snail_reset()
	player.ball_begin()
	player.squirrel_begin()
	became.append(player.is_squirrel())
	player.ball_reset()
	ok("ни мышка, ни птичка, ни улитка, ни мячик белкой не становятся и по слову игры", not became.has(true), str(became))
	await _stand(HERO)


# ------------------------------------------------------------------ СТВОЛ

func _climb() -> void:
	# Контроль: котик у ствола жмёт «вверх» — только прыгает и падает назад.
	await _stand(TREE_A)
	var floor_feet: float = _feet()
	var peak: float = floor_feet
	hold(KEY_W)
	var t0: float = now()
	while now() - t0 < 1.0:
		peak = minf(peak, _feet())
		await get_tree().physics_frame
	release(KEY_W)
	await wait_until(func() -> bool: return player.on_ground, 1.5)
	ok("котик у ели «вверх» только прыгает: по стволу не лезет и падает назад (контроль)",
			floor_feet - peak < 60.0 and player.on_ground and absf(_feet() - floor_feet) < 1.0 and not player.climbing,
			"подскок %.0f px" % (floor_feet - peak))
	await _squirrel_at(TREE_A)
	var climbs: int = player.squirrel_climbs
	var top: float = _a.global_position.y + _a.climb_top()
	hold(KEY_W)
	await wait(0.15)
	var y1: float = _feet()
	await wait(0.2)
	var speed: float = (y1 - _feet()) / 0.2
	var reached: bool = await wait_until(func() -> bool: return absf(_feet() - top) < 1.5, 1.5)
	ok("белка у ели «вверх» — лезет по стволу быстрее котика на лиане", player.squirrel_climbs == climbs + 1
			and player.squirrel_clings() and player.climbing and absf(speed - Balance.SQUIRREL_CLIMB) < 25.0,
			"%.0f px/с, котик по лиане — %.0f" % [speed, Player.CLIMB_SPEED])
	await wait(0.3)
	ok("долезла до макушки — у шпиля стоит, выше не лезет", reached and absf(_feet() - top) < 1.5
			and floor_feet - _feet() > 70.0, "над землёй %.0f px, шпиль %.0f px" % [floor_feet - _feet(), floor_feet - top])
	release(KEY_W)
	await wait(0.2)
	var hold_y: float = _feet()
	await wait(0.6)
	ok("отпустила «вверх» — держится за ствол и не падает", absf(_feet() - hold_y) < 0.5
			and player.squirrel_clings() and not player.on_ground, "сдвиг %.1f px" % (_feet() - hold_y))
	hold(KEY_S)
	var down: bool = await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.1)
	release(KEY_S)
	await wait(0.1)
	ok("S — слезла по стволу до корней и отпустила его", down and not player.squirrel_clings()
			and absf(_feet() - floor_feet) < 1.0 and not player.climbing)


# ------------------------------------------------------------------ ЛАПЫ ЕЛИ

func _branches() -> void:
	await _squirrel_at(TREE_A)
	var floor_feet: float = _feet()
	hold(KEY_W)
	await wait(0.32)
	release(KEY_W)
	await wait(0.1)
	var branches: int = player.squirrel_branches
	hold(KEY_D)
	await wait(0.06)
	release(KEY_D)
	await wait(0.1)
	var stood: bool = await wait_until(func() -> bool: return player.on_ground, 1.0)
	await wait(0.4)
	ok("со ствола вбок — встала на лапу ели: стоит над землёй и не падает", stood and player._fir_branch_under() == _a
			and _feet() < floor_feet - 8.0 and player.squirrel_branches == branches + 1 and not player.squirrel_clings(),
			"над землёй %.0f px" % (floor_feet - _feet()))
	player.squirrel_reset()
	var fell: bool = await wait_until(func() -> bool: return player.on_ground and absf(_feet() - floor_feet) < 1.0, 1.5)
	ok("котика лапа ели не держит: провалился на землю (контроль)", fell)
	# Сверху на верхний ярус, S — на ярус ниже.
	var tiers: Array = _a.fir_tiers()
	var top_y: float = _a.global_position.y + float(tiers[tiers.size() - 1][0])
	var next_y: float = _a.global_position.y + float(tiers[tiers.size() - 2][0])
	await _squirrel_at(HERO)
	player.global_position = Vector2(_a.global_position.x, top_y - 10.0 - Player.SIZE.y * 0.5)
	player.vel = Vector2.ZERO
	player.on_ground = false
	await wait(0.1)
	await wait_until(func() -> bool: return player.on_ground, 1.0)
	await wait(0.2)
	ok("упала сверху на ель — встала на верхний ярус", absf(_feet() - top_y) < 1.0 and player._fir_branch_under() == _a,
			"ступни %.1f, ярус %.1f" % [_feet(), top_y])
	hold(KEY_S)
	await wait(0.08)
	release(KEY_S)
	await wait(0.1)
	await wait_until(func() -> bool: return player.on_ground, 1.0)
	await wait(0.2)
	ok("S на лапе — спрыгнула на ярус ниже, а не до земли", absf(_feet() - next_y) < 1.0 and player._fir_branch_under() == _a,
			"ступни %.1f, ярус ниже %.1f" % [_feet(), next_y])
	# Прыжок от корней пробелом — сквозь лапы снизу, назад — на лапу.
	await _squirrel_at(TREE_A)
	hold(KEY_SPACE)
	await wait(0.1)
	release(KEY_SPACE)
	await wait(0.25)
	var landed: bool = await wait_until(func() -> bool: return player.on_ground, 1.5)
	await wait(0.2)
	ok("прыжок от корней — сквозь лапы снизу, а вниз — встала на лапу ели", landed and player._fir_branch_under() == _a
			and _feet() < floor_feet - 30.0, "над землёй %.0f px" % (floor_feet - _feet()))
	var cat_peak: float = await _jump_peak(HERO + 2, false)
	var squirrel_peak: float = await _jump_peak(HERO + 2, true)
	ok("белка прыгает выше котика: четыре с лишним клетки против трёх", squirrel_peak > cat_peak + 10.0 and squirrel_peak > 60.0,
			"%.0f против %.0f px" % [squirrel_peak, cat_peak])


## Высота прыжка с места в столбце col: котиком или белкой, px.
func _jump_peak(col: int, squirrel: bool) -> float:
	if squirrel:
		await _squirrel_at(col)
	else:
		await _stand(col)
	var feet0: float = _feet()
	var best: float = feet0
	hold(KEY_SPACE)
	await wait(0.05)
	release(KEY_SPACE)
	var t0: float = now()
	while now() - t0 < 1.2:
		best = minf(best, _feet())
		await get_tree().physics_frame
	return feet0 - best


# ------------------------------------------------------------------ С ВЕТКИ НА ВЕТКУ

func _leap() -> void:
	var tier: Array = _a.fir_tiers()[1]
	await _squirrel_at(HERO)
	player.global_position = Vector2(_a.global_position.x + float(tier[1]) - 6.0,
			_a.global_position.y + float(tier[0]) - 4.0 - Player.SIZE.y * 0.5)
	player.vel = Vector2.ZERO
	player.on_ground = false
	await wait_until(func() -> bool: return player.on_ground, 1.0)
	await wait(0.2)
	var on_a: bool = player._fir_branch_under() == _a
	var leaps: int = player.squirrel_leaps
	hold(KEY_D)
	hold(KEY_SPACE)
	await wait(0.1)
	release(KEY_SPACE)
	await wait_until(func() -> bool: return player.global_position.x >= _b.global_position.x - 12.0, 1.5)
	release(KEY_D)
	var on_b: bool = await wait_until(func() -> bool: return player.on_ground, 1.5)
	await wait(0.2)
	ok("с лапы одной ели прыжком — на лапу соседней: прыжок с ветки на ветку", on_a and on_b
			and player._fir_branch_under() == _b and player.squirrel_leaps == leaps + 1,
			"под лапами %s, прыжков %d" % [str(player._fir_branch_under()), player.squirrel_leaps - leaps])
	# Со ствола соседней ели пробелом и вбок — назад на лапу первой.
	await _squirrel_at(TREE_B)
	hold(KEY_W)
	await wait(0.32)
	release(KEY_W)
	await wait(0.1)
	leaps = player.squirrel_leaps
	hold(KEY_A)
	hold(KEY_SPACE)
	await wait(0.1)
	release(KEY_SPACE)
	await wait_until(func() -> bool: return player.global_position.x <= _a.global_position.x + 12.0, 1.5)
	release(KEY_A)
	var back: bool = await wait_until(func() -> bool: return player.on_ground, 1.5)
	await wait(0.2)
	ok("со ствола пробелом и вбок — на лапу соседней ели: тоже прыжок с ветки на ветку", back
			and player._fir_branch_under() == _a and player.squirrel_leaps == leaps + 1)


# ------------------------------------------------------------------ ПАДЕНИЯ

func _falls() -> void:
	await _squirrel_at(HERO + 2)
	var floor_y: float = player.global_position.y
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	var hp0: float = player.hp
	player.global_position.y = floor_y - 10.0 * float(World.TILE)
	player.vel = Vector2.ZERO
	player.on_ground = false
	await wait(0.1)
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.2)
	ok("белка падает с десяти клеток без ушиба: хвост пушистый", is_equal_approx(player.hp, hp0)
			and player.last_fall_tiles > 9.0 and player.is_squirrel(), "здоровье %.1f → %.1f" % [hp0, player.hp])
	player.squirrel_reset()
	player.hp = Player.MAX_HP
	player.global_position.y = floor_y - 10.0 * float(World.TILE)
	player.vel = Vector2.ZERO
	player.on_ground = false
	await wait(0.1)
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.2)
	ok("котик с той же высоты ушибается (контроль)", player.hp < Player.MAX_HP and player.last_fall_damage > 0.0,
			"здоровье %.1f" % player.hp)
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	# Срок вышел на стволе: котик отпускает ель и садится мягко.
	await _squirrel_at(TREE_A)
	var floor_feet: float = _feet()
	var top: float = _a.global_position.y + _a.climb_top()
	hold(KEY_W)
	await wait_until(func() -> bool: return absf(_feet() - top) < 1.5, 1.5)
	release(KEY_W)
	await wait(0.1)
	UI.hud.clear_notes()
	player.squirrel_t = 0.05
	await wait(0.1)
	var soft: bool = player._soft_fall
	await wait_until(func() -> bool: return player.on_ground, 1.5)
	await wait(0.2)
	ok("срок вышел на стволе — котик отпустил ель, сел на землю мягко", not player.is_squirrel() and soft
			and absf(_feet() - floor_feet) < 1.0 and not player.climbing and player.last_fall_damage == 0.0
			and note_has("снова котик"), _notes())
	# Срок вышел на лапе ели: лапа котика не держит, и он сядет мягко.
	await _squirrel_at(TREE_A)
	hold(KEY_W)
	await wait(0.32)
	release(KEY_W)
	await wait(0.1)
	hold(KEY_D)
	await wait(0.06)
	release(KEY_D)
	await wait(0.1)
	await wait_until(func() -> bool: return player.on_ground, 1.0)
	await wait(0.2)
	var on_branch: bool = player._fir_branch_under() == _a
	player.squirrel_t = 0.05
	await wait(0.1)
	var soft2: bool = player._soft_fall or player.on_ground and absf(_feet() - floor_feet) < 1.0
	await wait_until(func() -> bool: return player.on_ground and absf(_feet() - floor_feet) < 1.0, 1.5)
	ok("срок вышел на лапе ели — котик провалился на землю и сел мягко", on_branch and soft2
			and absf(_feet() - floor_feet) < 1.0 and player.last_fall_damage == 0.0)


# ------------------------------------------------------------------ ЧУТЬЁ

func _sense() -> void:
	_fruit_only([_a, _b, _m1, _m2])
	await _stand(HERO)
	var found0: int = player.squirrel_found_all
	player.squirrel_begin()
	var seen: bool = await wait_until(func() -> bool: return player.squirrel_seen.size() >= 3, 1.0)
	ok("белка заметила шишки на обеих елях и боровики в %d клетках — дальше края экрана" % FAR_SHROOM,
			seen and player.squirrel_seen.has(_a) and player.squirrel_seen.has(_b) and player.squirrel_seen.has(_m1)
			and player.squirrel_found == 3 and player.squirrel_found_all == found0 + 3,
			"заметила %d, мест %d" % [player.squirrel_seen.size(), player.squirrel_found])
	ok("боровики дальше круга чутья (%d клеток) — не заметила; ближние — первыми" % OUT_SHROOM,
			not player.squirrel_seen.has(_m2) and player.squirrel_seen.size() == 3 and player.squirrel_seen[0] == _a)
	var view: Rect2 = Rect2(player.global_position - VIEW_HALF, VIEW_HALF * 2.0)
	var icons: Array = []
	var arrows: Array = []
	for mark in player.squirrel_mark_plan(view):
		if bool(mark[2]):
			icons.append(int(mark[1]))
		else:
			arrows.append(int(mark[1]))
	ok("метки: над елями в кадре — значки шишек, к боровикам за краем экрана — стрелка со значком гриба",
			icons == [IDs.I.SEED_SPRUCE, IDs.I.SEED_SPRUCE] and arrows == [IDs.I.MUSHROOM], "в кадре %s, стрелки %s" % [icons, arrows])
	var a_i: int = World.plants.find(_a)
	Game.flora[a_i] = 0
	await wait(Balance.SQUIRREL_SENSE_PERIOD + 0.2)
	ok("ель без шишек белка не замечает", not player.squirrel_seen.has(_a) and player.squirrel_seen.has(_b))
	Game.flora[a_i] = int(Plant.info("spruce")["max"])
	await wait(Balance.SQUIRREL_SENSE_PERIOD + 0.2)
	ok("шишки снова выросли — ель опять видна, а в счёт мест второй раз не идёт", player.squirrel_seen.has(_a)
			and player.squirrel_found == 3, "мест %d" % player.squirrel_found)


func _over() -> void:
	ok("пока до конца далеко, рисунок не мигает", player.is_squirrel() and not player.squirrel_blinks())
	player.squirrel_t = Balance.POTION_WARN + 0.2
	UI.hud.clear_notes()
	var blinked: bool = false
	var steady: bool = false
	var t0: float = now()
	while player.is_squirrel() and now() - t0 < Balance.POTION_WARN + 2.0:
		if player.squirrel_t > 0.0 and player.squirrel_t <= Balance.POTION_WARN:
			if player.squirrel_blinks():
				blinked = true
			else:
				steady = true
		await get_tree().physics_frame
	ok("последние секунды рисунок мигает: кадр белка, кадр котик", blinked and steady)
	ok("срок вышел — котик, и сказано, сколько мест с шишками и грибами белка заметила", not player.is_squirrel()
			and note_has("снова котик") and note_has("Белка заметила шишки и грибы — мест: 3")
			and player.squirrel_seen.is_empty(), _notes())


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

func _kept() -> void:
	await _squirrel_at(HERO)
	var row: Dictionary = player.net_state_row(0)
	var own: Dictionary = player.net_own(0, 0, false)
	ok("по сети: байт формы «белка» — и в строке состояния, и владельцу; пакеты его доносят",
			player.net_form() == Player.FORM_SQUIRREL and int(row["form"]) == Player.FORM_SQUIRREL
			and int(own["form"]) == Player.FORM_SQUIRREL
			and int(NetCodec.decode_own(NetCodec.encode_own(own)).get("form", 0)) == Player.FORM_SQUIRREL
			and int(NetCodec.decode_state(NetCodec.encode_state(1, [row], [], []))["players"][0]["form"]) == Player.FORM_SQUIRREL)
	player.squirrel_reset()
	player._net_apply_form(Player.FORM_SQUIRREL)
	var as_squirrel: bool = player.is_squirrel()
	player._net_apply_form(Player.FORM_MOLE)
	var to_mole: bool = player.is_mole() and not player.is_squirrel()
	player._net_apply_form(0)
	ok("форма из пакета: белка, крот вместо белки, снова котик", as_squirrel and to_mole
			and not player.is_squirrel() and not player.is_mole())
	player.squirrel_begin()
	player.squirrel_t = 12.0
	var saved: Dictionary = player.save_state()
	player.squirrel_reset()
	player.load_state(saved)
	ok("сохранение: записался белкой — белкой и загрузился, с тем же остатком", player.is_squirrel()
			and absf(player.squirrel_t - 12.0) < 0.1, "осталось %.1f с" % player.squirrel_t)
	player.load_state({"pos": player.global_position})
	ok("запись героя до зелья читается: он котик", not player.is_squirrel())
	player.squirrel_reset()
	await _stand(HERO)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Ступни героя, px мира.
func _feet() -> float:
	return player.global_position.y + player.body.y * 0.5


## Поставить героя-котика на площадку в столбце col и дождаться, пока встанет.
func _stand(col: int) -> void:
	clear_input()
	player.mouse_reset()
	player.salamander_reset()
	player.penguin_reset()
	player.mole_reset()
	player.snail_reset()
	player.ball_reset()
	player.squirrel_reset()
	player.bird_end()
	player.feather_fall = false
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	stand_at_cell(Vector2i(_x0 + col, _row - 1))
	player.vel = Vector2.ZERO
	player.on_ground = false
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


## Герой — белка с полным сроком, стоит на площадке в столбце col.
func _squirrel_at(col: int) -> void:
	await _stand(col)
	player.squirrel_begin()
	await wait(0.15)


## Короткое нажатие правой кнопки: выпить или взмахнуть тем, что в лапе.
func _rmb() -> void:
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.25)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)


## Вещь id в лапу: n штук в пустую ячейку хотбара.
func _hand(id: int, n: int) -> void:
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(id, n)
	player.inv.selected = slot


## Убрать из рюкзака всё с номером id.
func _take(id: int) -> void:
	while player.inv.count_of(id) > 0:
		player.inv.remove_id(id, 1)


## Короткое нажатие E.
func _tap_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.15)


## Положить в котёл дары ids по одному — как игрок: дар в лапу, E.
func _put_all(ids: Array) -> void:
	await _stand(HERO)
	aim(World.cell_to_world(_pot_cell))
	for id in ids:
		_hand(int(id), 1)
		await wait(0.1)
		await _tap_e()


## Сварить ids, не дожидаясь часов: варка почти готова сразу.
func _brew_fast(ids: Array) -> void:
	await _put_all(ids)
	if _pot.brewing:
		_pot.job = Balance.BREW_TIME - 0.2
	await wait_until(func() -> bool: return not _pot.brewing, 3.0)
	await wait(0.2)


## Убрать из рюкзака всё, чем пользуется сценарий.
func _take_all() -> void:
	var ids: Array = [IDs.I.FOREST_POTION, IDs.I.MOUNTAIN_POTION, IDs.I.MOUSE_POTION, IDs.I.CAULDRON, IDs.I.FEATHER]
	ids.append_array(Cauldron.larder())
	for id in ids:
		_take(int(id))


## Убрать с земли всё, что на ней лежит.
func _sweep() -> void:
	var found: Array = []
	_collect(get_tree().root, found)
	for e in found:
		e.queue_free()


func _collect(node: Node, out: Array) -> void:
	if node is ItemEntity:
		if not node.is_queued_for_deletion():
			out.append(node)
		return
	for c in node.get_children():
		_collect(c, out)


## Стереть книгу рецептов в профиле этого прогона.
func _clear_book() -> void:
	var cfg: ConfigFile = ConfigFile.new()
	var path: String = Profile.default_path()
	if Profile.fetch(cfg, path) == OK and cfg.has_section(RecipeAlbum.SECTION):
		cfg.erase_section(RecipeAlbum.SECTION)
		Profile.store(cfg, path)
	RecipeAlbum.forget()


## Число секунд в плашке HUD (−100 — числа нет): плашка обновляется раз в четверть секунды.
func _hint_seconds() -> int:
	var re: RegEx = RegEx.create_from_string("(\\d+) с")
	var m: RegExMatch = re.search(UI.hud.hint_text)
	return int(m.get_string(1)) if m != null else -100


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
