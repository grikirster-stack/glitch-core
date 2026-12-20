extends ScenarioBase
## Горное зелье Гор (docs/adr/0029-cauldron.md, § 16, этап К3): крот-рудознатец.
##  * зелье края: котёл Гор варит «Горное зелье», Снега — «Ледяное», Адского края — «Огненное»;
##  * предмет: без рецепта, лавок и прилавка, не еда; описание, «где взять» — котёл Гор, шаги;
##  * котёл Гор: по рецепту мира — «Горное зелье» и свои слова; E пустой лапой называет рецепт и
##    зелье; книга рецептов и карточка зелья; старая книжка на полке — про горное;
##  * выпить: правая кнопка — крот на Balance.POTION_TIME секунд; плашка с зельем в лапе, на
##    телефоне его пьют; лапы работают, копает крот как котик;
##  * руда: котик под землёй видит на Balance.FOG_RADIUS клеток — жила в двенадцати клетках остаётся
##    в тумане (контроль); у крота руда в круге Balance.MOLE_SENSE_RADIUS проступает сразу, камень
##    рядом — нет, жила дальше круга — нет; прошёл по коридору — открылась и она; плашка считает
##    секунды;
##  * два превращения разом не бывает; мышка и птичка кротом не станут;
##  * срок вышел — котик, и сказано, сколько клеток руды крот открыл; руда осталась на карте;
##    перед концом рисунок мигает;
##  * байт формы 7 в пакетах сети, форма из пакета у клиента; сохранение крота.
## Зал вырезан в камне под землёй Гор; справа — сплошной камень с жилами и коридор в него.

const HALL_W: int = 24
const HALL_H: int = 8
## Где герой проверяет чутьё: столбец от левой стены зала (у правой стены).
const HERO_K: int = 22
## Коридор из зала вправо: на столько клеток в камень, высотой в две клетки над полом.
const CORRIDOR: int = 8
## Котёл — у левой стены; герой у котла стоит в двух клетках от него (E достаёт).
const POT_K: int = 4

var _x0: int = 0
var _floor: int = 0
var _pot_cell: Vector2i = Vector2i.ZERO
var _pot: Cauldron = null
## Клетки проверки чутья: жила рядом (в круге), камень рядом, жила за кругом.
var _near: Array = []
var _stone: Vector2i = Vector2i.ZERO
var _far: Vector2i = Vector2i.ZERO


func run() -> void:
	player.invuln = 1.0e9
	await wait(0.3)
	var home: int = World.world_seed
	make_biome(Biomes.MOUNTAINS, Biomes.world_seed(home, Biomes.MOUNTAINS))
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
	await _over()
	await _kept()
	_take_all()
	_clear_book()
	Game.brew_state = 0
	player.mole_reset()
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	clear_input()
	make_biome(Biomes.MEADOW, home)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ ЗАЛ И ЖИЛЫ

func _dig_hall() -> void:
	var low: int = 0
	_x0 = World.W / 2 + 70
	for x in range(_x0 - 2, _x0 + HALL_W + 32):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 34, World.H - 10)
	# Справа от зала — сплошной камень: ни пещер, ни чужой руды.
	for x in range(_x0 + HALL_W, _x0 + HALL_W + 30):
		for y in range(_floor - HALL_H - 4, _floor + 4):
			World.set_tile(x, y, IDs.T.STONE)
	_carve_box(_x0, _x0 + HALL_W - 1, _floor - HALL_H, _floor)
	# Коридор в камень: две клетки над полом.
	for x in range(_x0 + HALL_W - 1, _x0 + HALL_W + CORRIDOR):
		World.set_tile(x, _floor - 1, IDs.T.AIR)
		World.set_tile(x, _floor - 2, IDs.T.AIR)
	var hx: int = _x0 + HERO_K
	_near = [Vector2i(hx + 12, _floor - 5), Vector2i(hx + 13, _floor - 5), Vector2i(hx + 12, _floor - 6)]
	for c in _near:
		World.set_tile(c.x, c.y, IDs.T.IRON_ORE)
	_stone = Vector2i(hx + 12, _floor - 8)
	_far = Vector2i(hx + 21, _floor - 5)
	World.set_tile(_far.x, _far.y, IDs.T.COAL_ORE)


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
	ok("своё зелье края: в Горах — «Горное», в Снегу — «Ледяное», в Адском краю — «Огненное», на лугу — «Мышиное»",
			Brew.potion_of(Biomes.MOUNTAINS) == IDs.I.MOUNTAIN_POTION and Brew.potion_of(Biomes.SNOW) == IDs.I.ICE_POTION
			and Brew.potion_of(Biomes.HELL) == IDs.I.FIRE_POTION and Brew.potion_of(Biomes.MEADOW) == IDs.I.MOUSE_POTION
			and Brew.is_potion(IDs.I.MOUNTAIN_POTION))
	var made: bool = false
	for r in DB.recipes:
		if int(r["out"]) == IDs.I.MOUNTAIN_POTION:
			made = true
	var sold: bool = false
	for g in Farm.GOODS:
		if int(g[0]) == IDs.I.MOUNTAIN_POTION:
			sold = true
	ok("халявы нет: горного зелья нет ни в рецептах, ни в лавках города, ни среди товаров прилавка; оно не еда",
			not made and CityShop.deal_of(IDs.I.MOUNTAIN_POTION).is_empty() and not sold
			and DB.item_food(IDs.I.MOUNTAIN_POTION) <= 0.0 and DB.item_place(IDs.I.MOUNTAIN_POTION) == "wave:mole")
	var steps: PackedStringArray = ItemNotes.howto(IDs.I.MOUNTAIN_POTION)
	ok("у зелья описание про крота, «где взять» — котёл Гор, шаги с числом секунд",
			ItemNotes.about(IDs.I.MOUNTAIN_POTION).contains("крот") and ItemNotes.how_to_get(IDs.I.MOUNTAIN_POTION).contains("Гор")
			and steps.size() >= 3 and " ".join(steps).contains("%d секунд" % int(Balance.POTION_TIME)),
			ItemNotes.how_to_get(IDs.I.MOUNTAIN_POTION))
	ok("чутьё крота — дальше обзора под землёй", Balance.MOLE_SENSE_RADIUS > Balance.FOG_RADIUS and Balance.MOLE_SENSE_PERIOD > 0.0)


