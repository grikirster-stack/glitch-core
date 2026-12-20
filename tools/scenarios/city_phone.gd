extends ScenarioBase
## Город котиков на телефоне (#1092, «руками»): канатка пальцем и прохожие под пальцем.
##  * канатка пальцем, телефон лёжа: к ждущей гондоле — джойстиком; плашка «[E] — сесть в
##    гондолу» на 16:9, 20:9 и с крупными кнопками маленького телефона; тап по кнопке E сажает,
##    второй — выпускает на мостовую; в пути E не выпускает, кнопка прыжка — выпрыгнуть; у опоры
##    без гондолы плашка — «Забрать · [E] — позвать гондолу», тап по E зовёт гондолу назад.
##    Рычаг у площади на это время выключен — гондола ждёт седока; с автоматикой посадка та же,
##    а поездку целиком и выход на конце проверяет city_biome;
##  * прохожие ходят без физики, но по правилу мячика (BallChaser._span_clear): блок, поставленный
##    на их улице, они не проходят насквозь, через яму не идут по воздуху — у края поворачивают;
##    под прохожим выкопали мостовую или поставили на него блок — он переходит на ближайшее
##    целое место своей улицы; улицу перекопали целиком — он дома, засыпали — снова гуляет.

## Экраны телефона лёжа: холст, масштаб интерфейса, во сколько раз крупнее кнопки, имя (как в
## phone_plate; телефон всегда лёжа — window/handheld/orientation).
const SCREENS: Array = [[Vector2(1280, 720), 1.0, 1.0, "лёжа 16:9"], [Vector2(1600, 720), 1.0, 1.1, "лёжа 20:9"],
		[Vector2(1600, 720), 1.0, 1.3, "лёжа 20:9, маленький телефон"]]
## Палец, которым жмём кнопки: стик — нулевой.
const FINGER: int = 5

var tc: TouchControls = null
var hud: HUD = null
var _k0: float = 1.0
var _scale0: float = 1.0


func run() -> void:
	tc = get_tree().get_first_node_in_group("touch_controls")
	hud = UI.hud
	if tc == null or hud == null:
		ok("есть сенсорное управление и HUD", false)
		finish()
		return
	player.invuln = 1.0e9
	make_biome(Biomes.CITY, Biomes.world_seed(31337, Biomes.CITY))
	await wait(0.3)
	_k0 = tc.force_k
	_scale0 = UI.ui_scale
	tc.set_enabled(true)
	clear_input()
	select_empty_slot()
	await _cable_by_finger()
	await _walkers()
	UI.ui_scale = _scale0
	hud.size = get_viewport().get_visible_rect().size / _scale0
	tc.force_k = _k0
	tc._relayout()
	hud._lay_sig = -1
	tc.set_enabled(false)
	clear_input()
	player.invuln = 0.0
	finish()


## Что нарисовано в плашке на экране телефона (как phone_plate._shown_on).
func _shown_on(screen: Array) -> String:
	UI.ui_scale = float(screen[1])
	hud.size = (screen[0] as Vector2) / float(screen[1])
	tc.force_k = float(screen[2])
	tc._layout_team = tc._team_rows()
	tc._layout(screen[0])
	hud._lay_sig = -1
	hud.layout_rect("hint")
	return String(hud._lay.get("hint_text", ""))


## Плашка на всех экранах SCREENS — та, что ждём; иначе «экран: что нарисовано».
func _shown_everywhere(want: String) -> Array:
	var bad: Array = []
	for screen in SCREENS:
		var shown: String = _shown_on(screen)
		if shown != want:
			bad.append("%s: «%s»" % [screen[3], shown])
	return bad


## Тап по кнопке сенсорного слоя (e, jump…): палец лёг и поднялся.
func _tap(id: String) -> void:
	touch_event(FINGER, tc.btn_center[id], true)
	await wait(0.12)
	touch_event(FINGER, tc.btn_center[id], false)
	await wait(0.25)


