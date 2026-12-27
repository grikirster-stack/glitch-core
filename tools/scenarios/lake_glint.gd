extends ScenarioBase
## Солнечный зайчик у лапы (StarEcho.glint, star_echo_glint.gd; ADR-039, docs/star-echo.md).
##  * луча нет — лапа стоит прямо; горелка светит на воду рядом — по воде скачет зайчик, лапа тянется, хлопает и
##    ловит; строка об этом — один раз, в дневнике — раз в день;
##  * луч подвинули — зайчик перепрыгнул; далеко — лапа тянется, а не достаёт;
##  * цвет без имени — одна нота, с именем — имя, и роща на это молчит; два луча в одной клетке — зайчик их смеси;
##  * огонёк с мигалкой годится не хуже горелки; светит без остановки — лапа играет, а поёт всё реже;
##  * луч мимо воды по самой лапе, лёд вместо воды; о луче, ушедшем в воду, не говорят «упёрся в стену»;
##  * примеряют имя или приплыл Гость — зайчик ждёт; тап по наклонённой ладони и E работают; налёт прячет обоих;
##  * файл мира и вода те же; Пушок советует посветить, только когда лапа уже ждёт.

const SLOT: String = "lake_glint_scn"
const Glint := StarEcho.Glint
## Клеток от ладони к середине озера: досюда лапа достаёт, а сюда — уже нет.
const CLOSE: int = 3
const AWAY: int = 6
## На столько клеток над водой висит горелка.
const UP: int = 6

var _slot0: String = ""
var _diary := PlayDiary.new()
var _echo: StarEcho = null
var _side: int = 1
var _burners: Array[Vector2i] = []


func run() -> void:
	_slot0 = Save.slot
	Save.slot = SLOT
	player.invuln = 1.0e9
	Game.day_number = 2
	Game.time_of_day = 0.3
	Game.neighbour_state = YardNeighbour.St.DONE
	_echo = Game.star_echo
	var early: bool = _advised()
	Game.star_song.load_state({"fallen": true}, true)
	if await _shore():
		_diary.hero = player
		_diary.start()
		ok("Пушок советует посветить на воду, только когда лапа ждёт", not early and _advised())
		await _hunt()
		await _far()
		await _named()
		await _ember()
		await _all_night()
		await _busy()
		await _on_the_paw()
		await _on_ice()
		await _raid()
		_texts()
	_done()


func _done() -> void:
	_dark()
	_diary.stop()
	clear_input()
	Game.raid_active = false
	Save.remove(SLOT)
	Save.slot = _slot0
	finish()


# ---------------------------------------------------------------- ПОМОЩНИКИ

func _shore() -> bool:
	var found: bool = await wait_until(func() -> bool: return _echo.bank != StarEcho.NO_BANK, 3.0)
	ok("лапа у берега дикого озера", found)
	if found:
		_side = 1 if _echo.palm.x > _echo.bank.x else -1
		stand_at_cell(_echo.bank - Vector2i(2 * _side, 0))
		aim(player.global_position + Vector2(0, -40))
		UI.hud.clear_notes()
	return found


## Горелка над водой в dx клетках от ладони к середине озера; slant — стоит ещё дальше и светит наискосок.
func _shine(dx: int, fuel: int, slant: bool = false) -> void:
	var foot: Vector2i = _echo.palm + Vector2i(_side * dx, 0)
	var from: Vector2i = foot + Vector2i(_side * UP if slant else 0, -UP)
	var way: Vector2i = Vector2i(-_side if slant else 0, 1)
	for k in UP:
		World.set_tile(from.x + way.x * k, from.y + k, IDs.T.AIR)
	put_burner(from, fuel, Beams.DIR.find(way))
	_burners.append(from)


func _dark() -> void:
	for c in _burners:
		remove_machine(c)
	_burners.clear()


func _glint_at(dx: int, mask: int, sec: float = 1.5) -> bool:
	var spot := Vector2(_side * dx * World.TILE, 0)
	return await wait_until(func() -> bool: return _echo.glint.mask == mask and _echo.glint.at == spot, sec)


func _begins(phase: int, sec: float = 6.0) -> bool:
	return await wait_until(func() -> bool: return _echo.glint.phase == phase, sec)


func _straight() -> bool:
	return await wait_until(func() -> bool: return _echo.glint.mask == 0 and _echo.glint.lean == 0.0, 3.0)


func _told() -> int:
	return int(_diary.totals.get("story", {}).get(PlayDiary.STORY_WORDS["glint"], 0))


## Есть ли совет про луч в полном круге подсказок Пушка.
func _advised() -> bool:
	for k in YardNeighbour.TIPS.size() + 2:
		if Game.neighbour_talk(player) == YardNeighbour.TIP_GLINT:
			return true
	return false


