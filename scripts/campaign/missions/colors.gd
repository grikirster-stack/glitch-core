extends Mission
## Глава 4 «Цвета» (ADR-005 § 9, #178, #217): медь — зелёный, смесь — жёлтый.
##
## Красная горелка уже горит. Вторая пустая — медь кладёт игрок. Зеркало
## над смесителем смотрит мимо: тап или ПКМ сводит лучи, жёлтый сам доходит
## до маяка. Ночь — не ожидание, а оборона в три волны (ADR-005 § 9.1).
## Прожектор на старте ночи погашен: пока игрок не зажжёт его [E] у маяка,
## эхо доходит и бьёт. Свет держит эхо, но не рой: жуки летят к горелкам и
## грызут их — их бьют рукой (один удар — один жук). Без горелки нет жёлтого,
## без жёлтого гаснет прожектор, и эхо снова идёт к герою.
##
## Раньше ночь была 8 с и два эха: «один чувачок за два щелбана» (отзыв
## владельца, ноябрь 2026). Замер — сценарий campaign_nights.

## Ночь главы, с: три волны и выдох до рассвета. Волны через 7–8 с: при 12 с
## между ними бот-ребёнок (tools/kid_playtest.gd) стоял без дела 12 с подряд при
## пороге 8 с ночью (#239, критерий 4) — ADR-005 § 12.1.
const NIGHT_SEC: float = 28.0
## Волны: секунда ночи и кто откуда. «left» — вход лагеря, «right» — правый край
## над холмом. Рой — одна стая из n жуков, летит к горящей горелке сама.
const WAVES: Array = [
	{"at": 1.5, "spawn": [["echo", "left", 2]]},
	{"at": 8.0, "spawn": [["echo", "right", 2], ["swarm", "right", 4]]},
	{"at": 16.0, "spawn": [["echo", "left", 2], ["echo", "right", 1], ["swarm", "right", 5]]},
]
## За столько секунд до волны пёс говорит, откуда она идёт.
const WARN_SEC: float = 2.0
## Сколько эхо ведём к герою, с. Свет ярче порога перебивает — оно отступает.
const APPROACH_SEC: float = 16.0
## Ближе этого эхо уже у героя: удар засчитан, даже если кадр прошёл мимо.
const HIT_PX: float = 28.0

var _day0: int = 1
var _night_on: bool = false
var _night_t: float = 0.0
## Эхо дошло до героя (удар или дистанция). Сценарий читает.
var echo_struck: bool = false
## Игрок зажёг прожектор командой [E], пока эхо было в мире.
var lamp_lit: bool = false
## Секунды от выхода эха до удара или до отступления. −1 — ещё не было.
var strike_at: float = -1.0
var _echoes: Array = []
## Сколько волн уже объявлено (пёс сказал) и сколько вышло в мир.
var _warned: int = 0
var waves_out: int = 0


func _init() -> void:
	id = "colors"
	chapter = 4
	## Третья звезда — быстрее этого (ребёнок; бот-ребёнок проходит в 3–10 раз быстрее).
	par_sec = 150.0
	title = "Цвета"
	brief = "Медь горит зелёным. Два луча в смесителе дают жёлтый — его ждёт маяк."
	teaches = "медь даёт зелёный луч, смесь — жёлтый; прожектор гасит и зажигает по [E]"
	# Смеситель и маяк выучены — их чертежи открыты (§ 13): можно сделать ещё.
	learned = PackedStringArray(["MIXER", "PHAROS"])
	start_time = 0.30
	hold_time = 0.30


func kit() -> Array:
	return [[IDs.I.COPPER_ORE, 4]]


func build() -> void:
	# Красная — правее зеркала, носик влево.
	var red: Burner = CampaignBase.put("Burner", LightLayout.at(LightLayout.BURNER_R),
			{"dir": 2}) as Burner
	if red != null:
		red.dir = 2
		red.add_fuel(IDs.I.COAL, Burner.FUEL_MAX)
	# Вторая горелка пустая, носик вправо — зелёный входит в смеситель слева.
	var green: Burner = CampaignBase.put("Burner", LightLayout.at(LightLayout.BURNER_G),
			{"dir": 0}) as Burner
	if green != null:
		green.dir = 0
	# Зеркало над смесителем. Два тапа (шаг 45°) ставят «\»: вправо → вниз.
	var bend: Mirror = CampaignBase.put("Mirror", LightLayout.at(LightLayout.MIRROR4),
			{"dir": 0}) as Mirror
	if bend != null:
		bend.dir = 0
		bend.permanent = false
	# Смеситель: выход вправо. Красный входит сверху, зелёный — слева.
	var mixer: Mixer = CampaignBase.put("Mixer", LightLayout.at(LightLayout.MIXER),
			{"dir": 0}) as Mixer
	if mixer != null:
		mixer.dir = 0
	var pharos: Pharos = CampaignBase.put("Pharos", LightLayout.at(LightLayout.PHAROS)) as Pharos
	if pharos == null:
		push_error("colors: маяк не встал")
	# Подвал прошлой главы уже открыт: та же комната, сундук пуст.
	LightLayout.dig_cellar([])
	_clear_lane()


