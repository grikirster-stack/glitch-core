extends ScenarioBase
## Уступы домов Города котиков (docs/adr/0026-city-ledges.md): подоконники, навесы, карнизы,
## балкончики и край крыши держат котика — по домам можно лазить и бегать по крышам.
##  * у каждого городского дома есть подоконник, карнизы и край крыши; от улицы до крыши каждая
##    ступенька не выше прыжка; у лавки есть навес; у домика Мурграда и пекарни уступов нет;
##  * прыжок под витриной без «вверх» на подоконник не сажает — ни коротким нажатием, ни долгим;
##  * с «вверх» котик встаёт на подоконник, с него — на карниз, и так до края крыши;
##  * первый раз герою говорят, как лезть выше и как спуститься; плашка подсказывает то же;
##  * «вниз» — на один уступ ниже за нажатие: зажатая клавиша до улицы не роняет;
##  * сошёл с края — уступ ниже ловит сам, и соседний дом тоже;
##  * перо ночной птицы погасло над крышей — котик опускается на неё, а не на улицу;
##  * уснул на карнизе — на нём и лежит; записался на карнизе — на нём и загрузился;
##  * мячик уступов не замечает;
##  * на карнизе башни ратуши блестит секретик: с крыши до него не допрыгнуть, перо погасло
##    над башней — котик на карнизе, +2 рыбки раз на мир, блеск гаснет.

const HOMES: Array = [31337, 4242, 12345]

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	await wait(0.3)
	_murgrad()
	for home in HOMES:
		make_biome(Biomes.CITY, Biomes.world_seed(int(home), Biomes.CITY))
		await wait(0.1)
		_shape("дом %d" % int(home))
	make_biome(Biomes.CITY, Biomes.world_seed(31337, Biomes.CITY))
	Game.time_of_day = 0.3
	await wait(0.3)
	var house: VillageHouse = _pick_house()
	ok("в городе есть дом в три этажа с соседом стена к стене — на нём и лазим", house != null)
	if house != null:
		await _jump_height()
		await _no_snag(house)
		await _climb(house)
		await _drop(house)
		await _neighbour(house)
		await _feather(house)
		await _sleep_and_save(house)
		await _ball(house)
		await _spire()
	clear_input()
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ ЧТО ЕСТЬ У ДОМОВ

func _murgrad() -> void:
	var with_ledges: int = 0
	for h in World.village_houses:
		if not (h as VillageHouse).ledges().is_empty():
			with_ledges += 1
	ok("у домиков Мурграда уступов нет: мир луга ходит как раньше", with_ledges == 0 and not World.village_houses.is_empty(),
			"домов %d, с уступами %d" % [World.village_houses.size(), with_ledges])


func _shape(tag: String) -> void:
	var town: Array = _town()
	var bare: Array = []
	var steep: Array = []
	var shops: int = 0
	var no_awning: int = 0
	for h in town:
		var house: VillageHouse = h
		var street: float = house.floor_left.y
		var sill: float = street - 24.0
		var has_sill: bool = false
		var has_awning: bool = false
		var tops: Array = []
		for l in house.ledges():
			var ledge: Vector3 = l
			if is_equal_approx(ledge.x, sill):
				has_sill = true
			if is_equal_approx(ledge.x, street - 60.0):
				has_awning = true
		for p in house.parts:
			if not bool(p.get("tower", false)):
				tops.append(street - float(int(p["r1"])) * VillageHouse.C - VillageHouse.LEDGE_RISE)
		if not has_sill or tops.is_empty():
			bare.append(int(house.floor_left.x))
		# Лестница уступов: улица → подоконник → карнизы → край крыши; башня ратуши — не в счёт.
		var steps: Array = [street, sill] + tops
		steps.sort()
		steps.reverse()
		for k in range(1, steps.size()):
			if float(steps[k - 1]) - float(steps[k]) > Player.LEDGE_REACH:
				steep.append("%d: %.0f" % [int(house.floor_left.x), float(steps[k - 1]) - float(steps[k])])
		if house.deco.has("shop"):
			shops += 1
			if not has_awning:
				no_awning += 1
	ok("%s: у каждого городского дома есть подоконник и край крыши" % tag, bare.is_empty() and town.size() >= 10,
			"домов %d, без уступов %s" % [town.size(), str(bare)])
	ok("%s: от улицы до крыши каждая ступенька не выше прыжка котика" % tag, steep.is_empty(), str(steep))
	ok("%s: у каждой лавки есть навес-уступ" % tag, shops >= 4 and no_awning == 0, "лавок %d, без навеса %d" % [shops, no_awning])
	var bakery: int = 0
	for h in World.village_houses:
		if (h as VillageHouse).owner_index() != VillageHouse.TOWN and not (h as VillageHouse).ledges().is_empty():
			bakery += 1
	ok("%s: у пекарни и домиков Мурграда уступов нет" % tag, bakery == 0)


