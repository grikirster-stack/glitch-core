extends ScenarioBase
## Замок на копилку и четыре схемы тетради (docs/adr/0036-farm-light.md, #1516).
##  * чистый красный луч запирает копилку, зелёный, жёлтый и белый — нет; хватает огонька;
##  * под замком тени за ночь вытащат две рыбки, а не пять; луч погас — снова пять;
##  * хозяин кладёт рыбки, работник берёт плату и под замком;
##  * утром хозяину сказано, что замок помог, а без замка — чем защититься;
##  * «Копилка под замком», «Гости ночи», «Рывок рыбака», «Светофор двора» строятся и работают;
##  * новые строки переведены и влезают в ленту на шести языках.

const Fair = preload("res://scripts/world/neighbor_fair.gd")
const FLOOR_W: int = 30
const HELD: String = "Ночью тени унесли из копилки %s. Замок не дал взять больше."
const OPEN: String = "Ночью тени унесли из копилки %s. Поможет пост сторожа или красный луч на копилку."
const RAID: String = "Копилка под замком: унесёшь не больше одной рыбки. Оставайся рядом 7 секунд."

var _o: Vector2i = Vector2i.ZERO
var _uid: int = 0
var _day0: int = 0


func run() -> void:
	Game.rivalry_pilot = false
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	_uid = WormPets.uid_of(player)
	_day0 = Game.day_number
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 70, 14)
	_clear_yard()
	stand_at_cell(_o + Vector2i(24, 0))
	Game.workers_waiting.clear()
	Game.farm.clear()
	await wait(0.3)
	await _lock()
	await _scheme_lock()
	await _scheme_guests()
	await _scheme_lights()
	await _scheme_rush()
	_fits()
	_cleanup()
	finish()


# ------------------------------------------------------------------ ПЛОЩАДКА

func _clear_yard() -> void:
	for x in range(_o.x - 3, _o.x + FLOOR_W + 3):
		for y in range(_o.y - 6, _o.y + 5):
			World.set_tile(x, y, IDs.T.AIR if y <= _o.y else IDs.T.STONE)
			World.set_fluid(Vector2i(x, y), 0)


func _wipe() -> void:
	for c in World.machines.keys():
		if absi((c as Vector2i).x - _o.x) <= FLOOR_W and absi((c as Vector2i).y - _o.y) <= 6:
			if World.machines[c] is FishPail:
				(World.machines[c] as FishPail).fish = 0
			remove_machine(c)


func _find(kind: String, nth: int = 0) -> MachineBase:
	var found: Array = []
	for c in World.machines:
		if absi((c as Vector2i).x - _o.x) <= FLOOR_W and absi((c as Vector2i).y - _o.y) <= 6 \
				and String(World.machines[c].kind) == kind:
			found.append(World.machines[c])
	found.sort_custom(func(a, b) -> bool: return a.cell.x < b.cell.x)
	return found[nth] if nth < found.size() else null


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


func _until(check: Callable, sec: float = 3.0) -> bool:
	return await wait_until(check, sec)


func _night() -> void:
	Game.time_of_day = Balance.NIGHT_START + 0.03


## Тени таскают, пока дают: сколько рыбок ушло.
func _drain(pail: FishPail) -> int:
	var n: int = 0
	while n < 20 and pail.rob():
		n += 1
	return n


# ------------------------------------------------------------------ ЗАМОК

