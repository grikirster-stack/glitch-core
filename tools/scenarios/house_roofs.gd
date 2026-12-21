extends ScenarioBase
## Крыши Мурграда (docs/adr/0026-city-ledges.md, § 8): уступы есть у домов всех краёв, а по
## скатам ходят.
##  * в пяти краях у каждого дома, кроме норы разведчика (у неё один уступ — крышка колодца), есть уступы, у скатной крыши — скат,
##    у купола — макушка; на дом героя с земли залезают прыжками с «вверх» до самого верха;
##    на дом, куда с земли не залезть (обсерватория, капсула без пристройки), ведёт приставная
##    лестница (#1010): по её ступенькам — до самого верха; у дома героя лестницы нет;
##  * прыжок пробелом под окном своего дома на подоконник не сажает; бег вдоль дома с
##    прыжками на «вверх» на месте не держит;
##  * с «вверх» — на подоконник, на верх стены и на скат; герою сказано, как лезть;
##  * по скату до конька котик идёт, не отрываясь и медленнее, чем по ровному; через конёк —
##    на другой скат; с ската под трубой — на трубу, выше в доме ничего нет;
##  * «вниз» — по одному уступу до земли, без ушиба; со свеса дома героя — на землю без ушиба;
##  * хозяйка замечает котика на своей крыше облачком; подоконник — ещё не крыша, и второй
##    раз подряд она молчит;
##  * перо ночной птицы погасло над куполом капсулы — котик на макушке, идёт по куполу, не
##    отрываясь, и Зелёнчик это замечает.

const HOME: int = 31337
const EDGES: Array = [Biomes.MEADOW, Biomes.SNOW, Biomes.MOUNTAINS, Biomes.MUSHROOM, Biomes.HELL]
## Прыжок котика с места, px (сценарий city_ledges меряет его: около 49,2).
const APEX: float = 49.17

var _seed0: int = 0


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	await wait(0.3)
	for b in EDGES:
		if String(b) != Biomes.MEADOW:
			make_biome(String(b), Biomes.world_seed(HOME, String(b)))
			await wait(0.1)
		_shape(String(Biomes.NAMES[b]))
	make_biome(Biomes.MEADOW, _seed0)
	Game.time_of_day = 0.3
	await wait(0.3)
	var home: VillageHouse = World.house_of(-1)
	ok("в Мурграде стоит дом героя", home != null)
	if home != null:
		await _no_snag(home)
		await _run_past(home)
		await _climb(home)
		await _slope(home)
		await _down(home)
		await _eave(home)
		await _owner()
		await _dome()
	clear_input()
	player.bird_end()
	player.feather_fall = false
	finish()


# ------------------------------------------------------------------ ЧТО ЕСТЬ У ДОМОВ