# ------------------------------------------------------------------ КОТЁЛ ГОР

func _brew() -> void:
	_pot_cell = Vector2i(_x0 + POT_K, _floor - 1)
	_pot = put_machine("Cauldron", _pot_cell, 0) as Cauldron
	ok("котёл поставлен в Горах", _pot != null and World.biome == Biomes.MOUNTAINS)
	if _pot == null:
		return
	var recipe: Array = Cauldron.world_recipe()
	ok("рецепт котла — три дара из кладовой Гор", recipe.size() == Brew.PARTS
			and Brew.hits(Brew.larder(Biomes.MOUNTAINS), recipe) == Brew.PARTS, Cauldron.names(recipe))
	UI.hud.clear_notes()
	await _brew_fast(recipe)
	ok("три дара рецепта — «Горное зелье» тому, кто варил", player.inv.count_of(IDs.I.MOUNTAIN_POTION) == 1
			and player.inv.count_of(IDs.I.MOUSE_POTION) == 0 and _pot.potions == 1,
			"горных %d, мышиных %d" % [player.inv.count_of(IDs.I.MOUNTAIN_POTION), player.inv.count_of(IDs.I.MOUSE_POTION)])
	ok("рецепт найден, и сказано, что вышло горное зелье и что с ним делать", (Game.brew_state & Game.BREW_KNOWN) != 0
			and note_has("Вышло «Горное зелье»") and note_has("ищи руду"), _notes())
	ok("первое зелье Гор — запись в книге рецептов, у зелья карточка книги в журнале", RecipeAlbum.has(Biomes.MOUNTAINS)
			and note_has("В книге рецептов новый край: %s" % RecipeAlbum.land_name(Biomes.MOUNTAINS))
			and str(UI.journal.recipe_album_lines(IDs.I.MOUNTAIN_POTION))
				.contains("%s — %s" % [RecipeAlbum.land_name(Biomes.MOUNTAINS), Cauldron.names(Cauldron.world_recipe())]), _notes())
	select_empty_slot()
	UI.hud.clear_notes()
	await _tap_e()
	ok("E пустой лапой: котёл называет рецепт края и говорит, что сварит «Горное зелье»",
			note_has("Секретный рецепт этого края: %s" % Cauldron.names(recipe)) and note_has("котёл сварит «Горное зелье»"), _notes())
	UI.hud.clear_notes()
	await _brew_fast(recipe)
	ok("по найденному рецепту — ещё одно горное зелье и своё «Готово»", player.inv.count_of(IDs.I.MOUNTAIN_POTION) == 2
			and note_has("Готово: «Горное зелье»") and note_has("сквозь камень") and not note_has("найден"), _notes())
	remove_machine(_pot_cell)
	_pot = null
	_sweep()
	var house: VillageHouse = Cauldron.book_house()
	if house == null:
		print("  [крот] в этом мире Гор книжки с рецептом нет — полку не проверяем")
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
	ok("старая книжка на полке в Горах — про «Горное зелье» и второй дар рецепта", read.contains("Горное зелье")
			and read.contains(Cauldron.names([recipe[1]])), read)


