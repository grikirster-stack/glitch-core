extends ScenarioBase
## Грибное зелье Грибного леса (docs/adr/0029-cauldron.md, § 17, этап К3): улитка.
##  * зелье края: котёл Грибного леса варит «Грибное зелье», остальные края — свои зелья;
##  * предмет: без рецепта, лавок и прилавка, не еда; описание, «где взять» — котёл Грибного
##    леса, шаги с числом секунд;
##  * котёл Грибного леса: по рецепту мира — «Грибное зелье» и свои слова; E пустой лапой
##    называет рецепт и зелье; книга рецептов и карточка зелья; старая книжка на полке;
##  * выпить: правая кнопка — улитка на Balance.POTION_TIME секунд; плашка с зельем в лапе и
##    плашка улитки; лапок нет — не копает; ни санок, ни крыльев; не прыгает;
##  * по полу ползёт со скоростью Balance.SNAIL_SPEED_K шага; в стену — ползёт по ней вверх
##    (котик без прыжка — нет, контроль); у потолка держится и не падает, ползёт по нему; S —
##    отцепилась и упала с высоты мягко (котик с той же высоты ушибается, контроль);
##  * срок вышел на потолке — котик падает, но садится мягко; перед концом рисунок мигает;
##  * второе такое же зелье и перо не берёт (другое зелье смешивается — сценарий potion_mix);
##    мышка, птичка и герой с
##    зельем края улиткой не станут;
##  * байт формы 8 в пакетах сети, форма из пакета у клиента; сохранение улитки.
## Зал вырезан в камне под землёй Грибного леса: высокий, чтобы с потолка было больно падать.

const HALL_W: int = 24
const HALL_H: int = 10
## Котёл — у левой стены, подальше от правого угла, где улитка лезет вверх.
const POT_K: int = 4

var _x0: int = 0
var _floor: int = 0
var _pot_cell: Vector2i = Vector2i.ZERO
var _pot: Cauldron = null


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var home: int = World.world_seed
	make_biome(Biomes.MUSHROOM, Biomes.world_seed(home, Biomes.MUSHROOM))
	await wait(0.3)
	_dig_hall()
	Game.brew_state = 0
	_clear_book()
	_take_all()
	_items()
	await _brew()
	await _drink()
	await _floor_walk()
	await _climb()
	await _drop()
	await _over_on_ceiling()
	await _two_forms()
	await _kept()
	_take_all()
	_clear_book()
	Game.brew_state = 0
	player.snail_reset()
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	clear_input()
	make_biome(Biomes.MEADOW, home)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ ЗАЛ

## Зал — там, где пол не мягкий: ни мха пещерной улицы Мурграда и норы разведчика, ни листвы
## двора (World.village_soft, World.yard_soft) — иначе и котик с потолка не ушибётся.
func _dig_hall() -> void:
	for cand in [World.W / 2 + 70, World.W / 2 - 110, World.W / 4, World.W * 3 / 4, World.W / 2 + 160]:
		_x0 = int(cand)
		var low: int = 0
		for x in range(_x0 - 2, _x0 + HALL_W + 2):
			low = maxi(low, World.surface[x])
		_floor = mini(low + 36, World.H - 8)
		var soft: bool = false
		for x in range(_x0 - 1, _x0 + HALL_W + 1):
			var c: Vector2i = Vector2i(x, _floor)
			soft = soft or World.village_soft(c) or World.yard_soft(c) or World.village_burrow.has_point(c + Vector2i(0, -1))
		if not soft:
			break
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)


# ------------------------------------------------------------------ ПРЕДМЕТ

