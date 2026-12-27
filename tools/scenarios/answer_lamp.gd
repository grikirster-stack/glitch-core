extends ScenarioBase
## «Отзовись!» светом: снизу отвечают и лампе (Knock.lamp_called, LightCall; ADR-039, docs/home-yard.md).
##  * позывной лампы — две короткие вспышки и одна длинная, в темпе лапы или схемы; мигалка, рассвет, одна или
##    три короткие — не он;
##  * страница тетради «Отзовись!» встаёт по призраку и мигает сама: 5, 5 и 10 тактов, пианино поют «соль,
##    соль, до»; днём внизу спят — тихо;
##  * вечером снизу отвечают прямо под лампой: два коротких, один длинный; слова об этом — один раз; схема
##    зовёт весь вечер, а отвечают ей всё реже;
##  * рычагом тоже можно: после тишины отвечают сразу; не тот ритм, первого стука ещё не было, рядом никого,
##    мастерская — тихо;
##  * лампа вместо колокольчика — это ответ на первый стук: Пушок посылает к дневнику, утром ждёт росток;
##  * совет в тетради — кто ещё не пробовал и у кого есть своя лампа; сохранение, файл до лампы;
##  * чужой край: снизу отвечают тому, кто нашёл там кусочек письма Первой семёрки.

const SLOT: String = "answer_lamp_scn"
## Позывной рычагом: секунды вспышек.
const CALL: Array[float] = [0.3, 0.3, 1.2]
## Круг схемы в тактах: плюс — лампа горит, минус — темно.
const ROUND: Array[int] = [5, -5, 5, -5, 10, -10]
## Клетка лампы на площадке с рычагом и ширина площадки.
const LAMP_X: int = 6
const PAD_W: int = 14

var _o: Vector2i = Vector2i.ZERO
var _slot0: String = ""
var _seed0: int = 0
var _diary: PlayDiary = null


func run() -> void:
	_slot0 = Save.slot
	_seed0 = World.world_seed
	Save.slot = SLOT
	player.invuln = 1.0e9
	World.yard_skip = false
	World.village_force = World.V_SURFACE
	Knock.staged = true
	RollCall.staged = true
	_make()
	_o = Vector2i(World.W / 2 - 70, 14)
	_diary = PlayDiary.new()
	_diary.hero = player
	_diary.start()
	await wait(0.3)
	_rhythms()
	await _scheme()
	await _by_paw()
	await _instead_of_bell()
	_advice()
	_saved()
	await _in_snow()
	_done()


func _done() -> void:
	_diary.stop()
	Knock.staged = false
	RollCall.staged = false
	World.village_force = -1
	clear_input()
	for b in Biomes.ORDER:
		Save.remove(Game.voyage.park_slot(b))
	Save.remove(SLOT)
	Save.slot = _slot0
	World.biome = Biomes.MEADOW
	_make()
	finish()


# ---------------------------------------------------------------- ПОМОЩНИКИ

func _make() -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.generate(_seed0)
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	Game.time_of_day = 0.3
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


func _dusk() -> void:
	Game.time_of_day = Balance.DUSK_START + 0.001


## Пустая каменная площадка в небе, котик на ней.
func _pad() -> void:
	GhostPlan.stop()
	var box: Rect2i = Rect2i(_o - Vector2i(3, 6), Vector2i(PAD_W + 6, 12))
	for c in World.machines.keys():
		if box.has_point(c):
			remove_machine(c)
	clear_box(box.position, box.size.x, box.size.y)
	for x in range(box.position.x, box.end.x):
		World.set_tile(x, _o.y + 1, IDs.T.STONE)
	stand_at_cell(_o + Vector2i(4, 0))
	UI.hud.clear_notes()


## Огонёк с углём, рычаг и лампа в ряд.
func _lever_pad() -> Lever:
	_pad()
	(put_machine("Ember", _o, 0) as Ember).add_coal(Balance.EMBER_FUEL_MAX)
	put_machine("SignalLamp", _o + Vector2i(LAMP_X, 0), 0)
	return put_machine("Lever", _o + Vector2i(2, 0), 0) as Lever


## Мигнуть рычагом: вспышки spans, с, и темнота между ними.
func _flash(lever: Lever, spans: Array = CALL) -> void:
	for sec in spans:
		lever.interact(player)
		await wait(float(sec))
		lever.interact(player)
		await wait(0.4)


## Ответ снизу, который зазвучит за sec секунд (null — тихо).
func _hears(sec: float = 1.0) -> KnockFx:
	return KnockFx.live if await wait_until(func() -> bool: return KnockFx.playing(), sec) else null


func _rung() -> bool:
	return await wait_until(func() -> bool: return not KnockFx.playing(), 8.0)


