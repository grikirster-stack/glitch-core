extends ScenarioBase
## Огненное зелье Адского края (docs/adr/0029-cauldron.md, § 14, этап К3): саламандра в лаве.
##  * зелье края: котёл Адского края варит «Огненное зелье», остальные края — «Мышиное»;
##  * предмет: без рецепта, лавок и прилавка, не еда; описание про лаву, «где взять» — котёл
##    Адского края, шаги с числом секунд;
##  * котёл в Адском краю: по рецепту мира — «Огненное зелье» и свои слова; E пустой лапой
##    называет рецепт и зелье; первое зелье края — запись в книге рецептов, у зелья карточка книги;
##  * выпить: правая кнопка — герой саламандра на Balance.POTION_TIME секунд; плашка с зельем в
##    лапе, на телефоне кнопка «выпить»; лапы работают — копает и строит; тени её видят;
##  * два превращения разом не бывает: второе огненное зелье, мышиное и перо саламандра не
##    берёт и слышит почему; мышка огненное зелье не пьёт; птичка и мышка саламандрой не станут;
##  * в лаве саламандру не жжёт и «Горячо!» нет; плашка считает секунды; у поверхности держится
##    на плаву, S — ныряет, прыжок под лавой — всплывает, у поверхности — на берег; в лаве идёт
##    быстрее котика — во столько раз, сколько в балансе;
##  * копает серную жилу на дне лавовой ямы — сера в рюкзаке;
##  * срок вышел в лаве — саламандра без срока: своя форма в сети, слова и плашка «всплывай»,
##    всплывает сама, лава не жжёт; на берегу — котик; срок на суше — сразу котик, перед концом
##    рисунок мигает;
##  * байт формы (3 и 4) в пакетах сети, форма из пакета у клиента; сохранение саламандры;
##  * контроль: котика та же лава жжёт, и игра говорит «Горячо!».
## Зал вырезан в камне под землёй Адского края; в полу — лавовая яма, на её дне — серная жила.

const HALL_W: int = 30
const HALL_H: int = 8
## Лавовая яма в полу зала: столбцы от левой стены (оба края включительно) и глубина в клетках.
## Лава вровень с полом; по бокам и снизу — камень.
const PIT_FROM: int = 10
const PIT_TO: int = 21
const PIT_DEEP: int = 4
## Серная жила на дне ямы: столбцы от левой стены.
const ORE_COLS: Array = [15, 16]
## Котёл — у левой стены, подальше от ямы; герой у котла стоит в двух клетках от него (E достаёт).
const POT_K: int = 4

var _x0: int = 0
var _floor: int = 0
var _pot_cell: Vector2i = Vector2i.ZERO
var _pot: Cauldron = null
## Сколько раз игра сказала «Горячо!».
var _hot: int = 0


func run() -> void:
	Game.notification.connect(_on_note)
	player.invuln = 1.0e9
	await wait(0.3)
	var home: int = World.world_seed
	make_biome(Biomes.HELL, Biomes.world_seed(home, Biomes.HELL))
	await wait(0.3)
	_dig_hall()
	Game.brew_state = 0
	_clear_book()
	_take_all()
	_items()
	await _brew()
	await _drink()
	await _paws()
	await _two_forms()
	await _swim()
	await _speed()
	await _ore()
	await _hot_end()
	await _land_end()
	await _kept()
	await _control()
	_take_all()
	_clear_book()
	Game.brew_state = 0
	player.salamander_reset()
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	Game.notification.disconnect(_on_note)
	clear_input()
	make_biome(Biomes.MEADOW, home)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ ЗАЛ И ЯМА

func _dig_hall() -> void:
	var low: int = 0
	_x0 = World.W / 2 + 70
	for x in range(_x0 - 2, _x0 + HALL_W + 2):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 34, World.H - 10)
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)
	_fill_pit()


## Лавовая яма в полу: лава вровень с полом, камень по бокам и снизу, на дне — серная жила.
## Зовётся и заново: яма снова полная, жила цела.
func _fill_pit() -> void:
	for x in range(_x0 + PIT_FROM - 1, _x0 + PIT_TO + 2):
		for y in range(_floor, _floor + PIT_DEEP + 2):
			var edge: bool = x == _x0 + PIT_FROM - 1 or x == _x0 + PIT_TO + 1 or y >= _floor + PIT_DEEP
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.LAVA)
	for k in ORE_COLS:
		World.set_tile(_x0 + int(k), _floor + PIT_DEEP, IDs.T.SULFUR_ORE)