func _items() -> void:
	ok("своё зелье края: в Грибном лесу — «Грибное», в Горах — «Горное», в Снегу — «Ледяное», на лугу — «Мышиное»",
			Brew.potion_of(Biomes.MUSHROOM) == IDs.I.MUSHROOM_POTION and Brew.potion_of(Biomes.MOUNTAINS) == IDs.I.MOUNTAIN_POTION
			and Brew.potion_of(Biomes.SNOW) == IDs.I.ICE_POTION and Brew.potion_of(Biomes.MEADOW) == IDs.I.MOUSE_POTION
			and Brew.is_potion(IDs.I.MUSHROOM_POTION))
	var made: bool = false
	for r in DB.recipes:
		if int(r["out"]) == IDs.I.MUSHROOM_POTION:
			made = true
	var sold: bool = false
	for g in Farm.GOODS:
		if int(g[0]) == IDs.I.MUSHROOM_POTION:
			sold = true
	ok("халявы нет: грибного зелья нет ни в рецептах, ни в лавках города, ни среди товаров прилавка; оно не еда",
			not made and CityShop.deal_of(IDs.I.MUSHROOM_POTION).is_empty() and not sold
			and DB.item_food(IDs.I.MUSHROOM_POTION) <= 0.0 and DB.item_place(IDs.I.MUSHROOM_POTION) == "wave:snail")
	var steps: PackedStringArray = ItemNotes.howto(IDs.I.MUSHROOM_POTION)
	ok("у зелья описание про улитку, «где взять» — котёл Грибного леса, шаги с числом секунд",
			ItemNotes.about(IDs.I.MUSHROOM_POTION).contains("улитка") and ItemNotes.how_to_get(IDs.I.MUSHROOM_POTION).contains("Грибного леса")
			and steps.size() >= 3 and " ".join(steps).contains("%d секунд" % int(Balance.POTION_TIME)),
			ItemNotes.how_to_get(IDs.I.MUSHROOM_POTION))
	ok("улитка медленнее котика, а с потолка зала котику больно падать", Balance.SNAIL_SPEED_K < 1.0
			and float(HALL_H - 2) > Balance.FALL_SAFE_TILES)


# ------------------------------------------------------------------ КОТЁЛ ГРИБНОГО ЛЕСА

func _brew() -> void:
	_pot_cell = Vector2i(_x0 + POT_K, _floor - 1)
	_pot = put_machine("Cauldron", _pot_cell, 0) as Cauldron
	ok("котёл поставлен в Грибном лесу", _pot != null and World.biome == Biomes.MUSHROOM)
	if _pot == null:
		return
	var recipe: Array = Cauldron.world_recipe()
	ok("рецепт котла — три дара из кладовой Грибного леса", recipe.size() == Brew.PARTS
			and Brew.hits(Brew.larder(Biomes.MUSHROOM), recipe) == Brew.PARTS, Cauldron.names(recipe))
	UI.hud.clear_notes()
	await _brew_fast(recipe)
	ok("три дара рецепта — «Грибное зелье» тому, кто варил", player.inv.count_of(IDs.I.MUSHROOM_POTION) == 1
			and player.inv.count_of(IDs.I.MOUSE_POTION) == 0 and _pot.potions == 1,
			"грибных %d, мышиных %d" % [player.inv.count_of(IDs.I.MUSHROOM_POTION), player.inv.count_of(IDs.I.MOUSE_POTION)])
	ok("рецепт найден, и сказано, что вышло грибное зелье и что с ним делать", (Game.brew_state & Game.BREW_KNOWN) != 0
			and note_has("Вышло «Грибное зелье»") and note_has("ползи по потолку"), _notes())
	ok("первое зелье Грибного леса — запись в книге рецептов, у зелья карточка книги в журнале",
			RecipeAlbum.has(Biomes.MUSHROOM) and note_has("В книге рецептов новый край: %s" % RecipeAlbum.land_name(Biomes.MUSHROOM))
			and str(UI.journal.recipe_album_lines(IDs.I.MUSHROOM_POTION))
				.contains("%s — %s" % [RecipeAlbum.land_name(Biomes.MUSHROOM), Cauldron.names(Cauldron.world_recipe())]), _notes())
	select_empty_slot()
	UI.hud.clear_notes()
	await _tap_e()
	ok("E пустой лапой: котёл называет рецепт края и говорит, что сварит «Грибное зелье»",
			note_has("Секретный рецепт этого края: %s" % Cauldron.names(recipe)) and note_has("котёл сварит «Грибное зелье»"), _notes())
	UI.hud.clear_notes()
	await _brew_fast(recipe)
	ok("по найденному рецепту — ещё одно грибное зелье и своё «Готово»", player.inv.count_of(IDs.I.MUSHROOM_POTION) == 2
			and note_has("Готово: «Грибное зелье»") and note_has("по стенам и потолку") and not note_has("найден"), _notes())
	remove_machine(_pot_cell)
	_pot = null
	_sweep()
	var house: VillageHouse = Cauldron.book_house()
	if house == null:
		print("  [улитка] в этом мире Грибного леса книжки с рецептом нет — полку не проверяем")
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
	ok("старая книжка на полке в Грибном лесу — про «Грибное зелье» и второй дар рецепта", read.contains("Грибное зелье")
			and read.contains(Cauldron.names([recipe[1]])), read)


