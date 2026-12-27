extends "res://tools/mp/scenarios/mp_story.gd"
## mp_meeting: «Точка сбора» вдвоём (ADR-039, глава 5). Всю историю подряд проходит mp_story, а здесь — то, что бывает
## только вдвоём:
##  * кто стоит рядом у телескопа, тот и на поляне идёт следом; друг ещё на улице — на поляне его нет;
##  * нажали «Посадить» разом — цветок один, у обоих того же цвета, и строка о нём — только у того, кто опоздал;
##  * чужой цвет, второе семечко и просьбу до песни котёнка хост не принимает;
##  * назавтра Аня вернулась: цветок ждёт, и последние слова главы она слышит, даже если не поёт, — но только в первый
##    прилёт. Карточка к телескопу больше не зовёт.

const SEAT_HOST: int = 1
const SEAT_ANYA: int = 4


## Семь писем и семь имён собраны; котёнка ещё не слышали.
func _gathered() -> void:
	var song: StarEchoSong = Game.star_song
	song.load_state({"color": Beams.R, "beats": 3, "worked": StarEchoSong.ALL_WORK}, false)
	for seat in range(1, RollCall.SEATS):
		var mask: int = RollCall.mask_at(seat)
		song.learn(seat + 2, mask, StarEchoSong.compose(mask, song.color, 2 + seat % 2))
	Tech.read_chapter(Knock.DIARY)
	for land in SevenLetters.LANDS.size():
		for part in SevenLetters.PARTS:
			Tech.read_chapter(SevenLetters.page(land, part))
	Game.signal_sends = 1
	Game.signal_heard = RollCall.ALL


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	_seed0 = World.world_seed
	Knock.staged = true
	RollCall.staged = true
	World.yard_skip = false
	make_biome(Biomes.MEADOW, _seed0)
	Net.session["biome"] = World.biome
	player.invuln = 1.0e9
	Game.knock.state = Knock.St.DONE
	_gathered()
	_set_day(5, 0.3)
	launch(range(clients))
	ok("друзья в одном мире", await wait_players(1 + clients, 90.0) and await wait_proxies(clients, 30.0))
	await barrier("in")
	var look: VillageHouse = World.house_of(Village.STARGAZER)
	if hero_of(0) == null or look == null:
		ok("Аня и обсерватория есть", false)
		await _tidy()
		return
	hero_of(0).invuln = 1.0e9
	await _too_early()
	await _together(look)
	await _at_once()
	await _next_evening(look)
	await _tidy()


## До песни котёнка дороги нет: просьбу хост не принимает.
func _too_early() -> void:
	await barrier("asked")
	ok("хост: котёнок ещё не пел — семечко сажать рано", Game.star_song.gift == 0 and not RollCall.road_open())
	Game.signal_heard |= RollCall.SANG
	await barrier("sang")


func _together(look: VillageHouse) -> void:
	var door: Vector2 = look.door_pos() + Vector2(0.0, 4.0)
	_set_day(5, 0.9)
	ok("хост: Аня у обсерватории", await teleport_proxy(hero_of(0), door, 6.0))
	player.global_position = door
	player.vel = Vector2.ZERO
	var place = await _fly()
	ok("хост: полетел к роще один — друг на улице, и на поляне его нет", place != null and place.mates.is_empty()
			and not hero_of(0).indoors())
	await barrier("alone")
	if place != null:
		ok("хост: Аня вошла к телескопу — и на поляне они вдвоём", await wait_until(func() -> bool:
			return place.mates.keys() == [hero_of(0)], WAIT), str(place.mates))
		_press_there(place, [KEY_1 + SEAT_HOST])
		ok("хост: друг идёт следом и встаёт с другой стороны котика", _hurry(place, func() -> bool:
			return place.mates.get(hero_of(0)) == place.Clearing.mate_at(SEAT_HOST, 0))
				and place.Clearing.mate_at(SEAT_HOST, 0) < float(place.Clearing.X[SEAT_HOST]) and place.hero_x > float(place.Clearing.X[SEAT_HOST]),
				"%s, котик %.0f" % [place.mates, place.hero_x])
		_press_there(place, [KEY_ENTER])
	await barrier("ready", -1, 60.0)


func _at_once() -> void:
	var place = UI.telescope.meeting
	notes.clear()
	await barrier("now")
	UI.telescope.key(KEY_ENTER)
	ok("хост: семечко в земле", await wait_until(func() -> bool: return Game.star_song.gift != 0, WAIT))
	await barrier("sown", -1, 40.0)
	var first: bool = Game.star_song.gift == RollCall.mask_at(SEAT_HOST)
	ok("хост: нажали разом — цветок один, и строка о нём — у того, кто опоздал", Game.star_song.gift in
			[RollCall.mask_at(SEAT_HOST), RollCall.mask_at(SEAT_ANYA)] and notes_with("сажает семечко") == int(not first),
			"%d, строк %d" % [Game.star_song.gift, notes_with("сажает семечко")])
	_share("first", first)
	ok("хост: снизу отвечают", place != null and _not_me(place))
	ok("хост: в хронике семечко одно", " | ".join(Chronicle.lines()).count("В новом мире посажено семечко") == 1,
			" | ".join(Chronicle.lines()))
	await _written("flower")
	_fly_home()