# ------------------------------------------------------------------ ПРЕДМЕТ

func _items() -> void:
	ok("своё зелье края: в Адском краю — «Огненное»; на лугу и там, где своего зелья нет, — «Мышиное»",
			Brew.potion_of(Biomes.HELL) == IDs.I.FIRE_POTION and Brew.potion_of(Biomes.MEADOW) == IDs.I.MOUSE_POTION
			and Brew.potion_of("nowhere") == IDs.I.MOUSE_POTION and Brew.is_potion(IDs.I.FIRE_POTION))
	var made: bool = false
	for r in DB.recipes:
		if int(r["out"]) == IDs.I.FIRE_POTION:
			made = true
	var sold: bool = false
	for g in Farm.GOODS:
		if int(g[0]) == IDs.I.FIRE_POTION:
			sold = true
	ok("халявы нет: огненного зелья нет ни в рецептах, ни в лавках города, ни среди товаров прилавка; оно не еда",
			not made and CityShop.deal_of(IDs.I.FIRE_POTION).is_empty() and not sold
			and DB.item_food(IDs.I.FIRE_POTION) <= 0.0 and DB.item_place(IDs.I.FIRE_POTION) == "wave:salamander")
	var steps: PackedStringArray = ItemNotes.howto(IDs.I.FIRE_POTION)
	ok("у зелья описание про лаву, «где взять» — котёл Адского края, шаги с числом секунд",
			ItemNotes.about(IDs.I.FIRE_POTION).contains("лава") and ItemNotes.how_to_get(IDs.I.FIRE_POTION).contains("Адского края")
			and steps.size() >= 3 and " ".join(steps).contains("%d секунд" % int(Balance.POTION_TIME)),
			ItemNotes.how_to_get(IDs.I.FIRE_POTION))
	ok("в лаве саламандра идёт быстрее котика (0,35 шага), но не быстрее, чем по земле",
			Balance.SALAMANDER_LAVA_K > 0.35 and Balance.SALAMANDER_LAVA_K <= 1.0)


# ------------------------------------------------------------------ КОТЁЛ АДСКОГО КРАЯ

func _brew() -> void:
	_pot_cell = Vector2i(_x0 + POT_K, _floor - 1)
	_pot = put_machine("Cauldron", _pot_cell, 0) as Cauldron
	ok("котёл поставлен в Адском краю", _pot != null and World.biome == Biomes.HELL)
	if _pot == null:
		return
	var recipe: Array = Cauldron.world_recipe()
	ok("рецепт котла — три дара из кладовой Адского края", recipe.size() == Brew.PARTS
			and Brew.hits(Brew.larder(Biomes.HELL), recipe) == Brew.PARTS, Cauldron.names(recipe))
	UI.hud.clear_notes()
	await _brew_fast(recipe)
	ok("три дара рецепта — «Огненное зелье» тому, кто варил, а не мышиное",
			player.inv.count_of(IDs.I.FIRE_POTION) == 1 and player.inv.count_of(IDs.I.MOUSE_POTION) == 0 and _pot.potions == 1,
			"огненных %d, мышиных %d" % [player.inv.count_of(IDs.I.FIRE_POTION), player.inv.count_of(IDs.I.MOUSE_POTION)])
	ok("рецепт найден, и сказано, что вышло огненное зелье и что с ним делать", (Game.brew_state & Game.BREW_KNOWN) != 0
			and note_has("Вышло «Огненное зелье»") and note_has("ныряй в лаву"), _notes())
	ok("первое зелье Адского края — запись в книге рецептов", RecipeAlbum.has(Biomes.HELL)
			and note_has("В книге рецептов новый край: %s" % RecipeAlbum.land_name(Biomes.HELL)), _notes())
	ok("у огненного зелья в журнале тоже карточка книги рецептов", str(UI.journal.recipe_album_lines(IDs.I.FIRE_POTION))
			.contains("%s — %s" % [RecipeAlbum.land_name(Biomes.HELL), Cauldron.names(Cauldron.world_recipe())]))
	select_empty_slot()
	UI.hud.clear_notes()
	await _tap_e()
	ok("E пустой лапой: котёл называет рецепт края и говорит, что сварит «Огненное зелье»",
			note_has("Секретный рецепт этого края: %s" % Cauldron.names(recipe)) and note_has("котёл сварит «Огненное зелье»"), _notes())
	UI.hud.clear_notes()
	await _brew_fast(recipe)
	ok("по найденному рецепту — ещё одно огненное зелье и своё «Готово»", player.inv.count_of(IDs.I.FIRE_POTION) == 2
			and note_has("Готово: «Огненное зелье»") and note_has("лава не будет жечься") and not note_has("найден"), _notes())
	remove_machine(_pot_cell)
	_pot = null
	_sweep()