# ---------------------------------------------------------------- ОХОТА

func _hunt() -> void:
	var file: Dictionary = Game.star_song.save_state()
	await wait(0.8)
	ok("луча нет — ни зайчика, ни охоты", _echo.glint.mask == 0 and _echo.glint.lean == 0.0)
	_shine(CLOSE, IDs.I.COAL)
	ok("луч упал на воду — по воде скачет красный зайчик, а про стену не говорят",
			await _glint_at(CLOSE, Beams.R) and not note_has("Луч упёрся"), " | ".join(PackedStringArray(note_texts())))
	var caught: bool = await _begins(Glint.UP)
	var lean: float = _echo.glint.lean
	ok("лапа потянулась к нему и хлопнула", caught and lean * _side > 20.0, "наклон %.0f" % lean)
	ok("зайчик прыгнул на пальцы, и лапа спела его ноту", await _begins(Glint.TOP, 1.0) and _echo.glint.catches == 1
			and _echo._melody == [Beams.R] and await wait_until(func() -> bool: return _echo._pulse > 0.0, 0.5))
	ok("в ленте — что это было, и как поиграть", note_has("Лапа ловит солнечного зайчика") and fits_feed(Glint.SAY)
			and _told() == 1, " | ".join(PackedStringArray(note_texts())))
	UI.hud.clear_notes()
	ok("подержала и отпустила — зайчик снова на воде", await _begins(Glint.AIM, 3.0) and absf(_echo.glint.pos.x - _echo.glint.at.x) < 2.0)
	ok("ловит ещё раз, а слова и запись в дневнике — один раз", await _begins(Glint.TOP) and _echo.glint.catches == 2
			and not note_has("зайчик") and _told() == 1)
	ok("файл мира о зайчике не знает, вода на месте", Game.star_song.save_state() == file
			and World.get_tile_v(_echo.palm + Vector2i(_side * CLOSE, 0)) == IDs.T.WATER)


func _far() -> void:
	_dark()
	_shine(-CLOSE, IDs.I.COAL)
	var told: bool = await wait_until(func() -> bool: return note_has("Луч упёрся"), 1.5)
	ok("а луч в берег — «упёрся в стену», и лапе он не нужен", told and await _straight(),
			" | ".join(PackedStringArray(note_texts())))
	_dark()
	_shine(AWAY, IDs.I.COAL)
	ok("луч подвинули — зайчик перепрыгнул", await _glint_at(AWAY, Beams.R) and _echo.glint.catches == 0)
	await _begins(Glint.AIM, 1.0)
	var touched: bool = await wait_until(func() -> bool: return _echo.glint.phase != Glint.AIM, 4.0)
	ok("далеко — лапа тянется, а не достаёт", not touched and _echo.glint.lean * _side > 20.0, "наклон %.0f" % _echo.glint.lean)
	_dark()
	ok("луч погас — лапа поискала и выпрямилась", await _straight())


# ---------------------------------------------------------------- ПЕСНЯ

func _named() -> void:
	Game.star_song.load_state({"color": Beams.R, "beats": 3}, true)
	_shine(CLOSE, IDs.I.COAL)
	var caught: bool = await _begins(Glint.TOP)
	await await_frame()
	ok("цвет с именем лапа зовёт по имени", caught and _echo._melody == Game.star_song.tune(Beams.R) and _echo._melody.size() == 3)
	ok("роща лучу не отвечает", not await wait_until(func() -> bool: return _echo.echo_pulse > 0.0, 3.0))
	_shine(CLOSE, IDs.I.CRYSTAL, true)
	ok("синий луч в ту же клетку — зайчик пурпурный", await _glint_at(CLOSE, Beams.R | Beams.B))
	_dark()


## Тонкого луча огонька хватает. С мигалкой зайчик то есть, то нет, и медленного лапа ловить успевает.
func _ember() -> void:
	await _straight()
	var top: Vector2i = _echo.palm + Vector2i(_side * CLOSE, -UP)
	(put_machine("Ember", top, 1) as Ember).add_coal(Balance.EMBER_FUEL_MAX)
	put_machine("Blinker", top + Vector2i.DOWN, 3)
	_burners.append_array([top, top + Vector2i.DOWN])
	var caught: bool = await _begins(Glint.TOP, 8.0)
	ok("огонёк с мигалкой — лапа ловит, зайчик гаснет и появляется снова", caught and await _straight()
			and await _glint_at(CLOSE, Beams.R, 3.0))
	_dark()


