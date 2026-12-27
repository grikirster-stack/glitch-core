extends "res://tools/mp/scenarios/mp_players_base.gd"
## mp_paw, mp_paw_server: лапа у озера и имена за озером по сети (StarEcho, ADR-039, правило 8).
##
## Озеро и голоса одни на всех, считает хост, а лапу, пробу голосов и Гостя каждый видит у себя:
##  * вошёл в игру, где имена уже есть, — они пришли в снимке мира, а сон про Гостя — нет: его каждый увидит сам;
##  * вторые сумерки — звёздочка летит к озеру у обоих, раскрылся цветок — «Из озера тянется лапа!»;
##  * клиент показал лепесток и спел — роща выросла у обоих, лепесток цел, у хоста строка, кто дал имя;
##  * печь клиента открыла форму «Домик» всем, а печь Ириски — никому; имя дал другой — проба клиента
##    начинается заново;
##  * занятый голос и имя издалека хост не принимает и говорит почему;
##  * мяу-пианино: три ноты клиента — и роща отвечает у него;
##  * ночью Гость приходит к каждому; в файле хозяина — всё, что выросло;
##  * для наших миров клиент запоминает эту рощу, только пока своей дома нет (StarEcho._keep_grove).
##
## mp_paw_server — то же на выделенном сервере: своего героя у него нет, оба имени даёт клиент.

const WAIT: float = 10.0
const BARS: Array[String] = ["in", "clean", "fallen", "awake", "shore", "grove", "form", "word", "no", "far", "piano",
		"night", "done"]
## Всё, что могло вырасти до входа: роща и два имени.
const READY: Dictionary = {"fallen": true, "awake": true, "color": 4, "beats": 2, "worked": 6, "words": [
		{"shape": 1, "color": 1, "notes": [1, 4]}, {"shape": 2, "color": 2, "notes": [2, 1, 2]}], "dream": 3}
## Роща из своего мира клиента — в его профиле.
const HOME: Dictionary = {"fallen": true, "awake": true, "color": 5, "beats": 2, "home": true}


func _init() -> void:
	auto_launch = false


func _skip(bars: Array) -> void:
	for b in bars:
		await barrier(String(b))


## Смена day и час t — сразу и у клиента: пакет GLOBAL иначе ждёт до секунды.
func _set_day(day: int, t: float) -> void:
	Game.day_number = day
	Game.time_of_day = t
	Game.net_world.publish_global()


func _notes() -> String:
	return " | ".join(PackedStringArray(note_texts()))


func _press_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.12)


static func _stand(cell: Vector2i) -> Vector2:
	return Vector2(float(cell.x * World.TILE) + 8.0, float((cell.y + 1) * World.TILE) - Player.SIZE.y * 0.5)