# ------------------------------------------------------------------ ВЫПИТЬ

func _drink() -> void:
	_take_all()
	await _stand(6)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.FIRE_POTION, 3)
	player.inv.selected = slot
	await wait(0.2)
	ok("плашка с огненным зельем в лапе: правая кнопка — выпить, лава не будет жечься",
			UI.hud.hint_text.contains("выпить зелье") and UI.hud.hint_text.contains("лава"), UI.hud.hint_text)
	ok("на телефоне его пьют, а не машут им", player.drinks_in_hand() and player.wave_kind() == "salamander")
	UI.hud.clear_notes()
	var turns: int = player.salamander_turns
	aim(player.global_position + Vector2(260.0, -60.0))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var became: bool = await wait_until(func() -> bool: return player.is_salamander(), 1.0)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("правая кнопка мыши — и герой саламандра", became and player.salamander_turns == turns + 1
			and not player.is_mouse() and not player.is_bird())
	ok("зелье потрачено одно, срок — как в балансе", player.inv.count_of(IDs.I.FIRE_POTION) == 2
			and player.salamander_t > Balance.POTION_TIME - 1.5 and player.salamander_t <= Balance.POTION_TIME,
			"зелий %d, осталось %.1f с" % [player.inv.count_of(IDs.I.FIRE_POTION), player.salamander_t])
	ok("герою сказано, что он саламандра и лава не жжётся", note_has("Ты саламандра") and note_has("Лава не жжётся"), _notes())
	ok("лапы у саламандры работают, тело — как у котика", not player.is_shaped() and player.transformed()
			and player.body == Player.SIZE)
	ok("тени саламандру видят: прятаться — дело мышки", not player.unseen()
			and CatMob.nearest_hero(player.global_position, 300.0, true) == player)
	select_empty_slot()
	await wait(0.3)
	ok("на берегу плашка обычная: секунды саламандры — в лаве", not UI.hud.hint_text.contains("саламандра"), UI.hud.hint_text)


# ------------------------------------------------------------------ ЛАПЫ РАБОТАЮТ

func _paws() -> void:
	await _salamander_at(HALL_W - 2)
	var wall: Vector2i = Vector2i(_x0 + HALL_W, _floor - 1)
	aim(World.cell_to_world(wall))
	select_empty_slot()
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.8)
	var dug: float = player.mining_progress
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("саламандра копает: полоска копки идёт", dug > 0.0 or World.get_tile_v(wall) != IDs.T.STONE, "копка %.2f" % dug)
	World.set_tile(wall.x, wall.y, IDs.T.STONE)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.PLANKS, 4)
	player.inv.selected = slot
	var free: Vector2i = Vector2i(_x0 + HALL_W - 4, _floor - 1)
	aim(World.cell_to_world(free))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.3)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("саламандра строит: доска встала", World.get_tile_v(free) != IDs.T.AIR and player.inv.count_of(IDs.I.PLANKS) == 3,
			"тайл %d, досок %d" % [World.get_tile_v(free), player.inv.count_of(IDs.I.PLANKS)])
	World.set_tile(free.x, free.y, IDs.T.AIR)
	player.inv.slots[slot] = ItemStack.new()


# ------------------------------------------------------------------ ДВА ПРЕВРАЩЕНИЯ