## Под лампой в клетке c стучат позывной: два коротких, один длинный, и колокольчик ни при чём.
func _is_answer(fx: KnockFx, c: Vector2i) -> bool:
	return fx != null and fx._pool_at == World.cell_to_world(c + Vector2i(0, KnockFx.UNDER)) \
			and fx.score.map(func(hit: Array) -> Array: return [int(hit[1]), bool(hit[2])]) \
			== [[KnockFx.BELOW, false], [KnockFx.BELOW, false], [KnockFx.BELOW, true]]


## Прежний ответ отзвучал, и лампа будто молчит дольше LAMP_GAP: следующий зов — первый. Настоящую тишину
## ждём один раз, в _by_paw.
func _hush() -> void:
	await _rung()
	Game.knock._lamp_call = -INF
	UI.hud.clear_notes()


func _told(key: String) -> int:
	return int(_diary.totals.get("story", {}).get(PlayDiary.STORY_WORDS[key], 0))


func _notes() -> String:
	return " | ".join(PackedStringArray(note_texts()))


# ---------------------------------------------------------------- РИТМ

## Сколько раз сложился позывной: spans — такты по очереди, горит и не горит.
func _heard(spans: Array) -> int:
	var ear: LightCall = LightCall.new()
	var n: int = 0
	for i in spans.size():
		for tick in int(spans[i]):
			n += int(ear.hear(i % 2 == 0))
	return n


func _rhythms() -> void:
	var cases: Array = [
		["схема, три круга", [5, 5, 5, 5, 10, 10, 5, 5, 5, 5, 10, 10, 5, 5, 5, 5, 10, 10], 3],
		["быстрая лапа", [1, 2, 2, 1, 9, 1], 1],
		["медленная лапа", [8, 15, 7, 14, 40, 5], 1],
		["схему включили с середины", [10, 10, 5, 5, 5, 5, 10, 10], 1],
		["короткая, короткая", [4, 4, 4, 40], 0],
		["одна короткая", [4, 4, 12, 9], 0],
		["три короткие", [4, 4, 4, 4, 4, 4, 12, 9], 0],
		["длинная опоздала", [4, 4, 4, 20, 12, 9], 0],
		["мигалка 1 с", [10, 10, 10, 10, 10, 10, 10, 10], 0],
		["мигалка 0,2 с", [2, 2, 2, 2, 2, 2, 2, 2, 2, 2], 0],
		["горит весь день", [2400, 5], 0],
		["вторая длинная — уже новый счёт", [4, 4, 4, 4, 12, 4, 12, 4], 1],
	]
	var bad: Array = []
	for c in cases:
		if _heard(c[1]) != int(c[2]):
			bad.append("%s: %d вместо %d" % [c[0], _heard(c[1]), c[2]])
	ok("позывной лампы — ровно две короткие вспышки и длинная, в любом темпе", bad.is_empty(), " | ".join(PackedStringArray(bad)))
	var below: Knock = Knock.new()
	var turns: Array = []
	for sec in range(0, 100, 4):   # схема зовёт раз в четыре секунды
		if below._lamp_turn(float(sec)):
			turns.append(sec)
	var waited: bool = below._lamp_turn(99.0)
	ok("схеме отвечают всё реже, а после тишины — сразу", turns == [0, 8, 20, 40, 80] and not waited
			and below._lamp_turn(99.0 + Knock.LAMP_GAP), str(turns))


# ---------------------------------------------------------------- СХЕМА

func _scheme() -> void:
	_pad()
	Game.knock.state = Knock.St.DONE
	Game.knock.rang = Game.day_number
	var g: GhostPlan = GhostPlan.start(SchemeBook.PAGES[SchemeAdvice.page_of(SchemeAdvice.ANSWER)], _o)
	for e in g.cells.duplicate():
		MachineBase.place_machine(String(e["kind"]), e["c"])
	await wait(0.5)
	var lamp: SignalLamp = World.machines.get(_o + Vector2i(4, 0)) as SignalLamp
	ok("страница «Отзовись!» собралась по призраку", g.pending() == 0 and lamp != null, "осталось %d" % g.pending())
	for x in [0, 9]:
		(World.machines[_o + Vector2i(x, 0)] as Ember).add_coal(Balance.EMBER_FUEL_MAX)
	await wait(4.5)   # первый круг неровный: линия задержки ещё пустая
	var seen: Dictionary = await _watch(lamp, 9.5)
	ok("лампа сама мигает «коротко, коротко, длинно», а пианино поют «соль, соль, до»", _is_round(seen["runs"], ROUND)
			and _is_round(seen["notes"], [4, 4, 7]), "%s | %s" % [str(seen["runs"]), str(seen["notes"])])
	ok("днём внизу спят: схема зовёт, а в ответ тихо", not bool(seen["knock"]) and Game.knock.lamp == 0)
	UI.hud.clear_notes()
	_dusk()
	var fx: KnockFx = await _hears(5.0)
	ok("вечером снизу отвечают прямо под лампой: два коротких, один длинный", _is_answer(fx, lamp.cell),
			"" if fx == null else "%s, %s" % [str(fx.score), str(World.world_to_cell(fx._pool_at) - lamp.cell)])
	var t0: float = now()
	await _rung()
	ok("в ленте сказано, что это было", note_has("Лампа мигнула — и снизу ответили") and Game.knock.lamp == Game.day_number
			and _told("lamp") == 1, _notes())
	UI.hud.clear_notes()
	var again: bool = await _hears(8.0) != null
	var pause: float = now() - t0
	await _rung()
	ok("схема зовёт каждые четыре секунды, а второй ответ — через восемь и без слов", again and absf(pause - 8.0) < 0.5
			and not note_has("Лампа мигнула") and _told("lamp") == 1, "%.1f с | %s" % [pause, _notes()])


