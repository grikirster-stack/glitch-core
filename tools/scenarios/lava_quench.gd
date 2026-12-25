extends ScenarioBase
## Вода и лава (#1035; docs/adr/0001-core-loop.md, § 4.11): вода, остудившая лаву, уходит
## паром — одним ведром море не замостить.
##  * навёл полным ведром на саму лаву — ведро достаёт: вода льётся на лаву сверху;
##  * ПКМ: ведро пустое, лава застыла, герою раз сказано, что случилось;
##  * ведро — ровно четыре клетки камня в ряд (World.FLUID_MAX / Balance.LAVA_QUENCH_WATER),
##    вода ушла вся: вылито = ушло паром + осталось;
##  * каждая застывшая клетка шипела (#1031);
##  * обратно ведро не набрать; ещё три ведра — ещё двенадцать клеток, и воды в зале нет:
##    моста без конца одной и той же водой больше нет;
##  * лавы меньше, чем хватило бы воды, — лишняя вода остаётся;
##  * пруд за каменной стенкой от лавы не убывает; у ряда воды над лавой счёт тот же;
##  * настоящее море Адского края: ведро с берега — четыре клетки, герой шагами выходит на
##    камень и не обжигается.

## Море лавы: столько клеток в ширину, две в глубину; левый берег — в шести клетках от края зала.
const SEA: int = 26
const SHORE: int = 6

var _row: int = 0
var _x0: int = 0
## Сколько воды ушло паром до сценария (счётчик мира общий).
var _boiled0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	Game.fish_in_scenario = false
	# Первая подсказка про лаву говорится раз за игру: герой сценариев общий.
	player.remove_meta("quench_taught")
	await wait(0.3)
	# Зал в глубине, замурованный в камень: своя лава и вода мира в него не затекут.
	_x0 = World.W / 2 + 60
	_row = World.surface[_x0] + 30
	var x1: int = _x0 + SHORE + SEA + SHORE
	var wild: int = _count(IDs.T.LAVA, _x0 - 10, _row - 12, x1 + 10, _row + 10) + _count(IDs.T.WATER, _x0 - 10, _row - 12, x1 + 10, _row + 10)
	ok("у зала своей лавы и воды мира нет", wild == 0, "клеток %d" % wild)
	for x in range(_x0 - 6, x1 + 7):
		for y in range(_row - 9, _row + 6):
			World.set_tile(x, y, IDs.T.STONE)
	for x in range(_x0, x1 + 1):
		for y in range(_row - 5, _row):
			World.set_tile(x, y, IDs.T.AIR)
	for x in range(_sea_x(0), _sea_x(SEA)):
		for y in [_row, _row + 1]:
			World.set_tile(x, y, IDs.T.LAVA)
	stand_at_cell(Vector2i(_sea_x(0) - 2, _row - 1))
	player.camera.reset_smoothing()
	await wait(0.4)
	_boiled0 = World.water_boiled
	await _first_bucket()
	await _no_endless_bridge()
	await _far_pond()
	await _row_of_water()
	aim(player.global_position + Vector2(0.0, -60.0))
	await _hell_sea()
	clear_input()
	finish()


## Колонка k-й клетки моря (0 — у левого берега).
func _sea_x(k: int) -> int:
	return _x0 + SHORE + k


## Сколько клеток тайла id в прямоугольнике мира (границы включены).
func _count(id: int, xa: int, ya: int, xb: int, yb: int) -> int:
	var n: int = 0
	for x in range(xa, xb + 1):
		for y in range(ya, yb + 1):
			if World.get_tile(x, y) == id:
				n += 1
	return n


## Сколько клеток моря уже камень.
func _stone() -> int:
	return _count(IDs.T.STONE, _sea_x(0), _row, _sea_x(SEA) - 1, _row + 1)


## Сколько порций воды во всём зале.
func _water() -> int:
	var n: int = 0
	for x in range(_x0 - 5, _x0 + SHORE + SEA + SHORE + 6):
		for y in range(_row - 8, _row + 5):
			n += World.fluid_level(Vector2i(x, y))
	return n