func _two_forms() -> void:
	_take_all()
	await _salamander_at(6)
	var left: float = player.salamander_t
	aim(player.global_position + Vector2(260.0, -60.0))
	_hand(IDs.I.FIRE_POTION, 2)
	UI.hud.clear_notes()
	await _rmb()
	ok("второе огненное зелье саламандра не пьёт: оно цело, срок не начался заново, сказано почему",
			player.inv.count_of(IDs.I.FIRE_POTION) == 2 and player.salamander_t < left
			and note_has("два превращения разом не бывает"), "%s | осталось %.1f с" % [_notes(), player.salamander_t])
	_take(IDs.I.FIRE_POTION)
	_hand(IDs.I.MOUSE_POTION, 1)
	UI.hud.clear_notes()
	await _rmb()
	ok("и мышиное не пьёт: мышкой саламандра не станет", player.inv.count_of(IDs.I.MOUSE_POTION) == 1
			and not player.is_mouse() and player.is_salamander() and note_has("два превращения разом не бывает"), _notes())
	_take(IDs.I.MOUSE_POTION)
	_hand(IDs.I.FEATHER, 1)
	UI.hud.clear_notes()
	await _rmb()
	ok("и пером не взмахнёт: птичкой саламандра не станет", player.inv.count_of(IDs.I.FEATHER) == 1
			and not player.is_bird() and player.is_salamander() and note_has("два превращения разом не бывает"), _notes())
	_take(IDs.I.FEATHER)
	# Мышка: лапки малы — огненное зелье не пьёт.
	player.salamander_reset()
	player.mouse_begin()
	_hand(IDs.I.FIRE_POTION, 1)
	await _rmb()
	ok("мышка огненное зелье не пьёт: оно цело, мышка не стала саламандрой", player.inv.count_of(IDs.I.FIRE_POTION) == 1
			and player.is_mouse() and not player.is_salamander())
	_take(IDs.I.FIRE_POTION)
	player.salamander_begin()
	var mouse_fire: bool = player.is_salamander()
	player.mouse_reset()
	player.bird_begin()
	player.salamander_begin()
	var bird_fire: bool = player.is_salamander()
	player.bird_end()
	ok("ни мышка, ни птичка саламандрой не становятся и по слову игры", not mouse_fire and not bird_fire)
	await _stand(6)


# ------------------------------------------------------------------ В ЛАВЕ

func _swim() -> void:
	await _salamander_at(PIT_FROM - 2)
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	var hp0: float = player.hp
	_hot = 0
	UI.hud.clear_notes()
	hold(KEY_D)
	var dived: bool = await wait_until(func() -> bool: return player.in_lava(), 3.0)
	await wait(0.25)
	release(KEY_D)
	await wait(1.5)
	ok("саламандра шагнула с берега в лаву", dived and player.touches_lava())
	ok("лава саламандру не жжёт: здоровье цело, «Горячо!» не было", is_equal_approx(player.hp, hp0) and _hot == 0
			and not note_has("Горячо"), "здоровье %.1f → %.1f, «Горячо» %d" % [hp0, player.hp, _hot])
	aim(player.global_position + Vector2(0.0, -48.0))
	await wait(0.3)
	ok("плашка в лаве считает секунды саламандры", UI.hud.hint_text.contains("Ты саламандра")
			and UI.hud.hint_text.contains("%d" % ceili(player.salamander_t)), UI.hud.hint_text)
	# У поверхности — на плаву.
	_surface_at(PIT_FROM + 3)
	await wait(0.6)
	var y0: float = player.global_position.y
	await wait(0.5)
	ok("у поверхности саламандра держится на плаву: середина в лаве, голова над ней", player.in_lava()
			and not player.head_in_lava() and absf(player.global_position.y - y0) < 2.0,
			"сдвиг %.1f px" % (player.global_position.y - y0))
	# S — нырнуть.
	hold(KEY_S)
	var under: bool = await wait_until(func() -> bool: return player.head_in_lava(), 1.5)
	await wait(0.4)
	release(KEY_S)
	ok("S — саламандра ныряет с головой", under and player.head_in_lava() and player.global_position.y > y0 + 12.0,
			"глубже на %.0f px" % (player.global_position.y - y0))
	# Прыжок под лавой — всплыть.
	var y1: float = player.global_position.y
	hold(KEY_SPACE)
	var up: bool = await wait_until(func() -> bool: return not player.head_in_lava(), 2.5)
	release(KEY_SPACE)
	ok("прыжок под лавой — саламандра всплывает", up and player.global_position.y < y1 - 8.0,
			"выше на %.0f px" % (y1 - player.global_position.y))
	# У поверхности прыжок с шагом — на берег.
	_surface_at(PIT_TO - 1)
	await wait(0.3)
	var out: bool = await _to_shore()
	ok("у поверхности прыжок с шагом к берегу — саламандра на берегу и всё ещё саламандра", out and player.is_salamander()
			and player.global_position.x > float((_x0 + PIT_TO + 1) * World.TILE), "x %.0f" % player.global_position.x)
	ok("всё это время лава не жгла", is_equal_approx(player.hp, hp0) and _hot == 0,
			"здоровье %.1f → %.1f, «Горячо» %d" % [hp0, player.hp, _hot])
	player.invuln = 1.0e9


