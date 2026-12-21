extends ScenarioBase
## Песчаное зелье Костяного края (docs/adr/0029-cauldron.md, § 22, этап К3; #1283): ящерица-песчанка.
##  * зелье края: котёл Костяного края варит «Песчаное зелье», остальные края — своё, луг — мышиное;
##  * предмет: без рецепта, лавок и прилавка, не еда; описание, «где взять» — котёл Костяного края, шаги;
##  * котёл: по рецепту мира — «Песчаное зелье» и свои слова; E пустой лапой называет рецепт и зелье;
##    книга рецептов и карточка зелья;
##  * выпить: правая кнопка — ящерица на Balance.POTION_TIME секунд; плашка с зельем в лапе, на телефоне
##    его пьют; лапы работают, тело — котика; плашка считает секунды;
##  * два превращения разом не бывает; мышка, птичка, улитка, мячик и белка ящерицей не станут;
##  * чутьё: кости в песчанике в двенадцати клетках — в тумане у котика (контроль), у ящерицы
##    проступили; песчаник рядом и кости дальше круга — в тумане;
##  * песок: котик на песке «вниз» стоит (контроль); ящерица «вниз» — нырнула, плывёт вниз, вбок и
##    вверх, без нажатий стоит на месте; песчаник — тоже плывёт; камень — стена и для неё; падения в
##    песке нет; у поверхности прыжок — выскочила и стоит на песке;
##  * песчаный столбик на каменном полу: котик упирается (контроль), ящерица проплывает насквозь;
##  * срок вышел в песке — ящерица без срока (форма 11), сказано выбираться, сама ползёт вверх;
##    выбралась — котик; срок вышел на воздухе — сразу котик и сказано, сколько костей почуяла;
##    перед концом рисунок мигает;
##  * хост: ящерице в песке место правдоподобно, котику там — стена, камень — стена обоим;
##  * байт формы 10 и 11 в пакетах сети, форма из пакета у клиента; сохранение ящерицы (и без срока).
## Зал вырыт глубоко под землёй (туман — Balance.FOG_RADIUS): слева каменный пол с котлом и песчаным
## столбиком, справа — ванна песка вровень с полом, под песком песчаник, в песчанике — кости.

## Ширина зала и его высота над полом, клеток.
const HALL_W: int = 34
const HALL_H: int = 6
## Где стоит герой у котла, где котёл и песчаный столбик: столбцы от левой стены.
const HERO: int = 4
const POT: int = 2
const PILLAR: int = 8
## Песчаная ванна: столбцы от левой стены; песок — SAND_D клеток вглубь, ниже — песчаник SANDSTONE_D.
const POOL_L: int = 12
const POOL_R: int = 33
const SAND_D: int = 4
const SANDSTONE_D: int = 4
## Где ящерица нюхает: столбец ванны.
const SNIFF: int = POOL_L + 2

var _x0: int = 0
var _floor: int = 0
var _pot_cell: Vector2i = Vector2i.ZERO
var _pot: Cauldron = null
var _near: Array = []
var _stone: Vector2i = Vector2i.ZERO
var _far: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	Game.fish_in_scenario = false
	await wait(0.3)
	var home: int = World.world_seed
	make_biome(Biomes.BONES, Biomes.world_seed(home, Biomes.BONES))
	Game.time_of_day = 0.3
	await wait(0.3)
	_dig_hall()
	Game.brew_state = 0
	_clear_book()
	_take_all()
	_items()
	await _brew()
	await _drink()
	await _two_forms()
	await _sense()
	await _dive()
	await _pillar()
	await _sanded()
	await _over()
	_host()
	await _kept()
	_take_all()
	_clear_book()
	Game.brew_state = 0
	player.lizard_reset()
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	clear_input()
	make_biome(Biomes.MEADOW, home)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ ЗАЛ, ПЕСОК И КОСТИ