# ------------------------------------------------------------------ ПРЫЖОК

func _jump_height() -> void:
	# Под витриной, клавишей прыжка без «вверх»: уступы такой прыжок не ловят.
	await _stand_under(_pick_house())
	var y0: float = _feet()
	var top: float = y0
	hold(KEY_SPACE)
	for k in 50:
		await get_tree().physics_frame
		top = minf(top, _feet())
	release(KEY_SPACE)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	var apex: float = y0 - top
	# Этаж дома — 48 px: прыжка едва хватает, запас даёт подтягивание (World.LEDGE_MANTLE).
	ok("прыжок котика — около 49 px; с подтягиванием до карниза выше — запас не меньше 5 px",
			apex > 48.0 and apex < 51.0 and apex + World.LEDGE_MANTLE - 48.0 >= 5.0 and Player.LEDGE_REACH <= apex + 1.0,
			"%.1f px" % apex)


# ------------------------------------------------------------------ БЕЗ «ВВЕРХ» НЕ ЦЕПЛЯЕТ

func _no_snag(house: VillageHouse) -> void:
	await _stand_under(house)
	var street: float = _feet()
	var lands0: int = player.ledge_lands
	UI.hud.clear_notes()
	await wait(0.4)
	ok("под витриной плашка зовёт на уступ", UI.hud.hint_text == HUD.HINT_LEDGE_UP and player.under_ledge(), UI.hud.hint_text)
	# Короткое нажатие прыжка.
	hold(KEY_SPACE)
	await wait(0.08)
	release(KEY_SPACE)
	await wait(0.3)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	ok("короткий прыжок под витриной: котик снова на улице", absf(_feet() - street) < 1.0 and not player.on_ledge,
			"%.1f против %.1f" % [_feet(), street])
	# Прыжок зажат до самой посадки — всё равно на улице: цепляет только «вверх».
	hold(KEY_SPACE)
	await wait(0.3)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	release(KEY_SPACE)
	await wait(0.1)
	ok("прыжок, зажатый до посадки, на подоконник тоже не сажает", absf(_feet() - street) < 1.0 and not player.on_ledge
			and player.ledge_lands == lands0 and not note_has("на уступе"), "%.1f против %.1f" % [_feet(), street])


# ------------------------------------------------------------------ ВВЕРХ ДО КРЫШИ

func _climb(house: VillageHouse) -> void:
	await _stand_under(house)
	var street: float = _feet()
	UI.hud.clear_notes()
	await _hop_up()
	var sill: float = house.floor_left.y - 24.0
	ok("с «вверх» котик встаёт на подоконник", absf(_feet() - sill) < 0.5 and player.on_ledge and player.on_ground,
			"ступни %.1f, подоконник %.1f, улица %.1f" % [_feet(), sill, street])
	ok("герою сказано, как лезть выше и как спуститься", note_has("Котик на уступе") and note_has("W") and note_has("S"), _notes())
	await wait(0.4)
	ok("на уступе плашка говорит, как спрыгнуть", UI.hud.hint_text == HUD.HINT_LEDGE, UI.hud.hint_text)
	UI.hud.clear_notes()
	var levels: Array = _levels(house)
	var reached: Array = []
	for k in levels.size():
		await _hop_up()
		reached.append(snappedf(_feet(), 0.1))
	var want: Array = []
	for y in levels:
		want.append(snappedf(float(y), 0.1))
	ok("с подоконника — на карниз, с карниза на карниз — до края крыши", reached == want and player.on_ledge,
			"%s против %s" % [str(reached), str(want)])
	ok("второй раз про уступ не говорят", not note_has("Котик на уступе"), _notes())
	# Выше крыши прыгать некуда: котик возвращается на неё же.
	var roof: float = _feet()
	await _hop_up()
	ok("прыжок на крыше — и снова на крыше", absf(_feet() - roof) < 0.5 and player.on_ledge)
	# Сон на карнизе: спящего уступ держит.
	hold(KEY_SPACE)
	await wait(0.05)
	release(KEY_SPACE)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	ok("обычный прыжок с крыши вверх возвращает на неё и без «вверх»", absf(_feet() - roof) < 0.5 and player.on_ledge)


