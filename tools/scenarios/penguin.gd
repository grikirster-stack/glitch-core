extends ScenarioBase
## Ледяное зелье Снега (docs/adr/0029-cauldron.md, § 15, этап К3): пингвин.
##  * зелье края: котёл Снега варит «Ледяное зелье», Адского края — «Огненное», луга — «Мышиное»;
##  * предмет: без рецепта, лавок и прилавка, не еда; описание, «где взять» — котёл Снега, шаги
##    с числом секунд;
##  * котёл Снега: по рецепту мира — «Ледяное зелье» и свои слова; E пустой лапой называет
##    рецепт и зелье; книга рецептов и карточка зелья; старая книжка на полке — про ледяное;
##  * выпить: правая кнопка — пингвин на Balance.POTION_TIME секунд; плашка с зельем в лапе, на
##    телефоне его пьют; лапы работают, тело как у котика;
##  * два превращения разом не бывает: второе ледяное, огненное, мышиное зелье и перо пингвин не
##    берёт; саламандра ледяное не пьёт; мышка его не пьёт; птичка и мышка пингвином не станут;
##  * по камню ковыляет (Balance.PENGUIN_WALK_K шага котика); на снегу едет на пузе, как на
##    санках, — без санок в лапе, с горки быстрее бега; котик на том же снегу идёт пешком;
##  * пробивает лёд над озером, ныряет; под водой воздух не кончается, плашка считает секунды;
##    плывёт со скоростью шага (котик — SWIM_SPEED_K), ныряет быстрее котика;
##  * срок вышел подо льдом — пингвин без срока: своя форма в сети, слова и плашка «всплывай»,
##    воздух не кончается; выплыл в прорубь — котик с полным воздухом; срок на суше — сразу
##    котик, перед концом рисунок мигает;
##  * байт формы (5 и 6) в пакетах сети, форма из пакета у клиента; сохранение пингвина;
##  * контроль: у котика подо льдом воздух кончается.
## Зал вырезан в камне под землёй Снега: каменный пол, снежная горка со спуском и выкатом, озеро
## подо льдом вровень с полом.

const HALL_W: int = 52
const HALL_H: int = 10
## Снежная горка: площадка с HILL_FROM на четыре клетки высотой HILL_H, спуск ◣ на HILL_H
## клеток, выкат по снегу до RUN_TO. Левее горки — каменный пол.
const HILL_FROM: int = 15
const HILL_H: int = 5
const RUN_TO: int = 35
## Озеро подо льдом: столбцы POOL_FROM..POOL_TO, вода в POOL_DEEP рядов под ледяной коркой.
const POOL_FROM: int = 38
const POOL_TO: int = 49
const POOL_DEEP: int = 4
## Где пингвин пробивает прорубь.
const HOLE_K: int = 40
## Котёл — на каменном полу; герой у котла стоит в двух клетках от него (E достаёт).
const POT_K: int = 4

var _x0: int = 0
var _floor: int = 0
var _pot_cell: Vector2i = Vector2i.ZERO
var _pot: Cauldron = null


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var home: int = World.world_seed
	make_biome(Biomes.SNOW, Biomes.world_seed(home, Biomes.SNOW))
	await wait(0.3)
	_dig_hall()
	Game.brew_state = 0
	_clear_book()
	_take_all()
	_items()
	await _brew()
	await _drink()
	await _two_forms()
	await _waddle()
	await _belly()
	await _ice()
	await _swim_speed()
	await _wet_end()
	await _land_end()
	await _kept()
	await _control()
	_take_all()
	_clear_book()
	Game.brew_state = 0
	player.penguin_reset()
	player.air = player.max_air()
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	clear_input()
	make_biome(Biomes.MEADOW, home)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ ЗАЛ, ГОРКА И ОЗЕРО

