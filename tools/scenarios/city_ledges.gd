extends ScenarioBase
## Уступы домов Города котиков (docs/adr/0026-city-ledges.md): подоконники, навесы, карнизы,
## балкончики, верх стены, скаты и трубы держат котика — по домам лазят и бегают по крышам.
##  * у каждого городского дома есть подоконник, карнизы и верх стены под крышей; от улицы до
##    крыши каждая ступенька не выше прыжка; у лавки есть навес; у дома с двускатной крышей —
##    скат, у пекарни — подоконник и навес;
##  * прыжок под витриной без «вверх» на подоконник не сажает — ни коротким нажатием, ни долгим;
##  * с «вверх» котик встаёт на подоконник, с него — на карниз, и так до верха стены и выше;
##  * первый раз герою говорят, как лезть выше и как спуститься; плашка подсказывает то же;
##  * «вниз» — на один уступ ниже за нажатие: зажатая клавиша до улицы не роняет;
##  * сошёл с края — уступ ниже ловит сам, и соседний дом тоже;
##  * по скату котик идёт вверх и вниз, не отрываясь, и медленнее, чем по ровному; прыжок на
##    скате сажает на скат; «вниз» роняет сквозь скат на верх стены; с ската — на трубу;
##  * перо ночной птицы погасло над крышей — котик опускается на неё, а не на улицу;
##  * уснул на крыше — на ней и лежит; записался на крыше — на ней и загрузился;
##  * мячик ложится на уступ сверху, снизу сквозь него пролетает, с крутого ската скатывается;
##  * на башне ратуши блестит секретик: с крыши до него не допрыгнуть, перо погасло над
##    башней — котик на ней, +2 рыбки раз на мир, блеск гаснет;
##  * горожане на балкончиках и котята в окнах (#1010): в каждом городе есть; горожанин стоит на
##    плите своего балкончика и гуляет только по ней; снизу с ним не здороваются, залез к нему —
##    здоровается сверху; за мячиком на улицу не прыгает; ночью — дома; котёнок — в окне
##    верхнего этажа без балкончика; тот же сид — те же.

const HOMES: Array = [31337, 4242, 12345]

var _seed0: int = 0
## Высота прыжка котика с места, px (замер _jump_height).
var _apex: float = 49.2


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	await wait(0.3)
	for home in HOMES:
		make_biome(Biomes.CITY, Biomes.world_seed(int(home), Biomes.CITY))
		await wait(0.1)
		_shape("дом %d" % int(home))
		_balcony_folk("дом %d" % int(home))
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
		await _slopes()
		await _feather(house)
		await _sleep_and_save()
		await _ball(house)
		await _spire()
	await _balcony_hello()
	clear_input()
	make_biome(Biomes.MEADOW, _seed0)
	await wait(0.2)
	finish()


# ------------------------------------------------------------------ ЧТО ЕСТЬ У ДОМОВ