# ------------------------------------------------------------------ ВЫПИТЬ

func _drink() -> void:
	_take_all()
	await _stand(6)
	var cat_dig: float = player.dig_k()
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.MOUNTAIN_POTION, 3)
	player.inv.selected = slot
	await wait(0.2)
	ok("плашка с горным зельем в лапе: правая кнопка — выпить, почуешь руду",
			UI.hud.hint_text.contains("выпить зелье") and UI.hud.hint_text.contains("руду"), UI.hud.hint_text)
	ok("на телефоне его пьют, а не машут им", player.drinks_in_hand() and player.wave_kind() == "mole")
	UI.hud.clear_notes()
	var turns: int = player.mole_turns
	aim(player.global_position + Vector2(-60.0, -60.0))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	var became: bool = await wait_until(func() -> bool: return player.is_mole(), 1.0)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("правая кнопка мыши — и герой крот", became and player.mole_turns == turns + 1
			and not player.is_mouse() and not player.is_penguin() and not player.is_salamander())
	ok("зелье потрачено одно, срок — как в балансе", player.inv.count_of(IDs.I.MOUNTAIN_POTION) == 2
			and player.mole_t > Balance.POTION_TIME - 1.5 and player.mole_t <= Balance.POTION_TIME,
			"зелий %d, осталось %.1f с" % [player.inv.count_of(IDs.I.MOUNTAIN_POTION), player.mole_t])
	ok("герою сказано, что он крот и что руда видна сквозь камень", note_has("Ты крот")
			and note_has("сквозь камень"), _notes())
	ok("лапы у крота работают, тело — как у котика, копает он как котик", not player.is_shaped()
			and player.transformed() and player.land_formed() and player.body == Player.SIZE
			and is_equal_approx(player.dig_k(), cat_dig), "копка %.2f, у котика %.2f" % [player.dig_k(), cat_dig])
	select_empty_slot()
	await wait(0.4)
	ok("когда сказать больше нечего, плашка считает секунды крота", UI.hud.hint_text.contains("Ты крот")
			and absi(_hint_seconds() - ceili(player.mole_t)) <= 1, UI.hud.hint_text)


# ------------------------------------------------------------------ ДВА ПРЕВРАЩЕНИЯ

func _two_forms() -> void:
	_take_all()
	await _mole_at(6)
	var left: float = player.mole_t
	aim(player.global_position + Vector2(-60.0, -60.0))
	for id in [IDs.I.MOUNTAIN_POTION, IDs.I.ICE_POTION, IDs.I.MOUSE_POTION, IDs.I.FEATHER]:
		_hand(int(id), 1)
		UI.hud.clear_notes()
		await _rmb()
		ok("крот не берёт «%s»: вещь цела, он всё ещё крот, сказано почему" % DB.item_name(int(id)),
				player.inv.count_of(int(id)) == 1 and player.is_mole() and not player.is_penguin()
				and not player.is_mouse() and not player.is_bird() and player.mole_t < left
				and note_has("два превращения разом не бывает"), _notes())
		_take(int(id))
	player.mole_reset()
	player.penguin_begin()
	_hand(IDs.I.MOUNTAIN_POTION, 1)
	UI.hud.clear_notes()
	await _rmb()
	ok("пингвин горное зелье не пьёт и слышит почему", player.inv.count_of(IDs.I.MOUNTAIN_POTION) == 1
			and player.is_penguin() and not player.is_mole() and note_has("два превращения разом не бывает"), _notes())
	player.penguin_reset()
	_take(IDs.I.MOUNTAIN_POTION)
	player.mouse_begin()
	player.mole_begin()
	var mouse_mole: bool = player.is_mole()
	player.mouse_reset()
	player.bird_begin()
	player.mole_begin()
	var bird_mole: bool = player.is_mole()
	player.bird_end()
	ok("ни мышка, ни птичка кротом не становятся и по слову игры", not mouse_mole and not bird_mole)
	await _stand(6)


# ------------------------------------------------------------------ ЧУТЬЁ