func stages() -> Array:
	return [
		{"title": "Медь",
			"hint": "Тап медью у второй горелки",
			"say": ["Красный уже горит. Вторая горелка пустая.",
					"Медь в топке даёт зелёный луч."],
			"goals": [["Положи медь во вторую горелку", func() -> Vector2i: return flag(_green()),
				IDs.I.COPPER_ORE, func() -> Vector2: return LightLayout.world_at(LightLayout.BURNER_G)]]},
		{"title": "Смесь",
			"hint": "Тап по зеркалу сводит лучи",
			"say": ["Два цвета надо свести. Зеркало над лагерем смотрит мимо.",
					"На выходе смесителя будет жёлтый."],
			"goals": [["Сведи лучи в смеситель", func() -> Vector2i: return flag(_yellow_out()),
				IDs.I.MIXER, func() -> Vector2: return LightLayout.world_at(LightLayout.MIX_OUT)]]},
		{"title": "Маяк",
			"hint": "[E] у маяка гасит прожектор" if not UI.touch_on else "Тап по маяку гасит прожектор",
			"say": ["Жёлтый дошёл. Прожектор горит — эхо к нему не подойдёт.",
					"Погаси его: ночью зажжёшь снова, когда эхо будет близко."],
			"goals": [["Погаси прожектор маяка", func() -> Vector2i: return flag(_lamp_out()),
				IDs.I.PHAROS, func() -> Vector2: return LightLayout.world_at(LightLayout.PHAROS)]]},
		{"title": "Ночь",
			"hint": "Эхо бьёт, пока прожектор погашен",
			"say": ["Ночь. Три волны до рассвета.", "Эхо боится света. Жуков свет не пугает."],
			"enter": _begin_night,
			"goals": [["Продержись до рассвета", func() -> Vector2i: return Vector2i(_waves_held(), WAVES.size()),
				IDs.I.PHAROS, func() -> Vector2: return _night_mark()]]},
	]


## Сенсорный слой включают после старта главы. Статическая строка этапа
## уже записана, поэтому команду прожектора считаем заново: на телефоне тап,
## на ПК — [E]. Индекс этапа не меняется.
func live_hint() -> String:
	if stage == 2:
		return "Тап по маяку гасит прожектор" if UI.touch_on else "[E] у маяка гасит прожектор"
	if stage == 3:
		var p: Pharos = _pharos()
		if p == null or p.lamp_off or not p._lit:
			return "Зажги прожектор — тап по маяку" if UI.touch_on else "Зажги прожектор — [E] у маяка"
		if _bugs_alive() > 0:
			return "Бей жуков у горелки — тап по жуку" if UI.touch_on else "Бей жуков у горелки — ЛКМ"
		return "Стой в свете — эхо не подойдёт"
	return super()


func on_tick(delta: float) -> void:
	if not _night_on or result != Result.RUNNING:
		return
	_night_t += delta
	_steer(delta)
	if _night_t >= NIGHT_SEC:
		Game.time_of_day = Balance.NIGHT_END - 0.002
		_night_on = false


func fail_reason() -> String:
	if stage < 3 or result != Result.RUNNING:
		return ""
	var p = Game.player
	if p != null and is_instance_valid(p) and bool(p.get("dead")):
		var lamp: Pharos = _pharos()
		if lamp == null or lamp.lamp_off or not lamp._lit:
			return "Эхо дошло. Прожектор был погашен."
		return "Ночь победила. Стой в свете прожектора, жуков бей рукой."
	return ""


func outro() -> String:
	return "Рассвет. Три волны позади: прожектор держал эхо, а рой ты прогнал рукой.\n" \
			+ "МУРЛЫКА: «Свет держит, пока ты его не погасишь. Завтра научимся копить.»"


func _green() -> bool:
	var b: Burner = World.machines.get(LightLayout.at(LightLayout.BURNER_G)) as Burner
	return b != null and b.burning() and b.color == Beams.G