func _shape(tag: String) -> void:
	var houses: int = 0
	var bare: Array = []
	var no_slope: Array = []
	var burrow_ok: bool = true
	var dome_bad: Array = []
	var domes: int = 0
	var short: Array = []
	for h in World.village_houses:
		var house: VillageHouse = h
		var kind: String = String(house.s()["kind"])
		if String(house.s()["arch"]) == "burrow":
			# У норы уступ один — крышка её колодца на улице (#1424); на саму нору не залезть.
			burrow_ok = burrow_ok and house.ledges().size() == 1 and house.well_lid.has_area() \
					and not house.climb_spot().is_finite()
			continue
		houses += 1
		if house.ledges().is_empty():
			bare.append(kind)
		for p in house.parts:
			var roof: String = String(p["roof"])
			if roof in ["gable", "steep", "shed_l", "shed_r", "dome", "obs"] and _slopes(house) == 0:
				no_slope.append(kind)
		# Обсерватория — в один этаж, окна круглые, пристройки нет: подоконника под её куполом
		# не бывает — к стене приставлена лестница (#1010). К капсуле Зелёнчика пристройку иногда
		# ставят — тогда по ней залезают, а без пристройки — по лестнице.
		if kind == "stars":
			domes += 1
			if house.ladder.is_empty() or _reach(house) != house.ledges().size():
				dome_bad.append("лестница %s, достижимо %d из %d" % [str(not house.ladder.is_empty()), _reach(house),
						house.ledges().size()])
		# На каждый дом — до верха стены верхнего этажа: сам или по лестнице.
		var wall_top: float = house.floor_left.y - float(int(house.parts[house.parts.size() - 1]["r1"])) * VillageHouse.C
		for p in house.parts:
			if bool(p["main"]) and not bool(p.get("tower", false)):
				wall_top = minf(wall_top, house.floor_left.y - float(int(p["r1"])) * VillageHouse.C)
		var spot: Vector2 = house.climb_spot()
		if not spot.is_finite() or spot.y > wall_top - VillageHouse.LEDGE_RISE + 0.5:
			short.append("%s: %s" % [kind, "никуда" if not spot.is_finite() else "%.0f px" % (house.floor_left.y - spot.y)])
	ok("%s: у каждого дома Мурграда есть уступы, у скатной крыши и купола — скат" % tag, houses >= 5 and bare.is_empty()
			and no_slope.is_empty(), "домов %d, без уступов %s, без ската %s" % [houses, str(bare), str(no_slope)])
	ok("%s: у норы разведчика уступ один — крышка колодца на улице, на саму нору не залезть" % tag, burrow_ok)
	var home: VillageHouse = World.house_of(-1)
	var all: int = home.ledges().size() if home != null else 0
	ok("%s: на дом героя с земли залезают прыжками с «вверх» — до самого верха" % tag, home != null and all >= 4
			and _reach(home) == all, "уступов %d, достижимо %d" % [all, _reach(home) if home != null else 0])
	ok("%s: на обсерваторию — по приставной лестнице до самого купола; на каждый дом Мурграда, кроме норы, залезают с земли до верха стены" % tag,
			domes == 1 and dome_bad.is_empty() and short.is_empty() and home != null and home.ladder.is_empty(),
			"обсерваторий %d, %s; не долезть: %s" % [domes, str(dome_bad), str(short)])


## Сколько у дома наклонных уступов.
func _slopes(house: VillageHouse) -> int:
	var n: int = 0
	for l in house.ledges():
		if World.ledge_sloped(l):
			n += 1
	return n


## До скольких уступов дома котик добирается с земли одними прыжками с «вверх» с места (и
## шагая по уступам): осторожная оценка — шаг вбок в прыжке в неё не входит.
func _reach(house: VillageHouse) -> int:
	var lines: Array = house.ledges()
	var ground: float = house.floor_left.y
	var span: Vector2 = house.ledge_span()
	var hop: float = APEX + World.LEDGE_MANTLE - 0.5
	var got: Dictionary = {}
	var grew: bool = true
	var first: bool = true
	while grew:
		grew = false
		var x: float = span.x - 8.0
		while x <= span.y + 8.0:
			var here: PackedFloat32Array = PackedFloat32Array()
			for l in lines:
				here.append(World.ledge_y(l, x, _half()))
			for j in lines.size():
				if got.has(j) or here[j] == INF:
					continue
				var from_ground: bool = first and here[j] >= ground - hop
				var from_ledge: bool = false
				for i in lines.size():
					if got.has(i) and here[i] != INF and here[j] >= here[i] - hop:
						from_ledge = true
				if from_ground or from_ledge:
					got[j] = true
					grew = true
			x += 1.0
		first = false
	return got.size()


# ------------------------------------------------------------------ БЕЗ «ВВЕРХ» НЕ ЦЕПЛЯЕТ

