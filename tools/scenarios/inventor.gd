extends ScenarioBase
## Сосед-изобретатель, этап К3б (docs/adr/0009-living-universe.md, § 17): машины в рисунке
## постройки файла мира и библиотека «на вырост» — мир worlds/clockwork_yard.json.
##  * файл: машины в legend (предмет, поворот, настройки, лента пульта словами), библиотека
##    и сид разобраны без замечаний; биом мира — горы; кривые описания — ошибки словами;
##  * мир: машины стоят, повёрнуты и настроены, как в файле; забрать их нельзя, крутить можно;
##    на месте построек библиотеки — пустая площадка; сид файла ставит постройки в ряд;
##  * огонькам сосед подкидывает уголь из своего сундука и говорит об этом; ночью его штуки
##    работают;
##  * «Часовой» ходит сам: мигалка пускает заводного котика, он доходит до поста, зажигает
##    лампу и возвращается; так по кругу;
##  * «Салютная пушка»: герой встал на плитку — котик съездил и запустил салют; пока котик
##    в пути, второй раз его не пустить (плитка под ним — замок);
##  * перекрутили пульт, переписали ленту, сменили цвет огонька, увели котика, поставили
##    стену у него на пути, сняли машину — сосед всё возвращает; нет детали — ждёт, пока её
##    принесут (бесплатного подвоза нет);
##  * библиотека: прошла смена — он говорит, что придумал новое, и собирает «Шарманку» по
##    блоку и по машине из сундука; она играет; ещё смена — «Эстафета»; больше — ничего;
##    обе записаны в хронике мира (Chronicle) новыми постройками;
##  * сохранение помнит библиотеку, уголь и машины;
##  * мир без файла — без соседа.

const FILE: String = "res://worlds/clockwork_yard.json"
const SLOT: String = "inventor_test"
const WAIT: float = 60.0
const NOON: float = 0.3
## Сид из файла мира: на нём в горах все четыре постройки встают в ряд у поста.
const YARD_SEED: int = 2
const STEP: int = ClockworkConsole.Cmd.STEP
const TURN: int = ClockworkConsole.Cmd.TURN
const HOLD: int = ClockworkConsole.Cmd.WAIT
const END: int = ClockworkConsole.Cmd.END

var _seed0: int = 0
var _post: KeeperPost = null


func run() -> void:
	player.invuln = 1.0e9
	_seed0 = World.world_seed
	var plain_hash: int = hash(World.tiles)
	var src: String = _first_yard(FileAccess.get_file_as_string(FILE))
	_file(src)
	ok("файл мира применён", WorldPack.apply_text(src) == "" and WorldPack.has_keeper())
	ok("в мире без теней рассвет про тени не говорит: «Доброе утро»", is_zero_approx(WorldPack.night_danger())
			and Tr.shown(Game.dawn_line(3)) == "День 3. Доброе утро!", Tr.shown(Game.dawn_line(3)))
	_make(WorldPack.world_seed())
	await wait(0.4)
	_post = World.keeper_post()
	if _post == null:
		ok("пост соседа стоит", false)
		_restore(plain_hash)
		finish()
		return
	_placed()
	await _fuel()
	await _sentry()
	await _cannon()
	await _tamper()
	await _library()
	await _saving()
	Engine.time_scale = 1.0
	_restore(plain_hash)
	clear_input()
	finish()


# ------------------------------------------------------------------ ФАЙЛ

## «Заводной двор», каким он открылся: четыре постройки и запас под них. Остальное, что сосед
## строит теперь (поля, кольца, стена из экранов, ёлка), проверяет сценарий live_worlds.
func _first_yard(src: String) -> String:
	var j: Dictionary = JSON.parse_string(src)
	j["structures"] = (j["structures"] as Array).slice(0, 4)
	j["keeper"]["library"] = ["Шарманка", "Эстафета"]
	j["keeper"]["keeps"] = ["Часовой", "Салютная пушка", "Шарманка", "Эстафета"]
	j["keeper"]["stock"] = [["COAL", 12], ["EMBER", 6], ["PLATE", 9], ["CLOCKWORK", 4], ["BLINKER", 1],
			["SIGNAL_LAMP", 1], ["LAUNCHER", 2], ["PIANO", 8], ["DELAY", 6], ["IRON_BLOCK", 120],
			["COPPER_BLOCK", 120], ["GLASS", 40]]
	return JSON.stringify(j)