# ------------------------------------------------------------------ ВНИЗ ПО ОДНОМУ

func _drop(house: VillageHouse) -> void:
	var levels: Array = _levels(house)
	var roof: float = float(levels[levels.size() - 1])
	var below: float = float(levels[levels.size() - 2])
	ok("котик на краю крыши", absf(_feet() - roof) < 0.5 and player.on_ledge)
	var drops0: int = player.ledge_drops
	hold(KEY_S)
	await wait(0.5)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.6)
	ok("«вниз» — на один карниз ниже; клавиша зажата — дальше не падает", absf(_feet() - below) < 0.5 and player.on_ledge
			and player.ledge_drops == drops0 + 1, "ступни %.1f, карниз %.1f" % [_feet(), below])
	release(KEY_S)
	await wait(0.2)
	var hp0: float = player.hp
	player.invuln = 0.0
	# Дальше — по нажатию на уступ, до самой улицы.
	var guard: int = 0
	while player.on_ledge and guard < 8:
		guard += 1
		hold(KEY_S)
		await wait(0.1)
		release(KEY_S)
		await wait(0.2)
		await wait_until(func() -> bool: return player.on_ground, 3.0)
		await wait(0.1)
	ok("нажатие за нажатием котик спускается на улицу и не ушибается", absf(_feet() - house.floor_left.y) < 1.0
			and not player.on_ledge and is_equal_approx(player.hp, hp0) and guard >= levels.size(),
			"нажатий %d, ступни %.1f, улица %.1f, здоровье %.1f" % [guard, _feet(), house.floor_left.y, player.hp])
	player.invuln = 1.0e9


# ------------------------------------------------------------------ СОСЕДНИЙ ДОМ

func _neighbour(house: VillageHouse) -> void:
	var next: VillageHouse = _right_neighbour(house)
	var levels: Array = _levels(house)
	var roof: float = float(levels[levels.size() - 1])
	# Встать на край крыши у правой стены и пойти вправо, на соседа.
	_put_on(house, roof, house.floor_left.x + house.wall_w() - 20.0)
	await wait(0.3)
	ok("котик стоит на краю крыши у стены соседа", absf(_feet() - roof) < 0.5 and player.on_ledge)
	hold(KEY_D)
	var across: bool = await wait_until(func() -> bool:
		return player.global_position.x > next.floor_left.x + 24.0 and player.on_ground, 4.0)
	release(KEY_D)
	await wait(0.2)
	var theirs: Array = []
	for l in next.ledges():
		theirs.append(snappedf((l as Vector3).x, 0.1))
	ok("сошёл с края на соседний дом — встал на его уступ, не на улицу", across and player.on_ledge
			and theirs.has(snappedf(_feet(), 0.1)) and _feet() >= roof - 0.5 and _feet() < next.floor_left.y - 20.0,
			"ступни %.1f, крыша %.1f, улица %.1f" % [_feet(), roof, next.floor_left.y])


# ------------------------------------------------------------------ ПЕРО НАД КРЫШЕЙ