func _lock() -> void:
	var ember: Ember = put_machine("Ember", _o, 0) as Ember
	ember.add_coal(Balance.EMBER_FUEL_MAX)
	ember.set_color(Beams.R)
	var lever: Lever = put_machine("Lever", _o + Vector2i(2, 0), 0) as Lever
	var pail: FishPail = put_machine("Pail", _o + Vector2i(4, 0), 0) as FishPail
	pail.stamp(player)
	pail.fish = 20
	await wait(0.4)
	ok("луча нет — замка нет", not pail.locked)
	lever.set_on(true)
	ok("красный луч огонька запер копилку", await _until(func() -> bool: return pail.locked))
	ok("подсказка говорит о замке", pail.logic_hint().contains("под замком"), pail.logic_hint())
	var others: PackedStringArray = []
	for color in [Beams.G, Beams.B, Beams.R | Beams.G, Beams.W]:
		ember.set_color(color)
		await wait(0.4)
		if pail.locked:
			others.append(str(color))
	ok("зелёный, синий, жёлтый и белый не запирают", others.is_empty(), ", ".join(others))
	ember.set_color(Beams.R)
	await _until(func() -> bool: return pail.locked)
	ok("хозяин кладёт рыбки и под замком", pail.deposit(player, 2) and pail.fish == 22)
	ok("работник берёт плату и под замком", FishPail.pay(pail, _uid, Balance.WORKER_PAY) and pail.fish == 22 - Balance.WORKER_PAY)
	pail.fish = 20
	ok("днём тени не крадут", _drain(pail) == 0)
	_night()
	var under: int = _drain(pail)
	ok("ночь под замком: тени вытащили две рыбки", pail.locked and under == Balance.PAIL_LOCK_LOSS and pail.fish == 20 - under,
			str(under))
	pail.give_back(1)
	ok("тень спугнули — рыбка вернулась, и предел ночи это помнит", pail.fish == 19 and _drain(pail) == 1)
	UI.hud.clear_notes()
	Game.day_number += 1
	Game.time_of_day = 0.3
	await wait(0.2)
	ok("утром сказано, что замок помог", note_has("Замок не дал"), " | ".join(PackedStringArray(note_texts())))
	# Луч гаснет посреди ночи — предел снова пять.
	pail.fish = 20
	_night()
	under = _drain(pail)
	lever.set_on(false)
	var opened: bool = await _until(func() -> bool: return not pail.locked)
	var rest: int = _drain(pail)
	ok("луч погас — тени добрали до пяти за ночь", opened and under == Balance.PAIL_LOCK_LOSS
			and under + rest == Balance.PAIL_NIGHT_LOSS, "%d + %d" % [under, rest])
	UI.hud.clear_notes()
	Game.day_number += 1
	Game.time_of_day = 0.3
	await wait(0.2)
	ok("утром сказано, чем защититься", note_has("пост сторожа или красный луч"), " | ".join(PackedStringArray(note_texts())))


# ------------------------------------------------------------------ СХЕМЫ

func _scheme_lock() -> void:
	var built: bool = await _build("Копилка под замком")
	var pail: FishPail = _find("Pail") as FishPail
	ok("«Копилка под замком» встала по призраку", built and pail != null)
	if pail == null:
		return
	pail.stamp(player)
	pail.fish = 20
	_night()
	await wait(0.8)
	var free: bool = not pail.locked
	var foe: Node = spawn_phantom_at(pail.global_position + Vector2(-24.0, -20.0), "shade")
	var shut: bool = await _until(func() -> bool: return pail.locked)
	foe.queue_free()
	var back: bool = await _until(func() -> bool: return not pail.locked)
	ok("врага нет — копилка открыта, подошёл — заперта, ушёл — открыта", free and shut and back, "%s %s %s" % [free, shut, back])
	# Настоящая тень: сама тянется к копилке и успевает не больше двух рыбок за ночь. Рыбки держит она.
	var before: int = pail.fish
	var thieves: Array = []
	for i in 3:
		thieves.append(spawn_phantom_at(pail.global_position + Vector2(-20.0 + 20.0 * float(i), -18.0), "shade"))
	var stole: bool = await _until(func() -> bool: return pail.fish < before, 20.0)
	await wait(Balance.SHADE_DRAIN_PERIOD * 3.0)
	ok("три тени у копилки: ушло не больше двух рыбок", stole and before - pail.fish <= Balance.PAIL_LOCK_LOSS
			and pail.robbed <= Balance.PAIL_LOCK_LOSS, "%d → %d" % [before, pail.fish])
	for t in thieves:
		if is_instance_valid(t):
			t.queue_free()
	await wait(0.3)
	pail.robbed = 0
	Game.time_of_day = 0.3


func _scheme_guests() -> void:
	var built: bool = await _build("Гости ночи")
	var counter: BeamCounter = _find("Counter") as BeamCounter
	ok("«Гости ночи» встала по призраку", built and counter != null)
	if counter == null:
		return
	await wait(0.6)
	var steps: Array = [counter.value]
	for i in 2:
		var foe: Node = spawn_phantom_at(counter.global_position + Vector2(-20.0, -20.0), "echo")
		await wait(1.0)
		foe.queue_free()
		await wait(0.8)
		steps.append(counter.value)
	ok("каждый гость прибавил один", steps == [0, 1, 2], str(steps))