func _file(src: String) -> void:
	var r: Dictionary = WorldPack.parse(src)
	var pack: Dictionary = r["pack"]
	ok("файл мира с машинами и библиотекой разобран без ошибок и предупреждений", bool(r["ok"])
			and (r["errors"] as Array).is_empty() and (r["warnings"] as Array).is_empty(), "%s %s" % [str(r["errors"]), str(r["warnings"])])
	var st: Array = pack.get("structures", [])
	var sentry: Dictionary = st[0] if st.size() == 4 else {}
	var specs: Array = sentry.get("machines", [])
	var console: Dictionary = {}
	for s in specs:
		if String(s["kind"]) == "Clockwork":
			console = s
	var five: int = ClockworkConsole.rep(5)
	ok("машины в legend: шесть описаний у «Часового», символ — номер описания, лента пульта — словами, с блоками «повтори»",
			specs.size() == 6 and int((sentry["legend"] as Dictionary)["E"]) <= WorldPack.MACHINE_BASE
			and int(console.get("dir", -1)) == 1 and int(console.get("item", -1)) == IDs.I.CLOCKWORK
			and (console.get("state", {}) as Dictionary).get("tape") == [TURN, five, STEP, END, HOLD, TURN, five, STEP, END],
			str(console))
	var k: Dictionary = pack.get("keeper", {})
	ok("устав: библиотека «на вырост» из двух построек, за новую — через смену; держит и их; сид мира — из файла",
			k.get("library") == ["Шарманка", "Эстафета"] and int(k.get("library_days", 0)) == 1
			and (k.get("keeps", []) as Array).size() == 4 and int((pack["world"] as Dictionary).get("seed", -1)) == YARD_SEED,
			"%s, смен %s, держит %s" % [str(k.get("library")), str(k.get("library_days")), str(k.get("keeps"))])
	var land: String = String((pack["world"] as Dictionary).get("biome", ""))
	ok("свой биом: «Заводной двор» стоит в горах", land == Biomes.MOUNTAINS, "биом «%s»" % land)
	var j: Dictionary = JSON.parse_string(src)
	var wrong_item: Dictionary = j.duplicate(true)
	wrong_item["structures"][0]["legend"]["M"] = {"item": "BURNER"}
	var wrong_tape: Dictionary = j.duplicate(true)
	wrong_tape["structures"][0]["legend"]["C"]["state"]["tape"] = "шаг прыг шаг"
	var wrong_key: Dictionary = j.duplicate(true)
	wrong_key["structures"][0]["legend"]["E"]["state"] = {"permanent": false}
	var wrong_lib: Dictionary = j.duplicate(true)
	wrong_lib["keeper"]["library"] = ["Карусель"]
	var wrong_seed: Dictionary = j.duplicate(true)
	wrong_seed["world"]["seed"] = "первый"
	var e1: Array = WorldPack.parse(JSON.stringify(wrong_item))["errors"]
	var e2: Array = WorldPack.parse(JSON.stringify(wrong_tape))["errors"]
	var e3: Array = WorldPack.parse(JSON.stringify(wrong_key))["errors"]
	var e4: Array = WorldPack.parse(JSON.stringify(wrong_lib))["errors"]
	var w5: Array = WorldPack.parse(JSON.stringify(wrong_seed))["warnings"]
	ok("кривые описания — словами: не та машина, нет такой команды, чужой ключ состояния, нет такой постройки, сид не число",
			not e1.is_empty() and String(e1[0]).contains("BURNER") and String(e1[0]).contains("CLOCKWORK")
			and not e2.is_empty() and String(e2[0]).contains("«прыг»")
			and not e3.is_empty() and String(e3[0]).contains("«permanent»")
			and not e4.is_empty() and String(e4[0]).contains("«Карусель»") and String(e4[0]).contains("Часовой")
			and w5.size() == 1 and String(w5[0]).contains("world.seed"),
			"%s | %s | %s | %s | %s" % [str(e1), str(e2), str(e3), str(e4), str(w5)])
	ok("фразы по умолчанию есть и на новые случаи: «строю новое» и «несу уголь»; название постройки встаёт на место {thing}",
			KeeperRules.phrases({}, "new").size() == 2 and KeeperRules.phrases({}, "fuel").size() == 2
			and WorldPack.KEEPER_CASES.find("new") == 6 and WorldPack.KEEPER_CASES.find("fuel") == 7
			and KeeperRules.fill("{nick}, смотри: строю «{thing}»!", "Кира", "Шарманка") == "Кира, смотри: строю «Шарманка»!"
			and KeeperRules.fill("Придумал новую штуку — «{thing}».", "", "") == "Придумал новую штуку — новую штуку.")


# ------------------------------------------------------------------ МИР