func _no_snag(home: VillageHouse) -> void:
	await _stand_under(home)
	var ground: float = _feet()
	var lands0: int = player.ledge_lands
	ok("под окном своего дома котик стоит на земле, а над ним — подоконник", absf(ground - home.floor_left.y) < 1.0
			and player.under_ledge() and not player.on_ledge, "ступни %.1f, земля %.1f" % [ground, home.floor_left.y])
	hold(KEY_SPACE)
	await wait(0.3)
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	release(KEY_SPACE)
	await wait(0.1)
	ok("прыжок пробелом под окном на подоконник не сажает", absf(_feet() - ground) < 1.0 and not player.on_ledge
			and player.ledge_lands == lands0, "%.1f против %.1f" % [_feet(), ground])


## Бег вдоль своего дома с прыжками на «вверх» (так прыгают многие): уступы не держат на
## месте — по земле или по подоконнику и крыше, но котик оказывается за домом.
func _run_past(home: VillageHouse) -> void:
	clear_input()
	var span: Vector2 = home.ledge_span()
	player.global_position = Vector2(home.floor_left.x + 4.0, home.floor_left.y - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	var hp0: float = player.hp
	player.invuln = 0.0
	var t0: float = now()
	hold(KEY_D)
	while player.global_position.x < span.y + 24.0 and now() - t0 < 10.0:
		hold(KEY_W)
		await wait(0.35)
		release(KEY_W)
		await wait(0.15)
	var took: float = now() - t0
	release_all()
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.2)
	var path: float = span.y + 24.0 - home.floor_left.x - 4.0
	ok("бег вдоль дома с прыжками на «вверх»: уступы не держат — котик за домом и не ушибся",
			player.global_position.x >= span.y + 24.0 and took < path / Player.SPEED * 2.0 + 2.0 and is_equal_approx(player.hp, hp0),
			"за %.1f с при пути %.0f px, здоровье %.1f" % [took, path, player.hp])
	player.invuln = 1.0e9


# ------------------------------------------------------------------ ВВЕРХ ДО СКАТА

func _climb(home: VillageHouse) -> void:
	await _stand_under(home)
	var ground: float = _feet()
	UI.hud.clear_notes()
	player.set("_ledge_told", false)   # бег вдоль дома мог посадить на уступ раньше
	var sill: float = _sill_y(home)
	await _hop_up()
	ok("с «вверх» котик встаёт на подоконник своего дома", absf(_feet() - sill) < 0.5 and player.on_ledge
			and player.ledge_house == home and sill < ground - 20.0, "ступни %.1f, подоконник %.1f" % [_feet(), sill])
	ok("герою сказано, как лезть выше и как спуститься", note_has("Котик на уступе"), _notes())
	var wall: float = home.floor_left.y - float(VillageHouse.FLOOR1_ROWS) * VillageHouse.C - VillageHouse.LEDGE_RISE
	await _hop_up()
	ok("с подоконника — на верх стены", absf(_feet() - wall) < 0.5 and player.on_ledge and not player.on_slope,
			"ступни %.1f, верх стены %.1f" % [_feet(), wall])
	var want: float = _hop_target(player.global_position.x, _feet())
	await _hop_up()
	var line: PackedVector2Array = _roof(home)
	ok("с верха стены — на скат крыши", player.on_slope and player.on_ledge and _feet() < wall - 4.0
			and absf(_feet() - VillageHouse.line_y(line, player.global_position.x)) < 0.75 and (want == INF or absf(_feet() - want) < 0.75),
			"ступни %.1f, скат %.1f" % [_feet(), VillageHouse.line_y(line, player.global_position.x)])


# ------------------------------------------------------------------ ПО СКАТУ