func _shape(tag: String) -> void:
	var town: Array = _town()
	var bare: Array = []
	var steep: Array = []
	var shops: int = 0
	var no_awning: int = 0
	var pitched: int = 0
	var no_slope: int = 0
	for h in town:
		var house: VillageHouse = h
		var street: float = house.floor_left.y
		var sill: float = street - 24.0
		var tops: Array = []
		for p in house.parts:
			if not bool(p.get("tower", false)):
				tops.append(street - float(int(p["r1"])) * VillageHouse.C - VillageHouse.LEDGE_RISE)
		if not _has_flat(house, sill) or tops.is_empty():
			bare.append(int(house.floor_left.x))
		for y in tops:
			if not _has_flat(house, float(y)):
				bare.append(int(house.floor_left.x))
		# Лестница уступов: улица → подоконник → карнизы → верх стены; башня ратуши — не в счёт.
		var steps: Array = [street, sill] + tops
		steps.sort()
		steps.reverse()
		for k in range(1, steps.size()):
			if float(steps[k - 1]) - float(steps[k]) > Player.LEDGE_REACH:
				steep.append("%d: %.0f" % [int(house.floor_left.x), float(steps[k - 1]) - float(steps[k])])
		if house.deco.has("shop"):
			shops += 1
			if not _has_flat(house, street - 60.0):
				no_awning += 1
		if house.landmark == "" and String(_top(house)["roof"]) in ["gable", "steep", "shed_l", "shed_r"]:
			pitched += 1
			if _slope_of(house).is_empty():
				no_slope += 1
	ok("%s: у каждого городского дома есть подоконник, карнизы и верх стены" % tag, bare.is_empty() and town.size() >= 10,
			"домов %d, без уступов %s" % [town.size(), str(bare)])
	ok("%s: от улицы до крыши каждая ступенька не выше прыжка котика" % tag, steep.is_empty(), str(steep))
	ok("%s: у каждой лавки есть навес-уступ" % tag, shops >= 4 and no_awning == 0, "лавок %d, без навеса %d" % [shops, no_awning])
	ok("%s: у каждого дома со скатной крышей скат — уступ" % tag, pitched >= 3 and no_slope == 0,
			"со скатом %d, без уступа %d" % [pitched, no_slope])
	var bakery: VillageHouse = null
	for h in World.village_houses:
		if (h as VillageHouse).owner_index() == VillageHouse.BAKERY:
			bakery = h
	ok("%s: у пекарни есть подоконник и навес над ним" % tag, bakery != null and _has_flat(bakery, bakery.floor_left.y - 24.0)
			and _has_flat(bakery, bakery.floor_left.y - 60.0))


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
	_apex = y0 - top
	# Этаж дома — 48 px: прыжка едва хватает, запас даёт подтягивание (World.LEDGE_MANTLE).
	ok("прыжок котика — около 49 px; с подтягиванием до карниза выше — запас не меньше 5 px",
			_apex > 48.0 and _apex < 51.0 and _apex + World.LEDGE_MANTLE - 48.0 >= 5.0 and Player.LEDGE_REACH <= _apex + 1.0,
			"%.1f px" % _apex)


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
	# Прыжок за прыжком, пока есть куда: каждый сажает на верхний уступ, до которого котик достаёт.
	var levels: Array = _levels(house)
	var reached: Array = []
	var missed: Array = []
	var guard: int = 0
	while guard < 10:
		guard += 1
		var before: float = _feet()
		var want: float = _hop_target(player.global_position.x, before)
		await _hop_up()
		if want < INF and absf(_feet() - want) > 0.75:
			missed.append("с %.1f на %.1f, а не на %.1f" % [before, _feet(), want])
		if _feet() > before - 1.0:
			break
		reached.append(snappedf(_feet(), 0.1))
	var cornices: int = 0
	for y in levels:
		if reached.has(snappedf(float(y), 0.1)):
			cornices += 1
	var roof: float = float(levels[levels.size() - 1])
	ok("с подоконника — на карниз, с карниза на карниз — до верха стены под крышей", cornices >= levels.size() - 1
			and _feet() <= roof + 0.5 and player.on_ledge, "%s из %s" % [str(reached), str(levels)])
	ok("каждый прыжок с «вверх» сажает на верхний уступ, до которого котик достаёт", missed.is_empty(), str(missed))
	ok("второй раз про уступ не говорят", not note_has("Котик на уступе"), _notes())
	# Выше прыгать некуда: котик возвращается на то же место.
	var high: float = _feet()
	await _hop_up()
	ok("выше некуда: прыжок с «вверх» возвращает на то же место", absf(_feet() - high) < 0.5 and player.on_ledge)
	hold(KEY_SPACE)
	await wait(0.05)
	release(KEY_SPACE)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	ok("обычный прыжок с крыши вверх возвращает на неё и без «вверх»", absf(_feet() - high) < 0.5 and player.on_ledge)


# ------------------------------------------------------------------ ВНИЗ ПО ОДНОМУ