func _dig_hall() -> void:
	var low: int = 0
	_x0 = World.W / 2 + 60
	for x in range(_x0 - 2, _x0 + HALL_W + 2):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 34, World.H - 10)
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)
	# Горка: площадка, под спуском — снег до пола, выкат — снег в ряду пола.
	for x in range(_x0 + HILL_FROM, _x0 + HILL_FROM + 4):
		for y in range(_floor - HILL_H, _floor):
			World.set_tile(x, y, IDs.T.SNOW)
	for i in HILL_H:
		var rx: int = _x0 + HILL_FROM + 4 + i
		World.set_tile(rx, _floor - HILL_H + i, IDs.T.SNOW_RAMP_L)
		for y in range(_floor - HILL_H + i + 1, _floor):
			World.set_tile(rx, y, IDs.T.SNOW)
	for x in range(_x0 + HILL_FROM, _x0 + RUN_TO + 1):
		World.set_tile(x, _floor, IDs.T.SNOW)
	_fill_pool()


## Озеро: ледяная корка вровень с полом, под ней вода, камень по бокам и снизу.
func _fill_pool() -> void:
	for x in range(_x0 + POOL_FROM - 1, _x0 + POOL_TO + 2):
		for y in range(_floor, _floor + POOL_DEEP + 2):
			var edge: bool = x == _x0 + POOL_FROM - 1 or x == _x0 + POOL_TO + 1 or y == _floor + POOL_DEEP + 1
			var t: int = IDs.T.STONE if edge else (IDs.T.ICE if y == _floor else IDs.T.WATER)
			World.set_tile(x, y, t)


# ------------------------------------------------------------------ ПРЕДМЕТ

func _items() -> void:
	ok("своё зелье края: в Снегу — «Ледяное», в Адском краю — «Огненное», на лугу — «Мышиное»",
			Brew.potion_of(Biomes.SNOW) == IDs.I.ICE_POTION and Brew.potion_of(Biomes.HELL) == IDs.I.FIRE_POTION
			and Brew.potion_of(Biomes.MEADOW) == IDs.I.MOUSE_POTION and Brew.is_potion(IDs.I.ICE_POTION))
	var made: bool = false
	for r in DB.recipes:
		if int(r["out"]) == IDs.I.ICE_POTION:
			made = true
	var sold: bool = false
	for g in Farm.GOODS:
		if int(g[0]) == IDs.I.ICE_POTION:
			sold = true
	ok("халявы нет: ледяного зелья нет ни в рецептах, ни в лавках города, ни среди товаров прилавка; оно не еда",
			not made and CityShop.deal_of(IDs.I.ICE_POTION).is_empty() and not sold
			and DB.item_food(IDs.I.ICE_POTION) <= 0.0 and DB.item_place(IDs.I.ICE_POTION) == "wave:penguin")
	var steps: PackedStringArray = ItemNotes.howto(IDs.I.ICE_POTION)
	ok("у зелья описание про пингвина, «где взять» — котёл Снега, шаги с числом секунд",
			ItemNotes.about(IDs.I.ICE_POTION).contains("пингвин") and ItemNotes.how_to_get(IDs.I.ICE_POTION).contains("Снега")
			and steps.size() >= 3 and " ".join(steps).contains("%d секунд" % int(Balance.POTION_TIME)),
			ItemNotes.how_to_get(IDs.I.ICE_POTION))
	ok("числа пингвина: в воде быстрее котика, вверх-вниз тоже, по земле — медленнее",
			Balance.PENGUIN_SWIM_K > Player.SWIM_SPEED_K and Balance.PENGUIN_DIVE_K > 1.0 and Balance.PENGUIN_WALK_K < 1.0)


# ------------------------------------------------------------------ КОТЁЛ СНЕГА