## Без сна Гостя: он у каждого свой.
static func _state() -> Dictionary:
	var d: Dictionary = Game.star_song.save_state()
	d.erase("dream")
	return d


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var server: bool = Net.dedicated
	var echo: StarEcho = Game.star_echo
	var song: StarEchoSong = Game.star_song
	player.invuln = 1.0e9
	Game.day_number = 1
	Game.time_of_day = 0.3
	song.load_state(READY, false)
	share_put("server", server)
	launch([0])
	ok("хост + клиент вошли", await wait_players(2, 90.0))
	ok("прокси клиента с вводом", await wait_proxies(1, 30.0))
	await barrier("in")
	var p0: Player = hero_of(0)
	var bank: bool = await wait_until(func() -> bool: return echo.bank != StarEcho.NO_BANK, 5.0)
	ok("хост: у озера есть берег", bank and p0 != null)
	if p0 == null or not bank:
		await _skip(BARS.slice(1))
		finish()
		return
	p0.invuln = 1.0e9
	for s in p0.inv.slots:
		s.take(s.count)
	# Всё сначала: озеро пустое, цветов ещё не было.
	Game.light_blooms = 0
	song.load_state({}, false)
	echo.share()
	await barrier("clean", -1, 30.0)
	_set_day(2, Balance.DUSK_START + 0.001)
	ok("хост: вторые сумерки — звёздочка упала, а лапа ещё спит", await wait_until(func() -> bool: return song.fallen, 4.0)
			and not song.awake)
	await barrier("fallen", -1, 30.0)
	_set_day(2, 0.3)
	UI.hud.clear_notes()
	var bud: LightBud = _bud(p0)
	ok("хост: первый цветок раскрылся — лапа проснулась", bud != null and bud.shine(LightBud.seconds_for(Beams.B)) and song.awake
			and (server or await wait_until(func() -> bool: return note_has("Из озера тянется лапа"), WAIT)), _notes())
	await barrier("awake", -1, 30.0)
	# Клиент у воды с лепестком: показать, спеть.
	p0.inv.add(Herbarium.petal(Beams.B), 3)
	ok("клиент у воды", await teleport_proxy(p0, _stand(echo.bank), 6.0))
	UI.hud.clear_notes()
	await barrier("shore")
	await barrier("grove", -1, 40.0)
	ok("хост: клиент спел — за озером синяя роща, лепестки у него целы", song.color == Beams.B and song.beats == 3
			and p0.inv.count_of(Herbarium.petal(Beams.B)) == 3, str(song.save_state()))
	if not server:
		ok("хост: в ленте — кто дал имя и какое", note_has("%s даёт имя за озером: Роща «Ми-ми-ми»! Голосов теперь 1 из 7" % p0.nick),
				_notes())
	# Дело двора: печь клиента открывает форму всем.
	var spot: Vector2i = flat_cell()
	var rival: MachineBase = put_machine("Oven", spot + Vector2i(1, 0), 0)
	if rival != null:
		rival.placed_by = NetCodec.FAIR_TRADER_UID
		echo.worked(rival)
		remove_machine(rival.cell)
	ok("хост: печь Ириски, соперницы по ярмарке, форму не открывает", rival != null and song.worked == 0, "%d" % song.worked)
	var oven: MachineBase = put_machine("Oven", spot, 0)
	if oven != null:
		oven.placed_by = WormPets.uid_of(p0)
		echo.worked(oven)
	ok("хост: печь клиента — форма «Домик» в общей копилке", song.worked == 1 << 2, "%d" % song.worked)
	p0.inv.add(Herbarium.petal(Beams.R), 1)
	await barrier("form", -1, 30.0)
	UI.hud.clear_notes()
	if server:
		await barrier("word", -1, 40.0)
	else:
		# Клиент как раз примеряет красный голос, а имя даёт хозяин мира.
		player.inv.add(Herbarium.petal(Beams.R), 1)
		player.global_position = _stand(echo.bank)
		player.vel = Vector2.ZERO
		await wait(0.2)
		ok("хост: дал имя домику", echo.give_name(player, 2, Beams.R, Beams.B, 3) == ""
				and note_has("Домик «Лу-ми-лу»! Голосов теперь 2 из 7"),
				_notes())
		await barrier("word", -1, 40.0)
	ok("хост: у домика одно имя, и второй раз его не дают", song.words.size() == 1
			and song.words[0] == {"shape": 2, "color": Beams.R, "notes": [Beams.R, Beams.B, Beams.R]}, str(song.words))
	song.remember(1)
	echo.share()
	await barrier("no", -1, 30.0)
	# Издалека лапа не расслышит.
	p0.inv.add(Herbarium.petal(Beams.G), 1)
	ok("клиент далеко от озера", await teleport_proxy(p0, World.cell_to_world(spot + Vector2i(2, 0)), 6.0))
	await barrier("far", -1, 30.0)
	ok("хост: имя издалека не принято", song.words.size() == 1, str(song.words))
	# Мяу-пианино рядом с клиентом.
	var piano: MachineBase = put_machine("Piano", spot + Vector2i(3, 0), Herbarium.ORDER.find(Beams.B))
	share_put("piano", spot + Vector2i(3, 0))
	await barrier("piano", -1, 40.0)
	ok("хост: клиент сыграл три ноты, у него отвечает роща, у хозяина мира пианино просто звучит", piano != null
			and int(piano.get("plays")) == 3 and echo._keys == 0, "%d" % (int(piano.get("plays")) if piano != null else -1))
	# Ночь: Гость приходит к каждому. Третье имя — чтобы он пришёл.
	song.learn(1, Beams.G, StarEchoSong.compose(Beams.G, Beams.B, 2))
	echo.share()
	if not server:
		player.global_position = p0.global_position
		player.vel = Vector2.ZERO
	UI.hud.clear_notes()
	_set_day(2, 0.95)
	if not server:
		ok("хост: ночью Гость пришёл и к хозяину", await wait_until(func() -> bool: return song.dream == 3, 25.0), _notes())
	await barrier("night", -1, 60.0)
	share_put("state", _state())
	await barrier("done", -1, 40.0)
	var saved: Dictionary = Game.save_state().get("star_echo", {})
	ok("хост: в записи мира — роща, два имени и дела двора", saved.get("color") == Beams.B and saved.get("worked") == 6
			and (saved.get("words", []) as Array).size() == 2, str(saved))
	share_clear(["server", "piano", "state"])
	await wait_exit([0], 20.0)
	song.load_state({}, false)
	finish()