func _drop(house: VillageHouse) -> void:
	var levels: Array = _levels(house)
	var roof: float = float(levels[levels.size() - 1])
	var below: float = float(levels[levels.size() - 2])
	_put_on(roof, _window_x(house))
	await wait(0.3)
	ok("котик на верху стены под крышей", absf(_feet() - roof) < 0.5 and player.on_ledge and not player.on_slope)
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
	# Встать на верх стены у правого края и пойти вправо, на соседа.
	_put_on(roof, house.floor_left.x + house.wall_w() - 20.0)
	await wait(0.3)
	ok("котик стоит на верху стены у соседа", absf(_feet() - roof) < 0.5 and player.on_ledge and player.ledge_house == house)
	hold(KEY_D)
	var across: bool = await wait_until(func() -> bool:
		return player.global_position.x > next.floor_left.x + 24.0 and player.on_ground, 4.0)
	release(KEY_D)
	await wait(0.2)
	ok("сошёл с края на соседний дом — встал на его уступ, не на улицу", across and player.on_ledge
			and player.ledge_house == next and _feet() < next.floor_left.y - 20.0,
			"ступни %.1f, крыша %.1f, улица %.1f" % [_feet(), roof, next.floor_left.y])


# ------------------------------------------------------------------ ПО СКАТУ

func _slopes() -> void:
	var house: VillageHouse = _pick_pitched()
	ok("в городе есть дом с двускатной крышей — по ней и ходим", house != null)
	if house == null:
		return
	var line: PackedVector2Array = _slope_of(house)
	var eave: Vector2 = line[0]
	var ridge: Vector2 = line[1]
	var k: float = (eave.y - ridge.y) / (ridge.x - eave.x)
	var levels: Array = _levels(house)
	var roof: float = float(levels[levels.size() - 1])
	# С верха стены у левого края: прыжок с «вверх» — и котик на скате.
	_put_on(roof, house.floor_left.x + float(int(_top(house)["c0"])) * VillageHouse.C + 12.0)
	await wait(0.3)
	await _hop_up()
	ok("с верха стены прыжок с «вверх» сажает на скат", player.on_slope and player.on_ledge
			and absf(_feet() - VillageHouse.line_y(line, player.global_position.x)) < 0.75,
			"ступни %.1f, скат %.1f" % [_feet(), VillageHouse.line_y(line, player.global_position.x)])
	# Вверх по скату до конька: котик всё время «на земле» и идёт медленнее, чем по ровному.
	var flat_speed: float = Player.SPEED * player.fatigue_work_k() * Skills.run_k(player.skills)
	var air: int = 0
	var off: float = 0.0
	var frames: int = 0
	var fastest: float = 0.0
	hold(KEY_D)
	while player.global_position.x < ridge.x - 3.0 and frames < 900:
		await get_tree().physics_frame
		frames += 1
		if not player.on_ground or not player.on_slope:
			air += 1
		off = maxf(off, absf(_feet() - VillageHouse.line_y(line, player.global_position.x)))
		fastest = maxf(fastest, absf(player.vel.x))
	release(KEY_D)
	await wait(0.3)
	ok("вверх по скату до конька котик идёт, не отрываясь от крыши", air == 0 and off < 0.75 and frames < 900
			and player.global_position.x >= ridge.x - 3.0, "кадров в воздухе %d из %d, отрыв %.2f px" % [air, frames, off])
	var want_speed: float = flat_speed / sqrt(1.0 + k * k)
	ok("на скате скорость — вдоль ската: по горизонтали котик идёт медленнее", fastest > want_speed * 0.9
			and fastest < want_speed * 1.06 and want_speed < flat_speed * 0.9,
			"быстрее всего %.0f px/с, по расчёту %.0f, по ровному %.0f, уклон %.2f" % [fastest, want_speed, flat_speed, k])
	ok("котик у конька: выше на этой крыше только труба", absf(_feet() - ridge.y) < 3.0 * maxf(1.0, k) + 1.0 and player.on_slope,
			"ступни %.1f, конёк %.1f" % [_feet(), ridge.y])
	# Через конёк — вниз по другому скату: тоже не отрываясь.
	air = 0
	frames = 0
	hold(KEY_D)
	while player.global_position.x < ridge.x + 14.0 and frames < 300:
		await get_tree().physics_frame
		frames += 1
		if not player.on_ground or not player.on_slope:
			air += 1
	release(KEY_D)
	await wait(0.3)
	ok("через конёк и вниз по другому скату — тоже не отрываясь", air == 0 and player.global_position.x >= ridge.x + 14.0
			and _feet() > ridge.y + 4.0, "кадров в воздухе %d из %d" % [air, frames])
	# Прыжок пробелом на ходу вверх по скату, от самого свеса: котик садится на крышу выше
	# места, откуда прыгнул, а не проваливается сквозь неё.
	_put_on(VillageHouse.line_y(line, eave.x + 10.0), eave.x + 10.0)
	await wait(0.3)
	var from_y: float = _feet()
	hold_all([KEY_D, KEY_SPACE])
	await wait(0.12)
	release_all()   # короткий шаг в прыжке: с разбега котик перелетел бы узкую крышу целиком
	await wait(0.2)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.2)
	ok("прыжок без «вверх» вверх по скату сажает на скат выше, а не сквозь него", player.on_slope
			and player.ledge_house == house and _feet() < from_y - 4.0 and player.global_position.x < ridge.x,
			"ступни %.1f, прыгнул с %.1f, верх стены %.1f" % [_feet(), from_y, roof])
	# Труба: с ската под ней — прыжок с «вверх».
	if not house.chimney.is_empty():
		var cx: float = house.floor_left.x + float(house.chimney["x"]) + float(house.chimney["w"]) * 0.5
		var cap: float = house.floor_left.y + float(house.chimney["top"]) - 5.0
		_put_on(VillageHouse.line_y(line, cx), cx)
		await wait(0.3)
		var want: float = _hop_target(cx, _feet())
		await _hop_up()
		ok("с ската под трубой прыжок с «вверх» сажает на трубу", absf(_feet() - cap) < 0.5 and player.on_ledge
				and not player.on_slope and (want == INF or absf(want - cap) < 0.5), "ступни %.1f, труба %.1f" % [_feet(), cap])
		_put_on(VillageHouse.line_y(line, ridge.x - 20.0), ridge.x - 20.0)
		await wait(0.3)
	# «Вниз» на скате: сквозь него — на верх стены под крышей.
	ok("котик стоит на скате", player.on_slope and player.on_ground)
	var drops0: int = player.ledge_drops
	hold(KEY_S)
	await wait(0.1)
	release(KEY_S)
	await wait(0.2)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.2)
	ok("«вниз» на скате: котик проходит сквозь скат и встаёт на верх стены под ним", absf(_feet() - roof) < 0.5
			and player.on_ledge and not player.on_slope and player.ledge_drops == drops0 + 1,
			"ступни %.1f, верх стены %.1f" % [_feet(), roof])