func _cable_by_finger() -> void:
	var cw: Cableway = World.cableway
	var pyl: Array = World.city_cable["pylons"]
	var first: Vector2i = pyl[0]
	var last: Vector2i = pyl[pyl.size() - 1]
	# Рычаг у площади выключен: гондола ждёт у площади, пока в неё не сядут, и после посадки стоит
	# Balance.CABIN_RIDE_WAIT — успеть выйти. Посадка и выход с автоматикой те же.
	var lever: Lever = World.machines.get(World.city_cable["lever"]) as Lever
	lever.set_on(false)
	World.beams.mark_dirty()
	await wait(0.2)
	var cab: Dictionary = cw.cabin_on_line(first)
	var waiting: bool = cw.cabin_stop(cab) == first and int(cab["st"]) == Cableway.ST_STOP
	# К гондоле — джойстиком по мостовой, как ребёнок: с четырёх клеток в сторону от линии.
	var station: Vector2 = Cableway.station(first)
	var side: int = -signi(last.x - first.x)
	var x: int = first.x + side * 4
	player.global_position = Vector2(float(x * World.TILE) + 8.0, float(int(World.surface[x]) * World.TILE) - 12.0)
	player.vel = Vector2.ZERO
	await wait(0.4)
	touch_event(0, tc.stick_center, true)
	await wait(0.05)
	var drag: InputEventScreenDrag = InputEventScreenDrag.new()
	drag.index = 0
	drag.relative = Vector2(-float(side) * tc.stick_radius * 0.8, 0.0)
	drag.position = get_viewport().get_final_transform() * (tc.stick_center + drag.relative)
	Input.parse_input_event(drag)
	var came: bool = await wait_until(func() -> bool: return absf(player.global_position.x - station.x) < 6.0, 5.0)
	touch_event(0, tc.stick_center, false)
	await wait(0.3)
	var board_bad: Array = _shown_everywhere("[E] — сесть в гондолу")
	ok("канатка пальцем: к ждущей гондоле — джойстиком, плашка «[E] — сесть в гондолу» на телефоне лёжа",
			waiting and came and hud._plate_text() == "[E] — сесть в гондолу" and board_bad.is_empty(),
			"гондола ждёт: %s, дошёл: %s (dx %.0f), плашка «%s» %s" % [waiting, came, player.global_position.x - station.x,
			hud._plate_text(), " / ".join(board_bad)])
	await _tap("e")
	var seat_bad: Array = _shown_everywhere("[E] — выйти · прыжок — выпрыгнуть")
	var seated: bool = player.riding == int(cab["id"])
	await _tap("e")
	ok("тап по кнопке E сажает в гондолу («[E] — выйти · прыжок — выпрыгнуть»), второй — выпускает на мостовую",
			seated and seat_bad.is_empty() and player.riding < 0 and int(cab["st"]) == Cableway.ST_STOP
			and absf(player.global_position.x - station.x) < 12.0,
			"сел: %s, едет: %d, %s" % [seated, player.riding, " / ".join(seat_bad)])
	# Снова сесть и поехать: в пути E не выпускает, кнопка прыжка — выпрыгнуть.
	await wait(0.3)
	await _tap("e")
	var went: bool = await wait_until(func() -> bool: return int(cab["st"]) == Cableway.ST_GO, 4.0)
	await wait(0.8)
	await _tap("e")
	var kept: bool = player.riding == int(cab["id"])
	var riding_plate: String = hud._plate_text()
	await _tap("jump")
	var out: bool = player.riding < 0
	var landed: bool = await wait_until(func() -> bool: return player.on_ground, 4.0)
	ok("в пути тап по E не выпускает («Гондола едет… прыжок — выпрыгнуть»), кнопка прыжка — выпрыгнуть",
			went and kept and riding_plate == "Гондола едет… прыжок — выпрыгнуть" and out and landed and player.hp > 0,
			"поехала: %s, осталась: %s, плашка «%s», выпрыгнул: %s, на земле: %s" % [went, kept, riding_plate, out, landed])
	# Гондола без седока едет дальше, к дальнему концу; позвать её — E у опоры.
	player.global_position = station + Vector2(0.0, -12.0)
	player.vel = Vector2.ZERO
	await wait(0.4)
	var call_bad: Array = _shown_everywhere("Забрать · [E] — позвать гондолу")
	var going_away: bool = int(cab["st"]) == Cableway.ST_GO and cab["goal"] == last
	await _tap("e")
	ok("у опоры без гондолы — «Забрать · [E] — позвать гондолу»; тап по E зовёт гондолу назад",
			going_away and call_bad.is_empty() and cab["goal"] == first,
			"уезжала: %s, цель %s; %s" % [going_away, str(cab["goal"]), " / ".join(call_bad)])
	lever.set_on(true)
	World.beams.mark_dirty()
	UI.ui_scale = _scale0
	hud.size = get_viewport().get_visible_rect().size / _scale0
	tc.force_k = _k0
	tc._relayout()
	hud._lay_sig = -1


## Прохожий с улицей подлиннее: на ней есть где поставить блок и выкопать яму.
func _street_cat() -> CityCat:
	for c in get_tree().get_nodes_in_group("city_cat"):
		var cat: CityCat = c
		if not cat.on_balcony_now() and cat.walk_to - cat.walk_from > 200.0 and cat.stands_ok(cat.position.x):
			return cat
	return null


## Ряд мостовой под прохожим.
func _floor_row(cat: CityCat) -> int:
	return int(round(cat.chaser.feet / float(World.TILE)))


## Поставить прохожего в x: каждая проверка начинается с одного места улицы.
func _place_cat(cat: CityCat, x: float) -> void:
	cat.position.x = x
	cat._target_x = x
	cat._idle_t = 0.0