func _make(sd: int) -> void:
	if World.tilemap:
		World.tilemap.clear()
	World.biome = WorldPack.biome() if WorldPack.active() else Biomes.MEADOW
	World.generate(sd)
	Game.reset_run()
	Threat.reset()
	Game.tasks_total = World.terminals.size()
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO


func _rect(i: int) -> Rect2i:
	return World.pack_structures[i]["rect"]


## Клетка машины: постройка i, столбец col верхнего ряда (в нижнем ряду — пол).
func _at(i: int, col: int) -> Vector2i:
	return _rect(i).position + Vector2i(col, 0)


func _m(i: int, col: int) -> MachineBase:
	return World.machines.get(_at(i, col)) as MachineBase


func _console(i: int, col: int) -> ClockworkConsole:
	return World.machines.get(_at(i, col)) as ClockworkConsole


func _chest_count(id: int) -> int:
	var box: Chest = _post.chest()
	return chest_count(box, id) if box != null else -1


func _calm() -> bool:
	return _post.state == KeeperPost.St.HOME and KeeperRules.faults(_post.blueprint(), _post.cell, 1).is_empty()


func _home(c: ClockworkConsole) -> bool:
	return c != null and int(c.state) != ClockworkConsole.St.RUN and c.where() == c.home() and c.facing() == c.home_face()


## Герой в стороне от плиток: у поста соседа.
func _step_aside() -> void:
	stand_at_cell(_post.cell + Vector2i(-3, 0))


func _placed() -> void:
	var names: Array = []
	var shifted: Array = []
	for s in World.pack_structures:
		names.append(String(s["name"]))
		if not bool(s["ok"]) or String(s["why"]) != "":
			shifted.append("%s: %s" % [s["name"], s["why"]])
	ok("сид из файла мира: все четыре постройки встали в ряд справа от поста, ни одна не сдвинута",
			World.world_seed == YARD_SEED and names == ["Часовой", "Салютная пушка", "Шарманка", "Эстафета"] and shifted.is_empty()
			and _post.cell.x < _rect(0).position.x and _rect(0).end.x <= _rect(1).position.x
			and _rect(1).end.x <= _rect(2).position.x and _rect(2).end.x <= _rect(3).position.x,
			"сид %d, %s" % [World.world_seed, str(shifted)])
	var e0: Ember = _m(0, 0) as Ember
	var blink: BeamBlinker = _m(0, 1) as BeamBlinker
	var con: ClockworkConsole = _console(0, 3)
	var e1: Ember = _m(0, 6) as Ember
	ok("«Часовой»: огонёк, мигалка на два такта по 2 с, плитка, пульт, зелёный огонёк, плитка и лампа — как в файле",
			e0 != null and e0.dir == 0 and e0.color == Beams.R and blink != null and blink.half_ticks() == 20
			and _m(0, 2) is PressurePlate and con != null and con.dir == 1 and con.tape_len() == 9
			and con.tape_text() == "кругом, повтори 5, шаг, конец, жди, кругом, повтори 5, шаг, конец"
			and con.tape_check() == [ClockworkConsole.Why.NONE, -1] and e1 != null and e1.color == Beams.G
			and _m(0, 7) is PressurePlate and _m(0, 8) is SignalLamp and not World.machines.has(_at(0, 4)),
			"лента «%s»" % (con.tape_text() if con != null else "?"))
	ok("под машинами — пол постройки; заводной котик стоит на плитке слева от пульта и смотрит влево",
			World.get_tile_v(_at(0, 0) + Vector2i(0, 1)) == IDs.T.IRON_BLOCK and con != null
			and con.cat_cell() == _at(0, 2) and con.facing() == -1 and (_m(0, 2) as PressurePlate).pressed_now())
	var all_kept: bool = true
	for i in 2:
		for col in _rect(i).size.x:
			var m: MachineBase = _m(i, col)
			if m != null and not (m.kept and m.permanent and m.turn_free):
				all_kept = false
	ok("машины его построек — часть мира: забрать нельзя, крутить и настраивать можно", all_kept
			and _m(1, 7) is FireworkLauncher and (_m(1, 5) as Ember).color == Beams.B)
	var empty: bool = true
	for i in [2, 3]:
		var rc: Rect2i = _rect(i)
		for x in range(rc.position.x, rc.end.x):
			for y in range(rc.position.y, rc.end.y):
				if World.get_tile(x, y) != IDs.T.AIR or World.machines.has(Vector2i(x, y)):
					empty = false
			if not DB.tile_solid(World.get_tile(x, rc.end.y)):
				empty = false
	var bp: Dictionary = _post.blueprint()
	ok("на месте библиотеки — пустая ровная площадка; в эталоне пока только то, что уже стоит",
			empty and bool(World.pack_structures[2]["later"]) and bool(World.pack_structures[3]["later"])
			and bp.has(_at(0, 0)) and bp[_at(0, 3)] is Dictionary and bp.has(_at(1, 7))
			and not bp.has(_at(2, 0)) and not bp.has(_at(3, 0)) and _post.lib_n == 0)
	ok("сосед зовётся по файлу; в сундуке — уголь и детали", _post.keeper_name() == "Винтик"
			and _chest_count(IDs.I.COAL) == 12 and _chest_count(IDs.I.PIANO) == 8 and _chest_count(IDs.I.CLOCKWORK) == 4
			and _chest_count(IDs.I.IRON_BLOCK) == 120)
	var stats: Dictionary = PackReport.keeper_stats()
	ok("отчёт о мире (--pack-check): машин 14, библиотека из двух построек, в запасе есть всё",
			int(stats.get("machines", 0)) == 14 and (stats.get("library", []) as Array).size() == 2
			and int(stats["library"][0]["machines"]) == 19 and int(stats["library"][1]["machines"]) == 12
			and (stats.get("not_in_stock", [1]) as Array).is_empty() and int(stats.get("library_days", 0)) == 1, str(stats))