func _brew() -> void:
	_pot_cell = Vector2i(_x0 + POT_K, _floor - 1)
	_pot = put_machine("Cauldron", _pot_cell, 0) as Cauldron
	ok("котёл поставлен в Снегу", _pot != null and World.biome == Biomes.SNOW)
	if _pot == null:
		return
	var recipe: Array = Cauldron.world_recipe()
	ok("рецепт котла — три дара из кладовой Снега", recipe.size() == Brew.PARTS
			and Brew.hits(Brew.larder(Biomes.SNOW), recipe) == Brew.PARTS, Cauldron.names(recipe))
	UI.hud.clear_notes()
	await _brew_fast(recipe)
	ok("три дара рецепта — «Ледяное зелье» тому, кто варил", player.inv.count_of(IDs.I.ICE_POTION) == 1
			and player.inv.count_of(IDs.I.MOUSE_POTION) == 0 and _pot.potions == 1,
			"ледяных %d, мышиных %d" % [player.inv.count_of(IDs.I.ICE_POTION), player.inv.count_of(IDs.I.MOUSE_POTION)])
	ok("рецепт найден, и сказано, что вышло ледяное зелье и что с ним делать", (Game.brew_state & Game.BREW_KNOWN) != 0
			and note_has("Вышло «Ледяное зелье»") and note_has("ныряй подо лёд"), _notes())
	ok("первое зелье Снега — запись в книге рецептов, у зелья карточка книги в журнале", RecipeAlbum.has(Biomes.SNOW)
			and note_has("В книге рецептов новый край: %s" % RecipeAlbum.land_name(Biomes.SNOW))
			and str(UI.journal.recipe_album_lines(IDs.I.ICE_POTION))
				.contains("%s — %s" % [RecipeAlbum.land_name(Biomes.SNOW), Cauldron.names(Cauldron.world_recipe())]), _notes())
	select_empty_slot()
	UI.hud.clear_notes()
	await _tap_e()
	ok("E пустой лапой: котёл называет рецепт края и говорит, что сварит «Ледяное зелье»",
			note_has("Секретный рецепт этого края: %s" % Cauldron.names(recipe)) and note_has("котёл сварит «Ледяное зелье»"), _notes())
	UI.hud.clear_notes()
	await _brew_fast(recipe)
	ok("по найденному рецепту — ещё одно ледяное зелье и своё «Готово»", player.inv.count_of(IDs.I.ICE_POTION) == 2
			and note_has("Готово: «Ледяное зелье»") and note_has("воздух не кончится") and not note_has("найден"), _notes())
	remove_machine(_pot_cell)
	_pot = null
	_sweep()
	# Старая книжка на полке у жителя — про ледяное зелье (тому, у кого котёл был в лапах).
	var house: VillageHouse = Cauldron.book_house()
	if house == null:
		print("  [пингвин] в этом мире Снега книжки с рецептом нет — полку не проверяем")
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
	ok("старая книжка на полке в Снегу — про «Ледяное зелье» и второй дар рецепта", read.contains("Ледяное зелье")
			and read.contains(Cauldron.names([recipe[1]])), read)


# ------------------------------------------------------------------ ВЫПИТЬ

func _drink() -> void:
	_take_all()
	await _stand(6)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.ICE_POTION, 3)
	player.inv.selected = slot
	await wait(0.2)
	ok("плашка с ледяным зельем в лапе: правая кнопка — выпить, нырнёшь подо лёд",
			UI.hud.hint_text.contains("выпить зелье") and UI.hud.hint_text.contains("подо лёд"), UI.hud.hint_text)
	ok("на телефоне его пьют, а не машут им", player.drinks_in_hand() and player.wave_kind() == "penguin")
	UI.hud.clear_notes()
	var turns: int = player.penguin_turns
	aim(player.global_position + Vector2(260.0, -60.0))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var became: bool = await wait_until(func() -> bool: return player.is_penguin(), 1.0)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("правая кнопка мыши — и герой пингвин", became and player.penguin_turns == turns + 1
			and not player.is_mouse() and not player.is_salamander() and not player.is_bird())
	ok("зелье потрачено одно, срок — как в балансе", player.inv.count_of(IDs.I.ICE_POTION) == 2
			and player.penguin_t > Balance.POTION_TIME - 1.5 and player.penguin_t <= Balance.POTION_TIME,
			"зелий %d, осталось %.1f с" % [player.inv.count_of(IDs.I.ICE_POTION), player.penguin_t])
	ok("герою сказано, что он пингвин и что под водой воздух не кончается", note_has("Ты пингвин")
			and note_has("воздух не кончается"), _notes())
	ok("лапы у пингвина работают, тело — как у котика", not player.is_shaped() and player.transformed()
			and player.land_formed() and player.body == Player.SIZE)