## Смотреть на лампу sec секунд: сколько тактов она горит и не горит (runs), что поют пианино (notes) и
## стучали ли снизу (knock).
func _watch(lamp: SignalLamp, sec: float) -> Dictionary:
	var pianos: Array = World.machines.values().filter(func(m) -> bool: return m is MeowPiano and absi((m as MeowPiano).cell.x - lamp.cell.x) == 1)
	var plays: Array = pianos.map(func(m) -> int: return (m as MeowPiano).plays)
	var out: Dictionary = {"runs": [], "notes": [], "knock": false}
	var was: bool = lamp.lit_color != 0
	var from: int = World.beams.logic_tick
	var t0: float = now()
	while now() - t0 < sec:
		await await_frame()
		out["knock"] = bool(out["knock"]) or KnockFx.playing()
		for i in pianos.size():
			if (pianos[i] as MeowPiano).plays != int(plays[i]):
				plays[i] = (pianos[i] as MeowPiano).plays
				(out["notes"] as Array).append((pianos[i] as MeowPiano).dir)
		var lit: bool = lamp.lit_color != 0
		if lit != was:
			(out["runs"] as Array).append((World.beams.logic_tick - from) * (1 if was else -1))
			from = World.beams.logic_tick
			was = lit
	(out["runs"] as Array).pop_front()   # первый отрезок начался до нас
	return out


## Повторяется ли в got круг one — не меньше двух раз подряд, с любого места.
func _is_round(got: Array, one: Array) -> bool:
	if got.size() < one.size() * 2:
		return false
	for shift in one.size():
		if range(got.size()).all(func(i: int) -> bool: return int(got[i]) == int(one[(i + shift) % one.size()])):
			return true
	return false


# ---------------------------------------------------------------- РЫЧАГ

func _by_paw() -> void:
	var lever: Lever = _lever_pad()
	var lamp: Vector2i = _o + Vector2i(LAMP_X, 0)
	await wait(Knock.LAMP_GAP + 0.5)
	_dusk()
	await _flash(lever)
	ok("мигнул рычагом после тишины — ответили сразу", _is_answer(await _hears(), lamp))
	await _hush()
	_dusk()
	await _flash(lever, [0.3, 1.2])
	var short: KnockFx = await _hears()
	await wait(2.0)
	await _flash(lever, [0.3, 0.3, 0.3, 1.2])
	ok("не тот ритм — тихо", short == null and await _hears() == null)
	Game.knock.state = Knock.St.QUIET
	_dusk()
	await _flash(lever)
	ok("снизу ещё ни разу не стучали — тихо", await _hears() == null)
	Game.knock.state = Knock.St.DONE
	Game.creative = true
	_dusk()
	await _flash(lever)
	var workshop: KnockFx = await _hears()
	Game.creative = false
	ok("в мастерской — тихо", workshop == null)
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	_dusk()
	await _flash(lever)
	var alone: KnockFx = await _hears()
	stand_at_cell(_o + Vector2i(4, 0))
	_dusk()
	await _flash(lever)
	ok("котика рядом нет — лампе не отвечают; вернулся — отвечают сразу", alone == null and _is_answer(await _hears(), lamp),
			"до котика %d клеток" % absi(World.world_to_cell(World.spawn_point).x - lamp.x))
	await _hush()


# ---------------------------------------------------------------- ВМЕСТО КОЛОКОЛЬЧИКА