# ------------------------------------------------------------------ УГОЛЬ

func _embers(first: int, last: int) -> Array:
	var out: Array = []
	for i in range(first, last + 1):
		for col in _rect(i).size.x:
			var m: MachineBase = _m(i, col)
			if m is Ember:
				out.append(m)
	return out


func _fuel() -> void:
	Game.time_of_day = NOON
	var embers: Array = _embers(0, 1)
	var dry: bool = embers.size() == 4
	for e in embers:
		if (e as Ember).coal != 0:
			dry = false
	var went: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.GO, 8.0)
	var said: String = _post.say_text
	ok("огоньки его построек без угля — сосед берёт уголь из сундука и идёт; говорит, что несёт уголь", dry and went
			and KeeperRules.phrases(WorldPack.keeper(), "fuel").has(said) and _post.carry_tile != IDs.T.AIR,
			"огоньков %d, говорит «%s»" % [embers.size(), said])
	var fed: bool = await wait_until(func() -> bool:
		for e in embers:
			if (e as Ember).coal < 1:
				return false
		return _calm(), WAIT)
	ok("в каждом огоньке — по углю из сундука; это не починка: счёт починок не вырос", fed and _post.fed == 4
			and _post.fixed == 0 and _chest_count(IDs.I.COAL) == 8, "подкинул %d, в сундуке угля %d" % [_post.fed, _chest_count(IDs.I.COAL)])
	# Ночь: солнца нет, огоньки горят от угля — штука работает.
	Game.time_of_day = 0.9
	await wait(1.2)
	var lit: bool = true
	for e in embers:
		if not (e as Ember).lit() or (e as Ember).sunny:
			lit = false
	var con: ClockworkConsole = _console(0, 3)
	var runs0: int = con.beam_runs
	var ran: bool = await wait_until(func() -> bool: return con.beam_runs != runs0, 12.0)
	ok("ночью огоньки горят от угля, и заводной котик ходит", lit and ran, "пусков по лучу %d → %d" % [runs0, con.beam_runs])
	Game.time_of_day = NOON
	await wait_until(func() -> bool: return _home(con) and _calm(), WAIT)


# ------------------------------------------------------------------ ЧАСОВОЙ

func _sentry() -> void:
	Game.time_of_day = NOON
	var con: ClockworkConsole = _console(0, 3)
	var lamp: SignalLamp = _m(0, 8) as SignalLamp
	var far_plate: PressurePlate = _m(0, 7) as PressurePlate
	await wait_until(func() -> bool: return _home(con), 12.0)
	var runs0: int = con.beam_runs
	var t0: float = now()
	var left: bool = await wait_until(func() -> bool: return con.cat_cell() != _at(0, 2), 8.0)
	ok("«Часовой»: мигалка сама пускает заводного котика — он уходит с плитки у пульта", left and con.beam_runs != runs0
			and int(con.state) == ClockworkConsole.St.RUN, "пусков по лучу %d → %d" % [runs0, con.beam_runs])
	var reached: bool = await wait_until(func() -> bool: return lamp.lit_color == Beams.G, 8.0)
	ok("дошёл до поста: встал на дальнюю плитку — зелёный огонёк достал до лампы", reached and con.cat_cell() == _at(0, 7)
			and far_plate.pressed_now(), "котик в %s, лампа %d" % [str(con.cat_cell() - _rect(0).position), lamp.lit_color])
	var back: bool = await wait_until(func() -> bool: return _home(con), 8.0)
	ok("вернулся к пульту и встал, как стоял; лампа погасла; лента кончилась там же, где началась", back
			and lamp.lit_color == 0 and int(con.state) == ClockworkConsole.St.DONE and now() - t0 < 12.0,
			"круг за %.1f с" % (now() - t0))
	var runs1: int = con.beam_runs
	var again: bool = await wait_until(func() -> bool: return con.beam_runs != runs1 and lamp.lit_color == Beams.G, 14.0)
	ok("и снова, сам: никто его не трогал", again and int(con.state) != ClockworkConsole.St.FAIL)
	await wait_until(func() -> bool: return _home(con), 8.0)