func _dig_hall() -> void:
	var low: int = 0
	_x0 = World.W / 2 + 70
	for x in range(_x0 - 2, _x0 + HALL_W + 24):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 34, World.H - 16)
	var bottom: int = _floor + SAND_D + SANDSTONE_D
	# Сплошной камень вокруг: ни пещер, ни чужого песка, ни чужих костей.
	for x in range(_x0 - 3, _x0 + HALL_W + 24):
		for y in range(_floor - HALL_H - 4, bottom + 4):
			World.set_tile(x, y, IDs.T.STONE)
	for x in range(_x0, _x0 + HALL_W):
		for y in range(_floor - HALL_H, _floor):
			World.set_tile(x, y, IDs.T.AIR)
	for x in range(_x0 + POOL_L, _x0 + POOL_R + 1):
		for y in range(_floor, bottom):
			World.set_tile(x, y, IDs.T.SAND if y < _floor + SAND_D else IDs.T.SANDSTONE)
	for dy in range(1, 4):
		World.set_tile(_x0 + PILLAR, _floor - dy, IDs.T.SAND)
	var deep: int = _floor + SAND_D + 2
	_near = [Vector2i(_x0 + SNIFF + 8, deep), Vector2i(_x0 + SNIFF + 9, deep), Vector2i(_x0 + SNIFF + 8, deep + 1)]
	for c in _near:
		World.set_tile(c.x, c.y, IDs.T.FOSSIL)
	_stone = Vector2i(_x0 + SNIFF + 8, deep - 1)
	_far = Vector2i(_x0 + POOL_R - 1, deep)
	World.set_tile(_far.x, _far.y, IDs.T.FOSSIL)


## Закрыть клетки туманом заново: чутьё открывает только неразведанное.
func _hide(cells: Array) -> void:
	for c in cells:
		var cell: Vector2i = c
		World.explored[cell.y * World.W + cell.x] = 0


func _explored(cells: Array) -> bool:
	for c in cells:
		if not World.is_explored(c):
			return false
	return true


# ------------------------------------------------------------------ ПРЕДМЕТ

func _items() -> void:
	ok("своё зелье края: в Костяном краю — «Песчаное», в Ёлочном лесу — «Лесное», в Горах — «Горное», на лугу — «Мышиное»",
			Brew.potion_of(Biomes.BONES) == IDs.I.SAND_POTION and Brew.potion_of(Biomes.FOREST) == IDs.I.FOREST_POTION
			and Brew.potion_of(Biomes.MOUNTAINS) == IDs.I.MOUNTAIN_POTION and Brew.potion_of(Biomes.MEADOW) == IDs.I.MOUSE_POTION
			and Brew.is_potion(IDs.I.SAND_POTION) and Brew.flask_of(IDs.I.SAND_POTION) == IDs.I.FLASK_SAND)
	var made: bool = false
	for r in DB.recipes:
		if int(r["out"]) == IDs.I.SAND_POTION:
			made = true
	var sold: bool = false
	for g in Farm.GOODS:
		if int(g[0]) == IDs.I.SAND_POTION:
			sold = true
	ok("халявы нет: песчаного зелья нет ни в рецептах, ни в лавках города, ни среди товаров прилавка; оно не еда",
			not made and CityShop.deal_of(IDs.I.SAND_POTION).is_empty() and not sold
			and DB.item_food(IDs.I.SAND_POTION) <= 0.0 and DB.item_place(IDs.I.SAND_POTION) == "wave:lizard")
	var steps: PackedStringArray = ItemNotes.howto(IDs.I.SAND_POTION)
	ok("у зелья описание про ящерицу, «где взять» — котёл Костяного края, шаги с числом секунд",
			ItemNotes.about(IDs.I.SAND_POTION).contains("ящерица") and ItemNotes.how_to_get(IDs.I.SAND_POTION).contains("Костяного края")
			and steps.size() >= 3 and " ".join(steps).contains("%d секунд" % int(Balance.POTION_TIME)),
			ItemNotes.how_to_get(IDs.I.SAND_POTION))
	ok("числа ящерицы: в песке быстрее, чем котик в воде; кости чует дальше обзора под землёй",
			Balance.LIZARD_SAND_K > Player.SWIM_SPEED_K and Balance.LIZARD_SENSE_RADIUS > Balance.FOG_RADIUS
			and Balance.LIZARD_SENSE_PERIOD > 0.0)