func _scheme_rush() -> void:
	ok("нейрон страницы упакован, как его пакует игра", SchemeBook.RUSH_NEURON
			== Neuron.pack(PackedInt32Array([0, 0, 1, -1]), 1), str(SchemeBook.RUSH_NEURON))
	Game.fair.command(player, Fair.Act.JOIN)
	Game.fair._yards[Fair.ANGLER]["history"] = [18, 18, 24]
	var y: Dictionary = Game.fair._yards[Game.fair._members[_uid]]
	y["phase"] = Fair.Phase.PLAY
	y["target"] = Fair.ANGLER
	y["focus"] = 0
	y["ready"] = true
	var built: bool = await _build("Рывок рыбака")
	var rod: WorkRod = _find("Rod") as WorkRod
	var nerve: Neuron = _find("Neuron") as Neuron
	ok("«Рывок рыбака» встала по призраку", built and rod != null and nerve != null and nerve.weights[2] == 1
			and nerve.weights[3] == -1 and nerve.threshold == 1)
	if rod == null or nerve == null:
		return
	for i in 2:
		(_find("Sensor", i) as BeamSensor).placed_by = _uid
	rod.stamp(player)
	for x in range(rod.cell.x + 2, rod.cell.x + 7):
		for dy in [1, 2]:
			World.set_tile(x, rod.cell.y + dy, IDs.T.AIR)
			World.set_fluid(Vector2i(x, rod.cell.y + dy), World.FLUID_MAX)
	rod._look()
	var said: PackedStringArray = []
	rod.body()["fish"] = float(rod.fish_cap)
	said.append(str(await _until(func() -> bool: return rod.told_call(), 5.0)))
	rod.body()["fish"] = 1.0
	said.append(str(await _until(func() -> bool: return not rod.told_call(), 5.0)))
	rod.body()["fish"] = float(rod.fish_cap)
	said.append(str(await _until(func() -> bool: return rod.told_call(), 5.0)))
	Game.fair.record(_uid, "fish", 6)
	Game.fair.record(_uid, "stall", 4)
	said.append(str(await _until(func() -> bool: return not rod.told_call(), 5.0)))
	ok("отстаёшь и рыба есть — зовёт, рыбы мало — нет, рыба выросла — снова, вырвался вперёд — нет",
			said == PackedStringArray(["true", "true", "true", "true"]) and rod.fish_cap > 0, "%s, предел %d" % [" ".join(said), rod.fish_cap])
	ok("удочка под зелёным не стоит", not rod.told_stop())


func _scheme_lights() -> void:
	var built: bool = await _build("Светофор двора")
	var pail: FishPail = _find("Pail") as FishPail
	var box: OrderBox = _find("OrderBox") as OrderBox
	var lamp: SignalLamp = _find("SignalLamp") as SignalLamp
	var stands: PackedStringArray = []
	for c in World.machines:
		if absi((c as Vector2i).x - _o.x) <= FLOOR_W and absi((c as Vector2i).y - _o.y) <= 6:
			stands.append("%s%s:%d" % [World.machines[c].kind, str(c - _o), int(World.machines[c].dir)])
	ok("«Светофор двора» встала по призраку", built and pail != null and box != null and lamp != null, " ".join(stands))
	if pail == null or box == null or lamp == null:
		return
	pail.stamp(player)
	await wait(0.8)
	var seen: Array = [lamp.lit_color]
	box.set_order(0, IDs.I.GLASS)
	await wait(1.0)
	seen.append(lamp.lit_color)
	pail.fish = Balance.PAIL_CAP
	await wait(1.0)
	seen.append(lamp.lit_color)
	box.put(IDs.I.GLASS, box.target(IDs.I.GLASS))
	await wait(1.0)
	seen.append(lamp.lit_color)
	pail.fish = 3
	await wait(1.0)
	seen.append(lamp.lit_color)
	ok("порядок — темно, заказ — зелёная, и копилка полна — жёлтая, только копилка — красная, забрал — темно",
			seen == [0, Beams.G, Beams.R | Beams.G, Beams.R, 0], str(seen))


# ------------------------------------------------------------------ СЛОВА

func _fits() -> void:
	var bad: PackedStringArray = []
	var language: String = Tr.language()
	var pail: FishPail = FishPail.new()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for said in [Tr.pack(HELD, [FishPail.fishes_word(2)]), Tr.pack(OPEN, [FishPail.fishes_word(5)]), Tr.word(RAID)]:
			var shown: String = Tr.shown(said)
			if not fits_feed(shown) or (lang != "ru" and has_cyrillic(shown)):
				bad.append("%s: %s" % [lang, shown])
		pail.fish = 30
		pail.locked = true
		var hint: String = pail.logic_hint()
		if hint.length() > 60 or (lang != "ru" and has_cyrillic(hint)):
			bad.append("%s: %s" % [lang, hint])
		for p in SchemeBook.PAGES.slice(SchemeBook.PAGES.size() - 7):
			for key in [p["title"], p["line"]] + Array(p["steps"]):
				if lang != "ru" and has_cyrillic(Tr.s(String(key))):
					bad.append("%s: %s" % [lang, key])
	Tr.set_language(language, false)
	pail.free()
	ok("слова замка и схем переведены, строки влезают в ленту на шести языках", bad.is_empty(), " | ".join(bad))


func _cleanup() -> void:
	_wipe()
	clear_cells(_o + Vector2i(-3, -6), _o + Vector2i(FLOOR_W + 2, 4))
	Game.farm.clear()
	Game.workers_waiting.clear()
	Game.day_number = _day0
	Game.time_of_day = 0.3
	player.invuln = 0.0
	clear_input()