# ------------------------------------------------------------------ САЛЮТНАЯ ПУШКА

func _cannon() -> void:
	Game.time_of_day = NOON
	var con: ClockworkConsole = _console(1, 4)
	var gun: FireworkLauncher = _m(1, 7) as FireworkLauncher
	_step_aside()
	await wait(0.6)
	ok("«Салютная пушка» ждёт: котик у пульта, пусков нет, салюта нет", _home(con) and con.runs == 0 and gun.shots == 0
			and con.cat_cell() == _at(1, 3))
	stand_at_cell(_at(1, 1))
	var started: bool = await wait_until(func() -> bool: return int(con.state) == ClockworkConsole.St.RUN, 3.0)
	_step_aside()
	ok("герой встал на плитку — луч дошёл до пульта, заводной котик поехал", started and con.beam_runs == 1)
	var away: bool = await wait_until(func() -> bool: return con.cat_cell() != _at(1, 3), 3.0)
	# Пока котик в пути, плитка под ним не нажата: луч до пульта не доходит.
	stand_at_cell(_at(1, 1))
	await wait(1.0)
	_step_aside()
	ok("пока котик в пути, второй раз его не пустить: плитка у пульта — замок", away and con.runs == 1,
			"пусков %d" % con.runs)
	var fired: bool = await wait_until(func() -> bool: return gun.shots == 1, 6.0)
	ok("котик встал на плитку у пушки — салют", fired, "выстрелов %d" % gun.shots)
	var back: bool = await wait_until(func() -> bool: return _home(con), 8.0)
	ok("и вернулся к пульту: готов к следующему гостю", back and con.cat_cell() == _at(1, 3) and gun.shots == 1)
	stand_at_cell(_at(1, 1))
	var twice: bool = await wait_until(func() -> bool: return gun.shots == 2, 8.0)
	_step_aside()
	ok("ещё раз встал на плитку — ещё салют", twice and con.runs >= 2)
	await wait_until(func() -> bool: return _home(con), 12.0)
	# Герой остался на плитке — пушка палит раз за разом; ушёл — котик доезжает и встаёт.
	await wait(0.6)


# ------------------------------------------------------------------ ЧИНИТ И НАСТРАИВАЕТ

