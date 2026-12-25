extends ScenarioBase
## Городское зелье Города котиков (docs/adr/0029-cauldron.md, § 18, этап К3): мячик.
##  * зелье края: котёл Города котиков варит «Городское зелье», остальные края — свои зелья;
##  * предмет: без рецепта, лавок и прилавка, не еда; описание, «где взять» — котёл Города
##    котиков, шаги с числом секунд;
##  * котёл Города: по рецепту мира — «Городское зелье» и свои слова; E пустой лапой называет
##    рецепт и зелье; книга рецептов и карточка зелья; старая книжка на полке;
##  * выпить: правая кнопка — мячик на Balance.POTION_TIME секунд; плашка с зельем в лапе и
##    плашка мячика; лапок нет — не копает; ни санок, ни крыльев;
##  * мячик скачет сам, без клавиш (котик стоит, контроль); держи пробел — раскачка выше шести
##    клеток (котик прыжком — около трёх, контроль), отпустил — отскоки затухают; S — лежит и
##    катится быстрее шага котика; от стены отскакивает назад (котик в неё упирается, контроль),
##    от потолка — вниз; с десяти клеток падает без ушиба (котик ушибается, контроль);
##  * крыши Города: на карниз, на который падает, мячик садится и отскакивает (котика без
##    «вверх» карниз выше его места не ловит, контроль); S в прыжке — проваливается сквозь
##    карниз на один уступ и ложится;
##  * друг взмахом лапы пинает мячик — от себя и вверх; котика не пинают; удар без оглушения по
##    сети — пинок: мячик летит без вспышки (котику — вспышка, контроль); отскок товарища
##    слышен по скорости из сети;
##  * перед концом рисунок мигает; срок вышел высоко в прыжке — котик падает, но садится мягко;
##  * второе такое же зелье и перо не берёт (другое зелье смешивается — сценарий potion_mix);
##    мышка, птичка, улитка и
##    герой с зельем края мячиком не станут, мячик — улиткой;
##  * байт формы 9 в пакетах сети, форма из пакета у клиента; сохранение мячика.
## Зал вырезан в камне под землёй Города котиков: высокий, чтобы мячику было куда скакать.

const HALL_W: int = 24
const HALL_H: int = 14
## Котёл — у левой стены, подальше от середины, где мячик скачет.
const POT_K: int = 4

var _x0: int = 0
var _floor: int = 0
var _pot_cell: Vector2i = Vector2i.ZERO
var _pot: Cauldron = null


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var home: int = World.world_seed
	make_biome(Biomes.CITY, Biomes.world_seed(home, Biomes.CITY))
	await wait(0.3)
	_dig_hall()
	Game.brew_state = 0
	_clear_book()
	_take_all()
	_items()
	await _brew()
	await _drink()
	await _hops()
	await _pump()
	await _roll()
	await _walls()
	await _soft()
	await _roofs()
	await _kick()
	await _over()
	await _two_forms()
	await _kept()
	_take_all()
	_clear_book()
	Game.brew_state = 0
	player.ball_reset()
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	clear_input()
	make_biome(Biomes.MEADOW, home)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ ЗАЛ