func _instead_of_bell() -> void:
	var lever: Lever = _lever_pad()
	Game.knock.reset()
	Tech.reset()
	Game.knock.state = Knock.St.CALLED
	Game.knock.rang = Game.day_number
	await _hush()
	_dusk()
	await _flash(lever)
	var fx: KnockFx = await _hears()
	ok("на первый стук можно ответить и лампой", _is_answer(fx, _o + Vector2i(LAMP_X, 0)) and Game.knock.state == Knock.St.ANSWERED
			and Game.knock.answered == Game.day_number, "состояние %d" % Game.knock.state)
	var busy: String = String(Game.knock.call_card(player).get("text", ""))
	await _rung()
	ok("отзвучало — слова про лампу, а Пушок и карточка посылают к дневнику", note_has("Лампа мигнула")
			and note_has("Ищи конверт над терминалом") and busy == "Ответь на стук"
			and String(Game.knock.call_card(player).get("text", "")) == "Прочитай терминал", "%s | %s" % [busy, _notes()])
	ok("в дневнике игры и в хронике мира это ответ на стук", _told("answer") == 1
			and " | ".join(Chronicle.lines()).count("На стук снизу ответили") == 1, " | ".join(Chronicle.lines()))
	Game.day_number += 1
	Game.time_of_day = 0.3
	ok("утром под колокольчиком ждёт росток", await wait_until(func() -> bool: return Game.knock.state == Knock.St.GIFT, 3.0))


# ---------------------------------------------------------------- СОВЕТ И СОХРАНЕНИЕ

func _advised() -> bool:
	return SchemeAdvice.picks(player).any(func(e: Dictionary) -> bool: return String(e["title"]) == SchemeAdvice.ANSWER)


func _advice() -> void:
	var lamp: SignalLamp = World.machines.get(_o + Vector2i(LAMP_X, 0)) as SignalLamp
	var tried: bool = _advised()
	Game.knock.lamp = 0
	lamp.placed_by = WormPets.uid_of(player)
	var mine: bool = _advised()
	for side in [Vector2i.LEFT, Vector2i.RIGHT]:
		put_machine("Piano", lamp.cell + side, 0)
	var built: bool = _advised()
	for side in [Vector2i.LEFT, Vector2i.RIGHT]:
		remove_machine(lamp.cell + side)
	Game.knock.state = Knock.St.CALLED
	var bell_first: bool = _advised()
	Game.knock.state = Knock.St.QUIET
	var early: bool = _advised()
	Game.knock.state = Knock.St.DONE
	lamp.placed_by = 777
	var alien: bool = _advised()
	remove_machine(lamp.cell)
	var none: bool = _advised()
	ok("совет — у кого своя лампа и кто ею ещё не звал; схема уже стоит или зовёт колокольчик — молчит", mine
			and not tried and not built and not bell_first and not early and not alien and not none,
			str([mine, tried, built, bell_first, early, alien, none]))


func _saved() -> void:
	Game.knock.lamp = 4
	var saved: Dictionary = Game.save_state()
	Game.knock.reset()
	Game.load_state(saved)
	var back: int = Game.knock.lamp
	(saved["knock"] as Dictionary).erase("lamp")
	Game.load_state(saved)
	ok("сохранение помнит, что лампе уже отвечали; файл до лампы — ещё нет", back == 4 and Game.knock.lamp == 0
			and Game.knock.state == Knock.St.DONE, "%d, %d" % [back, Game.knock.lamp])
	Game.knock.lamp = 4
	var joined: Dictionary = (Save.gather_join()["game"] as Dictionary).get("knock", {})
	ok("гостю чужая память о лампе не едет: ему об этом скажут самому", int(joined.get("state", -1)) == Knock.St.DONE
			and not joined.has("lamp") and Game.knock.lamp == 4, str(joined))


# ---------------------------------------------------------------- ЧУЖОЙ КРАЙ

func _in_snow() -> void:
	var flew: bool = Game.voyage.travel(Biomes.SNOW)
	await wait(0.3)
	var lever: Lever = _lever_pad()
	await _hush()
	_dusk()
	await _flash(lever)
	var before: KnockFx = await _hears()
	for t in World.terminals:
		if Tech.letter_parts(0) == 0:
			player._read_terminal(t)
	await _hush()
	_dusk()
	await _flash(lever)
	var fx: KnockFx = await _hears()
	ok("в Снегу отвечают тому, кто нашёл кусочек письма: маяк отсюда видят", flew and not Knock.enabled() and before == null
			and Tech.letter_parts(0) == 1 and _is_answer(fx, _o + Vector2i(LAMP_X, 0)),
			"прилетел %s, кусочков %d, без письма %s" % [flew, Tech.letter_parts(0), str(before)])
	await _rung()
	ok("и говорят об этом, а домашние дела сюда не зовут", note_has("Лампа мигнула") and not note_has("Пушок")
			and Game.knock.state == Knock.St.QUIET and Game.knock.save_state().get("lamp") == Game.day_number, _notes())