func _tamper() -> void:
	Game.time_of_day = NOON
	_step_aside()
	await wait_until(_calm, WAIT)
	# Ходки соседа — втрое быстрее: ждём не его шаги, а итог (часы у всех общие — игровые).
	Engine.time_scale = 3.0
	var con: ClockworkConsole = _console(1, 4)
	var fixed0: int = _post.fixed
	con.turn()
	var went: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.GO, 8.0)
	var said: String = _post.say_text
	var set_back: bool = await wait_until(func() -> bool: return con.dir == 1 and _home(con) and _calm(), WAIT)
	ok("перекрутили пульт (котик встал с другой стороны) — сосед говорит, что чинит, приходит и ставит, как было",
			went and KeeperRules.phrases(WorldPack.keeper(), "fix").has(said) and set_back and con.cat_cell() == _at(1, 3)
			and _post.fixed == fixed0 + 1, "говорит «%s», починок %d" % [said, _post.fixed - fixed0])
	con.set_tape([STEP, STEP, STEP])
	var tape_back: bool = await wait_until(func() -> bool: return con.tape_len() == 9 and _calm(), WAIT)
	ok("переписали ленту — вернул свою", tape_back and con.tape_text() == "кругом, шаг, шаг, шаг, жди, кругом, шаг, шаг, шаг",
			con.tape_text())
	var ember: Ember = _m(1, 5) as Ember
	ember.set_color(Beams.G)
	var color_back: bool = await wait_until(func() -> bool: return ember.color == Beams.B and _calm(), WAIT)
	ok("сменили цвет огонька — вернул синий", color_back)
	# Увели котика: пуск и «стоп» на полпути. Он стоит не у пульта и не едет.
	con.run()
	await wait_until(func() -> bool: return con.cat_cell() == _at(1, 5), 4.0)
	con.stop()
	var stray: bool = con.cat_cell() != _at(1, 3) and int(con.state) == ClockworkConsole.St.IDLE
	var led_back: bool = await wait_until(func() -> bool: return _home(con) and _calm(), WAIT)
	ok("увели заводного котика («стоп» на полпути) — сосед отвёл его к пульту", stray and led_back and con.cat_cell() == _at(1, 3))
	# Стена на пути часового: котик упёрся («не могу: стена»), а блок — чужой на его клетке.
	var sentry: ClockworkConsole = _console(0, 3)
	await wait_until(func() -> bool: return _home(sentry), 12.0)
	var wall: Vector2i = _at(0, 5)
	var tidied0: int = _post.tidied
	World.set_tile(wall.x, wall.y, IDs.T.STONE)
	var stuck: bool = await wait_until(func() -> bool: return int(sentry.state) == ClockworkConsole.St.FAIL, 12.0)
	var cleared: bool = await wait_until(func() -> bool:
		return World.get_tile_v(wall) == IDs.T.AIR and int(sentry.state) != ClockworkConsole.St.FAIL and _calm(), WAIT)
	var runs0: int = sentry.beam_runs
	var walks: bool = await wait_until(func() -> bool: return sentry.beam_runs != runs0, 14.0)
	ok("поставили стену на пути часового: котик отказался («не могу: стена») — сосед убрал блок в сундук и вернул котика; тот снова ходит",
			stuck and cleared and walks and _post.tidied == tidied0 + 1 and _chest_count(IDs.I.STONE) >= 1,
			"упёрся %s, убрано %d, камня в сундуке %d" % [str(stuck), _post.tidied - tidied0, _chest_count(IDs.I.STONE)])
	# Сняли машину: лампа одна в запасе — ставит её; сняли ещё раз — запаса нет, а лампу не
	# накопать: ждёт, пока её принесут.
	await wait_until(func() -> bool: return _home(sentry), 12.0)
	var lamp_cell: Vector2i = _at(0, 8)
	var lamps0: int = _chest_count(IDs.I.SIGNAL_LAMP)
	remove_machine(lamp_cell)
	var put: bool = await wait_until(func() -> bool: return World.machines.get(lamp_cell) is SignalLamp and _calm(), WAIT)
	var lamp: MachineBase = World.machines.get(lamp_cell) as MachineBase
	ok("сняли лампу — сосед принёс такую же из сундука и поставил; она снова часть мира", put and lamps0 == 1
			and _chest_count(IDs.I.SIGNAL_LAMP) == 0 and lamp != null and lamp.kept and lamp.permanent)
	remove_machine(lamp_cell)
	var waits: bool = await wait_until(func() -> bool: return _post.state == KeeperPost.St.WAIT, 8.0)
	var wait_said: String = _post.say_text
	await wait(6.0)
	var no_lamp: bool = World.machines.get(lamp_cell) == null and _chest_count(IDs.I.SIGNAL_LAMP) == 0
	_post.chest().receive_item(IDs.I.SIGNAL_LAMP, 1)
	var supplied: bool = await wait_until(func() -> bool: return World.machines.get(lamp_cell) is SignalLamp and _calm(), WAIT)
	ok("сняли ещё раз, а в сундуке лампы нет: ждёт и говорит об этом — из воздуха лампа не берётся; игрок положил лампу в сундук — поставил",
			waits and KeeperRules.phrases(WorldPack.keeper(), "wait").has(wait_said) and no_lamp and supplied, "говорит «%s»" % wait_said)
	# Пол под машинами — тоже его: выкопали — вернул.
	var floor_cell: Vector2i = _at(0, 4) + Vector2i(0, 1)
	World.set_tile(floor_cell.x, floor_cell.y, IDs.T.AIR)
	var floor_back: bool = await wait_until(func() -> bool: return World.get_tile_v(floor_cell) == IDs.T.IRON_BLOCK and _calm(), WAIT)
	ok("выкопали пол под дорожкой котика — положил железный блок обратно", floor_back)
	# Чужую машину на своей клетке не трогает; свою, но чужого вида — тоже.
	var foreign: Vector2i = _at(0, 4)
	var mine: MachineBase = put_machine("Lever", foreign, 0)
	await wait(3.0)
	ok("машину игрока на пустой клетке своей постройки не трогает", mine != null and World.machines.get(foreign) == mine and _calm())
	remove_machine(foreign)
	await wait_until(func() -> bool: return int(sentry.state) != ClockworkConsole.St.FAIL and _calm(), WAIT)
	Engine.time_scale = 1.0