# ------------------------------------------------------------------ ПЕРО НАД КРЫШЕЙ

func _feather(house: VillageHouse) -> void:
	var mid: float = house.floor_left.x + house.wall_w() * 0.5
	var top: float = World.ledge_below(-INF, mid, _half())
	player.global_position = Vector2(mid, house.floor_left.y - 11.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	player.bird_begin()
	player.global_position = Vector2(mid, top - 60.0)
	player.vel = Vector2.ZERO
	await wait(0.2)
	player.bird_t = 0.05
	await wait_until(func() -> bool: return not player.is_bird(), 1.0)
	var landed: bool = await wait_until(func() -> bool: return player.on_ground, 6.0)
	ok("перо погасло над крышей — котик опустился на неё, а не на улицу", landed and player.on_ledge
			and absf(_feet() - top) < 0.75 and top < house.floor_left.y - 60.0, "ступни %.1f, крыша %.1f" % [_feet(), top])


# ------------------------------------------------------------------ СОН И СОХРАНЕНИЕ

func _sleep_and_save() -> void:
	var roof: float = _feet()
	ok("котик на крыше", player.on_ledge and player.on_ground)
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
	# Ровный уступ (подоконник, карниз, верх стены) шире мячика и крутой скат крыши.
	var flat: PackedVector2Array = PackedVector2Array()
	var steep: PackedVector2Array = PackedVector2Array()
	for h in World.village_houses:
		if not is_instance_valid(h):
			continue
		for l in (h as VillageHouse).ledges():
			var line: PackedVector2Array = l
			var w: float = line[line.size() - 1].x - line[0].x
			if not World.ledge_sloped(line) and w >= 28.0 and (flat.is_empty() or line[0].y < flat[0].y):
				flat = line
			elif World.ledge_sloped(line) and line.size() == 3 and steep.is_empty() \
					and absf(VillageHouse.line_dy(line, line[0].x + 2.0)) >= 0.6:
				steep = line
	if flat.is_empty() or steep.is_empty():
		ok("в городе есть ровный уступ и крутой скат", false, "ровный %d, скат %d" % [flat.size(), steep.size()])
		return
	# Ровный уступ ловит мячик сверху: лёг и уснул на нём.
	var mid: float = (flat[0].x + flat[flat.size() - 1].x) * 0.5
	var ball: ToyBall = _drop_ball(Vector2(mid, flat[0].y - 40.0), Vector2.ZERO)
	var lay: bool = await wait_until(func() -> bool: return ball.grounded and ball._still >= ToyBall.SLEEP_AFTER, 6.0)
	await wait(1.0)
	ok("мячик упал на уступ дома — лёг на него, а не на улицу, и уснул", lay and ball.on_ledge
			and absf(ball.global_position.y + ToyBall.RADIUS - flat[0].y) < 1.0,
			"низ мячика %.1f, уступ %.1f" % [ball.global_position.y + ToyBall.RADIUS, flat[0].y])
	# Снизу сквозь уступ мячик пролетает, а падая обратно — ложится на него.
	ball.queue_free()
	ball = _drop_ball(Vector2(mid, flat[0].y + 12.0), Vector2(0.0, -260.0))
	var above: bool = await wait_until(func() -> bool: return ball.global_position.y + ToyBall.RADIUS < flat[0].y - 4.0, 2.0)
	var back: bool = await wait_until(func() -> bool: return ball.grounded and ball.on_ledge, 4.0)
	ok("снизу сквозь уступ мячик пролетает, а падая обратно — ложится на него", above and back
			and absf(ball.global_position.y + ToyBall.RADIUS - flat[0].y) < 1.0, "низ %.1f" % (ball.global_position.y + ToyBall.RADIUS))
	ball.queue_free()
	# Крутой скат: мячик катится туда, куда скат опускается, и падает с края.
	var x0: float = steep[1].x + (steep[0].x - steep[1].x) * 0.3
	var down: int = 1 if VillageHouse.line_dy(steep, x0) > 0.0 else -1
	var top_y: float = VillageHouse.line_y(steep, x0)
	ball = _drop_ball(Vector2(x0, top_y - 20.0), Vector2.ZERO)
	var rolled: bool = await wait_until(func() -> bool: return ball.on_ledge and ball.grounded, 3.0)
	var start_x: float = ball.global_position.x
	var gone: bool = await wait_until(func() -> bool:
		return (ball.global_position.x - start_x) * float(down) > 12.0 and not ball.on_ledge, 4.0)
	var low: bool = await wait_until(func() -> bool: return ball.grounded, 6.0)
	ok("с крутого ската мячик скатывается вниз и падает с края", rolled and gone and low
			and ball.global_position.y > top_y, "x %.1f → %.1f, y %.1f (скат %.1f)" % [start_x, ball.global_position.x,
			ball.global_position.y, top_y])
	ball.queue_free()


## Мячик в точке at со скоростью v — в мире.
func _drop_ball(at: Vector2, v: Vector2) -> ToyBall:
	var ball: ToyBall = ToyBall.create(at, v)
	World.add_world_node(ball)
	ball.global_position = at
	return ball


# ------------------------------------------------------------------ СЕКРЕТИК НА БАШНЕ

func _spire() -> void:
	var hall: VillageHouse = World.town_hall
	var top: Vector3 = hall.tower_ledge() if hall != null else Vector3(INF, 0.0, 0.0)
	var roof: float = INF
	if hall != null:
		var levels: Array = _levels(hall)
		roof = float(levels[levels.size() - 1])
	ok("у ратуши есть карниз башни, и на нём блестит секретик", hall != null and top.x < INF and hall.spire_shines()
			and _has_flat(hall, top.x))
	ok("с крыши ратуши до карниза башни не допрыгнуть: выше прыжка с подтягиванием",
			roof - top.x > Player.LEDGE_REACH + World.LEDGE_MANTLE + 16.0, "%.0f px" % (roof - top.x))
	if hall == null or top.x == INF:
		return
	Game.fish_in_scenario = true
	var fish0: int = Profile.read_fish()
	var mid: float = (top.y + top.z) * 0.5
	var spire: float = World.ledge_below(-INF, mid, _half())
	UI.hud.clear_notes()
	clear_input()
	player.bird_begin()
	player.global_position = Vector2(mid, spire - 70.0)
	player.vel = Vector2.ZERO
	await wait(0.2)
	player.bird_t = 0.05
	await wait_until(func() -> bool: return not player.is_bird(), 1.0)
	var landed: bool = await wait_until(func() -> bool: return player.on_ground, 6.0)
	await wait(0.2)
	ok("перо погасло над башней — котик на её шпиле", landed and player.on_ledge and absf(_feet() - spire) < 0.75
			and spire < top.x - 20.0 and player.ledge_house == hall, "ступни %.1f, шпиль %.1f, карниз %.1f" % [_feet(), spire, top.x])
	ok("секретик башни: +2 рыбки, строка герою, блеск погас", Profile.read_fish() == fish0 + Player.SPIRE_FISH
			and note_has("Секретик! На башне ратуши") and Profile.read_flag("secrets", VillageHouse.spire_key())
			and not hall.spire_shines(), "%d → %d | %s" % [fish0, Profile.read_fish(), _notes()])
	# «Вниз» на шпиле — на карниз башни; второй раз рыбок нет.
	UI.hud.clear_notes()
	hold(KEY_S)
	await wait(0.1)
	release(KEY_S)
	await wait(0.2)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.2)
	ok("«вниз» на шпиле — котик на карнизе башни; второй раз рыбок нет", player.on_ledge and absf(_feet() - top.x) < 0.5
			and Profile.read_fish() == fish0 + Player.SPIRE_FISH and not note_has("Секретик"),
			"ступни %.1f, карниз %.1f | %s" % [_feet(), top.x, _notes()])
	Game.fish_in_scenario = false