# ------------------------------------------------------------------ КОТЁЛ КОСТЯНОГО КРАЯ

func _brew() -> void:
	_pot_cell = Vector2i(_x0 + POT, _floor - 1)
	_pot = put_machine("Cauldron", _pot_cell, 0) as Cauldron
	ok("котёл поставлен в Костяном краю", _pot != null and World.biome == Biomes.BONES)
	if _pot == null:
		return
	var recipe: Array = Cauldron.world_recipe()
	ok("рецепт котла — три дара из кладовой Костяного края", recipe.size() == Brew.PARTS
			and Brew.hits(Brew.larder(Biomes.BONES), recipe) == Brew.PARTS, Cauldron.names(recipe))
	UI.hud.clear_notes()
	await _brew_fast(recipe)
	ok("три дара рецепта — «Песчаное зелье» тому, кто варил", player.inv.count_of(IDs.I.SAND_POTION) == 1
			and player.inv.count_of(IDs.I.MOUSE_POTION) == 0 and _pot.potions == 1,
			"песчаных %d, мышиных %d" % [player.inv.count_of(IDs.I.SAND_POTION), player.inv.count_of(IDs.I.MOUSE_POTION)])
	ok("рецепт найден, и сказано, что вышло песчаное зелье и что с ним делать", (Game.brew_state & Game.BREW_KNOWN) != 0
			and note_has("Вышло «Песчаное зелье»") and note_has("ищи кости в песчанике"), _notes())
	ok("первое зелье края — запись в книге рецептов, у зелья карточка книги в журнале", RecipeAlbum.has(Biomes.BONES)
			and note_has("В книге рецептов новый край: %s" % RecipeAlbum.land_name(Biomes.BONES))
			and str(UI.journal.recipe_album_lines(IDs.I.SAND_POTION))
				.contains("%s — %s" % [RecipeAlbum.land_name(Biomes.BONES), Cauldron.names(Cauldron.world_recipe())]), _notes())
	select_empty_slot()
	UI.hud.clear_notes()
	await _tap_e()
	ok("E пустой лапой: котёл называет рецепт края и говорит, что сварит «Песчаное зелье»",
			note_has("Секретный рецепт этого края: %s" % Cauldron.names(recipe)) and note_has("котёл сварит «Песчаное зелье»"), _notes())
	UI.hud.clear_notes()
	await _brew_fast(recipe)
	ok("по найденному рецепту — ещё одно песчаное зелье и своё «Готово»", player.inv.count_of(IDs.I.SAND_POTION) == 2
			and note_has("Готово: «Песчаное зелье»") and note_has("поплывёшь сквозь песок") and not note_has("найден"), _notes())
	remove_machine(_pot_cell)
	_pot = null
	_sweep()


# ------------------------------------------------------------------ ВЫПИТЬ

func _drink() -> void:
	_take_all()
	await _stand(HERO)
	var cat_dig: float = player.dig_k()
	_hand(IDs.I.SAND_POTION, 3)
	await wait(0.3)
	ok("плашка с песчаным зельем в лапе: правая кнопка — выпить, поплывёшь ящеркой",
			UI.hud.hint_text.contains("выпить зелье") and UI.hud.hint_text.contains("ящеркой"), UI.hud.hint_text)
	ok("на телефоне его пьют, а не машут им", player.drinks_in_hand() and player.wave_kind() == "lizard")
	UI.hud.clear_notes()
	var turns: int = player.lizard_turns
	aim(player.global_position + Vector2(-60.0, -60.0))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var became: bool = await wait_until(func() -> bool: return player.is_lizard(), 1.0)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("правая кнопка мыши — и герой ящерица", became and player.lizard_turns == turns + 1
			and not player.is_mouse() and not player.is_mole() and not player.is_squirrel())
	ok("зелье потрачено одно, срок — как в балансе", player.inv.count_of(IDs.I.SAND_POTION) == 2
			and player.lizard_t > Balance.POTION_TIME - 1.5 and player.lizard_t <= Balance.POTION_TIME,
			"зелий %d, осталось %.1f с" % [player.inv.count_of(IDs.I.SAND_POTION), player.lizard_t])
	ok("герою сказано, что он ящерица, как нырнуть в песок и что кости видно издалека", note_has("Ты ящерица-песчанка")
			and note_has("«Вниз» на песке") and note_has("Кости в породе"), _notes())
	ok("лапы у ящерицы работают, тело — как у котика, копает она как котик", not player.is_shaped()
			and player.transformed() and player.land_formed() and player.body == Player.SIZE
			and is_equal_approx(player.dig_k(), cat_dig), "копка %.2f, у котика %.2f" % [player.dig_k(), cat_dig])
	select_empty_slot()
	await wait(0.4)
	ok("когда сказать больше нечего, плашка считает секунды ящерицы и зовёт в песок", UI.hud.hint_text.contains("Ты ящерица")
			and UI.hud.hint_text.contains("нырнёшь") and absi(_hint_seconds() - ceili(player.lizard_t)) <= 1, UI.hud.hint_text)