# ------------------------------------------------------------------ ВЫПИТЬ

func _drink() -> void:
	_take_all()
	await _stand(8)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.MUSHROOM_POTION, 3)
	player.inv.selected = slot
	await wait(0.2)
	ok("плашка с грибным зельем в лапе: правая кнопка — выпить, поползёшь по стенам",
			UI.hud.hint_text.contains("выпить зелье") and UI.hud.hint_text.contains("по стенам"), UI.hud.hint_text)
	ok("на телефоне его пьют, а не машут им", player.drinks_in_hand() and player.wave_kind() == "snail")
	UI.hud.clear_notes()
	var turns: int = player.snail_turns
	aim(player.global_position + Vector2(60.0, -60.0))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var became: bool = await wait_until(func() -> bool: return player.is_snail(), 1.0)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("правая кнопка мыши — и герой улитка", became and player.snail_turns == turns + 1 and not player.is_mouse())
	ok("зелье потрачено одно, срок — как в балансе", player.inv.count_of(IDs.I.MUSHROOM_POTION) == 2
			and player.snail_t > Balance.POTION_TIME - 1.5 and player.snail_t <= Balance.POTION_TIME,
			"зелий %d, осталось %.1f с" % [player.inv.count_of(IDs.I.MUSHROOM_POTION), player.snail_t])
	ok("герою сказано, что он улитка и как ползти", note_has("Ты улитка") and note_has("по потолку"), _notes())
	ok("лапок у улитки нет: она превращена, санок и крыльев ей не держать", player.is_shaped() and player.transformed()
			and player.ski_gear() == 0 and not player._can_glide())
	select_empty_slot()
	await wait(0.4)
	ok("плашка считает секунды улитки", UI.hud.hint_text.contains("Ты улитка")
			and absi(_hint_seconds() - ceili(player.snail_t)) <= 1, UI.hud.hint_text)
	# Копать нечем.
	var wall: Vector2i = Vector2i(_x0 - 1, _floor - 1)
	await _snail_at(1)
	aim(World.cell_to_world(wall))
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.8)
	var dug: float = player.mining_progress
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("улитка не копает: стена цела, полоска копки пуста", World.get_tile_v(wall) == IDs.T.STONE and dug <= 0.0,
			"копка %.2f" % dug)


# ------------------------------------------------------------------ ПО ПОЛУ

func _floor_walk() -> void:
	await _stand(8)
	var cat_speed: float = await _walk_speed()
	await _snail_at(8)
	var snail_speed: float = await _walk_speed()
	ok("по полу улитка ползёт — доля шага котика из баланса",
			absf(snail_speed / maxf(cat_speed, 1.0) - Balance.SNAIL_SPEED_K) < 0.06,
			"%.0f против %.0f px/с" % [snail_speed, cat_speed])
	await _snail_at(8)
	var y0: float = player.global_position.y
	hold(KEY_SPACE)
	await wait(0.4)
	release(KEY_SPACE)
	ok("улитка не прыгает: прыжок на полу ничего не делает", player.on_ground
			and absf(player.global_position.y - y0) < 1.0)


# ------------------------------------------------------------------ ПО СТЕНЕ И ПОТОЛКУ