# ------------------------------------------------------------------ ДВА ПРЕВРАЩЕНИЯ

func _two_forms() -> void:
	_take_all()
	await _penguin_at(6)
	var left: float = player.penguin_t
	aim(player.global_position + Vector2(260.0, -60.0))
	for id in [IDs.I.ICE_POTION, IDs.I.FIRE_POTION, IDs.I.MOUSE_POTION, IDs.I.FEATHER]:
		_hand(int(id), 1)
		UI.hud.clear_notes()
		await _rmb()
		ok("пингвин не берёт «%s»: вещь цела, он всё ещё пингвин, сказано почему" % DB.item_name(int(id)),
				player.inv.count_of(int(id)) == 1 and player.is_penguin() and not player.is_salamander()
				and not player.is_mouse() and not player.is_bird() and player.penguin_t < left
				and note_has("два превращения разом не бывает"), _notes())
		_take(int(id))
	# Саламандра ледяное не пьёт.
	player.penguin_reset()
	player.salamander_begin()
	_hand(IDs.I.ICE_POTION, 1)
	UI.hud.clear_notes()
	await _rmb()
	ok("саламандра ледяное зелье не пьёт и слышит почему", player.inv.count_of(IDs.I.ICE_POTION) == 1
			and player.is_salamander() and not player.is_penguin() and note_has("два превращения разом не бывает"), _notes())
	player.salamander_reset()
	# Мышка: лапки малы — ледяное зелье не пьёт.
	player.mouse_begin()
	await _rmb()
	ok("мышка ледяное зелье не пьёт: оно цело, мышка не стала пингвином", player.inv.count_of(IDs.I.ICE_POTION) == 1
			and player.is_mouse() and not player.is_penguin())
	_take(IDs.I.ICE_POTION)
	player.penguin_begin()
	var mouse_ice: bool = player.is_penguin()
	player.mouse_reset()
	player.bird_begin()
	player.penguin_begin()
	var bird_ice: bool = player.is_penguin()
	player.bird_end()
	ok("ни мышка, ни птичка пингвином не становятся и по слову игры", not mouse_ice and not bird_ice)
	await _stand(6)


# ------------------------------------------------------------------ ПО КАМНЮ И ПО СНЕГУ

func _waddle() -> void:
	await _stand(1)
	var cat_speed: float = await _walk_speed()
	await _penguin_at(1)
	var penguin_speed: float = await _walk_speed()
	ok("по камню пингвин ковыляет: шаг — доля шага котика из баланса",
			absf(penguin_speed / maxf(cat_speed, 1.0) - Balance.PENGUIN_WALK_K) < 0.06,
			"%.0f против %.0f px/с" % [penguin_speed, cat_speed])
	ok("на камне пингвин не едет на пузе", player.ride_gear() == 0)


func _belly() -> void:
	# Котик на снежной площадке без санок идёт пешком.
	await _stand_on(_x0 + HILL_FROM + 2, _floor - HILL_H)
	select_empty_slot()
	await wait(0.2)
	ok("котик на снегу без санок в лапе идёт пешком (контроль)", not player.ski_pose() and player.ride_gear() == 0)
	# Пингвин на той же площадке — на пузе, как на санках, хоть лапа пуста.
	player.penguin_begin()
	await wait(0.3)
	ok("пингвин на снегу едет на пузе, как на санках, — без санок в лапе", player.ski_pose()
			and player.ride_gear() == IDs.I.SLED and player.inv.selected_stack().is_empty())
	# Толчок к спуску (по ровному санки тормозит трение) — дальше пингвин едет сам.
	var ramp_x: float = float((_x0 + HILL_FROM + 4) * World.TILE)
	hold(KEY_D)
	await wait_until(func() -> bool: return player.global_position.x > ramp_x + 6.0, 3.0)
	release(KEY_D)
	var top: float = 0.0
	var bottom_x: float = float((_x0 + HILL_FROM + 4 + HILL_H) * World.TILE)
	var t0: float = now()
	while now() - t0 < 5.0 and player.global_position.x < bottom_x + 32.0:
		top = maxf(top, absf(player.vel.x))
		await get_tree().physics_frame
	ok("с горки пингвин разгоняется на пузе быстрее бега котика", top > Player.SPRINT_SPEED,
			"скорость %.0f px/с" % top)
	await _stand(6)