# ------------------------------------------------------------------ ДВА ПРЕВРАЩЕНИЯ

func _two_forms() -> void:
	_take_all()
	await _lizard_at(HERO)
	var left: float = player.lizard_t
	aim(player.global_position + Vector2(-60.0, -60.0))
	for id in [IDs.I.SAND_POTION, IDs.I.FOREST_POTION, IDs.I.MOUSE_POTION, IDs.I.FEATHER]:
		_hand(int(id), 1)
		UI.hud.clear_notes()
		await _rmb()
		ok("ящерица не берёт «%s»: вещь цела, она всё ещё ящерица, сказано почему" % DB.item_name(int(id)),
				player.inv.count_of(int(id)) == 1 and player.is_lizard() and not player.is_squirrel()
				and not player.is_mouse() and not player.is_bird() and player.lizard_t < left
				and note_has("два превращения разом не бывает"), _notes())
		_take(int(id))
	player.lizard_reset()
	player.mole_begin()
	_hand(IDs.I.SAND_POTION, 1)
	UI.hud.clear_notes()
	await _rmb()
	ok("крот песчаное зелье не пьёт и слышит почему", player.inv.count_of(IDs.I.SAND_POTION) == 1
			and player.is_mole() and not player.is_lizard() and note_has("два превращения разом не бывает"), _notes())
	player.mole_reset()
	_take(IDs.I.SAND_POTION)
	var became: Array = []
	player.mouse_begin()
	player.lizard_begin()
	became.append(player.is_lizard())
	player.mouse_reset()
	player.bird_begin()
	player.lizard_begin()
	became.append(player.is_lizard())
	player.bird_end()
	player.snail_begin()
	player.lizard_begin()
	became.append(player.is_lizard())
	player.snail_reset()
	player.squirrel_begin()
	player.lizard_begin()
	became.append(player.is_lizard())
	player.squirrel_reset()
	ok("ни мышка, ни птичка, ни улитка, ни белка ящерицей не становятся и по слову игры", not became.has(true), str(became))
	await _stand(HERO)


# ------------------------------------------------------------------ ЧУТЬЁ

func _sense() -> void:
	await _stand(SNIFF)
	var all: Array = _near.duplicate()
	all.append(_stone)
	all.append(_far)
	_hide(all)
	await wait(1.0)
	ok("котик на песке кости в песчанике в дюжине клеток не видит: они в тумане (контроль)",
			not World.is_explored(_near[0]) and not World.is_explored(_far))
	var found0: int = player.lizard_found_all
	player.lizard_begin()
	var seen: bool = await wait_until(func() -> bool: return _explored(_near), 1.0)
	ok("ящерица чует кости: окаменелости в песчанике проступили в тумане сразу", seen
			and player.lizard_found_all >= found0 + _near.size(), "открыто %d" % (player.lizard_found_all - found0))
	ok("песчаник рядом с костями остался в тумане: открываются только кости", not World.is_explored(_stone))
	ok("кости дальше круга чутья — тоже в тумане", not World.is_explored(_far))
	player.lizard_reset()