func _climb() -> void:
	# Контроль: котик, упёршись в стену без прыжка, по ней не лезет.
	await _stand(HALL_W - 1)
	var cy0: float = player.global_position.y
	hold(KEY_D)
	await wait(0.8)
	release(KEY_D)
	ok("котик, упёршись в стену без прыжка, на ней не держится (контроль)", player.on_ground
			and absf(player.global_position.y - cy0) < 1.0)
	# Улитка — ползёт.
	await _snail_at(HALL_W - 1)
	var y0: float = player.global_position.y
	hold(KEY_D)
	await wait(0.8)
	ok("улитка ползёт в стену — и по ней вверх", not player.on_ground and player.global_position.y < y0 - 30.0
			and player._snail_side() == 1, "выше на %.0f px" % (y0 - player.global_position.y))
	var up: bool = await wait_until(func() -> bool: return player.touching_ceiling(), 3.0)
	release(KEY_D)
	await wait(0.2)
	var top_y: float = player.global_position.y
	await wait(1.0)
	ok("доползла до потолка и держится в углу, не падает", up and absf(player.global_position.y - top_y) < 1.0
			and not player.on_ground, "сдвиг %.1f px" % (player.global_position.y - top_y))
	var x0: float = player.global_position.x
	hold(KEY_A)
	await wait(1.0)
	release(KEY_A)
	await wait(0.6)
	ok("по потолку улитка ползёт и не падает", player.global_position.x < x0 - 40.0
			and absf(player.global_position.y - top_y) < 1.0 and player._snail_side() == 2,
			"левее на %.0f px, сдвиг вниз %.1f px" % [x0 - player.global_position.x, player.global_position.y - top_y])


func _drop() -> void:
	# Улитка с потолка: S — отцепилась и упала мягко.
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	var hp0: float = player.hp
	hold(KEY_S)
	var fell: bool = await wait_until(func() -> bool: return player.on_ground, 3.0)
	release(KEY_S)
	await wait(0.3)
	ok("S — улитка отцепилась от потолка и упала, а ушиба нет: падает на домик", fell
			and is_equal_approx(player.hp, hp0) and player.is_snail(), "здоровье %.1f → %.1f" % [hp0, player.hp])
	# Контроль: котик с той же высоты ушибается.
	player.snail_reset()
	player.hp = Player.MAX_HP
	hp0 = player.hp
	player.global_position = Vector2(float((_x0 + 12) * World.TILE) + 8.0, float((_floor - HALL_H) * World.TILE) + 12.0)
	player.vel = Vector2.ZERO
	player.on_ground = false   # флаг ещё от прошлой посадки: ждём новую
	await wait(0.1)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.3)
	ok("котик с потолка зала ушибается (контроль)", player.hp < hp0, "здоровье %.1f → %.1f" % [hp0, player.hp])
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9


func _over_on_ceiling() -> void:
	# Срок вышел на потолке: котик отпускается и садится мягко.
	await _snail_at(HALL_W - 1)
	hold(KEY_D)
	var up: bool = await wait_until(func() -> bool: return player.touching_ceiling(), 4.0)
	release(KEY_D)
	await wait(0.3)
	hold(KEY_A)
	await wait(0.6)
	release(KEY_A)
	var held: bool = await wait_until(func() -> bool: return player._snail_side() == 2, 1.0)
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	var hp0: float = player.hp
	ok("улитка снова под потолком — ждёт конца зелья там", up and held,
			"сторона %d, на земле %s, у потолка %s, осталось %.1f с" % [player._snail_side(), player.on_ground,
			player.touching_ceiling(), player.snail_t])
	ok("пока до конца далеко, рисунок не мигает", not player.snail_blinks())
	UI.hud.clear_notes()
	player.snail_t = Balance.POTION_WARN + 0.2
	var blinked: bool = false
	var steady: bool = false
	var t0: float = now()
	while player.is_snail() and now() - t0 < Balance.POTION_WARN + 2.0:
		if player.snail_t > 0.0 and player.snail_t <= Balance.POTION_WARN:
			if player.snail_blinks():
				blinked = true
			else:
				steady = true
		await get_tree().physics_frame
	ok("последние секунды рисунок мигает: кадр улитка, кадр котик", blinked and steady)
	var landed: bool = await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.3)
	ok("срок вышел на потолке — котик упал, но сел мягко, и ему сказано", landed and not player.is_snail()
			and is_equal_approx(player.hp, hp0) and note_has("снова котик"), "здоровье %.1f → %.1f | %s" % [hp0, player.hp, _notes()])
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9


# ------------------------------------------------------------------ ДВА ПРЕВРАЩЕНИЯ