## Первая слева клетка лавы в верхнем ряду моря; (−1, −1) — лавы не осталось.
func _first_lava() -> Vector2i:
	for k in SEA:
		if World.get_tile(_sea_x(k), _row) == IDs.T.LAVA:
			return Vector2i(_sea_x(k), _row)
	return Vector2i(-1, -1)


func _give(id: int, n: int) -> void:
	player.inv.remove_id(id, player.inv.count_of(id))
	if n <= 0:
		return
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(id, n)
	player.inv.selected = slot


# ------------------------------------------------------------------ ПЕРВОЕ ВЕДРО

func _first_bucket() -> void:
	_give(IDs.I.BUCKET, 0)
	_give(IDs.I.BUCKET_WATER, 4)
	var lava: Vector2i = Vector2i(_sea_x(1), _row)
	ok("полное ведро достаёт до самой лавы: вода польётся на неё сверху", player.can_bucket_at(lava)
			and player._pour_cell(lava) == lava + Vector2i(0, -1), str(player._pour_cell(lava)))
	ok("навёл в глубину лавы — вода польётся на её верх; в камень под лавой — некуда",
			player._pour_cell(lava + Vector2i(0, 1)) == lava + Vector2i(0, -1) and player._pour_cell(lava + Vector2i(0, 2)).x < 0,
			"%s, %s" % [str(player._pour_cell(lava + Vector2i(0, 1))), str(player._pour_cell(lava + Vector2i(0, 2)))])
	# Пустым ведром лаву не зачерпнуть — игра говорит почему и что с лавой делает вода.
	_give(IDs.I.BUCKET, 1)
	player._use_bucket(lava, IDs.I.BUCKET)
	ok("пустым ведром по лаве: не зачерпнуть, и сказано, что её остужает вода", player.inv.count_of(IDs.I.BUCKET) == 1
			and player.inv.count_of(IDs.I.BUCKET_WATER) == 4 and note_has("Лаву ведром не зачерпнуть")
			and World.get_tile_v(lava) == IDs.T.LAVA, "пустых %d, с водой %d" % [player.inv.count_of(IDs.I.BUCKET),
			player.inv.count_of(IDs.I.BUCKET_WATER)])
	_give(IDs.I.BUCKET, 0)
	_give(IDs.I.BUCKET_WATER, 4)
	aim(World.cell_to_world(lava))
	await wait(0.3)
	ok("подсказка с полным ведром над лавой — вылить", String(UI.hud.hint_text) == HUD.HINT_BUCKET_POUR, "«%s»" % UI.hud.hint_text)
	var hisses: int = World.lava_hisses
	var boiled: int = World.water_boiled
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.2)
	release_mouse(MOUSE_BUTTON_RIGHT)
	ok("ПКМ по лаве полным ведром: ведро пустое, герою сказано про пар", player.inv.count_of(IDs.I.BUCKET_WATER) == 3
			and player.inv.count_of(IDs.I.BUCKET) == 1 and note_has("уходит паром"),
			"вёдер воды %d, пустых %d" % [player.inv.count_of(IDs.I.BUCKET_WATER), player.inv.count_of(IDs.I.BUCKET)])
	var stone_now: int = _stone()
	await wait(2.0)
	var stone: int = _stone()
	var gone: int = World.water_boiled - boiled
	var most: int = World.FLUID_MAX / Balance.LAVA_QUENCH_WATER
	print("  [вода и лава] ведро: камня %d, паром ушло %d порций из %d, осталось %d" % [stone, gone, World.FLUID_MAX, _water()])
	ok("лава ответила сразу: ведро — ровно %d клетки камня, и больше не прибавилось" % most, stone_now == most and stone == most
			and most == 4, "сразу %d, потом %d" % [stone_now, stone])
	var in_row: bool = true
	for k in most:
		if World.get_tile(_sea_x(k), _row) != IDs.T.STONE:
			in_row = false
	ok("камень лёг в ряд по верху моря — по нему можно идти; лава под ним цела", in_row
			and _count(IDs.T.LAVA, _sea_x(0), _row + 1, _sea_x(most) - 1, _row + 1) == most)
	ok("вода ушла паром вся: вылито = ушло паром + осталось", gone == World.FLUID_MAX and _water() == 0, "%d + %d" % [gone, _water()])
	ok("каждая застывшая клетка шипела", World.lava_hisses == hisses + stone, "шипений %d, клеток %d" % [World.lava_hisses - hisses, stone])
	# Обратно ведро не набрать: воды не осталось. Пустым ведром по тому же месту — отказ.
	player.inv.selected = slot_of(IDs.I.BUCKET)
	player._use_bucket(lava + Vector2i(0, -1), IDs.I.BUCKET)
	ok("обратно ведро не набрать", player.inv.count_of(IDs.I.BUCKET_WATER) == 3 and player.inv.count_of(IDs.I.BUCKET) == 1
			and note_has("черпают воду"))