## Скорость саламандры и котика в лаве — с середины ямы, вправо.
func _speed() -> void:
	await _stand(6)
	_deep_at(PIT_FROM)
	await wait(0.1)
	var cat_speed: float = await _lava_speed()
	await _salamander_at(6)
	_deep_at(PIT_FROM)
	await wait(0.1)
	var fire_speed: float = await _lava_speed()
	ok("в лаве саламандра идёт быстрее котика — во столько раз, сколько в балансе",
			cat_speed > 0.0 and absf(fire_speed / Player.SPEED - Balance.SALAMANDER_LAVA_K) < 0.08 and fire_speed > cat_speed * 2.0,
			"%.0f против %.0f px/с" % [fire_speed, cat_speed])
	await _stand(6)


# ------------------------------------------------------------------ РУДА ПОД ЛАВОЙ

func _ore() -> void:
	await _salamander_at(6)
	var ore: Vector2i = Vector2i(_x0 + int(ORE_COLS[0]), _floor + PIT_DEEP)
	player.global_position = Vector2(float(ore.x * World.TILE) + 8.0, float(ore.y * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	var hp0: float = player.hp
	await wait(0.3)
	ok("саламандра на дне лавовой ямы, с головой в лаве", player.head_in_lava() and player.in_lava())
	var sulfur0: int = player.inv.count_of(IDs.I.SULFUR)
	aim(World.cell_to_world(ore))
	select_empty_slot()
	press_mouse(MOUSE_BUTTON_LEFT)
	var limit: float = DB.tile_hard(IDs.T.SULFUR_ORE) / maxf(0.1, player.dig_k()) + 2.0
	var broke: bool = await wait_until(func() -> bool: return World.get_tile_v(ore) != IDs.T.SULFUR_ORE, limit)
	release_mouse(MOUSE_BUTTON_LEFT)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.SULFUR) > sulfur0, 3.0)
	ok("под лавой саламандра копает серную жилу — сера в рюкзаке", broke and got,
			"жила %s, серы %d" % ["сломана" if broke else "цела", player.inv.count_of(IDs.I.SULFUR)])
	ok("и лава её всё это время не жгла", is_equal_approx(player.hp, hp0), "здоровье %.1f → %.1f" % [hp0, player.hp])
	player.invuln = 1.0e9
	await _stand(6)
	_take(IDs.I.SULFUR)
	_fill_pit()


# ------------------------------------------------------------------ СРОК ВЫШЕЛ

