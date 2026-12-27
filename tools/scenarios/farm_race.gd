extends ScenarioBase
## Датчик «ГОНКА», строка обгона и три схемы тетради (docs/adr/0036-farm-light.md, ADR-034).
##  * не участнику ярмарки режим «ГОНКА» по кругу не попадается, поставленный схемой — молчит;
##  * разминка — молчит; вражда — луч горит, пока смена не обошла прошлую смену соперника;
##  * обгон — одна строка в ленте за смену, после загрузки мира не повторяется, на рассвете — снова;
##  * плата за ночную смену возвращает двор назад, и датчик снова светит;
##  * равные очки решает дело, как в раунде; без вражды — гонка за ближайшим двором таблицы;
##    первый в таблице — молчит; «ГОНКА» автоматикой (+3 очка) не считается;
##  * «Копилка полна», «Ночь под заказ» и «Соперник впереди» строятся по призраку и работают;
##  * очки поровну — и обгон, и раунд называют дело, которое решило: «пруд побеждает прилавок»;
##  * строка обгона переведена и влезает на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const FLOOR_W: int = 30
const NOTE: String = "ты впереди"
const LEAD: String = "Вражда · ты впереди! %s в прошлой смене — %d очк., у тебя уже %d. Удержи до рассвета."
const LEAD_TIE: String = "Вражда · ты впереди! Очков поровну, по {n}, но {why}. Удержи до рассвета."
const ROUND_TIE: String = "Вражда · очки {ours}–{theirs}, но {why} · победы {wins}–{losses}. Выбери дело на завтра в журнале."

var _o: Vector2i = Vector2i.ZERO
var _uid: int = 0
var _day0: int = 0
var _sensor: BeamSensor = null
var _bench: WorkBench = null


func run() -> void:
	Game.rivalry_pilot = false
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_uid = WormPets.uid_of(player)
	_day0 = Game.day_number
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 70, 14)
	_clear_yard()
	stand_at_cell(_o + Vector2i(14, 0))
	Game.workers_waiting.clear()
	Game.farm.clear()
	await wait(0.3)
	await _quiet()
	ok("двор в ярмарке", Game.fair.command(player, Fair.Act.JOIN)["ok"])
	await _feud()
	_tie()
	await _table()
	await _schemes()
	_fits()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ПЛОЩАДКА

func _clear_yard() -> void:
	for x in range(_o.x - 3, _o.x + FLOOR_W + 3):
		for y in range(_o.y - 6, _o.y + 5):
			World.set_tile(x, y, IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), 0)
		World.set_tile(x, _o.y + 1, IDs.T.STONE)


func _put(kind: String, x: int, dir: int = 0) -> MachineBase:
	var m: MachineBase = put_machine(kind, _o + Vector2i(x, 0), dir)
	if m == null:
		return null
	m.placed_by = _uid
	if m.has_method("stamp"):
		m.call("stamp", player)
	return m


func _wipe() -> void:
	for c in World.machines.keys():
		if absi((c as Vector2i).x - _o.x) <= FLOOR_W and absi((c as Vector2i).y - _o.y) <= 6:
			remove_machine(c)


func _dawn() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001, false)
	Game.time_of_day = 0.3


func _me() -> Dictionary:
	return Game.fair._yards[Game.fair._members[_uid]]


func _rival() -> Dictionary:
	return Game.fair._yards[Fair.ANGLER]


## Датчик проверяет раз в SENSOR_CHECK: ждём, пока станет таким, и ещё чуть — не передумал ли.
func _lit(want: bool) -> bool:
	var reached: bool = await wait_until(func() -> bool: return _sensor.on == want, 1.5)
	await wait(BeamSensor.SENSOR_CHECK * 2.0)
	return reached and _sensor.on == want and _bench.told_call() == want


# ------------------------------------------------------------------ НЕ УЧАСТНИК

func _quiet() -> void:
	var ember: Ember = _put("Ember", 0) as Ember
	ember.add_coal(Balance.EMBER_FUEL_MAX)
	ember.set_color(Beams.G)
	_sensor = _put("Sensor", 2, 0) as BeamSensor
	_bench = _put("Bench", 4) as WorkBench
	var seen: Array = []
	for k in BeamSensor.MODES.size() - 1:
		_sensor.interact(player)
		seen.append(_sensor.dir)
	ok("не участнику ярмарки режим «ГОНКА» по кругу не попадается", not seen.has(BeamSensor.MODE_RACE)
			and _sensor.dir == 0, str(seen))
	_sensor.dir = BeamSensor.MODE_RACE
	ok("поставлен схемой — молчит", await _lit(false))


# ------------------------------------------------------------------ ВРАЖДА