# ------------------------------------------------------------------ МОСТА БЕЗ КОНЦА НЕТ

## Ещё три ведра, каждое — на первую клетку лавы у края моста. Прежде вода оставалась целой:
## одно ведро черпали обратно и лили дальше (замер из задачи: 4 + 3 + 3 + 3 клетки одной водой).
func _no_endless_bridge() -> void:
	var boiled: int = World.water_boiled
	var water0: int = _water()
	var stone0: int = _stone()
	var poured: int = 0
	for k in 3:
		var lava: Vector2i = _first_lava()
		if lava.x < 0:
			break
		stand_at_cell(Vector2i(lava.x - 2, _row - 1))
		player.inv.selected = slot_of(IDs.I.BUCKET_WATER)
		player._use_bucket(lava, IDs.I.BUCKET_WATER)
		poured += World.FLUID_MAX
		await wait(1.0)
	var gone: int = World.water_boiled - boiled
	var stone: int = _stone() - stone0
	print("  [вода и лава] ещё три ведра: камня +%d, паром ушло %d из %d, воды в зале %d" % [stone, gone, poured, _water()])
	ok("три ведра вылиты, подсказка про пар второй раз не говорится", poured == 3 * World.FLUID_MAX
			and player.inv.count_of(IDs.I.BUCKET_WATER) == 0 and player.inv.count_of(IDs.I.BUCKET) == 4
			and _notes("уходит паром") == 1, "подсказок %d" % _notes("уходит паром"))
	ok("мост вырос на двенадцать клеток, и вся вода ушла паром", stone == 12 and gone == poured and _water() == water0
			and water0 == 0, "камня +%d, паром %d, в зале %d → %d" % [stone, gone, water0, _water()])
	ok("моста без конца нет: воды в зале не осталось — лить больше нечего", _water() == 0
			and _stone() * Balance.LAVA_QUENCH_WATER == World.water_boiled - _boiled0, "камня %d, паром всего %d" % [_stone(),
			World.water_boiled - _boiled0])
	# Лавы меньше, чем хватило бы воды: ванночка в одну клетку на правом берегу — лишняя вода остаётся.
	var tub: Vector2i = Vector2i(_sea_x(SEA) + 3, _row)
	World.set_tile(tub.x, tub.y, IDs.T.LAVA)
	boiled = World.water_boiled
	World.pour_fluid(tub + Vector2i(0, -1), World.FLUID_MAX)
	await wait(1.0)
	var spare: int = _water()
	ok("лавы на одну клетку — ушло %d порции, остальная вода осталась лужей" % Balance.LAVA_QUENCH_WATER,
			World.get_tile(tub.x, tub.y) == IDs.T.STONE and World.water_boiled - boiled == Balance.LAVA_QUENCH_WATER
			and spare == World.FLUID_MAX - Balance.LAVA_QUENCH_WATER, "паром %d, осталось %d" % [World.water_boiled - boiled, spare])
	# Убираем лужу: дальше счёт воды в зале снова с нуля.
	for x in range(_sea_x(SEA), _sea_x(SEA) + SHORE + 1):
		for y in range(_row - 5, _row):
			World.set_fluid(Vector2i(x, y), 0)


## Сколько строк HUD содержат part.
func _notes(part: String) -> int:
	var n: int = 0
	for note in UI.hud.notes:
		if String(note.get("text", "")).contains(part):
			n += 1
	return n


# ------------------------------------------------------------------ ВОДА В СТОРОНЕ ОТ ЛАВЫ