## Зал — там, где пол не мягкий: ни мха пещерной улицы Мурграда и норы разведчика, ни листвы
## двора (World.village_soft, World.yard_soft) — иначе и котик с высоты не ушибётся.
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
	ok("своё зелье края: в Городе котиков — «Городское», в Грибном лесу — «Грибное», на лугу — «Мышиное»",
			Brew.potion_of(Biomes.CITY) == IDs.I.CITY_POTION and Brew.potion_of(Biomes.MUSHROOM) == IDs.I.MUSHROOM_POTION
			and Brew.potion_of(Biomes.MEADOW) == IDs.I.MOUSE_POTION and Brew.is_potion(IDs.I.CITY_POTION))
	var made: bool = false
	for r in DB.recipes:
		if int(r["out"]) == IDs.I.CITY_POTION:
			made = true
	var sold: bool = false
	for g in Farm.GOODS:
		if int(g[0]) == IDs.I.CITY_POTION:
			sold = true
	ok("халявы нет: городского зелья нет ни в рецептах, ни в лавках города, ни среди товаров прилавка; оно не еда",
			not made and CityShop.deal_of(IDs.I.CITY_POTION).is_empty() and not sold
			and DB.item_food(IDs.I.CITY_POTION) <= 0.0 and DB.item_place(IDs.I.CITY_POTION) == "wave:ball")
	var steps: PackedStringArray = ItemNotes.howto(IDs.I.CITY_POTION)
	ok("у зелья описание про мячик, «где взять» — котёл Города котиков, шаги с числом секунд",
			ItemNotes.about(IDs.I.CITY_POTION).contains("мячик") and ItemNotes.how_to_get(IDs.I.CITY_POTION).contains("Города котиков")
			and steps.size() >= 3 and " ".join(steps).contains("%d секунд" % int(Balance.POTION_TIME)),
			ItemNotes.how_to_get(IDs.I.CITY_POTION))
	var g: float = Player.GRAVITY * 2.0 * float(World.TILE)
	ok("сам мячик скачет ниже прыжка котика, раскачанный — выше шести клеток; с потолка зала котику больно",
			Balance.BALL_CAT_HOP < -Player.JUMP_VELOCITY and Balance.BALL_CAT_BOUNCE_MAX * Balance.BALL_CAT_BOUNCE_MAX / g > 6.0
			and float(HALL_H - 4) > Balance.FALL_SAFE_TILES)


# ------------------------------------------------------------------ КОТЁЛ ГОРОДА

func _brew() -> void:
	_pot_cell = Vector2i(_x0 + POT_K, _floor - 1)
	_pot = put_machine("Cauldron", _pot_cell, 0) as Cauldron
	ok("котёл поставлен в Городе котиков", _pot != null and World.biome == Biomes.CITY)
	if _pot == null:
		return
	var recipe: Array = Cauldron.world_recipe()
	ok("рецепт котла — три дара из кладовой Города", recipe.size() == Brew.PARTS
			and Brew.hits(Brew.larder(Biomes.CITY), recipe) == Brew.PARTS, Cauldron.names(recipe))
	UI.hud.clear_notes()
	await _brew_fast(recipe)
	ok("три дара рецепта — «Городское зелье» тому, кто варил", player.inv.count_of(IDs.I.CITY_POTION) == 1
			and player.inv.count_of(IDs.I.MOUSE_POTION) == 0 and _pot.potions == 1,
			"городских %d, мышиных %d" % [player.inv.count_of(IDs.I.CITY_POTION), player.inv.count_of(IDs.I.MOUSE_POTION)])
	ok("рецепт найден, и сказано, что вышло городское зелье и что с ним делать", (Game.brew_state & Game.BREW_KNOWN) != 0
			and note_has("Вышло «Городское зелье»") and note_has("скачи по крышам"), _notes())
	ok("первое зелье Города — запись в книге рецептов, у зелья карточка книги в журнале",
			RecipeAlbum.has(Biomes.CITY) and note_has("В книге рецептов новый край: %s" % RecipeAlbum.land_name(Biomes.CITY))
			and str(UI.journal.recipe_album_lines(IDs.I.CITY_POTION))
				.contains("%s — %s" % [RecipeAlbum.land_name(Biomes.CITY), Cauldron.names(Cauldron.world_recipe())]), _notes())
	select_empty_slot()
	UI.hud.clear_notes()
	await _tap_e()
	ok("E пустой лапой: котёл называет рецепт края и говорит, что сварит «Городское зелье»",
			note_has("Секретный рецепт этого края: %s" % Cauldron.names(recipe)) and note_has("котёл сварит «Городское зелье»"), _notes())
	UI.hud.clear_notes()
	await _brew_fast(recipe)
	ok("по найденному рецепту — ещё одно городское зелье и своё «Готово»", player.inv.count_of(IDs.I.CITY_POTION) == 2
			and note_has("Готово: «Городское зелье»") and note_has("поскачешь мячиком") and not note_has("найден"), _notes())
	remove_machine(_pot_cell)
	_pot = null
	_sweep()
	var house: VillageHouse = Cauldron.book_house()
	if house == null:
		print("  [мячик] в этом мире Города книжки с рецептом нет — полку не проверяем")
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
	ok("старая книжка на полке в Городе — про «Городское зелье» и второй дар рецепта", read.contains("Городское зелье")
			and read.contains(Cauldron.names([recipe[1]])), read)