func _slope(home: VillageHouse) -> void:
	var line: PackedVector2Array = _roof(home)
	var eave: Vector2 = line[0]
	var ridge: Vector2 = line[1]
	var k: float = (eave.y - ridge.y) / (ridge.x - eave.x)
	_put_on(VillageHouse.line_y(line, eave.x + 8.0), eave.x + 8.0)
	await wait(0.3)
	ok("котик на скате у самого свеса", player.on_slope and player.on_ground)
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
	ok("от свеса до конька котик идёт по скату, не отрываясь", air == 0 and off < 0.75 and frames < 900
			and player.global_position.x >= ridge.x - 3.0, "кадров в воздухе %d из %d, отрыв %.2f px" % [air, frames, off])
	var want_speed: float = flat_speed / sqrt(1.0 + k * k)
	ok("на скате котик идёт медленнее, чем по ровному: скорость — вдоль ската", fastest > want_speed * 0.9
			and fastest < want_speed * 1.06 and want_speed < flat_speed * 0.9,
			"быстрее всего %.0f px/с, по расчёту %.0f, по ровному %.0f, уклон %.2f" % [fastest, want_speed, flat_speed, k])
	air = 0
	frames = 0
	hold(KEY_D)
	while player.global_position.x < ridge.x + 12.0 and frames < 300:
		await get_tree().physics_frame
		frames += 1
		if not player.on_ground or not player.on_slope:
			air += 1
	release(KEY_D)
	await wait(0.3)
	ok("через конёк — на другой скат, тоже не отрываясь", air == 0 and player.global_position.x >= ridge.x + 12.0
			and _feet() > ridge.y + 4.0, "кадров в воздухе %d из %d" % [air, frames])
	# Труба — самое высокое место дома: с ската под ней прыжок с «вверх».
	var cx: float = home.floor_left.x + float(home.chimney["x"]) + float(home.chimney["w"]) * 0.5
	var cap: float = home.floor_left.y + float(home.chimney["top"]) - 5.0
	_put_on(VillageHouse.line_y(line, cx), cx)
	await wait(0.3)
	await _hop_up()
	ok("с ската под трубой — на трубу: выше в доме ничего нет", absf(_feet() - cap) < 0.5 and player.on_ledge
			and not player.on_slope and absf(World.ledge_below(-INF, cx, _half()) - cap) < 0.01,
			"ступни %.1f, труба %.1f" % [_feet(), cap])


# ------------------------------------------------------------------ ВНИЗ

func _down(home: VillageHouse) -> void:
	ok("котик на трубе своего дома", player.on_ledge and player.ledge_house == home)
	var hp0: float = player.hp
	player.invuln = 0.0
	var seen: Array = [snappedf(_feet(), 0.1)]
	var guard: int = 0
	while player.on_ledge and guard < 8:
		guard += 1
		hold(KEY_S)
		await wait(0.1)
		release(KEY_S)
		await wait(0.2)
		await wait_until(func() -> bool: return player.on_ground, 3.0)
		await wait(0.1)
		seen.append(snappedf(_feet(), 0.1))
	var stepwise: bool = true
	for i in range(1, seen.size()):
		if float(seen[i]) <= float(seen[i - 1]):
			stepwise = false
	ok("«вниз» — по одному уступу: с трубы на скат, со ската на верх стены и на землю, без ушиба", guard >= 3 and stepwise
			and absf(_feet() - home.floor_left.y) < 1.0 and not player.on_ledge and is_equal_approx(player.hp, hp0),
			"%s, здоровье %.1f" % [str(seen), player.hp])
	player.invuln = 1.0e9


## Со свеса крыши своего дома — на землю: дом в один этаж, котик не ушибается.
func _eave(home: VillageHouse) -> void:
	var line: PackedVector2Array = _roof(home)
	var eave: Vector2 = line[0]
	_put_on(VillageHouse.line_y(line, eave.x + 20.0), eave.x + 20.0)
	await wait(0.3)
	var hp0: float = player.hp
	player.invuln = 0.0
	var air: int = 0
	var frames: int = 0
	hold(KEY_A)
	while player.on_slope and frames < 300:
		await get_tree().physics_frame
		frames += 1
		if not player.on_ground:
			air += 1
	var left_at: float = player.global_position.x
	# Клавишу отпускаем на свесе: соседний дом бывает в четырёх клетках (сид 3141 — кузница слева), и
	# с зажатым «влево» котик за 0,6 с долетал до её подоконника — в игре так спрыгнуть можно.
	release(KEY_A)
	await wait(0.9)
	# Под свесом — земля, куст у стены или лиана Большого дерева: уступов там нет.
	ok("вниз по скату до свеса котик тоже идёт, не отрываясь, а со свеса падает вниз и не ушибается",
			air <= 1 and left_at < eave.x and _feet() > eave.y + 1.0 and not player.on_ledge
			and is_equal_approx(player.hp, hp0), "сошёл в %.1f при свесе %.1f, ступни %.1f, здоровье %.1f" % [left_at, eave.x, _feet(), player.hp])
	player.invuln = 1.0e9