func _hot_end() -> void:
	await _salamander_at(6)
	_deep_at(PIT_TO - 2)
	await wait(0.2)
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	var hp0: float = player.hp
	_hot = 0
	UI.hud.clear_notes()
	player.salamander_t = 0.2
	var hot: bool = await wait_until(func() -> bool: return player.salamander_hot, 1.0)
	ok("срок вышел в лаве: герой остаётся саламандрой без срока, и ему сказано всплывать",
			hot and player.is_salamander() and player.salamander_t <= 0.0 and note_has("всплывай")
			and not note_has("снова котик"), _notes())
	ok("по сети это своя форма — «саламандра без срока»", player.net_form() == Player.FORM_HOT
			and int(player.net_state_row(0)["form"]) == Player.FORM_HOT and int(player.net_own(0, 0, false)["form"]) == Player.FORM_HOT)
	aim(player.global_position + Vector2(0.0, -48.0))
	await wait(0.3)
	ok("плашка говорит всплывать", UI.hud.hint_text.contains("всплывай"), UI.hud.hint_text)
	var surfaced: bool = await wait_until(func() -> bool: return not player.head_in_lava(), 4.0)
	await wait(0.8)
	ok("саламандра без срока всплывает сама, без клавиш, и держится у поверхности", surfaced
			and not player.head_in_lava() and player.touches_lava() and player.salamander_hot)
	ok("пока она в лаве, лава не жжёт", is_equal_approx(player.hp, hp0) and _hot == 0,
			"здоровье %.1f → %.1f, «Горячо» %d" % [hp0, player.hp, _hot])
	UI.hud.clear_notes()
	var out: bool = await _to_shore()
	ok("выбралась на берег — снова котик, и ему об этом сказано", out and not player.is_salamander()
			and player.net_form() == 0 and note_has("снова котик"), _notes())
	player.invuln = 1.0e9


func _land_end() -> void:
	await _salamander_at(6)
	ok("пока до конца далеко, рисунок не мигает", not player.salamander_blinks())
	player.salamander_t = Balance.POTION_WARN + 0.2
	UI.hud.clear_notes()
	var blinked: bool = false
	var steady: bool = false
	var t0: float = now()
	while player.is_salamander() and now() - t0 < Balance.POTION_WARN + 2.0:
		if player.salamander_t > 0.0 and player.salamander_t <= Balance.POTION_WARN:
			if player.salamander_blinks():
				blinked = true
			else:
				steady = true
		await get_tree().physics_frame
	ok("последние секунды рисунок мигает: кадр саламандра, кадр котик", blinked and steady)
	ok("срок вышел на суше — сразу котик, без «всплывай», и ему сказано", not player.is_salamander()
			and not player.salamander_hot and note_has("снова котик") and not note_has("всплывай"), _notes())


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

func _kept() -> void:
	await _salamander_at(6)
	var row: Dictionary = player.net_state_row(0)
	var own: Dictionary = player.net_own(0, 0, false)
	ok("по сети: байт формы «саламандра» — и в строке состояния, и владельцу; пакеты его доносят",
			player.net_form() == Player.FORM_SALAMANDER and int(row["form"]) == Player.FORM_SALAMANDER
			and int(own["form"]) == Player.FORM_SALAMANDER
			and int(NetCodec.decode_own(NetCodec.encode_own(own)).get("form", 0)) == Player.FORM_SALAMANDER
			and int(NetCodec.decode_state(NetCodec.encode_state(1, [row], [], []))["players"][0]["form"]) == Player.FORM_SALAMANDER)
	player.salamander_t = 0.0
	player.salamander_hot = true
	row = player.net_state_row(0)
	ok("и «саламандра без срока» доходит пакетом",
			int(NetCodec.decode_state(NetCodec.encode_state(1, [row], [], []))["players"][0]["form"]) == Player.FORM_HOT)
	# Форма из пакета хоста: так героя видит клиент.
	player.salamander_reset()
	player._net_apply_form(Player.FORM_SALAMANDER)
	var as_fire: bool = player.is_salamander() and player.salamander_t > 0.0
	player._net_apply_form(Player.FORM_HOT)
	var as_hot: bool = player.salamander_hot and player.salamander_t <= 0.0
	player._net_apply_form(0)
	ok("форма из пакета: саламандра, потом без срока, потом снова котик", as_fire and as_hot and not player.is_salamander())
	player.mouse_begin()
	player._net_apply_form(Player.FORM_SALAMANDER)
	ok("пакет «саламандра» у мышки: форму решает хост — герой саламандра", player.is_salamander() and not player.is_mouse())
	player._net_apply_form(0)
	# Сохранение.
	player.salamander_begin()
	player.salamander_t = 12.0
	var saved: Dictionary = player.save_state()
	player.salamander_reset()
	player.load_state(saved)
	ok("сохранение: записался саламандрой — саламандрой и загрузился, с тем же остатком", player.is_salamander()
			and absf(player.salamander_t - 12.0) < 0.1 and not player.salamander_hot, "осталось %.1f с" % player.salamander_t)
	player.salamander_t = 0.0
	player.salamander_hot = true
	saved = player.save_state()
	player.salamander_reset()
	player.load_state(saved)
	ok("записался саламандрой без срока — так и загрузился", player.salamander_hot and player.salamander_t <= 0.0)
	player.load_state({"pos": player.global_position})
	ok("запись героя до зелья читается: он котик", not player.is_salamander())
	player.salamander_reset()
	await _stand(6)