# ------------------------------------------------------------------ БИБЛИОТЕКА

func _wait_built(timeout: float) -> bool:
	return await wait_until(func() -> bool: return not _post.lib_busy and _calm(), timeout)


func _library() -> void:
	Game.time_of_day = NOON
	_step_aside()
	# Уголь огонькам больше не подвозят даром: дальше смен много, а запас у Винтика конечный —
	# уголь в его сундук кладёт игрок.
	_post.chest().receive_item(IDs.I.COAL, 60)
	await wait_until(_calm, WAIT)
	await wait(1.5)
	ok("первая смена: всё в порядке, за новое он пока не берётся", _post.lib_n == 0 and _post.lib_day == Game.day_number
			and not _post.lib_busy and _post.thing_name() == "", "день %d, отметка %d" % [Game.day_number, _post.lib_day])
	var fixed0: int = _post.fixed
	var pianos0: int = _chest_count(IDs.I.PIANO)
	Game.day_number += 1
	var began: bool = await wait_until(func() -> bool: return _post.lib_n == 1, 6.0)
	var said: String = _post.say_text
	ok("прошла смена — берётся за первую постройку библиотеки и говорит, что придумал: название — на месте {thing}", began
			and _post.lib_busy and _post.thing_name() == "Шарманка" and said.contains("Шарманка") and not said.contains("{")
			and _post.blueprint().has(_at(2, 0)) and not _post.blueprint().has(_at(3, 0)), "говорит «%s»" % said)
	Engine.time_scale = 6.0
	var built: bool = await _wait_built(600.0)
	Engine.time_scale = 1.0
	var organ: Rect2i = _rect(2)
	var machines: int = 0
	var floor_ok: bool = true
	for col in organ.size.x:
		if _m(2, col) != null:
			machines += 1
		if World.get_tile_v(_at(2, col) + Vector2i(0, 1)) != IDs.T.IRON_BLOCK:
			floor_ok = false
	var organ_con: ClockworkConsole = _console(2, 4)
	ok("собрал «Шарманку» сам, по блоку и по машине из сундука: пол, 19 машин, пульт с лентой, пианино с нотами",
			built and machines == 19 and floor_ok and organ_con != null and organ_con.dir == 1 and organ_con.tape_len() == 11
			and organ_con.tape_check() == [ClockworkConsole.Why.NONE, -1]
			and organ_con.kept and (_m(2, 7) as MeowPiano).dir == 2 and (_m(2, 9) as MeowPiano).dir == 0
			and (_m(2, 15) as MeowPiano).dir == 3 and (_m(2, 19) as MeowPiano).dir == 1 and (_m(2, 8) as BeamDelay).ticks() == 5
			and _post.fixed - fixed0 == organ.get_area() - 1 and _chest_count(IDs.I.PIANO) == pianos0 - 7,
			"машин %d, починок %d из %d, пианино в сундуке %d" % [machines, _post.fixed - fixed0, organ.get_area() - 1, _chest_count(IDs.I.PIANO)])
	ok("достроил — отметил смену: следующую начнёт не раньше, чем через смену", not _post.lib_busy
			and _post.lib_day == Game.day_number and _post.lib_n == 1)
	ok("хроника мира: «Шарманка» записана новой постройкой — название из файла мира", _chron_built() == ["Шарманка"],
			str(Chronicle.list))
	# Уголь в огоньки новой постройки — тоже его забота.
	await wait_until(func() -> bool:
		for e in _embers(2, 2):
			if (e as Ember).coal < 1:
				return false
		return _calm(), WAIT)
	Game.time_of_day = NOON
	var keys: Array = []
	for col in [7, 9, 11, 13, 15, 17, 19]:
		keys.append(_m(2, col) as MeowPiano)
	await wait_until(func() -> bool: return _home(organ_con), 8.0)
	stand_at_cell(_at(2, 1))
	var first: bool = await wait_until(func() -> bool: return (keys[0] as MeowPiano).plays == 1, 5.0)
	_step_aside()
	var early: bool = (keys[6] as MeowPiano).plays == 0 and (keys[3] as MeowPiano).plays == 0
	var whole: bool = await wait_until(func() -> bool: return (keys[6] as MeowPiano).plays == 1, 6.0)
	var once: bool = true
	for p in keys:
		if (p as MeowPiano).plays != 1:
			once = false
	ok("«Шарманка» играет: герой встал на плитку — котик нажал свою, и семь пианино прозвучали по очереди, через задержки",
			first and early and whole and once, "первая %s, последняя %s" % [str(first), str(whole)])
	await wait_until(func() -> bool: return _home(organ_con), 10.0)
	# Вторая постройка — через смену после первой.
	await wait(1.5)
	ok("в ту же смену за вторую не берётся", _post.lib_n == 1 and not _post.lib_busy)
	Game.day_number += 1
	var began2: bool = await wait_until(func() -> bool: return _post.lib_n == 2, 6.0)
	ok("ещё смена — «Эстафета»", began2 and _post.thing_name() == "Эстафета" and _post.say_text.contains("Эстафета"),
			"говорит «%s»" % _post.say_text)
	Engine.time_scale = 6.0
	var built2: bool = await _wait_built(600.0)
	await wait_until(func() -> bool:
		for e in _embers(3, 3):
			if (e as Ember).coal < 1:
				return false
		return _calm(), 120.0)
	Engine.time_scale = 1.0
	Game.time_of_day = NOON
	var c1: ClockworkConsole = _console(3, 4)
	var c2: ClockworkConsole = _console(3, 8)
	var horn: MeowPiano = _m(3, 11) as MeowPiano
	var gun: FireworkLauncher = _m(3, 12) as FireworkLauncher
	await wait_until(func() -> bool: return _home(c1) and _home(c2), 8.0)
	stand_at_cell(_at(3, 1))
	var one: bool = await wait_until(func() -> bool: return c1 != null and c1.beam_runs == 1, 4.0)
	_step_aside()
	var two: bool = await wait_until(func() -> bool: return c2 != null and c2.beam_runs == 1, 6.0)
	var relay_first: bool = gun != null and gun.shots == 0
	var fired: bool = await wait_until(func() -> bool: return gun != null and gun.shots == 1 and horn.plays == 1, 8.0)
	var both_home: bool = await wait_until(func() -> bool: return _home(c1) and _home(c2), 10.0)
	ok("«Эстафета» работает: первый котик доехал до плитки — поехал второй; второй встал на свою — мяу и салют; оба вернулись",
			built2 and one and two and relay_first and fired and both_home and c1.runs == 1 and c2.runs == 1,
			"первый %s, второй %s, салют %s" % [str(one), str(two), str(fired)])
	Game.day_number += 5
	await wait(2.5)
	ok("библиотека кончилась — нового не начинает; всё построенное держит", _post.lib_n == 2 and not _post.lib_busy and _calm()
			and _post.blueprint().has(_at(3, 12)))
	ok("хроника мира помнит обе постройки библиотеки — каждую один раз", _chron_built() == ["Шарманка", "Эстафета"],
			str(_chron_built()))