## Росток клиента на полке в небе, как в сценарии star_echo.
func _bud(p0: Player) -> LightBud:
	var cell := Vector2i(World.W / 2 + 40, 30)
	for dx in 2:
		World.set_tile(cell.x - dx, cell.y + 1, IDs.T.GRASS)
	var bud: LightBud = put_machine("LightBud", cell, 0) as LightBud
	if bud != null:
		bud.stamp(p0)
		bud.lit = Beams.B
	return bud


# ------------------------------------------------------------------ КЛИЕНТ

## Попросить у хоста имя командой, мимо лапы: "" — дал, иначе что он ответил.
func _ask(shape: int, mask: int, second: int) -> String:
	var said: Array = []
	InvOps.send(NetCodec.InvOp.NAME, {"shape": shape, "color": mask, "second": second, "size": 2},
			func(_ok: bool, no: String) -> void: said.append(no))
	await wait_until(func() -> bool: return not said.is_empty(), WAIT)
	return String(said[0]) if not said.is_empty() else "нет ответа"


func run_client(i: int) -> void:
	var nw: NetWorld = Game.net_world
	var echo: StarEcho = Game.star_echo
	var song: StarEchoSong = Game.star_song
	ok("c%d: мир хоста получен" % i, await wait_until(func() -> bool: return nw.is_joined, 25.0))
	var known: Dictionary = READY.duplicate(true)
	known.erase("dream")
	ok("c%d: имена, которые уже звучат, пришли в снимке мира, а Гостя во сне увидит сам" % i, song.save_state() == known, str(song.save_state()))
	ok("c%d: роща светится на горизонте и по сети" % i, echo.enabled() and echo.grove_color() == LightBud.tone_of(4))
	await barrier("in")
	ok("c%d: у хоста всё сначала — и у клиента тоже" % i, await wait_until(func() -> bool: return song.save_state().is_empty(), WAIT),
			str(song.save_state()))
	await barrier("clean")
	ok("c%d: вторые сумерки — звёздочка летит к озеру" % i, await wait_until(func() -> bool: return song.fallen and echo._fall > 0.0, WAIT),
			"%s, осталось %.1f" % [song.fallen, echo._fall])
	await barrier("fallen")
	ok("c%d: раскрылся первый цветок — лапа зовёт и клиента" % i, await wait_until(func() -> bool:
		return song.awake and note_has("Из озера тянется лапа"), WAIT), _notes())
	await barrier("awake")
	await barrier("shore")
	Knock.staged = true
	ok("c%d: карточка зовёт отнести лепесток к озеру" % i, await wait_until(func() -> bool:
		return String(Game.knock.step(player).get("text", "")) == "Отнеси лепесток к озеру", WAIT), str(Game.knock.step(player)))
	await _grove(i)
	var kept: Dictionary = Profile.read_grove()
	ok("c%d: своей рощи дома ещё нет — на горизонте наших миров будет эта" % i, kept.get("color") == Beams.B
			and kept.get("home") == false, str(kept))
	Profile.write_grove(HOME)
	ok("c%d: имя есть — к лапе карточка больше не зовёт" % i, Game.knock.step(player).is_empty(), str(Game.knock.step(player)))
	Knock.staged = false
	await barrier("grove")
	ok("c%d: своя печь открыла форму «Домик»" % i, await wait_until(func() -> bool: return song.worked == 1 << 2, WAIT), "%d" % song.worked)
	await _try_red(i)
	await barrier("form")
	if share_get("server") == true:
		await _press_e()
	ok("c%d: у домика есть имя, и проба кончилась" % i, await wait_until(func() -> bool:
		return song.words.size() == 1 and echo.preview == 0 and note_has("«Лу-ми-лу»! Голосов теперь 2 из 7"), WAIT), _notes())
	if share_get("server") != true:
		ok("c%d: в ленте — кто дал имя" % i, note_has("даёт имя за озером: Домик «Лу-ми-лу»"), _notes())
	ok("c%d: своя роща дома уже есть — в гостях её не затирают" % i, Profile.read_grove() == HOME, str(Profile.read_grove()))
	await barrier("word")
	await wait_until(func() -> bool: return song.worked == 6, WAIT)
	var no: String = await _ask(1, Beams.R, Beams.B)
	ok("c%d: занятый голос хост не отдаёт и говорит почему" % i, no == StarEcho.TAKEN, no)
	await barrier("no")
	await wait_until(func() -> bool: return player.inv.count_of(Herbarium.petal(Beams.G)) == 1, WAIT)
	await wait_until(func() -> bool: return not echo.in_reach(player.global_position), WAIT)
	no = await _ask(1, Beams.G, Beams.B)
	ok("c%d: издалека лапа не слышит" % i, no == StarEcho.FAR, no)
	await barrier("far")
	await _piano(i)
	await barrier("piano")
	UI.hud.clear_notes()
	ok("c%d: ночью Гость во сне пришёл и к клиенту" % i, await wait_until(func() -> bool: return song.dream == 3, 25.0)
			and note_has("Гость во сне"), "сон %d, имён %d | %s" % [song.dream, song.words.size(), _notes()])
	var again: Array = []
	nw.snapshot_applied.connect(func() -> void: again.append(true), CONNECT_ONE_SHOT)
	nw.request_snapshot()
	ok("c%d: новый снимок мира, как после перелёта, — имена те же, а сон не повторится" % i, await wait_until(func() -> bool:
		return not again.is_empty(), WAIT) and song.dream == 3 and song.words.size() == 2, "сон %d, имён %d" % [song.dream, song.words.size()])
	await barrier("night")
	await wait_until(func() -> bool: return share_get("state") != null, WAIT)
	ok("c%d: за озером у клиента то же, что у хоста" % i, share_get("state") == _state(), str(_state()))
	clear_input()
	await barrier("done")
	finish()