# ------------------------------------------------------------------ ВЫПИТЬ

func _drink() -> void:
	_take_all()
	await _stand(8)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.CITY_POTION, 3)
	player.inv.selected = slot
	var told: bool = await wait_until(func() -> bool: return UI.hud.hint_text.contains("мячиком"), 1.0)
	ok("плашка с городским зельем в лапе: правая кнопка — выпить, поскачешь мячиком",
			told and UI.hud.hint_text.contains("выпить зелье"), UI.hud.hint_text)
	ok("на телефоне его пьют, а не машут им", player.drinks_in_hand() and player.wave_kind() == "ball")
	UI.hud.clear_notes()
	var turns: int = player.ball_turns
	aim(player.global_position + Vector2(60.0, -60.0))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var became: bool = await wait_until(func() -> bool: return player.is_ball(), 1.0)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("правая кнопка мыши — и герой мячик", became and player.ball_turns == turns + 1 and not player.is_mouse())
	ok("зелье потрачено одно, срок — как в балансе", player.inv.count_of(IDs.I.CITY_POTION) == 2
			and player.ball_t > Balance.POTION_TIME - 1.5 and player.ball_t <= Balance.POTION_TIME,
			"зелий %d, осталось %.1f с" % [player.inv.count_of(IDs.I.CITY_POTION), player.ball_t])
	ok("герою сказано, что он мячик, как скакать и что друзья могут пнуть", note_has("Ты мячик")
			and note_has("пробел — выше") and note_has("Друзья могут пнуть"), _notes())
	ok("лапок у мячика нет: он превращён, санок и крыльев ему не держать", player.is_shaped() and player.transformed()
			and player.ski_gear() == 0 and not player._can_glide())
	select_empty_slot()
	await wait(0.4)
	ok("плашка мячика — как скакать и сколько секунд", UI.hud.hint_text.contains("Ты мячик")
			and UI.hud.hint_text.contains("S — катиться") and absi(_hint_seconds() - ceili(player.ball_t)) <= 1, UI.hud.hint_text)
	# Копать нечем.
	var wall: Vector2i = Vector2i(_x0 - 1, _floor - 1)
	await _ball_at(1)
	aim(World.cell_to_world(wall))
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.8)
	var dug: float = player.mining_progress
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("мячик не копает: стена цела, полоска копки пуста", World.get_tile_v(wall) == IDs.T.STONE and dug <= 0.0,
			"копка %.2f" % dug)


# ------------------------------------------------------------------ СКАЧЕТ САМ

func _hops() -> void:
	await _stand(12)
	var cy: float = player.global_position.y
	await wait(1.0)
	ok("котик без клавиш стоит на месте (контроль)", player.on_ground and absf(player.global_position.y - cy) < 1.0)
	await _ball_at(12)
	var b0: int = player.ball_bounces
	var top: float = await _peak(2.0)
	ok("мячик скачет сам, без клавиш: отскок за отскоком", player.ball_bounces >= b0 + 2,
			"отскоков %d" % (player.ball_bounces - b0))
	ok("сам подпрыгивает почти на две клетки", top > 1.3 and top < 2.4, "%.2f клетки" % top)