## Постройки библиотеки, записанные в хронике мира, по порядку.
func _chron_built() -> Array:
	var out: Array = []
	for rec in Chronicle.list:
		for e in rec["ev"]:
			if String(e[0]) == "lib":
				out.append(String(e[1]))
	return out


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saving() -> void:
	_step_aside()
	await wait_until(_calm, WAIT)
	var fed0: int = _post.fed
	var fixed0: int = _post.fixed
	var lib_day0: int = _post.lib_day
	var cell0: Vector2i = _post.cell
	ok("сохранение записано", Save.save_game(SLOT))
	remove_machine(_at(2, 7))
	World.set_tile(_at(3, 0).x, _at(3, 0).y + 1, IDs.T.AIR)
	ok("загрузка вернула мир", Save.load_game(SLOT))
	await wait(0.4)
	_post = World.keeper_post()
	var con: ClockworkConsole = _console(1, 4)
	var piano: MeowPiano = _m(2, 7) as MeowPiano
	ok("после загрузки: пост на месте, библиотека построена и в эталоне, счёт и уголь целы, машины — его",
			_post != null and _post.cell == cell0 and _post.lib_n == 2 and _post.lib_day == lib_day0 and not _post.lib_busy
			and _post.fed == fed0 and _post.fixed == fixed0 and piano != null and piano.dir == 2 and piano.kept and piano.permanent
			and con != null and con.kept and con.tape_len() == 9 and con.dir == 1
			and World.get_tile_v(_at(3, 0) + Vector2i(0, 1)) == IDs.T.COPPER_BLOCK and _post.blueprint().has(_at(3, 12))
			and (_m(0, 0) as Ember).coal >= 1)
	await wait(2.0)
	ok("и чинить после загрузки нечего", _post != null and _calm(), "состояние %d" % (_post.state if _post != null else -1))
	Save.remove(SLOT)


func _restore(plain_hash: int) -> void:
	WorldPack.clear()
	_make(_seed0)
	ok("файл мира снят — обычный мир без соседа", not WorldPack.active() and hash(World.tiles) == plain_hash
			and World.keeper_post() == null and World.keeper_cell.x < 0)