func _feud() -> void:
	_sensor.dir = BeamSensor.MODE_LOW
	_sensor.interact(player)
	ok("участнику — после «ПУСТО» идёт «ГОНКА»", _sensor.dir == BeamSensor.MODE_RACE, str(_sensor.dir))
	ok("разминка до первого рассвета — гонки нет", await _lit(false))
	_dawn()
	var y: Dictionary = _me()
	y["phase"] = Fair.Phase.PLAY
	y["target"] = Fair.ANGLER
	y["focus"] = 0
	_rival()["history"] = [18, 18, 24]
	_rival()["last_focus"] = 1
	UI.hud.clear_notes()
	ok("вражда, двор ещё ничего не заработал — датчик светит, место зовёт", await _lit(true))
	Game.fair.record(_uid, "fish", 6)
	ok("очки равны, а пруд бьёт прилавок — луч погас, строка в ленте называет причину", Fair.points(y["cash"], 0) == 24
			and await _lit(false) and note_has(NOTE) and note_has("Очков поровну, по 24, но пруд побеждает прилавок"),
			" | ".join(PackedStringArray(note_texts())))
	UI.hud.clear_notes()
	Game.fair.record(_uid, "stall", 2)
	ok("отрыв растёт — лента молчит", not note_has(NOTE))
	Game.fair.restore(Game.fair.save_state().duplicate(true))
	Game.fair.record(_uid, "stall", 1)
	ok("после загрузки мира о том же не говорит", not note_has(NOTE) and await _lit(false))
	Game.fair.record(_uid, "pay", 4)
	ok("зарплата съела отрыв — датчик снова светит", await _lit(true), str(Fair.points(_me()["cash"], _me()["focus"])))
	ok("«ГОНКА» — не автоматика двора: очков за неё нет", Fair.light_runs(_me()["cash"]) == 0)
	_dawn()
	# Вражда могла закончиться на рассвете: ставим второй раунд сами.
	y = _me()
	y["phase"] = Fair.Phase.PLAY
	y["target"] = Fair.ANGLER
	_rival()["history"] = [18, 18, 12]
	_rival()["last_focus"] = 3
	UI.hud.clear_notes()
	Game.fair.record(_uid, "fish", 5)
	ok("новая смена — новая строка", note_has(NOTE))
	await wait(0.1)


## Раунд при равных очках решает дело, и строка рассвета называет какое — победителю и проигравшему одно и то же.
## Дела одинаковые или бонус не взят — ничья, строка обычная.
func _tie() -> void:
	var keep: Array = [_me().duplicate(true), _rival().duplicate(true)]
	var wrong: PackedStringArray = []
	for lane in 3:
		var beaten: int = (lane + 1) % 3
		for row in [[lane, beaten, "24–24, но %s · победы 1–0"], [beaten, lane, "24–24, но %s · победы 0–1"]]:
			var told: String = _told_round(row[0], row[1])
			if not told.contains(String(row[2]) % Fair.BEATS[lane]):
				wrong.append(told)
	ok("раунд при равных очках: сказано, какое дело победило, — и тому, кто выиграл, и тому, кто проиграл", wrong.is_empty(),
			" | ".join(wrong))
	ok("дела одинаковые или без бонуса — ничья, строка обычная", _told_round(0, 0).contains("очки 24–24 · победы 0–0")
			and _told_round(3, 1).contains("очки 24–24 · победы 0–0"))
	_me().merge(keep[0], true)
	_rival().merge(keep[1], true)
	UI.hud.clear_notes()


## Строка о раунде 24–24, где у двора взял бонус дело mine, а у соперника — theirs.
func _told_round(mine: int, theirs: int) -> String:
	var y: Dictionary = _me()
	y.merge({"phase": Fair.Phase.PLAY, "target": Fair.ANGLER, "rounds": 0, "wins": 0, "losses": 0, "history": [24],
			"last_focus": mine}, true)
	_rival().merge({"history": [24], "last_focus": theirs}, true)
	UI.hud.clear_notes()
	Game.fair._round(y)
	return " | ".join(PackedStringArray(note_texts()))


# ------------------------------------------------------------------ БЕЗ ВРАЖДЫ

func _table() -> void:
	var y: Dictionary = _me()
	y["phase"] = Fair.Phase.FREE
	y["target"] = 0
	y["history"] = [12, 12, 12]
	y["cash"] = [0, 0, 0, 0]
	y["focus"] = 0
	_rival()["history"] = [30, 30, 30]
	Game.fair._yards[Fair.MERCHANT]["history"] = [15, 15, 15]
	var goal: int = Fair.shift_goal(y["history"], 15)
	UI.hud.clear_notes()
	ok("без вражды — гонка за ближайшим двором выше", await _lit(true), "цель смены %d" % goal)
	Game.fair.record(_uid, "fish", 6)
	ok("смены хватает, чтобы его обойти, — луч погас, строки о вражде нет", Fair.points(y["cash"], 0) >= goal
			and await _lit(false) and not note_has(NOTE), "%d из %d" % [Fair.points(y["cash"], 0), goal])
	y["cash"] = [0, 0, 0, 0]
	y["history"] = [40, 40, 40]
	ok("первый в таблице — молчит", await _lit(false))
	y["history"] = [12, 12, 12]
	var was: int = _sensor.placed_by
	_sensor.placed_by = _uid + 1
	ok("датчик чужого двора гонку хозяина не показывает", await _lit(false))
	_sensor.placed_by = was
	ok("свой — показывает", await _lit(true))