func _pump() -> void:
	await _stand(12)
	hold(KEY_SPACE)
	await wait(0.1)
	release(KEY_SPACE)
	var cat_top: float = await _peak(1.0)
	await _ball_at(12)
	hold(KEY_SPACE)
	var top: float = await _peak(5.0)
	release(KEY_SPACE)
	ok("держи пробел — мячик раскачивается выше шести клеток, куда выше прыжка котика (контроль)",
			top >= 6.0 and top > cat_top * 1.8 and cat_top > 2.0, "мячик %.1f, котик %.1f клетки" % [top, cat_top])
	ok("раскачка — не выше потолка из баланса", player.last_ball_up <= Balance.BALL_CAT_BOUNCE_MAX + 0.5 and top < 10.5,
			"отскок %.0f px/с" % player.last_ball_up)
	await wait(4.5)
	var low: float = await _peak(1.2)
	ok("отпустил пробел — отскоки затухают до прыжка на месте", low < 2.4, "%.2f клетки" % low)
	# Низкий потолок над серединой зала: мячик бьётся в него и отлетает вниз.
	for x in range(_x0 + 9, _x0 + 16):
		World.set_tile(x, _floor - 4, IDs.T.STONE)
	await _ball_at(12)
	var c0: int = player.ball_ceils
	hold(KEY_SPACE)
	var hit: bool = await wait_until(func() -> bool: return player.ball_ceils > c0, 3.0)
	var vy: float = player.vel.y
	release(KEY_SPACE)
	ok("мячик бьётся в потолок — и отлетает вниз", hit and vy > 0.0, "скорость %.0f px/с" % vy)
	for x in range(_x0 + 9, _x0 + 16):
		World.set_tile(x, _floor - 4, IDs.T.AIR)


func _roll() -> void:
	await _stand(4)
	var cat_speed: float = await _walk_speed()
	await _ball_at(4)
	hold(KEY_S)
	var down: bool = await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.2)
	var b0: int = player.ball_bounces
	var still: bool = true
	var t0: float = now()
	while now() - t0 < 0.6:
		still = still and player.on_ground
		await get_tree().physics_frame
	ok("S — мячик не отскакивает: лежит на полу", down and still and player.ball_bounces == b0)
	var roll_speed: float = await _walk_speed()
	ok("с S мячик катится — быстрее шага котика, доля из баланса", player.on_ground and player.ball_bounces == b0
			and absf(roll_speed / maxf(cat_speed, 1.0) - Balance.BALL_CAT_SPEED_K) < 0.06,
			"%.0f против %.0f px/с" % [roll_speed, cat_speed])
	release(KEY_S)
	var hop: bool = await wait_until(func() -> bool: return player.ball_bounces > b0, 1.0)
	ok("отпустил S — мячик снова скачет сам", hop)


func _walls() -> void:
	var wall_x: float = float((_x0 + HALL_W) * World.TILE)
	# Контроль: котик в стену упирается и стоит.
	await _stand(HALL_W - 8)
	hold(KEY_D)
	await wait(1.2)
	var x1: float = player.global_position.x
	await wait(0.3)
	var x2: float = player.global_position.x
	release(KEY_D)
	ok("котик бежит в стену — упирается и стоит (контроль)", x2 >= wall_x - Player.SIZE.x * 0.5 - 1.5
			and absf(x2 - x1) < 1.0, "до стены %.1f px" % (wall_x - x2))
	await _ball_at(HALL_W - 8)
	var w0: int = player.ball_walls
	hold(KEY_D)
	var hit: bool = await wait_until(func() -> bool: return player.ball_walls > w0, 2.5)
	var vx: float = player.vel.x
	var hx: float = player.global_position.x
	await wait(0.15)
	var back: float = hx - player.global_position.x
	release(KEY_D)
	ok("мячик влетает в стену — и отскакивает назад, хоть «вправо» и зажато", hit and vx < -Balance.BALL_CAT_WALL_MIN
			and back > 10.0, "скорость %.0f px/с, назад на %.0f px" % [vx, back])
	await wait(0.3)