# ------------------------------------------------------------------ ПЕСОК

func _dive() -> void:
	# Контроль: котик на песке жмёт «вниз» — стоит.
	await _stand(SNIFF)
	var top: float = _feet()
	hold(KEY_S)
	await wait(0.6)
	release(KEY_S)
	ok("котик на песке «вниз» стоит на песке (контроль)", player.on_ground and absf(_feet() - top) < 1.0
			and not player.in_sand(), "ступни %.1f, песок %.1f" % [_feet(), top])
	player.lizard_begin()
	var dives: int = player.lizard_dives
	var hp0: float = player.hp
	hold(KEY_S)
	var under: bool = await wait_until(func() -> bool: return player.in_sand() and player.head_in_sand(), 1.5)
	await wait(0.25)
	release(KEY_S)
	ok("ящерица «вниз» на песке — нырнула с головой", under and player.lizard_dives == dives + 1
			and _feet() > top + 16.0, "ступни на %.1f px ниже песка" % (_feet() - top))
	await wait(0.2)
	var still: Vector2 = player.global_position
	await wait(0.6)
	ok("в песке без нажатий ящерица стоит, где была: не тонет и не всплывает",
			player.global_position.distance_to(still) < 1.5 and player.in_sand(), "сдвиг %.1f px" % player.global_position.distance_to(still))
	ok("плашка в песке: плыви куда хочешь", UI.hud.hint_text.contains("Ты в песке"), UI.hud.hint_text)
	var x0: float = player.global_position.x
	hold(KEY_D)
	await wait(0.6)
	release(KEY_D)
	ok("вбок ящерица плывёт сквозь песок", player.global_position.x > x0 + 40.0 and player.in_sand(),
			"на %.1f px" % (player.global_position.x - x0))
	hold(KEY_S)
	var deep: bool = await wait_until(func() -> bool: return World.get_tile_v(World.world_to_cell(player.global_position)) == IDs.T.SANDSTONE, 2.0)
	ok("вниз — сквозь песок в песчаник", deep, str(World.world_to_cell(player.global_position)))
	await wait(1.2)
	release(KEY_S)
	var bottom: float = float((_floor + SAND_D + SANDSTONE_D) * World.TILE)
	ok("камень под песчаником — стена и для ящерицы", _feet() <= bottom + 0.5 and _feet() > bottom - 4.0,
			"ступни %.1f, камень %.1f" % [_feet(), bottom])
	ok("в песке падения нет: здоровье то же", is_equal_approx(player.hp, hp0), "%.1f → %.1f" % [hp0, player.hp])
	hold(KEY_W)
	var near_top: bool = await wait_until(func() -> bool: return not player.head_in_sand(), 3.0)
	release(KEY_W)
	await wait(0.05)
	hold(KEY_SPACE)
	await wait(0.1)
	release(KEY_SPACE)
	var out: bool = await wait_until(func() -> bool: return player.on_ground and not player.in_sand(), 2.0)
	ok("вверх — к поверхности, прыжок у поверхности — выскочила и стоит на песке", near_top and out
			and absf(_feet() - top) < 1.0, "ступни %.1f, песок %.1f" % [_feet(), top])
	player.lizard_reset()


## Песчаный столбик на каменном полу: котик в него упирается, ящерица проплывает насквозь.
func _pillar() -> void:
	var wall: float = float((_x0 + PILLAR) * World.TILE)
	await _stand(HERO)
	hold(KEY_D)
	await wait(1.0)
	release(KEY_D)
	ok("котик в песчаный столбик упирается (контроль)", player.global_position.x + Player.SIZE.x * 0.5 <= wall + 0.5,
			"%.1f, столбик с %.1f" % [player.global_position.x, wall])
	await _lizard_at(HERO)
	var dives: int = player.lizard_dives
	hold(KEY_D)
	var through: bool = await wait_until(func() -> bool:
		return player.global_position.x - Player.SIZE.x * 0.5 > wall + float(World.TILE), 3.0)
	release(KEY_D)
	await wait(0.3)
	ok("ящерица шагнула в песчаный столбик — проплыла насквозь и стоит на полу за ним", through
			and player.lizard_dives == dives + 1 and player.on_ground and not player.in_sand(),
			"%.1f, столбик с %.1f" % [player.global_position.x, wall])
	player.lizard_reset()