## Ведём прохожего к x через препятствие: цель держим, стоять не даём. Ответ — сколько раз из
## n он оказался не на целом месте и перешёл ли за колонку col.
func _push_cat(cat: CityCat, goal: float, col: int, n: int) -> Dictionary:
	var dir: float = signf(goal - cat.position.x)
	var wrong: int = 0
	var crossed: bool = false
	for i in n:
		cat._idle_t = 0.0
		cat._target_x = goal
		await wait(0.1)
		if not cat.stands_ok(cat.position.x):
			wrong += 1
		if (cat.position.x - (float(col) + 0.5) * World.TILE) * dir > 0.0:
			crossed = true
	return {"wrong": wrong, "crossed": crossed}


func _walkers() -> void:
	Game.time_of_day = 0.4
	var cat: CityCat = _street_cat()
	ok("в Городе есть прохожий на длинной улице, его место целое", cat != null)
	if cat == null:
		return
	# Герой в стороне: прохожий гуляет, а не стоит и смотрит на него, но и не засыпает.
	player.global_position = Vector2(cat.position.x + 400.0, cat.position.y - 40.0)
	player.vel = Vector2.ZERO
	await wait(0.3)
	var row: int = _floor_row(cat)
	var start: float = cat.position.x
	var dir: float = 1.0 if cat.walk_to - start > start - cat.walk_from else -1.0
	var goal: float = cat.walk_to - 2.0 if dir > 0.0 else cat.walk_from + 2.0
	# Блок в два ряда поперёк улицы — в трёх клетках впереди.
	var wall: int = int(floor((start + dir * 48.0) / World.TILE))
	World.set_tile(wall, row - 1, IDs.T.STONE)
	World.set_tile(wall, row - 2, IDs.T.STONE)
	_place_cat(cat, start)
	var at_wall: Dictionary = await _push_cat(cat, goal, wall, 40)
	ok("блок на улице прохожий не проходит насквозь: стоит перед ним",
			int(at_wall["wrong"]) == 0 and not bool(at_wall["crossed"]),
			"в блоке %d раз из 40, прошёл: %s" % [at_wall["wrong"], at_wall["crossed"]])
	World.set_tile(wall, row - 1, IDs.T.AIR)
	World.set_tile(wall, row - 2, IDs.T.AIR)
	# Яма в мостовой в две клетки — там же, прохожий снова на старте.
	var hole: Array = [Vector2i(wall, row), Vector2i(wall + int(dir), row)]
	var paved: int = World.get_tile_v(hole[0])
	for c in hole:
		World.set_tile(c.x, c.y, IDs.T.AIR)
	_place_cat(cat, start)
	var at_hole: Dictionary = await _push_cat(cat, goal, wall, 40)
	ok("через яму прохожий не идёт по воздуху: поворачивает у края",
			int(at_hole["wrong"]) == 0 and not bool(at_hole["crossed"]),
			"над ямой %d раз из 40, перешёл: %s" % [at_hole["wrong"], at_hole["crossed"]])
	for c in hole:
		World.set_tile(c.x, c.y, paved)
	# Выкопали прямо под ним — и поставили блок прямо на него.
	for case in [["под прохожим выкопали мостовую", 0, IDs.T.AIR], ["на прохожего поставили блок", -1, IDs.T.STONE]]:
		_place_cat(cat, start)
		await wait(0.2)
		var spot: Vector2i = Vector2i(int(floor(cat.position.x / World.TILE)), row + int(case[1]))
		var before: int = World.get_tile_v(spot)
		var was: float = cat.position.x
		World.set_tile(spot.x, spot.y, int(case[2]))
		await wait(0.2)
		ok("%s — он на ближайшем целом месте своей улицы" % String(case[0]),
				cat.stands_ok(cat.position.x) and absf(cat.position.x - was) <= 2.0 * World.TILE and cat.visible
				and cat.position.x >= cat.walk_from and cat.position.x <= cat.walk_to,
				"был %.0f, стал %.0f" % [was, cat.position.x])
		World.set_tile(spot.x, spot.y, before)
	# Перекопали всю его улицу: встать негде — дома; засыпали — снова на улице.
	var street: Array = []
	for cx in range(int(floor(cat.walk_from / World.TILE)), int(floor(cat.walk_to / World.TILE)) + 1):
		var c: Vector2i = Vector2i(cx, row)
		if World.is_solid_cell(c):
			street.append([c, World.get_tile_v(c)])
			World.set_tile(c.x, c.y, IDs.T.AIR)
	await wait(0.3)
	var gone: bool = cat.away_from_street and not cat.visible
	for pair in street:
		var c: Vector2i = pair[0]
		World.set_tile(c.x, c.y, int(pair[1]))
	var back: bool = await wait_until(func() -> bool: return cat.visible and not cat.away_from_street, 3.0)
	ok("улицу перекопали целиком — прохожий дома; засыпали — снова гуляет",
			gone and back and cat.stands_ok(cat.position.x), "клеток %d, дома: %s, вернулся: %s" % [street.size(), gone, back])