## Пруд в полу левого берега: между ним и морем — камень. Вода теряется только у лавы.
func _far_pond() -> void:
	var boiled: int = World.water_boiled
	for x in range(_x0 + 1, _x0 + 4):
		World.set_tile(x, _row, IDs.T.AIR)
		World.set_fluid(Vector2i(x, _row), World.FLUID_MAX)
	var pond0: int = _pond()
	await wait(2.0)
	ok("пруд за каменной стенкой от лавы не убывает", pond0 == 3 * World.FLUID_MAX and _pond() == pond0
			and World.water_boiled == boiled, "порций %d → %d" % [pond0, _pond()])


func _pond() -> int:
	var n: int = 0
	for x in range(_x0 + 1, _x0 + 4):
		n += World.fluid_level(Vector2i(x, _row))
	return n


# ------------------------------------------------------------------ РЯД ВОДЫ НАД ЛАВОЙ

## Пять клеток воды разом над нетронутой лавой у правого берега: счёт тот же.
func _row_of_water() -> void:
	var boiled: int = World.water_boiled
	var water0: int = _water()
	var stone0: int = _stone()
	var hisses: int = World.lava_hisses
	var poured: int = 0
	for k in range(SEA - 7, SEA - 2):
		World.set_fluid(Vector2i(_sea_x(k), _row - 1), World.FLUID_MAX)
		poured += World.FLUID_MAX
	await wait(6.0)
	var gone: int = World.water_boiled - boiled
	var stone: int = _stone() - stone0
	print("  [вода и лава] пять клеток воды: камня +%d, паром ушло %d из %d" % [stone, gone, poured])
	ok("ряд воды над лавой: застыло не меньше пяти клеток, и каждая шипела", stone >= 5 and World.lava_hisses == hisses + stone,
			"камня +%d, шипений %d" % [stone, World.lava_hisses - hisses])
	ok("и тут вода считается: вылито = ушло паром + прибавилось, клеток не больше, чем ушло воды",
			gone + (_water() - water0) == poured and stone * Balance.LAVA_QUENCH_WATER <= gone,
			"паром %d, в зале %d → %d" % [gone, water0, _water()])


# ------------------------------------------------------------------ МОРЕ АДСКОГО КРАЯ