# ------------------------------------------------------------------ КОНЕЦ ЗЕЛЬЯ

func _sanded() -> void:
	await _lizard_at(SNIFF)
	var top: float = _feet()
	hold(KEY_S)
	await wait_until(func() -> bool: return player.head_in_sand() and _feet() > top + 24.0, 2.0)
	release(KEY_S)
	await wait(0.2)
	player.lizard_found = 2
	UI.hud.clear_notes()
	# Рядом с закопанной ящерицей — сундук (на сиде 2024 у песка стоит сундук руины): плашка всё
	# равно про песок — выбраться важнее, чем открыть сундук.
	var chest_at: Vector2i = World.world_to_cell(player.global_position) + Vector2i(1, 0)
	var chest_was: int = World.get_tile_v(chest_at)
	var chest: MachineBase = put_machine("Chest", chest_at, 0)
	player.lizard_t = 0.05
	var stuck: bool = await wait_until(func() -> bool: return player.lizard_sanded, 1.0)
	ok("срок вышел в песке — ящерица без срока: котик в песке застрял бы", stuck and player.is_lizard()
			and player.lizard_t <= 0.0 and player.net_form() == Player.FORM_SANDED, "форма %d" % player.net_form())
	ok("сказано выбираться, плашка — тоже", note_has("Зелье кончилось в песке") and not note_has("снова котик"), _notes())
	await wait(0.3)
	var chest_near: bool = chest != null and String(player.interact_target().get("kind", "")) == player.ET_CHEST
	ok("плашка: выбирайся из песка — и рядом с сундуком, до которого достаёт E", chest_near
			and UI.hud.hint_text.contains("выбирайся"), "«%s», сундук под E: %s (%s)" % [UI.hud.hint_text, str(chest_near),
			String(player.interact_target().get("kind", "ничего"))])
	remove_machine(chest_at)
	World.set_tile(chest_at.x, chest_at.y, chest_was)
	var out: bool = await wait_until(func() -> bool: return not player.is_lizard(), 4.0)
	await wait_until(func() -> bool: return player.on_ground, 1.5)
	ok("без нажатий ящерица сама выбралась наверх — и котик стоит на песке", out and player.on_ground
			and absf(_feet() - top) < 1.0 and not player.body_in_sand(), "ступни %.1f, песок %.1f" % [_feet(), top])
	ok("выбралась — сказано, что снова котик и сколько костей почуяла", note_has("снова котик")
			and note_has("клеток с окаменелостями на карте: 2"), _notes())


func _over() -> void:
	await _lizard_at(HERO)
	ok("пока до конца далеко, рисунок не мигает", not player.lizard_blinks())
	player.lizard_found = 5
	player.lizard_t = Balance.POTION_WARN + 0.2
	UI.hud.clear_notes()
	var blinked: bool = false
	var steady: bool = false
	var t0: float = now()
	while player.is_lizard() and now() - t0 < Balance.POTION_WARN + 2.0:
		if player.lizard_t > 0.0 and player.lizard_t <= Balance.POTION_WARN:
			if player.lizard_blinks():
				blinked = true
			else:
				steady = true
		await get_tree().physics_frame
	ok("последние секунды рисунок мигает: кадр ящерица, кадр котик", blinked and steady)
	ok("срок вышел на воздухе — сразу котик, и сказано, сколько костей почуяла", not player.is_lizard()
			and not player.lizard_sanded and note_has("снова котик") and note_has("клеток с окаменелостями на карте: 5"), _notes())


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