# ------------------------------------------------------------------ ПОДО ЛЬДОМ

func _ice() -> void:
	await _stand_on(_x0 + HOLE_K, _floor)
	player.penguin_begin()
	await wait(0.2)
	var hole: Vector2i = Vector2i(_x0 + HOLE_K, _floor)
	aim(World.cell_to_world(hole))
	select_empty_slot()
	press_mouse(MOUSE_BUTTON_LEFT)
	var limit: float = DB.tile_hard(IDs.T.ICE) / maxf(0.1, player.dig_k()) + 2.0
	var broke: bool = await wait_until(func() -> bool: return World.get_tile_v(hole) != IDs.T.ICE, limit)
	release_mouse(MOUSE_BUTTON_LEFT)
	var wet: bool = await wait_until(func() -> bool: return player.in_water(), 2.0)
	ok("пингвин пробил лёд лапами и нырнул в прорубь", broke and wet)
	# Под лёд: вниз и вправо.
	hold(KEY_S)
	hold(KEY_D)
	await wait(0.6)
	release(KEY_D)
	await wait(0.2)
	release(KEY_S)
	var col: int = World.world_to_cell(player.global_position).x
	ok("пингвин под водой подо льдом", player.head_in_water() and World.get_tile(col, _floor) == IDs.T.ICE,
			"столбец %d, над ним %d" % [col, World.get_tile(col, _floor)])
	aim(player.global_position + Vector2(0.0, -40.0))
	await wait(2.0)
	ok("под водой воздух у пингвина не кончается", player.head_in_water() and player.air >= player.max_air() - 0.01,
			"воздух %.1f из %.1f" % [player.air, player.max_air()])
	ok("плашка в воде считает секунды пингвина", UI.hud.hint_text.contains("Ты пингвин")
			and absi(_hint_seconds() - ceili(player.penguin_t)) <= 1, UI.hud.hint_text)
	# Нырок: S — вниз быстрее котика.
	var dive: float = await _dive_speed()
	ok("S — пингвин ныряет быстрее котика", dive > Player.SWIM_DOWN * 1.15, "%.0f px/с, котик — %.0f" % [dive, Player.SWIM_DOWN])
	await _stand(6)


func _swim_speed() -> void:
	await _stand(6)
	_deep_at(POOL_FROM + 1)
	player.air = player.max_air()
	await wait(0.1)
	var cat_speed: float = await _water_speed()
	var cat_dive: float = await _dive_speed()
	await _penguin_at(6)
	_deep_at(POOL_FROM + 1)
	await wait(0.1)
	var penguin_speed: float = await _water_speed()
	ok("в воде пингвин плывёт со скоростью шага по земле, котик — медленнее",
			cat_speed > 0.0 and absf(penguin_speed / Player.SPEED - Balance.PENGUIN_SWIM_K) < 0.1
			and penguin_speed > cat_speed * 1.4, "%.0f против %.0f px/с" % [penguin_speed, cat_speed])
	ok("котик ныряет не быстрее, чем в балансе (контроль)", cat_dive <= Player.SWIM_DOWN + 1.0, "%.0f px/с" % cat_dive)
	player.air = player.max_air()
	await _stand(6)


# ------------------------------------------------------------------ СРОК ВЫШЕЛ