## Жёлтый на выходе смесителя. Маяк сюда не подмешиваем: иначе «сведи лучи»
## закрывается тем же лучом, что и следующий этап (#217).
func _yellow_out() -> bool:
	if World.beams == null:
		return false
	return World.beams.color_at(LightLayout.at(LightLayout.MIX_OUT)) == Beams.Y


func _pharos() -> Pharos:
	return World.machines.get(LightLayout.at(LightLayout.PHAROS)) as Pharos


func _pharos_yellow() -> bool:
	var p: Pharos = _pharos()
	return p != null and p.color == Beams.Y and p.active


## Прожектор погашен, жёлтый луч при этом остаётся: иначе этап «Маяк» —
## просто следствие смеси, и своего действия у него нет.
func _lamp_out() -> bool:
	var p: Pharos = _pharos()
	return p != null and p.color == Beams.Y and p.active and p.lamp_off and not p._lit


## Рассвет после всех волн. Пережить ночь без дела нельзя: без прожектора эхо
## бьёт, без рук рой съедает горелку (замер campaign_nights).
func _night_done() -> bool:
	return _night_t >= NIGHT_SEC and Game.day_number > _day0


## Сколько волн пережито: волна пережита, когда вышла следующая; последняя — на рассвете.
func _waves_held() -> int:
	if _night_done():
		return WAVES.size()
	return maxi(0, waves_out - 1)


## Маркер карточки: горелка, которую грызут жуки, иначе маяк.
func _night_mark() -> Vector2:
	for e in _echoes:
		if String(e["kind"]) != "swarm":
			continue
		for b in e["made"]:
			if b == null or not is_instance_valid(b):
				continue
			var bug: Phantom = b as Phantom
			if bug.alive and bug.target_machine != null and is_instance_valid(bug.target_machine):
				return bug.target_machine.global_position
	return LightLayout.world_at(LightLayout.PHAROS)


## Живых жуков роя этой ночи.
func _bugs_alive() -> int:
	var n: int = 0
	for e in _echoes:
		if String(e["kind"]) != "swarm":
			continue
		for b in e["made"]:
			if b != null and is_instance_valid(b) and (b as Phantom).alive:
				n += 1
	return n


func _begin_night() -> void:
	_day0 = Game.day_number
	hold_time = -1.0
	# Реплику ночи нельзя запечь в stages(): сенсорный слой включают после
	# старта главы, и тогда на телефоне остаётся команда [E].
	announce("ВОЛНА 1 ИЗ 3", "Эхо идут слева! " + ("Зажги прожектор — тап по маяку." if UI.touch_on
			else "Зажги прожектор — [E] у маяка."), World.cell_to_world(_echo_spot()))
	Game.time_of_day = Balance.NIGHT_START
	_night_on = true
	_night_t = 0.0
	_warned = 1
	waves_out = 0
	# Прожектор на старте ночи погашен, даже если игрок снова его зажёг.
	# Иначе эхо выходит уже в свете и отступает, не дойдя.
	var p: Pharos = _pharos()
	if p != null and p.color == Beams.Y:
		p.lamp_off = true
		p.relight()
	_echoes.clear()
	for w in WAVES:
		for s in w["spawn"]:
			var kind: String = String(s[0])
			var spot: Vector2i = _echo_spot() if String(s[1]) == "left" else _right_spot()
			if kind == "swarm":
				_release(spot, float(w["at"]), kind, int(s[2]))
				continue
			# Эхо волны выходит по одному с шагом 0.8 с: стая призраков читается.
			for i in int(s[2]):
				_release(spot, float(w["at"]) + 0.8 * float(i), kind, 1)


## Тёмная клетка у входа лагеря, откуда до героя есть ход по воздуху.
## Вентиляция базы светит сильнее порога бегства — оттуда эхо сразу убегает.
func _echo_spot() -> Vector2i:
	var door: Vector2i = CampaignBase.camp_door()
	var flee: float = float(Balance.PHANTOMS["echo"]["light_flee"])
	var best: Vector2i = door + Vector2i(-4, -2)
	var bd: int = 1 << 30
	for y in range(door.y - 4, door.y + 1):
		for x in range(door.x - 8, door.x - 1):
			var c: Vector2i = Vector2i(x, y)
			if not _open(c) or World.light_at(c) > flee:
				continue
			if not _open(c + Vector2i(0, 1)):
				continue
			var d: int = absi(c.x - door.x) + absi(c.y - (door.y - 1))
			if d < bd:
				bd = d
				best = c
	return best


func _open(c: Vector2i) -> bool:
	if not World.in_bounds(c.x, c.y):
		return false
	if World.machines.has(c):
		return false
	return not World.is_solid_cell(c)