func _two_forms() -> void:
	_take_all()
	await _snail_at(8)
	var left: float = player.snail_t
	aim(player.global_position + Vector2(60.0, -60.0))
	# Второе такое же зелье смешивать не с чем; другое — смесь (сценарий potion_mix).
	_hand(IDs.I.MUSHROOM_POTION, 1)
	UI.hud.clear_notes()
	await _rmb()
	ok("улитка второе грибное зелье не пьёт: оно цело, срок не начался заново, сказано почему",
			player.inv.count_of(IDs.I.MUSHROOM_POTION) == 1 and player.is_snail() and player.mix_head == 0
			and player.snail_t < left and note_has("Это зелье на тебе уже есть"), _notes())
	_take(IDs.I.MUSHROOM_POTION)
	_hand(IDs.I.FEATHER, 1)
	UI.hud.clear_notes()
	await _rmb()
	ok("улитка пером не взмахнёт: оно цело, сказано почему", player.inv.count_of(IDs.I.FEATHER) == 1
			and not player.is_bird() and player.is_snail() and note_has("Перо с зельем не смешать"), _notes())
	_take(IDs.I.FEATHER)
	player.snail_reset()
	player.salamander_begin()
	player.snail_begin()
	var fire_snail: bool = player.is_snail()
	player.salamander_reset()
	player.mouse_begin()
	player.snail_begin()
	var mouse_snail: bool = player.is_snail()
	player.mouse_reset()
	player.bird_begin()
	player.snail_begin()
	var bird_snail: bool = player.is_snail()
	player.bird_end()
	ok("ни мышка, ни птичка, ни герой с зельем края улиткой не становятся и по слову игры",
			not fire_snail and not mouse_snail and not bird_snail)
	await _stand(8)


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

func _kept() -> void:
	await _snail_at(8)
	var row: Dictionary = player.net_state_row(0)
	var own: Dictionary = player.net_own(0, 0, false)
	ok("по сети: байт формы «улитка» — и в строке состояния, и владельцу; пакеты его доносят",
			player.net_form() == Player.FORM_SNAIL and int(row["form"]) == Player.FORM_SNAIL
			and int(own["form"]) == Player.FORM_SNAIL
			and int(NetCodec.decode_own(NetCodec.encode_own(own)).get("form", 0)) == Player.FORM_SNAIL
			and int(NetCodec.decode_state(NetCodec.encode_state(1, [row], [], []))["players"][0]["form"]) == Player.FORM_SNAIL)
	player.snail_reset()
	player._net_apply_form(Player.FORM_SNAIL)
	var as_snail: bool = player.is_snail()
	player._net_apply_form(Player.FORM_MOLE)
	var to_mole: bool = player.is_mole() and not player.is_snail()
	player._net_apply_form(0)
	ok("форма из пакета: улитка, крот вместо улитки, снова котик", as_snail and to_mole
			and not player.is_snail() and not player.is_mole())
	player.mouse_begin()
	player._net_apply_form(Player.FORM_SNAIL)
	ok("пакет «улитка» у мышки: форму решает хост — герой улитка", player.is_snail() and not player.is_mouse())
	player._net_apply_form(0)
	player.snail_begin()
	player.snail_t = 12.0
	var saved: Dictionary = player.save_state()
	player.snail_reset()
	player.load_state(saved)
	ok("сохранение: записался улиткой — улиткой и загрузился, с тем же остатком", player.is_snail()
			and absf(player.snail_t - 12.0) < 0.1, "осталось %.1f с" % player.snail_t)
	player.load_state({"pos": player.global_position})
	ok("запись героя до зелья читается: он котик", not player.is_snail())
	player.snail_reset()
	await _stand(8)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Поставить героя-котика на пол зала в k клетках от левой стены и дождаться, пока встанет.
func _stand(k: int) -> void:
	clear_input()
	player.mouse_reset()
	player.salamander_reset()
	player.penguin_reset()
	player.mole_reset()
	player.snail_reset()
	player.bird_end()
	player.feather_fall = false
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	player.global_position = Vector2(float((_x0 + k) * World.TILE) + 8.0, float(_floor * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


## Герой — улитка с полным сроком, стоит в k клетках от левой стены.
func _snail_at(k: int) -> void:
	await _stand(k)
	player.snail_begin()
	await wait(0.2)


## Скорость вправо по полу зала, px/с.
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
	var ids: Array = [IDs.I.MUSHROOM_POTION, IDs.I.MOUSE_POTION, IDs.I.CAULDRON]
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