## Хост сверяет место героя клиента: ящерице песок не стена, котику — стена; камень — обоим.
func _host() -> void:
	var sand_at: Vector2 = Vector2(float((_x0 + SNIFF) * World.TILE) + 8.0, float((_floor + 2) * World.TILE))
	var stone_at: Vector2 = Vector2(float((_x0 + HALL_W + 6) * World.TILE) + 8.0, float((_floor + 2) * World.TILE))
	var from: Vector2 = sand_at + Vector2(0.0, -4.0)
	ok("хост: ящерице место в песке правдоподобно, котику там — стена",
			NetPlayers.position_ok(from, sand_at, 0.1, false, Player.SIZE, true)
			and not NetPlayers.position_ok(from, sand_at, 0.1, false, Player.SIZE, false))
	ok("хост: в камне стена и ящерице", not NetPlayers.position_ok(stone_at + Vector2(0.0, -4.0), stone_at, 0.1, false,
			Player.SIZE, true))


func _kept() -> void:
	await _lizard_at(HERO)
	var row: Dictionary = player.net_state_row(0)
	var own: Dictionary = player.net_own(0, 0, false)
	ok("по сети: байт формы «ящерица» — и в строке состояния, и владельцу; пакеты его доносят",
			player.net_form() == Player.FORM_LIZARD and int(row["form"]) == Player.FORM_LIZARD
			and int(own["form"]) == Player.FORM_LIZARD
			and int(NetCodec.decode_own(NetCodec.encode_own(own)).get("form", 0)) == Player.FORM_LIZARD
			and int(NetCodec.decode_state(NetCodec.encode_state(1, [row], [], []))["players"][0]["form"]) == Player.FORM_LIZARD)
	player.lizard_reset()
	player._net_apply_form(Player.FORM_LIZARD)
	var as_lizard: bool = player.is_lizard() and player.lizard_t > 0.0
	player._net_apply_form(Player.FORM_SANDED)
	var as_sanded: bool = player.is_lizard() and player.lizard_sanded
	player._net_apply_form(Player.FORM_MOLE)
	var to_mole: bool = player.is_mole() and not player.is_lizard()
	player._net_apply_form(0)
	ok("форма из пакета: ящерица, она же без срока в песке, крот вместо неё, снова котик", as_lizard and as_sanded
			and to_mole and not player.is_mole() and not player.is_lizard())
	player.lizard_begin()
	player.lizard_t = 12.0
	var saved: Dictionary = player.save_state()
	player.lizard_reset()
	player.load_state(saved)
	ok("сохранение: записался ящерицей — ящерицей и загрузился, с тем же остатком", player.is_lizard()
			and absf(player.lizard_t - 12.0) < 0.1, "осталось %.1f с" % player.lizard_t)
	player.lizard_reset()
	player.lizard_sanded = true
	saved = player.save_state()
	player.lizard_reset()
	player.load_state(saved)
	ok("сохранение: записался ящерицей без срока в песке — так и загрузился", player.lizard_sanded and player.lizard_t <= 0.0)
	player.load_state({"pos": player.global_position})
	ok("запись героя до зелья читается: он котик", not player.is_lizard())
	player.lizard_reset()
	await _stand(HERO)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Поставить героя-котика на пол зала в k клетках от левой стены и дождаться, пока встанет.
func _stand(k: int) -> void:
	clear_input()
	player.mouse_reset()
	player.salamander_reset()
	player.penguin_reset()
	player.mole_reset()
	player.snail_reset()
	player.ball_reset()
	player.squirrel_reset()
	player.lizard_reset()
	player.bird_end()
	player.feather_fall = false
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	player.global_position = Vector2(float((_x0 + k) * World.TILE) + 8.0, float(_floor * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


## Герой — ящерица с полным сроком, стоит в k клетках от левой стены.
func _lizard_at(k: int) -> void:
	await _stand(k)
	player.lizard_begin()
	await wait(0.2)


## Ступни героя, px мира.
func _feet() -> float:
	return player.global_position.y + player.body.y * 0.5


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
	var ids: Array = [IDs.I.SAND_POTION, IDs.I.FOREST_POTION, IDs.I.MOUSE_POTION, IDs.I.CAULDRON, IDs.I.FEATHER]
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