# ------------------------------------------------------------------ ХОЗЯИН ЗАМЕЧАЕТ

func _owner() -> void:
	var who: int = Village.ELDER
	var house: VillageHouse = World.house_of(who)
	var cat: VillageCat = World.village_npcs[who] as VillageCat if who < World.village_npcs.size() else null
	ok("у Бабушки Мурлыки есть дом, и она гуляет у него", house != null and cat != null)
	if house == null or cat == null:
		return
	cat.say_t = 0.0
	cat.say_text = ""
	player.set("_roof_greet_cd", 0.0)
	var greets0: int = player.roof_greets
	var sill: float = _sill_y(house)
	_put_on(sill, _sill_x(house))
	await wait(0.4)
	ok("подоконник — ещё не крыша: хозяйка молчит", player.on_ledge and player.ledge_house == house
			and player.roof_greets == greets0 and cat.say_t <= 0.0, "ступни %.1f, подоконник %.1f" % [_feet(), sill])
	var wall: float = INF
	for p in house.parts:
		if String(p["roof"]) != "none":
			wall = minf(wall, house.floor_left.y - float(int(p["r1"])) * VillageHouse.C - VillageHouse.LEDGE_RISE)
	var mid: float = house.floor_left.x + float(house.main_c0 + house.main_c1) * 0.5 * VillageHouse.C
	_put_on(wall, mid)
	await wait(0.4)
	var lines: Array = Village.ROOF_LINES[who]
	ok("котик на крыше Бабушки Мурлыки — она говорит ему облачком", player.on_ledge and player.ledge_house == house
			and player.roof_greets == greets0 + 1 and lines.has(cat.say_text) and cat.say_t > 0.0, "«%s»" % cat.say_text)
	cat.say_t = 0.0
	await _hop_up()
	ok("второй раз подряд хозяйка молчит", player.roof_greets == greets0 + 1 and cat.say_t <= 0.0)


# ------------------------------------------------------------------ КУПОЛ

func _dome() -> void:
	var who: int = 5
	var house: VillageHouse = World.house_of(who)
	var cat: VillageCat = World.village_npcs[who] as VillageCat if who < World.village_npcs.size() else null
	ok("у Зелёнчика есть капсула с куполом", house != null and cat != null and _slopes(house) == 1)
	if house == null or cat == null:
		return
	var dome: PackedVector2Array = PackedVector2Array()
	for l in house.ledges():
		if World.ledge_sloped(l):
			dome = l
	var mid: float = (dome[0].x + dome[dome.size() - 1].x) * 0.5
	var top: float = VillageHouse.line_top(dome)
	cat.say_t = 0.0
	player.set("_roof_greet_cd", 0.0)
	var greets0: int = player.roof_greets
	clear_input()
	player.bird_begin()
	player.global_position = Vector2(mid, top - 60.0)
	player.vel = Vector2.ZERO
	await wait(0.2)
	player.bird_t = 0.05
	await wait_until(func() -> bool: return not player.is_bird(), 1.0)
	var landed: bool = await wait_until(func() -> bool: return player.on_ground, 6.0)
	await wait(0.2)
	ok("перо погасло над капсулой — котик на макушке купола", landed and player.on_slope and absf(_feet() - top) < 0.75
			and player.ledge_house == house, "ступни %.1f, макушка %.1f" % [_feet(), top])
	ok("Зелёнчик замечает котика на своём куполе", player.roof_greets == greets0 + 1
			and (Village.ROOF_LINES[who] as Array).has(cat.say_text), "«%s»" % cat.say_text)
	var air: int = 0
	var off: float = 0.0
	var frames: int = 0
	var stop: float = dome[dome.size() - 2].x
	hold(KEY_D)
	while player.global_position.x < stop and frames < 600:
		await get_tree().physics_frame
		frames += 1
		if not player.on_ground or not player.on_slope:
			air += 1
		off = maxf(off, absf(_feet() - VillageHouse.line_y(dome, player.global_position.x)))
	var edge_y: float = _feet()
	await wait(0.2)
	await wait_until(func() -> bool: return player.on_ground and not player.on_slope, 4.0)
	release(KEY_D)
	await wait(0.3)
	var wall: float = house.floor_left.y - float(int(house.parts[house.parts.size() - 1]["r1"])) * VillageHouse.C - VillageHouse.LEDGE_RISE
	ok("по куполу котик идёт, не отрываясь, пока стекло не круче 45°", air == 0 and off < 0.75 and edge_y > top + 4.0,
			"кадров в воздухе %d из %d, отрыв %.2f px" % [air, frames, off])
	ok("с края купола котик соскальзывает к его основанию или на землю", player.on_ground and _feet() >= wall - 0.5,
			"ступни %.1f, основание купола %.1f" % [_feet(), wall])