## Мир Адского края: ближайшее к лагерю лавовое море, герой на его берегу с одним ведром.
## Проверка не в каменном зале, а на настоящем берегу: вода не должна убежать на берег.
func _hell_sea() -> void:
	var home: int = World.world_seed
	var force0: int = World.village_force
	World.village_force = -1
	# Мир Адского края этого сида; у лагеря моря нет (сид 7331: только лужи лавы в две
	# клетки) — край сида кампании, там море у берега есть.
	var edge: int = -1
	var dir: int = 0
	var camp: int = -1
	var hell: int = -1
	for sd in [Biomes.world_seed(home, Biomes.HELL), Biomes.world_seed(Campaign.SEED, Biomes.HELL)]:
		if edge >= 0 or int(sd) == hell:
			continue
		hell = int(sd)
		make_biome(Biomes.HELL, hell)
		await wait(0.3)
		camp = World.world_to_cell(World.spawn_point).x
		var found: Vector2i = _sea_edge(camp)
		edge = found.x
		dir = found.y
	ok("в Адском краю есть лавовое море с пологим берегом", edge >= 0, "x=%d, лагерь x=%d, мир %d" % [edge, camp, hell])
	if edge >= 0:
		var sea: Vector2i = Vector2i(edge, _top_lava(edge))
		var shore: Vector2i = Vector2i(edge - dir, _ground(edge - dir) - 1)
		stand_at_cell(shore)
		player.camera.reset_smoothing()
		await wait(0.4)
		var lava0: int = _count(IDs.T.LAVA, edge - 8, sea.y - 2, edge + 8, sea.y + 8)
		var boiled: int = World.water_boiled
		var hot: int = _notes("Горячо")
		_give(IDs.I.BUCKET, 0)
		_give(IDs.I.BUCKET_WATER, 1)
		player._use_bucket(sea, IDs.I.BUCKET_WATER)
		await wait(1.0)
		var cooled: int = lava0 - _count(IDs.T.LAVA, edge - 8, sea.y - 2, edge + 8, sea.y + 8)
		var wet: int = 0
		for x in range(edge - 8, edge + 9):
			for y in range(sea.y - 6, sea.y + 1):
				wet += World.fluid_level(Vector2i(x, y))
		print("  [вода и лава] Адский край: море у x=%d, берег %s, застыло %d, паром %d, воды осталось %d" % [edge, str(shore),
				cooled, World.water_boiled - boiled, wet])
		ok("настоящее море: ведро с берега — четыре клетки камня, вода ушла вся, на берег не убежала", cooled == 4
				and World.water_boiled - boiled == World.FLUID_MAX and wet == 0 and World.get_tile_v(sea) == IDs.T.STONE
				and player.inv.count_of(IDs.I.BUCKET) == 1, "застыло %d, воды %d" % [cooled, wet])
		# Шагами — на застывший камень: лава рядом, но котик на камне и не горит.
		player.invuln = 0.0
		player.hp = player.max_hp()
		hold(KEY_D if dir > 0 else KEY_A)
		var on_stone: bool = await wait_until(func() -> bool: return World.world_to_cell(player.global_position).x == edge, 3.0)
		release_all()
		await wait(0.5)
		var under: Vector2i = World.world_to_cell(player.global_position + Vector2(0.0, Player.SIZE.y * 0.5 + 4.0))
		ok("котик шагами вышел на застывший камень и не обжёгся", on_stone and World.get_tile_v(under) == IDs.T.STONE
				and is_equal_approx(player.hp, player.max_hp()) and _notes("Горячо") == hot,
				"под лапами %s (тайл %d), здоровье %.0f" % [str(under), World.get_tile_v(under), player.hp])
		player.invuln = 1.0e9
	World.village_force = force0
	make_biome(Biomes.MEADOW, home)
	await wait(0.2)


## Ближайший к лагерю край моря с пологим берегом: Vector2i(столбец края, в какую сторону
## от берега море) или (-1, 0). Земля берега не выше трёх клеток над лавой — с обрыва ведро
## до лавы не достаёт. Море, а не лужа (_sea_width): лаву в две клетки ведро застудит всю,
## а остаток воды ляжет лужей (сид 7331). Озеро в кратере вулкана — не море (сид 4242).
func _sea_edge(camp: int) -> Vector2i:
	for d in range(1, World.W):
		for side in [1, -1]:
			var x: int = camp + int(side) * d
			if x < 3 or x > World.W - 4 or _top_lava(x) < 0:
				continue
			if World.volcano != null and absi(x - World.volcano.cx) <= Volcano.HALF:
				continue
			for way in [1, -1]:
				var sx: int = x - int(way)
				var drop: int = _top_lava(x) - _ground(sx)
				if _top_lava(sx) < 0 and drop >= 0 and drop <= 3 and _sea_width(x, int(way)) >= SEA_REAL:
					return Vector2i(x, int(way))
	return Vector2i(-1, 0)


## Сколько столбцов от края моря нужно, чтобы считать его морем (_sea_width).
const SEA_REAL: int = 8


## Сколько столбцов подряд от x в сторону dir сверху лава на том же уровне, что у x
## (не больше SEA_REAL).
func _sea_width(x: int, dir: int) -> int:
	var y: int = _top_lava(x)
	var n: int = 0
	while n < SEA_REAL:
		var cx: int = x + dir * n
		if cx < 0 or cx >= World.W or _top_lava(cx) != y:
			break
		n += 1
	return n


## Верхняя клетка лавы в столбце x, если сверху в нём лава, а не земля; иначе −1.
func _top_lava(x: int) -> int:
	for y in range(2, World.H - 2):
		var t: int = World.get_tile(x, y)
		if t == IDs.T.LAVA:
			return y
		if World.is_solid_cell(Vector2i(x, y)):
			return -1
	return -1


## Верхняя твёрдая клетка столбца x.
func _ground(x: int) -> int:
	for y in range(2, World.H - 2):
		if World.is_solid_cell(Vector2i(x, y)):
			return y
	return World.H - 3