func _feather(house: VillageHouse) -> void:
	var levels: Array = _levels(house)
	var roof: float = float(levels[levels.size() - 1])
	var mid: float = house.floor_left.x + house.wall_w() * 0.5
	player.global_position = Vector2(mid, house.floor_left.y - 11.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	player.bird_begin()
	player.global_position = Vector2(mid, roof - 80.0)
	player.vel = Vector2.ZERO
	await wait(0.2)
	player.bird_t = 0.05
	await wait_until(func() -> bool: return not player.is_bird(), 1.0)
	var landed: bool = await wait_until(func() -> bool: return player.on_ground, 6.0)
	ok("перо погасло над крышей — котик опустился на неё, а не на улицу", landed and player.on_ledge
			and absf(_feet() - roof) < 0.5, "ступни %.1f, крыша %.1f" % [_feet(), roof])


# ------------------------------------------------------------------ СОН И СОХРАНЕНИЕ

func _sleep_and_save(house: VillageHouse) -> void:
	var levels: Array = _levels(house)
	var roof: float = float(levels[levels.size() - 1])
	ok("котик на крыше", absf(_feet() - roof) < 0.5 and player.on_ledge)
	# Свалился с ног от усталости: спит, пока не отдохнёт.
	Game.fatigue_in_scenario = true
	player.fatigue = Balance.FATIGUE_MAX - 0.05
	var fell: bool = await wait_until(func() -> bool: return player.sleeping, 3.0)
	await wait(1.0)
	ok("уснул на крыше — на ней и лежит", fell and player.sleeping and absf(_feet() - roof) < 0.5, "ступни %.1f" % _feet())
	player.fatigue = 0.0
	player.wake_up(false)
	Game.fatigue_in_scenario = false
	await wait(0.3)
	var data: Dictionary = Save.decode(Save.encode(Save.gather()))
	Save.apply(data)
	await wait(0.5)
	ok("записался на крыше — на ней и загрузился", absf(_feet() - roof) < 1.0 and player.on_ground and player.on_ledge,
			"ступни %.1f, крыша %.1f" % [_feet(), roof])


# ------------------------------------------------------------------ МЯЧИК

func _ball(house: VillageHouse) -> void:
	var levels: Array = _levels(_pick_house())
	var roof: float = float(levels[levels.size() - 1])
	var home: VillageHouse = _pick_house()
	var at: Vector2 = Vector2(home.floor_left.x + home.wall_w() * 0.5 + 24.0, roof - 30.0)
	var ball: ToyBall = ToyBall.create(at, Vector2.ZERO)
	World.add_world_node(ball)
	ball.global_position = at
	await wait_until(func() -> bool: return ball.grounded, 6.0)
	ok("мячик уступов не замечает: упал на улицу", ball.global_position.y > home.floor_left.y - 16.0,
			"мячик %.1f, улица %.1f" % [ball.global_position.y, home.floor_left.y])
	ball.queue_free()


# ------------------------------------------------------------------ СЕКРЕТИК НА БАШНЕ

func _spire() -> void:
	var hall: VillageHouse = World.town_hall
	var top: Vector3 = hall.tower_ledge() if hall != null else Vector3(INF, 0.0, 0.0)
	var roof: float = INF
	if hall != null:
		var levels: Array = _levels(hall)
		roof = float(levels[levels.size() - 1])
	ok("у ратуши есть карниз башни, и на нём блестит секретик", hall != null and top.x < INF and hall.spire_shines()
			and hall.ledges().has(top))
	ok("с крыши ратуши до карниза башни не допрыгнуть: выше прыжка с подтягиванием",
			roof - top.x > Player.LEDGE_REACH + World.LEDGE_MANTLE + 16.0, "%.0f px" % (roof - top.x))
	if hall == null or top.x == INF:
		return
	Game.fish_in_scenario = true
	var fish0: int = Profile.read_fish()
	var mid: float = (top.y + top.z) * 0.5
	UI.hud.clear_notes()
	clear_input()
	player.bird_begin()
	player.global_position = Vector2(mid, top.x - 70.0)
	player.vel = Vector2.ZERO
	await wait(0.2)
	player.bird_t = 0.05
	await wait_until(func() -> bool: return not player.is_bird(), 1.0)
	var landed: bool = await wait_until(func() -> bool: return player.on_ground, 6.0)
	await wait(0.2)
	ok("перо погасло над башней — котик на её карнизе", landed and player.on_ledge and absf(_feet() - top.x) < 0.5,
			"ступни %.1f, карниз %.1f" % [_feet(), top.x])
	ok("секретик башни: +2 рыбки, строка герою, блеск погас", Profile.read_fish() == fish0 + Player.SPIRE_FISH
			and note_has("Секретик! На башне ратуши") and Profile.read_flag("secrets", VillageHouse.spire_key())
			and not hall.spire_shines(), "%d → %d | %s" % [fish0, Profile.read_fish(), _notes()])
	# Подпрыгнул и встал снова — второй раз рыбок нет.
	UI.hud.clear_notes()
	await _hop_up()
	ok("второй раз на том же карнизе — ничего", player.on_ledge and absf(_feet() - top.x) < 0.5
			and Profile.read_fish() == fish0 + Player.SPIRE_FISH and not note_has("Секретик"), _notes())
	Game.fish_in_scenario = false


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _feet() -> float:
	return player.global_position.y + Player.SIZE.y * 0.5


## Дома города без пекарни (ратуша — тоже городской дом).
func _town() -> Array:
	var out: Array = []
	for h in World.village_houses:
		if (h as VillageHouse).owner_index() == VillageHouse.TOWN:
			out.append(h)
	return out


## Сосед справа стена к стене на той же улице (null — нет).
func _right_neighbour(house: VillageHouse) -> VillageHouse:
	for h in _town():
		var other: VillageHouse = h
		if other != house and absf(other.floor_left.x - (house.floor_left.x + house.wall_w())) < 1.0 \
				and absf(other.floor_left.y - house.floor_left.y) < 1.0:
			return other
	return null


## Дом для лазанья: не ратуша, ровно в три этажа, с соседом справа стена к стене; ближний к площади.
func _pick_house() -> VillageHouse:
	var best: VillageHouse = null
	var best_d: float = INF
	for h in _town():
		var house: VillageHouse = h
		if house.landmark != "" or house.floors() != 3 or _right_neighbour(house) == null or _window_x(house) < 0.0:
			continue
		var d: float = absf(house.floor_left.x - float(World.W / 2 * World.TILE))
		if d < best_d:
			best_d = d
			best = house
	return best


## Мировой x середины витрины первого этажа подальше от двери (−1 — витрин нет).
func _window_x(house: VillageHouse) -> float:
	var best: float = -1.0
	var best_d: float = -1.0
	var door: float = house.floor_left.x + house.door_x() + VillageHouse.DOOR_W * 0.5
	for w in house.windows:
		var at: Vector2 = w[0]
		if String(w[1]) != "sq" or at.y <= -float(VillageHouse.FLOOR1_ROWS) * VillageHouse.C:
			continue
		var x: float = house.floor_left.x + at.x + float(w[2]) * 0.5
		if absf(x - door) > best_d:
			best_d = absf(x - door)
			best = x
	return best


## Уступы над витриной по порядку снизу вверх, без подоконника и навеса: карнизы и край крыши.
func _levels(house: VillageHouse) -> Array:
	var out: Array = []
	for p in house.parts:
		if not bool(p.get("tower", false)):
			out.append(house.floor_left.y - float(int(p["r1"])) * VillageHouse.C - VillageHouse.LEDGE_RISE)
	out.sort()
	out.reverse()
	return out


## Поставить героя на улицу под витриной дома и дождаться, пока встанет.
func _stand_under(house: VillageHouse) -> void:
	clear_input()
	player.bird_end()
	player.feather_fall = false
	player.inv.selected = empty_slot()
	player.global_position = Vector2(_window_x(house), house.floor_left.y - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.2)


## Поставить героя на уступ высоты y в точке x.
func _put_on(_house: VillageHouse, y: float, x: float) -> void:
	clear_input()
	player.global_position = Vector2(x, y - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	player.set("_ledge_from", -INF)


## Прыжок с «вверх»: клавиша зажата до посадки.
func _hop_up() -> void:
	release(KEY_W)
	await wait(0.1)
	hold(KEY_W)
	await wait(0.25)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	release(KEY_W)
	await wait(0.1)


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