func _sense() -> void:
	await _stand(HERO_K)
	var all: Array = _near.duplicate()
	all.append(_stone)
	all.append(_far)
	_hide(all)
	await wait(1.0)
	ok("котик под землёй жилу в двенадцати клетках не видит: она в тумане (контроль)",
			not World.is_explored(_near[0]) and not World.is_explored(_far))
	var found0: int = player.mole_found_all
	player.mole_begin()
	var seen: bool = await wait_until(func() -> bool: return _explored(_near), 1.0)
	ok("крот чует руду: жила в двенадцати клетках проступила в тумане сразу", seen
			and player.mole_found_all >= found0 + _near.size(), "открыто %d" % (player.mole_found_all - found0))
	ok("камень рядом с жилой остался в тумане: открывается только руда", not World.is_explored(_stone))
	ok("жила дальше круга чутья — тоже в тумане", not World.is_explored(_far))
	# По коридору — ближе к дальней жиле.
	hold(KEY_D)
	await wait_until(func() -> bool: return player.global_position.x > float((_x0 + HERO_K + 6) * World.TILE), 3.0)
	release(KEY_D)
	var far_seen: bool = await wait_until(func() -> bool: return World.is_explored(_far), 1.5)
	var from: int = World.world_to_cell(player.global_position).x
	ok("прошёл по коридору — открылась и дальняя жила, хоть глазами её ещё не видно", far_seen
			and _far.x - from > Balance.FOG_RADIUS + 1, "до жилы %d клеток" % (_far.x - from))
	await _stand(6)


func _over() -> void:
	await _mole_at(6)
	ok("пока до конца далеко, рисунок не мигает", not player.mole_blinks())
	player.mole_found = 5
	player.mole_t = Balance.POTION_WARN + 0.2
	UI.hud.clear_notes()
	var blinked: bool = false
	var steady: bool = false
	var t0: float = now()
	while player.is_mole() and now() - t0 < Balance.POTION_WARN + 2.0:
		if player.mole_t > 0.0 and player.mole_t <= Balance.POTION_WARN:
			if player.mole_blinks():
				blinked = true
			else:
				steady = true
		await get_tree().physics_frame
	ok("последние секунды рисунок мигает: кадр крот, кадр котик", blinked and steady)
	ok("срок вышел — котик, и сказано, сколько клеток руды крот открыл", not player.is_mole()
			and note_has("снова котик") and note_has("клеток с рудой на карте: 5"), _notes())
	ok("найденная руда осталась на карте", _explored(_near) and World.is_explored(_far))


# ------------------------------------------------------------------ СЕТЬ И СОХРАНЕНИЕ

func _kept() -> void:
	await _mole_at(6)
	var row: Dictionary = player.net_state_row(0)
	var own: Dictionary = player.net_own(0, 0, false)
	ok("по сети: байт формы «крот» — и в строке состояния, и владельцу; пакеты его доносят",
			player.net_form() == Player.FORM_MOLE and int(row["form"]) == Player.FORM_MOLE
			and int(own["form"]) == Player.FORM_MOLE
			and int(NetCodec.decode_own(NetCodec.encode_own(own)).get("form", 0)) == Player.FORM_MOLE
			and int(NetCodec.decode_state(NetCodec.encode_state(1, [row], [], []))["players"][0]["form"]) == Player.FORM_MOLE)
	player.mole_reset()
	player._net_apply_form(Player.FORM_MOLE)
	var as_mole: bool = player.is_mole()
	player._net_apply_form(Player.FORM_PENGUIN)
	var to_ice: bool = player.is_penguin() and not player.is_mole()
	player._net_apply_form(0)
	ok("форма из пакета: крот, пингвин вместо крота, снова котик", as_mole and to_ice
			and not player.is_mole() and not player.is_penguin())
	player.mole_begin()
	player.mole_t = 12.0
	var saved: Dictionary = player.save_state()
	player.mole_reset()
	player.load_state(saved)
	ok("сохранение: записался кротом — кротом и загрузился, с тем же остатком", player.is_mole()
			and absf(player.mole_t - 12.0) < 0.1, "осталось %.1f с" % player.mole_t)
	player.load_state({"pos": player.global_position})
	ok("запись героя до зелья читается: он котик", not player.is_mole())
	player.mole_reset()
	await _stand(6)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Поставить героя-котика на пол зала в k клетках от левой стены и дождаться, пока встанет.
func _stand(k: int) -> void:
	clear_input()
	player.mouse_reset()
	player.salamander_reset()
	player.penguin_reset()
	player.mole_reset()
	player.bird_end()
	player.feather_fall = false
	player.hp = Player.MAX_HP
	player.invuln = 1.0e9
	player.global_position = Vector2(float((_x0 + k) * World.TILE) + 8.0, float(_floor * World.TILE) - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.15)


## Герой — крот с полным сроком, стоит в k клетках от левой стены.
func _mole_at(k: int) -> void:
	await _stand(k)
	player.mole_begin()
	await wait(0.2)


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
	var ids: Array = [IDs.I.MOUNTAIN_POTION, IDs.I.ICE_POTION, IDs.I.MOUSE_POTION, IDs.I.CAULDRON, IDs.I.FEATHER]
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