## Показать синий лепесток, спеть — и имя даёт хост.
func _grove(i: int) -> void:
	var echo: StarEcho = Game.star_echo
	aim(echo.global_position + Vector2(0, -32))
	ok("c%d: на берегу можно позвать лапу" % i, await wait_until(func() -> bool:
		return echo.in_reach(player.global_position) and player.inv.count_of(Herbarium.petal(Beams.B)) == 3, WAIT))
	UI.hud.clear_notes()
	await _press_e()
	ok("c%d: первое E только показывает лепесток" % i, echo.preview == Beams.B and Game.star_song.color == 0)
	await _press_e()
	ok("c%d: второе E — у рощи имя, лента зовёт посмотреть за озеро" % i, await wait_until(func() -> bool:
		return Game.star_song.beats == 3 and note_has("«Ми-ми-ми!» Смотри, за озером выросла роща"), WAIT)
			and Game.star_song.color == Beams.B and echo.preview == 0, _notes())
	ok("c%d: роща отвечает, лепестки целы" % i, await wait_until(func() -> bool: return echo.echo_pulse > 0.0, WAIT)
			and player.inv.count_of(Herbarium.petal(Beams.B)) == 3)


## Красный лепесток в лапке: примерить имя для домика, но ещё не спеть.
func _try_red(i: int) -> void:
	var echo: StarEcho = Game.star_echo
	var red: int = Herbarium.petal(Beams.R)
	await wait_until(func() -> bool: return player.inv.count_of(red) == 1, WAIT)
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].id == red:
			player.inv.selected = k
	UI.hud.clear_notes()
	await _press_e()
	ok("c%d: красный лепесток — проба имени для домика, второй голос — роща" % i, echo.preview == Beams.R and echo.choir.shape == 2
			and echo.choir.second == Beams.B, "проба %d, форма %d" % [echo.preview, echo.choir.shape])


func _piano(i: int) -> void:
	var echo: StarEcho = Game.star_echo
	await wait_until(func() -> bool: return share_get("piano") != null, WAIT)
	var cell: Vector2i = share_get("piano")
	ok("c%d: пианино пришло" % i, await wait_until(func() -> bool:
		return World.machines.get(cell) is MeowPiano and (World.machines[cell] as MeowPiano).dir == Herbarium.ORDER.find(Beams.B), WAIT))
	for k in player.inv.hotbar_size:
		if player.inv.slots[k].is_empty():
			player.inv.selected = k
			break
	aim(World.cell_to_world(cell))
	await wait(0.3)
	for _k in 3:
		await _press_e()
	ok("c%d: три ноты — и роща отвечает сама" % i, echo._keys == 3 and await wait_until(func() -> bool: return echo.echo_pulse > 0.0, WAIT),
			"нот %d" % echo._keys)