## Аня ушла спать, а назавтра вернулась: её процесс новый, и последних слов в нём ещё не слышали.
func _next_evening(look: VillageHouse) -> void:
	await barrier("leave")
	ok("хост: Аня ушла", await wait_until(func() -> bool: return Net.peers.size() == 1, 20.0))
	_set_day(6, _dusk())
	relaunch(0)
	ok("хост: Аня вернулась", await wait_players(1 + clients, 90.0) and await wait_proxies(clients, 30.0))
	hero_of(0).invuln = 1.0e9
	Game.time_of_day = _dusk()
	Game.net_world.publish_global()
	await _written("back")
	ok("хост: семечко посажено — карточка к телескопу не зовёт", not _to_telescope(), _step())
	_set_day(6, 0.95)
	ok("хост: Аня у обсерватории", await teleport_proxy(hero_of(0), look.door_pos() + Vector2(0.0, 4.0), 6.0))
	await barrier("lens")
	await barrier("seen", -1, 90.0)
	ok("хост: Аня просила посадить ещё — цветок прежний", Game.star_song.gift != 0 and _tale() == share_get("back"), str(_tale()))


# ------------------------------------------------------------------ АНЯ

func run_client(i: int) -> void:
	Knock.staged = true
	RollCall.staged = true
	if is_rejoin():
		await _back(i)
		return
	ok("Аня: мир получен", await wait_until(func() -> bool: return Game.net_world.is_joined, 25.0))
	await barrier("in")
	ok("Аня: котёнок ещё не пел — дороги нет, и хост семечка не примет", not RollCall.road_open() and await _refused(1))
	await barrier("asked")
	await barrier("sang")
	Game.signal_heard |= RollCall.SANG   # песню у ядра слышит каждый сам
	await barrier("alone", -1, 60.0)
	ok("Аня: чужой цвет и пустоту хост не принимает", await _refused(0) and await _refused(8) and Game.star_song.gift == 0)
	var place = await _fly()
	ok("Аня: летит к роще", place != null)
	if place != null:
		ok("Аня: хозяин мира — рядом", await wait_until(func() -> bool: return place.mates.size() == 1, WAIT), str(place.mates))
		_press_there(place, [KEY_1 + SEAT_ANYA, KEY_ENTER])
	notes.clear()
	await barrier("ready", -1, 60.0)
	await barrier("now")
	UI.telescope.key(KEY_ENTER)
	ok("Аня: цветок на грядке", place != null and await wait_until(func() -> bool:
		return Game.star_song.gift != 0 and not place._asked, WAIT) and _hurry(place, func() -> bool: return place.bloom == 1.0),
			str(Game.star_song.gift))
	await barrier("sown", -1, 40.0)
	ok("Аня: снизу отвечают и ей", place != null and _not_me(place))
	_check(i, "цветок один на двоих:", await _same("flower"))
	ok("Аня: строка о семечке — у того, кто опоздал", notes_with("сажает семечко") == int(share_get("first") == true), str(notes))
	_fly_home()
	await barrier("leave")
	finish()


## Просьбу посадить цвет mask хост отклонил.
func _refused(mask: int) -> bool:
	var said: Array = []
	InvOps.send(NetCodec.InvOp.NAME, {"shape": StarEchoSong.SEED, "color": mask}, func(done: bool, _why: String) -> void: said.append(done))
	return await wait_until(func() -> bool: return not said.is_empty(), 6.0) and said == [false]


func _back(i: int) -> void:
	ok("Аня вернулась: цветок ждёт", await wait_until(func() -> bool: return Game.net_world.is_joined, 25.0) and Game.star_song.gift != 0)
	_check(i, "назавтра", await _same("back"))
	ok("Аня вернулась: карточка к телескопу не зовёт", not _to_telescope(), _step())
	await barrier("lens")
	var view: TelescopeView = UI.telescope
	for land in TelescopeView.NEWS:
		view._told[land] = true   # о письмах и огоньках Звёздочка скажет первым делом
	view._told["lit"] = RollCall.SEATS
	var place = await _fly()
	ok("Аня вернулась: Звёздочка о цветке говорит «ваш»", view.note.contains("ваш цветок"), view.note)
	if place != null:
		ok("Аня вернулась: цветок уже вырос", place.bloom == 1.0)
		ok("Аня вернулась: ничего не нажимает — а снизу отвечают", _not_me(place), "%d, %s" % [place.knocks, place._line()])
	ok("Аня вернулась: второе семечко хост не примет", await _refused(RollCall.mask_at(6)))
	view.key(KEY_DOWN)
	view.open_meeting()
	place = view.meeting
	if place != null:
		for k in 160:
			place.tick(0.1)
		ok("Аня: слетала ещё раз — теперь стучат, только если спеть", place.knocks == 0 and String(place._line()).contains("Ваше семечко ждёт гостя"),
				"%d, %s" % [place.knocks, place._line()])
		view.key(KEY_ENTER)
		for k in 60:
			place.tick(0.1)
		ok("Аня: спела с котёнком — отвечают снова", _not_me(place), "%d, %s" % [place.knocks, place._line()])
	_fly_home()
	await barrier("seen", -1, 60.0)
	finish()