# ------------------------------------------------------------------ ЖИТЕЛИ НА БАЛКОНАХ (#1010)

## Горожане на балкончиках: [CityCat].
func _balcony_cats() -> Array:
	var out: Array = []
	for n in World.village_decor:
		if is_instance_valid(n) and n is CityCat and (n as CityCat).on_balcony_now():
			out.append(n)
	return out


## Что стоит на балкончиках и в окнах: горожане на плитах своих балкончиков, котята — в окнах
## верхних этажей без перил.
func _balcony_folk(tag: String) -> void:
	var cats: Array = _balcony_cats()
	var bad: Array = []
	for c in cats:
		var cat: CityCat = c
		var deck: Rect2 = cat.balcony
		var mine: bool = false
		for h in _town():
			for b in (h as VillageHouse).deco.get("balconies", []):
				mine = mine or Rect2((h as VillageHouse).floor_left + (b as Rect2).position, (b as Rect2).size) == deck
		var feet: float = cat.global_position.y + 11.0
		if not mine or absf(feet - (deck.end.y - 3.0)) > 0.01 or cat.walk_from < deck.position.x + 6.0 \
				or cat.walk_to > deck.end.x - 6.0 or cat.global_position.x < cat.walk_from - 0.5 \
				or cat.global_position.x > cat.walk_to + 0.5:
			bad.append("%s: ступни %.1f, плита %.1f, ходит %.0f…%.0f" % [str(cat.global_position), feet, deck.end.y - 3.0,
					cat.walk_from, cat.walk_to])
	var kittens: int = 0
	for h in _town():
		var house: VillageHouse = h
		if not house.deco.has("sill_kitten"):
			continue
		kittens += 1
		var spec: Array = house.deco["sill_kitten"]
		var w: Array = house.windows[int(spec[0])]
		var glass: Rect2 = Rect2(w[0], Vector2(float(w[2]), float(w[2])))
		var railed: bool = false
		for b in house.deco.get("balconies", []):
			railed = railed or (b as Rect2).intersects(glass)
		if String(w[1]) != "sq" or (w[0] as Vector2).y > -float(VillageHouse.FLOOR1_ROWS) * VillageHouse.C or railed \
				or house.landmark != "":
			bad.append("котёнок в окне %s дома %d" % [str(w), int(house.floor_left.x)])
	ok("%s: горожане на балкончиках стоят на своих плитах, котята — в окнах верхних этажей без перил" % tag,
			cats.size() >= 1 and kittens >= 1 and bad.is_empty(),
			"горожан %d, котят %d; %s" % [cats.size(), kittens, "; ".join(bad)])