func _wet_end() -> void:
	await _penguin_at(6)
	_deep_at(POOL_TO - 3)
	await wait(0.2)
	UI.hud.clear_notes()
	player.penguin_t = 0.2
	var wet: bool = await wait_until(func() -> bool: return player.penguin_wet, 1.0)
	ok("срок вышел подо льдом: герой остаётся пингвином без срока, и ему сказано всплывать",
			wet and player.is_penguin() and player.penguin_t <= 0.0 and note_has("всплывай")
			and not note_has("снова котик"), _notes())
	ok("по сети это своя форма — «пингвин под водой без срока»", player.net_form() == Player.FORM_WET
			and int(player.net_state_row(0)["form"]) == Player.FORM_WET and int(player.net_own(0, 0, false)["form"]) == Player.FORM_WET)
	aim(player.global_position + Vector2(0.0, -40.0))
	await wait(1.5)
	ok("пингвин без срока подо льдом: воздух не кончается, плашка велит всплывать", player.is_penguin()
			and player.head_in_water() and player.air >= player.max_air() - 0.01 and UI.hud.hint_text.contains("всплывай"),
			"воздух %.1f, «%s»" % [player.air, UI.hud.hint_text])
	# К проруби — и наверх.
	var hole_x: float = float((_x0 + HOLE_K) * World.TILE) + 8.0
	UI.hud.clear_notes()
	hold(KEY_A)
	await wait_until(func() -> bool: return absf(player.global_position.x - hole_x) < 5.0, 3.0)
	release(KEY_A)
	var up: bool = await wait_until(func() -> bool: return not player.is_penguin(), 3.0)
	ok("выплыл в прорубь — снова котик с полным воздухом, и ему об этом сказано", up and player.net_form() == 0
			and player.air >= player.max_air() - 0.01 and note_has("снова котик"), _notes())
	await _stand(6)


func _land_end() -> void:
	await _penguin_at(6)
	ok("пока до конца далеко, рисунок не мигает", not player.penguin_blinks())
	player.penguin_t = Balance.POTION_WARN + 0.2
	UI.hud.clear_notes()
	var blinked: bool = false
	var steady: bool = false
	var t0: float = now()
	while player.is_penguin() and now() - t0 < Balance.POTION_WARN + 2.0:
		if player.penguin_t > 0.0 and player.penguin_t <= Balance.POTION_WARN:
			if player.penguin_blinks():
				blinked = true
			else:
				steady = true
		await get_tree().physics_frame
	ok("последние секунды рисунок мигает: кадр пингвин, кадр котик", blinked and steady)
	ok("срок вышел на суше — сразу котик, без «всплывай», и ему сказано", not player.is_penguin()
			and not player.penguin_wet and note_has("снова котик") and not note_has("всплывай"), _notes())


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

func _kept() -> void:
	await _penguin_at(6)
	var row: Dictionary = player.net_state_row(0)
	var own: Dictionary = player.net_own(0, 0, false)
	ok("по сети: байт формы «пингвин» — и в строке состояния, и владельцу; пакеты его доносят",
			player.net_form() == Player.FORM_PENGUIN and int(row["form"]) == Player.FORM_PENGUIN
			and int(own["form"]) == Player.FORM_PENGUIN
			and int(NetCodec.decode_own(NetCodec.encode_own(own)).get("form", 0)) == Player.FORM_PENGUIN
			and int(NetCodec.decode_state(NetCodec.encode_state(1, [row], [], []))["players"][0]["form"]) == Player.FORM_PENGUIN)
	player.penguin_reset()
	player._net_apply_form(Player.FORM_PENGUIN)
	var as_penguin: bool = player.is_penguin() and player.penguin_t > 0.0
	player._net_apply_form(Player.FORM_WET)
	var as_wet: bool = player.penguin_wet and player.penguin_t <= 0.0
	player._net_apply_form(Player.FORM_SALAMANDER)
	var to_fire: bool = player.is_salamander() and not player.is_penguin()
	player._net_apply_form(0)
	ok("форма из пакета: пингвин, без срока, саламандра вместо пингвина, снова котик", as_penguin and as_wet
			and to_fire and not player.is_penguin() and not player.is_salamander())
	player.mouse_begin()
	player._net_apply_form(Player.FORM_PENGUIN)
	ok("пакет «пингвин» у мышки: форму решает хост — герой пингвин", player.is_penguin() and not player.is_mouse())
	player._net_apply_form(0)
	player.penguin_begin()
	player.penguin_t = 12.0
	var saved: Dictionary = player.save_state()
	player.penguin_reset()
	player.load_state(saved)
	ok("сохранение: записался пингвином — пингвином и загрузился, с тем же остатком", player.is_penguin()
			and absf(player.penguin_t - 12.0) < 0.1 and not player.penguin_wet, "осталось %.1f с" % player.penguin_t)
	player.penguin_t = 0.0
	player.penguin_wet = true
	saved = player.save_state()
	player.penguin_reset()
	player.load_state(saved)
	ok("записался пингвином без срока — так и загрузился", player.penguin_wet and player.penguin_t <= 0.0)
	player.load_state({"pos": player.global_position})
	ok("запись героя до зелья читается: он котик", not player.is_penguin())
	player.penguin_reset()
	await _stand(6)