# ------------------------------------------------------------------ ТЕТРАДЬ СХЕМ

func _build(title: String) -> bool:
	_wipe()
	_clear_yard()
	await wait(0.2)
	for p in SchemeBook.PAGES:
		if String(p["title"]) != title or SchemeBook.clean(p).is_empty():
			continue
		Game.creative = true
		var g: GhostPlan = GhostPlan.start(p, _o + Vector2i(5, 0))
		if g != null:
			g.build_all()
		await wait(0.8)
		Game.creative = false
		var done: bool = g != null and (not is_instance_valid(g) or g.pending() == 0)
		if is_instance_valid(g):
			g.queue_free()
		GhostPlan.active = null
		return done
	return false


func _find(kind: String) -> MachineBase:
	for c in World.machines:
		if absi((c as Vector2i).x - _o.x) <= FLOOR_W and absi((c as Vector2i).y - _o.y) <= 6 \
				and String(World.machines[c].kind) == kind:
			return World.machines[c]
	return null


func _schemes() -> void:
	# Копилка полна.
	var built: bool = await _build("Копилка полна")
	var pail: FishPail = _find("Pail") as FishPail
	var lamp: SignalLamp = _find("SignalLamp") as SignalLamp
	ok("«Копилка полна» встала по призраку", built and pail != null and lamp != null)
	if pail != null and lamp != null:
		pail.fish = Balance.PAIL_CAP - 1
		await wait(0.8)
		var dark: bool = lamp.lit_color == 0
		pail.fish = Balance.PAIL_CAP
		var lit: bool = await wait_until(func() -> bool: return lamp.lit_color != 0, 2.0)
		pail.fish = 3
		var off: bool = await wait_until(func() -> bool: return lamp.lit_color == 0, 2.0)
		ok("полна — лампа горит, забрали рыбок — погасла", dark and lit and off, "%s %s %s" % [dark, lit, off])
		pail.fish = 0
	# Ночь под заказ.
	built = await _build("Ночь под заказ")
	var box: OrderBox = _find("OrderBox") as OrderBox
	var bench: WorkBench = _find("Bench") as WorkBench
	var acc: Accumulator = _find("Accumulator") as Accumulator
	ok("«Ночь под заказ» встала по призраку", built and box != null and bench != null and acc != null)
	if box != null and bench != null and acc != null:
		box.set_order(0, IDs.I.GLASS)
		acc.stored = 60.0
		acc.color = Beams.W
		Game.time_of_day = Balance.NIGHT_START + 0.03
		var works: bool = await wait_until(func() -> bool: return bench.told_night(), 3.0)
		box.put(IDs.I.GLASS, box.target(IDs.I.GLASS))
		var rests: bool = await wait_until(func() -> bool: return not bench.told_night(), 3.0)
		Game.time_of_day = 0.3
		ok("ночь: заказ не набран — смена идёт, набран — конец смены", works and rests, "%s %s" % [works, rests])
	# Соперник впереди.
	built = await _build("Соперник впереди")
	var stall: Stall = _find("Stall") as Stall
	var sensor: BeamSensor = _find("Sensor") as BeamSensor
	ok("«Соперник впереди» встала по призраку", built and stall != null and sensor != null and sensor.dir == BeamSensor.MODE_RACE)
	if stall != null and sensor != null:
		sensor.placed_by = _uid
		stall.stamp(player)
		var calls: bool = await wait_until(func() -> bool: return stall.seller.told_call(), 3.0)
		Game.fair.record(_uid, "fish", 6)
		var ahead: bool = await wait_until(func() -> bool: return not stall.seller.told_call(), 3.0)
		ok("отстаёт — луч зовёт продавца, вырвался — погас", calls and ahead, "%s %s" % [calls, ahead])


# ------------------------------------------------------------------ СЛОВА

func _fits() -> void:
	var wide: PackedStringArray = []
	var language: String = Tr.language()
	var all: Array = [Tr.pack(LEAD, [Tr.word("Снежок"), 60, 63]), Tr.pack(LEAD, ["Котяра_Великий_1", 60, 63])]
	for lane in 3:
		var why: String = Tr.word(Fair.BEATS[lane])
		all.append(Tr.pack(LEAD_TIE, {"n": 63, "why": why}))
		all.append(Tr.pack(ROUND_TIE, {"ours": 63, "theirs": 63, "why": why, "wins": 1, "losses": 1}))
	for said in all:
		for lang in Tr.languages():
			Tr.set_language(lang, false)
			var shown: String = Tr.shown(said)
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown.replace("Котяра_Великий_1", ""))):
				wide.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("строки обгона и раунда поровну переведены и влезают в ленту на шести языках", wide.is_empty(), " | ".join(wide))


func _cleanup() -> void:
	_wipe()
	clear_cells(_o + Vector2i(-3, -6), _o + Vector2i(FLOOR_W + 2, 4))
	Game.farm.clear()
	Game.workers_waiting.clear()
	Game.day_number = _day0
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