# ------------------------------------------------------------------ ПОМОЩНИКИ

func _feet() -> float:
	return player.global_position.y + Player.SIZE.y * 0.5


func _half() -> float:
	return Player.SIZE.x * 0.5


## Скат главной крыши дома: самый высокий наклонный уступ в три точки (свес, конёк, свес).
func _roof(house: VillageHouse) -> PackedVector2Array:
	var best: PackedVector2Array = PackedVector2Array()
	for l in house.ledges():
		var line: PackedVector2Array = l
		if line.size() != 3 or not World.ledge_sloped(line):
			continue
		if best.is_empty() or VillageHouse.line_top(line) < VillageHouse.line_top(best):
			best = line
	return best


## Окно первого этажа, у которого есть подоконник: [левый верх, размер] в px дома.
func _low_window(house: VillageHouse) -> Array:
	for w in house.windows:
		var at: Vector2 = w[0]
		if String(w[1]) == "sq" and at.y > -float(VillageHouse.FLOOR1_ROWS) * VillageHouse.C:
			return w
	return []


## Мировой x середины окна первого этажа.
func _sill_x(house: VillageHouse) -> float:
	var w: Array = _low_window(house)
	return house.floor_left.x + (w[0] as Vector2).x + float(w[2]) * 0.5


## Мировой y подоконника окна первого этажа — ровный уступ над его серединой, ближний к земле.
func _sill_y(house: VillageHouse) -> float:
	var x: float = _sill_x(house)
	var best: float = -INF
	for l in house.ledges():
		var line: PackedVector2Array = l
		if World.ledge_sloped(line):
			continue
		var y: float = World.ledge_y(line, x, _half())
		if y != INF and y > best and y < house.floor_left.y - 8.0:
			best = y
	return best


## Куда сядет котик, прыгнув с «вверх» с места: на верхний уступ не выше вершины прыжка с
## подтягиванием. INF — уступ на самой границе досягаемости.
func _hop_target(x: float, feet: float) -> float:
	var reach: float = APEX + World.LEDGE_MANTLE
	var far: float = World.ledge_below(feet - reach - 1.5, x, _half())
	var near: float = World.ledge_below(feet - reach + 1.5, x, _half())
	return near if is_equal_approx(far, near) else INF


## Поставить героя на землю под окном дома и дождаться, пока встанет.
func _stand_under(house: VillageHouse) -> void:
	clear_input()
	player.bird_end()
	player.feather_fall = false
	player.inv.selected = empty_slot()
	player.global_position = Vector2(_sill_x(house), house.floor_left.y - Player.SIZE.y * 0.5 - 0.5)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 3.0)
	await wait(0.2)


## Поставить героя на уступ высоты y в точке x: чуть выше него, стоящим.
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