func _soft() -> void:
	await _ball_at(12)
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	var hp0: float = player.hp
	_drop_from(10)
	await wait(0.1)
	var b0: int = player.ball_bounces
	var bounced: bool = await wait_until(func() -> bool: return player.ball_bounces > b0, 3.0)
	await wait(0.2)
	ok("мячик падает с десяти клеток — не ушибается и отскакивает высоко", bounced and is_equal_approx(player.hp, hp0)
			and player.last_ball_up > Balance.BALL_CAT_HOP * 1.5,
			"здоровье %.1f → %.1f, отскок %.0f px/с" % [hp0, player.hp, player.last_ball_up])
	# Контроль: котик с той же высоты ушибается.
	player.ball_reset()
	player.hp = Player.MAX_HP
	hp0 = player.hp
	_drop_from(10)
	await wait(0.1)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.3)
	ok("котик с той же высоты ушибается (контроль)", player.hp < hp0, "здоровье %.1f → %.1f" % [hp0, player.hp])
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9


# ------------------------------------------------------------------ КРЫШИ ГОРОДА

func _roofs() -> void:
	var cornice: PackedVector2Array = _cornice()
	ok("в Городе есть дом с ровным карнизом высоко над улицей", cornice.size() == 2)
	if cornice.size() != 2:
		return
	var top: float = cornice[0].y
	var x: float = (cornice[0].x + cornice[1].x) * 0.5
	var above: Vector2 = Vector2(x, top - Player.SIZE.y * 0.5 - 24.0)
	# Контроль: котик прыгал не отсюда и «вверх» не держит — карниз выше его места его не ловит.
	await _stand(8)
	player.global_position = above
	player.vel = Vector2.ZERO
	player.on_ground = false
	await wait(0.05)
	await wait_until(func() -> bool: return player.on_ground, 4.0)
	await wait(0.2)
	var cat_feet: float = player.global_position.y + player.body.y * 0.5
	ok("котик, упавший сверху без «вверх», сквозь карниз пролетает (контроль)", cat_feet > top + 8.0,
			"ступни на %.0f, карниз на %.0f" % [cat_feet, top])
	# Мячик садится на любой уступ, на который падает, — и отскакивает от него.
	await _ball_at(8)
	player.global_position = above
	player.vel = Vector2.ZERO
	player.on_ground = false
	var b0: int = player.ball_bounces
	var bounce_feet: float = INF
	var t0: float = now()
	while now() - t0 < 3.0 and player.ball_bounces == b0:
		await get_tree().physics_frame
	bounce_feet = player.global_position.y + player.body.y * 0.5
	ok("мячик падает на карниз — отскакивает от него, а не пролетает", player.ball_bounces > b0
			and absf(bounce_feet - top) < 8.0, "ступни на %.0f, карниз на %.0f" % [bounce_feet, top])
	# S в прыжке — мячик проваливается сквозь карниз на уступ ниже (или на улицу) и ложится там.
	await wait(0.1)
	var drops0: int = player.ledge_drops
	hold(KEY_S)
	var fell: bool = await wait_until(func() -> bool:
		return player.on_ground and player.global_position.y + player.body.y * 0.5 > top + 8.0, 4.0)
	await wait(0.4)
	var lay: bool = player.on_ground
	var low_feet: float = player.global_position.y + player.body.y * 0.5
	release(KEY_S)
	ok("S в прыжке над карнизом — мячик провалился сквозь него на один уступ и лёг", fell and lay
			and player.ledge_drops == drops0 + 1 and low_feet > top + 8.0,
			"ступни на %.0f, карниз на %.0f, спрыгов %d" % [low_feet, top, player.ledge_drops - drops0])
	await _stand(8)


# ------------------------------------------------------------------ ПИНОК ДРУГА