## Горожанин на балкончике: гуляет по плите, снизу не здоровается, наверху — здоровается; за
## мячиком не прыгает; ночью дома. Тот же сид — те же места.
func _balcony_hello() -> void:
	var cats: Array = _balcony_cats()
	var places: Array = []
	for c in cats:
		places.append((c as CityCat).balcony)
	make_biome(Biomes.CITY, Biomes.world_seed(31337, Biomes.CITY))
	Game.time_of_day = 0.3
	await wait(0.3)
	var again: Array = []
	for c in _balcony_cats():
		again.append((c as CityCat).balcony)
	ok("тот же сид — горожане на тех же балкончиках", not places.is_empty() and places == again, "%d и %d" % [places.size(), again.size()])
	var cat: CityCat = null
	for c in _balcony_cats():
		if cat == null or absf((c as CityCat).global_position.x - float(World.W / 2 * World.TILE)) \
				< absf(cat.global_position.x - float(World.W / 2 * World.TILE)):
			cat = c
	if cat == null:
		return
	var deck: Rect2 = cat.balcony
	# Снизу, с улицы под балкончиком, — не здоровается: далеко.
	UI.hud.clear_notes()
	var below: int = World.surface[clampi(int(deck.get_center().x / float(World.TILE)), 0, World.W - 1)]
	player.global_position = Vector2(deck.get_center().x, float(below * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	cat.say_t = 0.0
	await wait(1.0)
	var quiet: bool = cat.say_t <= 0.0
	# Наверху, на плите рядом с ним, — здоровается сверху.
	var side: float = -1.0 if cat.global_position.x > deck.get_center().x else 1.0
	player.global_position = Vector2(cat.global_position.x + side * 12.0, deck.end.y - 3.0 - 11.0 - 2.0)
	player.vel = Vector2.ZERO
	player._ledge_from = -INF
	var stood: bool = await wait_until(func() -> bool: return player.on_ground and player.on_ledge, 2.0)
	var hello: bool = await wait_until(func() -> bool: return cat.say_t > 0.0, 2.0)
	var said: String = "".join(cat._say_lines)
	var from_list: bool = false
	for line in CityCat.BALCONY_HELLOS:
		from_list = from_list or said.replace(" ", "") == Tr.s(String(line)).replace(" ", "")
	ok("снизу горожанин на балкончике не здоровается, а залез к нему — здоровается сверху", quiet and stood and hello
			and from_list, "снизу молчал %s, стоит %s, «%s»" % [str(quiet), str(stood), said])
	# Гуляет только по плите.
	var xs: Array = []
	for k in 12:
		await wait(0.5)
		xs.append(cat.global_position.x)
	var inside: bool = true
	for x in xs:
		inside = inside and float(x) >= cat.walk_from - 0.5 and float(x) <= cat.walk_to + 0.5
	ok("горожанин гуляет только по своей плите", inside and absf(cat.global_position.y + 11.0 - (deck.end.y - 3.0)) < 0.01,
			str(xs.map(func(x): return int(x))))
	# Мячик на улице под балкончиком — горожанин не прыгает за ним.
	var ball: ToyBall = ToyBall.create(Vector2(deck.get_center().x, float(below * World.TILE) - ToyBall.RADIUS - 1.0), Vector2.ZERO)
	World.add_world_node(ball)
	ball.global_position = Vector2(deck.get_center().x, float(below * World.TILE) - ToyBall.RADIUS - 1.0)
	player.global_position = Vector2(deck.get_center().x + 60.0, float(below * World.TILE) - 11.0)
	player.vel = Vector2.ZERO
	await wait(2.0)
	ok("за мячиком на улице горожанин с балкончика не прыгает", absf(cat.global_position.y + 11.0 - (deck.end.y - 3.0)) < 0.01
			and cat.global_position.x >= cat.walk_from - 0.5 and cat.global_position.x <= cat.walk_to + 0.5)
	ball.queue_free()
	Game.time_of_day = 0.9
	await wait(0.2)
	ok("ночью горожанин с балкончика дома", not cat.visible)
	Game.time_of_day = 0.3
	await wait(0.2)


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _feet() -> float:
	return player.global_position.y + Player.SIZE.y * 0.5


func _half() -> float:
	return Player.SIZE.x * 0.5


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


## Дом для ходьбы по скату: не ратуша, с двускатной или крутой крышей; лучше — с трубой и
## поближе к площади.
func _pick_pitched() -> VillageHouse:
	var best: VillageHouse = null
	var best_d: float = INF
	for h in _town():
		var house: VillageHouse = h
		if house.landmark != "" or not (String(_top(house)["roof"]) in ["gable", "steep"]):
			continue
		var d: float = absf(house.floor_left.x - float(World.W / 2 * World.TILE)) + (0.0 if not house.chimney.is_empty() else 1.0e6)
		if d < best_d:
			best_d = d
			best = house
	return best


## Верхняя часть дома (башня ратуши — не в счёт).
func _top(house: VillageHouse) -> Dictionary:
	var top: Dictionary = {}
	for p in house.parts:
		if not bool(p.get("tower", false)) and (top.is_empty() or int(p["r1"]) > int(top["r1"])):
			top = p
	return top


## Скат крыши дома — его наклонный уступ в мировых px (пусто — крыша ровная).
func _slope_of(house: VillageHouse) -> PackedVector2Array:
	var best: PackedVector2Array = PackedVector2Array()
	var tower: Vector3 = house.tower_ledge()
	for l in house.ledges():
		var line: PackedVector2Array = l
		if not World.ledge_sloped(line):
			continue
		if tower.x < INF and VillageHouse.line_top(line) < tower.x:
			continue   # шпиль башни
		if best.is_empty() or VillageHouse.line_top(line) < VillageHouse.line_top(best):
			best = line
	return best


## Есть ли у дома ровный уступ на высоте y (мировые px).
func _has_flat(house: VillageHouse, y: float) -> bool:
	for l in house.ledges():
		var line: PackedVector2Array = l
		if not World.ledge_sloped(line) and absf(line[0].y - y) < 0.01:
			return true
	return false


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


## Верх стены каждой части дома по порядку снизу вверх: карнизы между этажами и линия под крышей.
func _levels(house: VillageHouse) -> Array:
	var out: Array = []
	for p in house.parts:
		if not bool(p.get("tower", false)):
			out.append(house.floor_left.y - float(int(p["r1"])) * VillageHouse.C - VillageHouse.LEDGE_RISE)
	out.sort()
	out.reverse()
	return out


## Куда сядет котик, прыгнув с «вверх» с места (ступни на высоте feet, середина тела — x):
## на верхний уступ не выше вершины прыжка с подтягиванием. INF — уступ на самой границе
## досягаемости: проверка была бы неустойчивой.
func _hop_target(x: float, feet: float) -> float:
	var reach: float = _apex + World.LEDGE_MANTLE
	var far: float = World.ledge_below(feet - reach - 1.5, x, _half())
	var near: float = World.ledge_below(feet - reach + 1.5, x, _half())
	return near if is_equal_approx(far, near) else INF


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


## Поставить героя на уступ высоты y в точке x: чуть выше него, стоящим — уступ ловит его
## тем же ходом, а скат в шести пикселях над головой не подтягивает к себе.
func _put_on(y: float, x: float) -> void:
	clear_input()
	player.global_position = Vector2(x, y - Player.SIZE.y * 0.5 - 0.1)
	player.vel = Vector2.ZERO
	player.on_ground = true
	player.on_ledge = false
	player.on_slope = false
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