## Луч горит сам. Охоты петь — на одну песню: дальше лапа только играет.
func _all_night() -> void:
	await _straight()
	_echo.glint.voice = 1.0
	_shine(CLOSE, IDs.I.COAL)
	var sang: bool = await _begins(Glint.TOP) and await wait_until(func() -> bool: return _echo._pulse > 0.0, 0.5)
	await _begins(Glint.AIM, 3.0)
	var again: bool = await _begins(Glint.TOP)
	var quiet: bool = not await wait_until(func() -> bool: return _echo._pulse > 0.0, 1.0)
	ok("светит без остановки — лапа ловит снова, а поёт уже не каждый раз", sang and again and quiet and _echo.glint.voice < 1.0)
	_echo.glint.voice = Glint.SONGS


# ---------------------------------------------------------------- ЛАПА ЗАНЯТА

func _busy() -> void:
	stand_at_cell(_echo.bank)
	await _begins(Glint.AIM, 3.0)
	await wait_until(func() -> bool: return absf(_echo.glint.lean) > 20.0, 2.0)
	# Эта точка — на вытянутых пальцах, а у прямой ладони там пусто.
	var tip: Vector2 = _echo.global_position + Vector2(-46 if _side < 0 else 68, -60)
	var lean: float = _echo.glint.lean
	var leaned: bool = _echo.hit(tip)
	_echo.glint.lean = 0.0
	var upright: bool = _echo.hit(tip)
	_echo.glint.lean = lean
	ok("тап по наклонённой ладони попадает в лапу", leaned and not upright
			and player.use_target(tip).get("kind") == Player.ET_STAR_ECHO)
	player.inv.add(Herbarium.petal(Beams.B), 1)
	Game.star_song.load_state({"fallen": true}, true)
	aim(_echo.global_position + Vector2(0, -32))
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	ok("E с лепестком — примеряем имя, а зайчик ждёт", _echo.preview == Beams.B and await _straight() and _echo.preview == Beams.B)
	stand_at_cell(_echo.bank - Vector2i(9 * _side, 0))
	ok("отошли — охота продолжается", await _glint_at(CLOSE, Beams.R, 2.0) and _echo.preview == 0)
	player.inv.remove_id(Herbarium.petal(Beams.B), 1)
	_echo._guest_time = 1.0
	ok("у лапы Гость — охоты нет", await _straight())
	_echo._guest_time = 0.0
	_dark()


# ---------------------------------------------------------------- МИМО ВОДЫ, ЛЁД, НАЛЁТ

func _on_the_paw() -> void:
	await _straight()
	stand_at_cell(_echo.bank - Vector2i(3 * _side, 0))
	put_burner(_echo.bank, IDs.I.COAL, 0 if _side > 0 else 2)
	_burners.append(_echo.bank)
	var on_paw: bool = await wait_until(func() -> bool: return _echo.glint.mask == Beams.R and absf(_echo.glint.at.x) <= World.TILE, 1.5)
	ok("горелка на берегу светит над водой — зайчик скачет по самой лапе", on_paw and await _begins(Glint.TOP))
	_dark()


func _on_ice() -> void:
	await _straight()
	var row: Array[Vector2i] = []
	for dx in range(-1, AWAY + 3):
		var c: Vector2i = _echo.palm + Vector2i(_side * dx, 0)
		if World.get_tile_v(c) == IDs.T.WATER:
			row.append(c)
			World.set_tile(c.x, c.y, IDs.T.ICE)
	_shine(CLOSE, IDs.I.COPPER_ORE)
	ok("озеро замёрзло — зелёный зайчик скачет по льду", await _glint_at(CLOSE, Beams.G) and await _begins(Glint.TOP))
	for c in row:
		World.set_tile(c.x, c.y, IDs.T.WATER)
	_dark()


func _raid() -> void:
	_shine(CLOSE, IDs.I.COAL)
	var played: bool = await _begins(Glint.UP)
	Game.raid_active = true
	ok("налёт — лапа прячется, и зайчика нет", played and await wait_until(func() -> bool: return not _echo.visible, 2.0)
			and _echo.glint.mask == 0 and _echo.glint.lean == 0.0)
	Game.raid_active = false
	ok("отбились — луч на месте, охота снова идёт", await _begins(Glint.TOP))


func _texts() -> void:
	var language: String = Tr.language()
	var bad: Array = []
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		for text: String in [Glint.SAY, Village.note_pack(Village.NEIGHBOUR, YardNeighbour.TIP_GLINT)]:
			var shown: String = Tr.shown(text)
			if not fits_feed(shown) or (lang != Tr.SOURCE and has_cyrillic(shown)):
				bad.append("%s: %s" % [lang, shown])
	Tr.set_language(language, false)
	ok("слова о зайчике переведены и влезают в ленту на всех языках", bad.is_empty(), " | ".join(PackedStringArray(bad)))