# ------------------------------------------------------------------ КОНТРОЛЬ

func _control() -> void:
	await _stand(6)
	_deep_at(POOL_TO - 3)
	player.air = player.max_air()
	await wait(1.5)
	ok("у котика подо льдом воздух кончается (контроль)", player.head_in_water() and player.air < player.max_air() - 1.0,
			"воздух %.1f из %.1f" % [player.air, player.max_air()])
	player.air = player.max_air()
	await _stand(6)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Поставить героя-котика на пол зала в k клетках от левой стены и дождаться, пока встанет.
func _stand(k: int) -> void:
	await _stand_on(_x0 + k, _floor)


## Поставить героя-котика в столбец x на пол floor_row и дождаться, пока встанет.
func _stand_on(x: int, floor_row: int) -> void:
	clear_input()
	player.mouse_reset()
	player.salamander_reset()
	player.penguin_reset()
	player.bird_end()
	player.feather_fall = false
	player.hp = Player.MAX_HP
	player.air = player.max_air()
	player.invuln = 1.0e9
	player.global_position = Vector2(float(x * World.TILE) + 8.0, float(floor_row * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


## Герой — пингвин с полным сроком, стоит в k клетках от левой стены.
func _penguin_at(k: int) -> void:
	await _stand(k)
	player.penguin_begin()
	await wait(0.2)


## Герой в воде с головой: второй ряд воды под льдом, столбец k от левой стены.
func _deep_at(k: int) -> void:
	clear_input()
	player.global_position = Vector2(float((_x0 + k) * World.TILE) + 8.0, float((_floor + 2) * World.TILE) + 8.0)
	player.vel = Vector2.ZERO


## Скорость шага вправо по полу зала, px/с.
func _walk_speed() -> float:
	hold(KEY_D)
	await wait(0.35)
	var x1: float = player.global_position.x
	var t1: float = now()
	await wait(0.6)
	var speed: float = (player.global_position.x - x1) / (now() - t1)
	release(KEY_D)
	await wait(0.2)
	return speed


## Скорость вправо под водой, px/с; −1 — вынырнул, замер не в счёт.
func _water_speed() -> float:
	hold(KEY_D)
	await wait(0.3)
	var x1: float = player.global_position.x
	var t1: float = now()
	await wait(0.5)
	var speed: float = (player.global_position.x - x1) / (now() - t1)
	var inside: bool = player.in_water()
	release(KEY_D)
	await wait(0.2)
	return speed if inside else -1.0


## Самая большая скорость вниз за 0,35 с с зажатой S (с середины озера), px/с.
func _dive_speed() -> float:
	_deep_at(POOL_FROM + 6)
	player.global_position.y -= 8.0
	await wait(0.05)
	var top: float = 0.0
	hold(KEY_S)
	var t0: float = now()
	while now() - t0 < 0.35:
		top = maxf(top, player.vel.y)
		await get_tree().physics_frame
	release(KEY_S)
	await wait(0.1)
	return top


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
	await _stand(6)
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
	var ids: Array = [IDs.I.ICE_POTION, IDs.I.FIRE_POTION, IDs.I.MOUSE_POTION, IDs.I.CAULDRON, IDs.I.FEATHER, IDs.I.ICE]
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


## Пустой короб из воздуха [x0..x1] × [y0..y1) в каменной рамке, пол — y1.
func _carve_box(x0: int, x1: int, y0: int, y1: int) -> void:
	for x in range(x0 - 1, x1 + 2):
		for y in range(y0 - 1, y1 + 1):
			var edge: bool = x == x0 - 1 or x == x1 + 1 or y == y0 - 1 or y == y1
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)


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