# ------------------------------------------------------------------ КОНТРОЛЬ

func _control() -> void:
	await _stand(PIT_FROM - 2)
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	player._lava_said = -1.0e9   # «Горячо!» не чаще раза в Balance.LAVA_WARN_GAP: замер скорости уже слышал его
	_hot = 0
	var hp0: float = player.hp
	hold(KEY_D)
	var dived: bool = await wait_until(func() -> bool: return player.in_lava(), 3.0)
	release(KEY_D)
	await wait(0.4)
	ok("котика та же лава жжёт, и игра говорит «Горячо!» (контроль)", dived and player.hp < hp0 and _hot >= 1,
			"здоровье %.1f → %.1f, «Горячо» %d" % [hp0, player.hp, _hot])
	player.invuln = 1.0e9
	player.hp = Player.MAX_HP
	await _stand(6)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Поставить героя-котика на пол зала в k клетках от левой стены и дождаться, пока встанет.
func _stand(k: int) -> void:
	clear_input()
	player.mouse_reset()
	player.salamander_reset()
	player.bird_end()
	player.feather_fall = false
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	player.global_position = Vector2(float((_x0 + k) * World.TILE) + 8.0, float(_floor * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


## Герой — саламандра с полным сроком, стоит в k клетках от левой стены.
func _salamander_at(k: int) -> void:
	await _stand(k)
	player.salamander_begin()
	await wait(0.2)


## Герой у поверхности лавы в столбце k от левой стены: середина в лаве, голова над ней.
func _surface_at(k: int) -> void:
	clear_input()
	player.global_position = Vector2(float((_x0 + k) * World.TILE) + 8.0, float(_floor * World.TILE) + 4.0)
	player.vel = Vector2.ZERO


## Герой в лаве с головой: второй ряд ямы, столбец k от левой стены.
func _deep_at(k: int) -> void:
	clear_input()
	player.global_position = Vector2(float((_x0 + k) * World.TILE) + 8.0, float((_floor + 1) * World.TILE) + 8.0)
	player.vel = Vector2.ZERO


## Скорость вправо в лаве, px/с; −1 — вышел из лавы, замер не в счёт.
func _lava_speed() -> float:
	hold(KEY_D)
	await wait(0.4)
	var x1: float = player.global_position.x
	var t1: float = now()
	await wait(0.5)
	var speed: float = (player.global_position.x - x1) / (now() - t1)
	var inside: bool = player.in_lava()
	release(KEY_D)
	await wait(0.2)
	return speed if inside else -1.0


## Из лавы на правый берег: шаг вправо и прыжки, пока герой не встанет на пол. true — встал.
func _to_shore() -> bool:
	hold(KEY_D)
	var out: bool = false
	var t0: float = now()
	while not out and now() - t0 < 3.0:
		hold(KEY_SPACE)
		await wait(0.12)
		release(KEY_SPACE)
		await wait(0.2)
		out = player.on_ground and not player.touches_lava()
	release(KEY_D)
	await wait(0.2)
	return out


## Короткое нажатие правой кнопки: выпить или взмахнуть тем, что в лапе.
func _rmb() -> void:
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.25)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)


## Дар id в лапу: n штук в пустую ячейку хотбара.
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
	var ids: Array = [IDs.I.FIRE_POTION, IDs.I.MOUSE_POTION, IDs.I.CAULDRON, IDs.I.PLANKS, IDs.I.FEATHER, IDs.I.SULFUR]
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


func _on_note(text: String, _color: Color) -> void:
	if text.begins_with("Горячо"):
		_hot += 1


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)