func _kick() -> void:
	await _stand(6)
	_take_all()
	select_empty_slot()
	# Друг — манекен-марионетка рядом: в сети пинок считает хост, здесь — одиночная игра.
	var friend: Player = Player.new()
	friend.net_role = Player.NetRole.PUPPET
	friend.peer_id = 77
	player.get_parent().add_child(friend)
	friend.global_position = Vector2(float((_x0 + 9) * World.TILE) + 8.0, float(_floor * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	Game.players.append(friend)
	await wait(0.2)
	friend.ball_begin()
	var given: int = player.ball_kicks_given
	aim(friend.global_position)
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_LEFT)
	var v: Vector2 = friend.vel
	ok("взмах лапой по другу-мячику — пинок: мячик летит от котика и вверх", friend.ball_kicks == 1
			and player.ball_kicks_given == given + 1 and v.x > 0.0 and v.y < 0.0
			and absf(v.length() - Balance.BALL_CAT_KICK) < 1.0 and -v.y >= Balance.BALL_CAT_KICK * Balance.BALL_CAT_KICK_UP - 1.0,
			"пинков %d, скорость %s" % [friend.ball_kicks, str(v)])
	# Отскок товарища: падал — и вдруг летит вверх. Здесь его слышно, по сети звук не шлют.
	var e0: int = friend.ball_echoes
	friend.vel = Vector2(0.0, 220.0)
	await wait(0.1)
	friend.vel = Vector2(0.0, -230.0)
	await wait(0.1)
	ok("отскок мячика-товарища узнан по скорости из сети: «бойнг» здесь же", friend.ball_echoes == e0 + 1)
	# Котика не пинают.
	friend.ball_reset()
	friend.vel = Vector2.ZERO
	await wait(0.4)
	aim(friend.global_position)
	press_mouse(MOUSE_BUTTON_LEFT)
	await wait(0.15)
	release_mouse(MOUSE_BUTTON_LEFT)
	ok("друга-котика взмах не пинает", friend.ball_kicks == 1 and friend.vel == Vector2.ZERO
			and player.ball_kicks_given == given + 1)
	Game.players.erase(friend)
	friend.queue_free()
	await wait(0.1)
	# По сети пинок приходит владельцу ударом без оглушения: мячик летит, не больно и без вспышки.
	await _ball_at(8)
	player.hp = Player.MAX_HP
	player._hit_flash = 0.0
	player.net_role = Player.NetRole.OWNER
	player.net_on_hit(Vector2(120.0, -300.0), 0.0)
	var kicked: Vector2 = player.vel
	var flash: float = player._hit_flash
	var stun: float = player._stun
	player.net_role = Player.NetRole.LOCAL
	ok("удар без оглушения у мячика — пинок: летит, вспышки и оглушения нет",
			kicked == Vector2(120.0, -300.0) and flash <= 0.0 and stun <= 0.0 and is_equal_approx(player.hp, Player.MAX_HP),
			"скорость %s, вспышка %.2f" % [str(kicked), flash])
	player.ball_reset()
	await _stand(8)
	player.net_role = Player.NetRole.OWNER
	player.net_on_hit(Vector2(60.0, 0.0), 0.3)
	var cat_flash: float = player._hit_flash
	player.net_role = Player.NetRole.LOCAL
	ok("тот же удар с оглушением по котику — вспышка (контроль)", cat_flash > 0.0)
	player._hit_flash = 0.0
	player._stun = 0.0
	await _stand(8)


# ------------------------------------------------------------------ КОНЕЦ ЗЕЛЬЯ

func _over() -> void:
	await _ball_at(8)
	ok("пока до конца далеко, рисунок не мигает", not player.ball_blinks())
	UI.hud.clear_notes()
	player.ball_t = Balance.POTION_WARN + 0.2
	var blinked: bool = false
	var steady: bool = false
	var t0: float = now()
	while player.is_ball() and now() - t0 < Balance.POTION_WARN + 2.0:
		if player.ball_t > 0.0 and player.ball_t <= Balance.POTION_WARN:
			if player.ball_blinks():
				blinked = true
			else:
				steady = true
		await get_tree().physics_frame
	ok("последние секунды рисунок мигает: кадр мячик, кадр котик", blinked and steady)
	ok("срок вышел — снова котик, и ему сказано", not player.is_ball() and note_has("снова котик"), _notes())
	# Срок вышел высоко в прыжке: котик падает, но садится мягко.
	await _ball_at(12)
	hold(KEY_SPACE)
	var high: bool = await wait_until(func() -> bool: return _height() >= 8.0 and player.vel.y < 0.0, 8.0)
	release(KEY_SPACE)
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	var hp0: float = player.hp
	player.ball_t = 0.02
	var over: bool = await wait_until(func() -> bool: return not player.is_ball(), 1.0)
	var air: bool = not player.on_ground and _height() > 7.0
	var landed: bool = await wait_until(func() -> bool: return player.on_ground, 4.0)
	await wait(0.3)
	ok("срок вышел высоко в прыжке — котик упал, но сел мягко", high and over and air and landed
			and player.last_fall_tiles > Balance.FALL_SAFE_TILES and is_equal_approx(player.hp, hp0),
			"высота %s, упал с %.1f клеток, здоровье %.1f → %.1f" % [high, player.last_fall_tiles, hp0, player.hp])
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9


# ------------------------------------------------------------------ ДВА ПРЕВРАЩЕНИЯ

func _two_forms() -> void:
	_take_all()
	await _ball_at(8)
	var left: float = player.ball_t
	aim(player.global_position + Vector2(60.0, -60.0))
	# Второе такое же зелье смешивать не с чем; другое — смесь (сценарий potion_mix).
	_hand(IDs.I.CITY_POTION, 1)
	UI.hud.clear_notes()
	await _rmb()
	ok("мячик второе городское зелье не пьёт: оно цело, срок не начался заново, сказано почему",
			player.inv.count_of(IDs.I.CITY_POTION) == 1 and player.is_ball() and player.mix_head == 0
			and player.ball_t < left and note_has("Это зелье на тебе уже есть"), _notes())
	_take(IDs.I.CITY_POTION)
	_hand(IDs.I.FEATHER, 1)
	UI.hud.clear_notes()
	await _rmb()
	ok("мячик пером не взмахнёт: оно цело, сказано почему", player.inv.count_of(IDs.I.FEATHER) == 1
			and not player.is_bird() and player.is_ball() and note_has("Перо с зельем не смешать"), _notes())
	_take(IDs.I.FEATHER)
	player.ball_reset()
	player.salamander_begin()
	player.ball_begin()
	var fire_ball: bool = player.is_ball()
	player.salamander_reset()
	player.mouse_begin()
	player.ball_begin()
	var mouse_ball: bool = player.is_ball()
	player.mouse_reset()
	player.bird_begin()
	player.ball_begin()
	var bird_ball: bool = player.is_ball()
	player.bird_end()
	player.snail_begin()
	player.ball_begin()
	var snail_ball: bool = player.is_ball()
	player.snail_reset()
	player.ball_begin()
	player.snail_begin()
	var ball_snail: bool = player.is_snail()
	player.ball_reset()
	ok("ни мышка, ни птичка, ни улитка, ни герой с зельем края мячиком не становятся, мячик — улиткой",
			not fire_ball and not mouse_ball and not bird_ball and not snail_ball and not ball_snail)
	await _stand(8)


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

func _kept() -> void:
	await _ball_at(8)
	var row: Dictionary = player.net_state_row(0)
	var own: Dictionary = player.net_own(0, 0, false)
	ok("по сети: байт формы «мячик» — и в строке состояния, и владельцу; пакеты его доносят",
			player.net_form() == Player.FORM_BALL and int(row["form"]) == Player.FORM_BALL
			and int(own["form"]) == Player.FORM_BALL
			and int(NetCodec.decode_own(NetCodec.encode_own(own)).get("form", 0)) == Player.FORM_BALL
			and int(NetCodec.decode_state(NetCodec.encode_state(1, [row], [], []))["players"][0]["form"]) == Player.FORM_BALL)
	player.ball_reset()
	player._net_apply_form(Player.FORM_BALL)
	var as_ball: bool = player.is_ball()
	player._net_apply_form(Player.FORM_SNAIL)
	var to_snail: bool = player.is_snail() and not player.is_ball()
	player._net_apply_form(0)
	ok("форма из пакета: мячик, улитка вместо мячика, снова котик", as_ball and to_snail
			and not player.is_ball() and not player.is_snail())
	player.mouse_begin()
	player._net_apply_form(Player.FORM_BALL)
	ok("пакет «мячик» у мышки: форму решает хост — герой мячик", player.is_ball() and not player.is_mouse())
	player._net_apply_form(0)
	player.ball_begin()
	player.ball_t = 12.0
	var saved: Dictionary = player.save_state()
	player.ball_reset()
	player.load_state(saved)
	ok("сохранение: записался мячиком — мячиком и загрузился, с тем же остатком", player.is_ball()
			and absf(player.ball_t - 12.0) < 0.1, "осталось %.1f с" % player.ball_t)
	player.load_state({"pos": player.global_position})
	ok("запись героя до зелья читается: он котик", not player.is_ball())
	player.ball_reset()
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
	player.ball_reset()
	player.bird_end()
	player.feather_fall = false
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	player.global_position = Vector2(float((_x0 + k) * World.TILE) + 8.0, float(_floor * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	player.on_ground = false   # флаг ещё от прошлой посадки: ждём новую
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


## Герой — мячик с полным сроком, стоит в k клетках от левой стены.
func _ball_at(k: int) -> void:
	await _stand(k)
	player.ball_begin()
	await wait(0.1)


## Ровный карниз дома над улицей: шириной от четырёх клеток, выше улицы на пять клеток и
## больше, и над его серединой до места, откуда падает герой, — ни другого уступа, ни блока.
## Две точки [левая, правая] в мире; нет такого — пусто. (На сиде 777 над первым таким
## карнизом шёл ещё один уступ — мячик садился на него и до карниза не долетал.)
func _cornice() -> PackedVector2Array:
	var all: Array = []
	for h in World.village_houses:
		if h is VillageHouse and is_instance_valid(h):
			all.append_array((h as VillageHouse).ledges())
	for h in World.village_houses:
		var house: VillageHouse = h as VillageHouse
		if house == null or not is_instance_valid(house):
			continue
		for l in house.ledges():
			var line: PackedVector2Array = l
			if line.size() != 2 or absf(line[0].y - line[1].y) > 0.5 or line[1].x - line[0].x < 64.0:
				continue
			if house.floor_left.y - line[0].y >= 80.0 and _clear_above(line, all):
				return line
	return PackedVector2Array()


## Над серединой уступа line на DROP_CLEAR px — ни другого уступа (all — уступы всех домов),
## ни блока: туда ставят героя, и падает он на этот уступ, а не на соседний.
const DROP_CLEAR: float = 56.0


func _clear_above(line: PackedVector2Array, all: Array) -> bool:
	var x: float = (line[0].x + line[1].x) * 0.5
	var top: float = line[0].y
	var half: float = Player.SIZE.x * 0.5
	if World.rect_solid(Rect2(x - half, top - DROP_CLEAR, 2.0 * half, DROP_CLEAR - 1.0)):
		return false
	for other in all:
		var pts: PackedVector2Array = other
		if pts == line:
			continue
		for k in pts.size() - 1:
			var a: Vector2 = pts[k]
			var b: Vector2 = pts[k + 1]
			if x < minf(a.x, b.x) - half or x > maxf(a.x, b.x) + half:
				continue
			var t: float = 0.0 if is_equal_approx(a.x, b.x) else clampf((x - a.x) / (b.x - a.x), 0.0, 1.0)
			var y: float = lerpf(a.y, b.y, t)
			if y < top - 0.5 and y > top - DROP_CLEAR:
				return false
	return true


## Поднять героя так, чтобы ступни были в tiles клетках над полом зала, и отпустить.
func _drop_from(tiles: int) -> void:
	player.global_position = Vector2(float((_x0 + 12) * World.TILE) + 8.0,
			float((_floor - tiles) * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	player.on_ground = false


## Высота ступней героя над полом зала, в клетках.
func _height() -> float:
	var feet: float = player.global_position.y + player.body.y * 0.5
	return (float(_floor * World.TILE) - feet) / float(World.TILE)


## Самая большая высота ступней над полом за seconds секунд, в клетках.
func _peak(seconds: float) -> float:
	var top: float = 0.0
	var t0: float = now()
	while now() - t0 < seconds:
		top = maxf(top, _height())
		await get_tree().physics_frame
	return top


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
	var ids: Array = [IDs.I.CITY_POTION, IDs.I.MOUSE_POTION, IDs.I.CAULDRON]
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