## Тёмный воздух у правого края лагеря, над холмом: вторая сторона волн.
## Свет прожектора и ламп сюда не достаёт — эхо выходит не в бегство.
func _right_spot() -> Vector2i:
	var b: Vector2i = World.beacon_cell
	var flee: float = float(Balance.PHANTOMS["echo"]["light_flee"])
	for x in range(b.x + 18, b.x + 28):
		for y in range(b.y - 5, b.y):
			var c: Vector2i = Vector2i(x, y)
			if _open(c) and _open(c + Vector2i(0, -1)) and World.light_at(c) <= flee:
				return c
	return Vector2i(b.x + 20, b.y - 4)


func _release(spot: Vector2i, after: float, kind: String = "echo", n: int = 1) -> void:
	_echoes.append({"t": after, "spot": spot, "ph": null, "led": false, "kind": kind, "n": n,
			"made": [], "wave": _wave_at(after)})


## Номер волны (с 1) по секунде выхода.
func _wave_at(t: float) -> int:
	var k: int = 0
	for i in WAVES.size():
		if t + 0.001 >= float(WAVES[i]["at"]):
			k = i + 1
	return k


## Пёс говорит про волну за WARN_SEC до неё; первую — сам выход ночи.
func _announce() -> void:
	while _warned < WAVES.size() and _night_t >= float(WAVES[_warned]["at"]) - WARN_SEC:
		_warned += 1
		match _warned:
			2:
				announce("ВОЛНА 2 ИЗ 3", "Справа эхо и рой! Жуков свет не пугает — бей их у горелки.",
						World.cell_to_world(_right_spot()))
			3:
				announce("ВОЛНА 3 ИЗ 3", "Последняя волна! Эхо с двух сторон, рой снова у горелок.",
						World.cell_to_world(_right_spot()))
	while waves_out < WAVES.size() and _night_t >= float(WAVES[waves_out]["at"]):
		waves_out += 1


func _steer(delta: float) -> void:
	var hero = Game.player
	if hero == null or not is_instance_valid(hero):
		return
	var flee: float = float(Balance.PHANTOMS["echo"]["light_flee"])
	var lamp: Pharos = _pharos()
	if lamp != null and lamp.color == Beams.Y and lamp.active and not lamp.lamp_off and lamp._lit:
		if not _echoes.is_empty():
			lamp_lit = true
	_announce()
	for e in _echoes:
		e["t"] = float(e["t"]) - delta
		if String(e["kind"]) == "swarm":
			# Рой не ведём: он сам ищет горящую горелку (SWARM_SEEK_PX).
			if float(e["t"]) <= 0.0 and not bool(e["led"]):
				e["led"] = true
				e["made"] = Threat.spawn_phantom("swarm", World.cell_to_world(e["spot"]), {"pack": int(e["n"])})
				UI.flash_ring(World.cell_to_world(e["spot"]), Color(1.0, 0.55, 0.3))
			continue
		# Убитое рукой эхо уже освобождено: приводить его к Phantom нельзя.
		var raw = e["ph"]
		var ph: Phantom = raw as Phantom if raw != null and is_instance_valid(raw) else null
		if ph == null or not ph.alive:
			if float(e["t"]) <= 0.0 and not bool(e["led"]):
				var made: Array = Threat.spawn_phantom("echo", World.cell_to_world(e["spot"]), {})
				if not made.is_empty():
					e["ph"] = made[0]
					e["led"] = true
					e["made"] = made
					ph = made[0]
			else:
				continue
		var dist: float = ph.global_position.distance_to(hero.global_position)
		if dist <= HIT_PX or hero.hp < hero.max_hp() - 0.5:
			if not echo_struck:
				echo_struck = true
				strike_at = _night_t
		if ph.state == Phantom.St.FLEE:
			if strike_at < 0.0:
				strike_at = _night_t
			continue
		if World.light_at(World.world_to_cell(ph.global_position)) > flee:
			continue
		var at: Vector2 = hero.global_position
		if ph.approach_t > 1.0 and ph.approach_at.distance_to(at) < 24.0:
			continue
		ph.approach(APPROACH_SEC, at)


## Воздух на линиях лучей главы: полка, сход красного, выход смесителя до маяка.
func _clear_lane() -> void:
	var b: Vector2i = World.beacon_cell
	# Полоса над полом и ряд зеркала: панели лагеря и лампы луч не пропускают.
	for y in [b.y - 5, b.y - 4, b.y - 3, b.y - 2, b.y - 1]:
		for x in range(b.x + 3, b.x + 14):
			if World.machines.has(Vector2i(x, y)):
				continue
			if World.get_tile(x, y) != IDs.T.AIR:
				World.set_tile(x, y, IDs.T.AIR)
