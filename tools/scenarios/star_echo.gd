extends ScenarioBase
## Первое имя у озера: вырастить синий цветок, примерить два ритма, спеть
## один из них. Проба остаётся на берегу, имя летит с котиком между краями.

const SLOT: String = "star_echo_scn"

var _slot0: String = ""
var _diary := PlayDiary.new()


func run() -> void:
	_slot0 = Save.slot
	Save.slot = SLOT
	player.invuln = 1.0e9
	_song_rules()
	var echo := Game.star_echo
	ok("в свободной игре есть озёрное эхо", is_instance_valid(echo))
	if not is_instance_valid(echo):
		_done()
		return
	Game.creative = true
	ok("в мастерской сцена выключена", not echo.enabled())
	Game.creative = false
	Game.handmade = true
	ok("на нарисованной карте сцена выключена", not echo.enabled())
	Game.handmade = false
	Game.on_paper = true
	ok("заочно песня не начинается", not echo.enabled())
	Game.on_paper = false
	Game.time_of_day = Balance.DUSK_START
	await wait(0.2)
	ok("первый вечер остаётся колокольчику", not Game.star_song.fallen)
	Game.day_number = 2
	ok("на закате звезда падает до первого цветка", await wait_until(func() -> bool:
		return Game.star_song.fallen and not Game.star_song.awake, 3.0))
	Game.time_of_day = 0.30
	ok("пока цветок не вырос, звезда не зовёт", not echo.in_reach(echo.global_position))
	if not _grow_blue() or not await _shore():
		_done()
		return
	var at := echo.global_position + Vector2(0, -32)
	ok("тап по ладони с берега выбирает лапу", player.use_target(at).get("kind") == Player.ET_STAR_ECHO)
	var blue := Herbarium.petal(Beams.B)
	player.inv.remove_id(blue, Balance.LIGHT_BUD_PETALS)
	await _tap_e()
	ok("без лепестка нет пробы и имени", echo.preview == 0 and Game.star_song.color == 0)
	player.inv.add(blue, Balance.LIGHT_BUD_PETALS)
	Game.voyage.fueling = true
	ok("при защите котолёта лапа не забирает нажатие", not echo.in_reach(player.global_position))
	Game.voyage.fueling = false
	Game.raid_active = true
	ok("в налёт лапа прячется и не забирает нажатие", await wait_until(func() -> bool:
		return not echo.visible and player.use_target(at).get("kind") != Player.ET_STAR_ECHO, 2.0))
	Game.raid_active = false
	if not await _shore():
		_done()
		return
	await _tap_e()
	ok("первое E только показывает лепесток", echo.preview == Beams.B and Game.star_song.color == 0
			and echo.grove_color() == Color.TRANSPARENT and _petals_intact())
	player.global_position = World.spawn_point
	player.vel = Vector2.ZERO
	ok("ушли с берега — проба забыта, лепестки целы", await wait_until(func() -> bool:
		return echo.preview == 0, 2.0) and Game.star_song.color == 0 and _petals_intact())
	if not await _shore():
		_done()
		return
	# Обе стороны озера подходят: две клетки по песку от кромки, 64 пикселя от лапы.
	var inland := Vector2i.LEFT if player.global_position.x < echo.global_position.x else Vector2i.RIGHT
	var far := echo.bank + inland * 2
	stand_at_cell(far)
	await _tap_e()
	ok("с дальнего места слышно два слога", echo.preview == Beams.B and echo._notes == 2
			and echo.hint(player).contains("Ми-ми"))
	ok("сохранение во время пробы", Save.save_game(SLOT), Save.last_error)
	await _tap_e()
	ok("второе E издали — «Ми-ми»", Game.star_song.color == Beams.B and Game.star_song.beats == 2
			and echo.preview == 0 and _petals_intact())
	ok("загрузка с берега", Save.load_game(SLOT), Save.last_error)
	ok("имени и пробы в файле ещё нет, цветок уже был", Game.star_song.awake and Game.star_song.color == 0
			and echo.preview == 0 and Game.light_blooms == 1 and _petals_intact())
	if not await _shore():
		_done()
		return
	stand_at_cell(far)
	await _tap_e()
	stand_at_cell(echo.bank)
	ok("шаг к воде меняет пробу на три слога", await wait_until(func() -> bool:
		return echo.preview == Beams.B and echo._notes == 3 and echo.hint(player).contains("Ми-ми-ми"), 2.0))
	_diary.hero = player
	_diary.start()
	await _tap_e()
	ok("второе E у воды — синяя роща «Ми-ми-ми»", _named() and echo.preview == 0)
	ok("имя рощи — и в профиле: её будет видно из наших миров", Profile.read_grove().get("color") == Beams.B
			and Profile.read_grove().get("beats") == 3 and Profile.read_grove().get("home") == true, str(Profile.read_grove()))
	ok("роща отвечает на песню", await wait_until(func() -> bool: return echo.echo_pulse > 0.0, 4.0))
	await _tap_e()
	ok("ещё один зов не тратит лепесток и не меняет имя", _named())
	ok("дневник отличает имя от повтора на месте", _story("grove") == 1 and _story("paw_return") == 0)
	var world_log: String = " ".join(Chronicle.lines())
	ok("хроника мира помнит, как назвали рощу", world_log.count("За озером выросла роща «Ми-ми-ми»") == 1, world_log)
	player.global_position = echo.global_position + Vector2(220, -60)
	player.vel = Vector2.ZERO
	await wait(0.15)
	if not await _shore():
		_done()
		return
	await _tap_e()
	await _tap_e()
	ok("ушли с берега и позвали снова — в дневнике одно возвращение", _story("paw_return") == 1)
	ok("песня — и в файле хозяина, и в снимке входа: по сети она общая",
			Game.save_state().has("star_echo") and Save.gather_join()["game"].get("star_echo") == Game.save_state()["star_echo"])
	_travel()
	await _at_home()
	await _piano()
	_done()


func _story(key: String) -> int:
	return int(_diary.totals.get("story", {}).get(PlayDiary.STORY_WORDS[key], 0))


func _song_rules() -> void:
	var song := StarEchoSong.new()
	song.load_state(null, true)
	ok("старый мир с цветком будит лапу без готового имени", song.awake and song.color == 0 and song.beats == 0)
	ok("один цветок не меняет формат старого файла", song.save_state(true).is_empty())
	song.load_state(song.save_state(), false)
	ok("в другом краю помнит цветение без местного счётчика", song.awake and not song.save_state(false).is_empty())
	song.fallen = true
	ok("после падения звезды запись нужна даже в краю с цветком", song.save_state(true).get("fallen") == true)
	for bad in [42, {"color": "4", "beats": 2}, {"color": 8, "beats": 2}, {"color": 4, "beats": 7}]:
		song.load_state(bad, false)
		ok("битая запись не даёт имени: %s" % str(bad), song.save_state().is_empty())
	var names := ["Лу-лу", "На-на", "Ми-ми", "Ра-ра", "Мур-мур", "Ля-ля", "Ви-ви"]
	for i in names.size():
		var mask: int = Herbarium.ORDER[i]
		ok("слог лепестка %d" % mask, StarEchoSong.name_for(mask, 2) == names[i])
	ok("радужный лепесток даёт первый голос", StarEchoSong.voice(LightBud.RAINBOW) == Beams.R)


func _grow_blue() -> bool:
	# Короткая полка травы в небе, как в light_flower. Ускоряем только время под лучом.
	var cell := Vector2i(World.W / 2 + 40, 30)
	clear_cells(cell + Vector2i(-1, -2), cell)
	for x in [cell.x - 1, cell.x]:
		World.set_tile(x, cell.y + 1, IDs.T.GRASS)
	stand_at_cell(cell + Vector2i.LEFT)
	var bud := put_machine("LightBud", cell, 0) as LightBud
	if bud == null:
		return false
	bud.stamp(player)
	bud.lit = Beams.B
	ok("синий цветок разбудил лапу", bud.shine(LightBud.seconds_for(Beams.B)) and bud.bloom == Beams.B
			and Game.light_blooms == 1 and Game.star_song.awake)
	bud.interact(player)
	ok("лепестки цветка в рюкзаке", _petals_intact() and bud.bloom == 0)
	return _petals_intact()


func _shore() -> bool:
	var echo := Game.star_echo
	var found := await wait_until(func() -> bool: return echo.bank.x >= 0, 3.0)
	ok("у дикого озера нашёлся песчаный берег", found and World.get_tile_v(echo.bank + Vector2i.DOWN) == IDs.T.SAND)
	if not found:
		return false
	stand_at_cell(echo.bank)
	# Целимся выше воды: нажатие адресовано именно лапе, даже если приплыла рыбка.
	aim(echo.global_position + Vector2(0, -32))
	var ready := await wait_until(func() -> bool: return echo.in_reach(player.global_position), 2.0)
	ok("на берегу можно позвать лапу", ready, str(echo.bank))
	return ready


func _tap_e() -> void:
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.15)


func _petals_intact() -> bool:
	return player.inv.count_of(Herbarium.petal(Beams.B)) == Balance.LIGHT_BUD_PETALS


func _named() -> bool:
	return Game.star_song.color == Beams.B and Game.star_song.beats == 3 and _petals_intact() \
			and Game.star_echo.grove_color() == LightBud.tone_of(Beams.B)


func _travel() -> void:
	var v := Game.voyage
	var home := World.world_seed
	ok("перелёт в Снег", v.travel(Biomes.SNOW) and World.biome == Biomes.SNOW)
	ok("в Снегу цветков ещё нет, роща и имя прилетели", Game.light_blooms == 0 and _named())
	ok("сохранение в Снегу", Save.save_game(SLOT), Save.last_error)
	Game.star_song.load_state({}, false)
	World.biome = Biomes.MEADOW
	ok("загрузка в Снег", Save.load_game(SLOT), Save.last_error)
	ok("после загрузки в Снегу имя на месте", World.biome == Biomes.SNOW and v.biome == Biomes.SNOW
			and Game.light_blooms == 0 and _named())
	ok("возвращение в Мурград", v.travel(Biomes.MEADOW) and World.world_seed == home and World.biome == Biomes.MEADOW)
	ok("дома один цветок и всё та же роща", Game.light_blooms == 1 and _named())


func _at_home() -> void:
	var cell := Vector2i(World.W / 2 + 40, 30)
	var bud := World.machines.get(cell) as LightBud
	ok("вернулись к нашему ростку", is_instance_valid(bud))
	if not is_instance_valid(bud):
		return
	stand_at_cell(cell + Vector2i.LEFT)
	bud.lit = Beams.B
	ok("росток в том же цвете снова раскрылся", bud.shine(LightBud.seconds_for(Beams.B)))
	ok("на этот раз первым позвал росток, ему ответила роща", await wait_until(func() -> bool:
		return Game.star_echo.echo_pulse > 0.0, 4.0))


func _piano() -> void:
	var echo := Game.star_echo
	var cell := Vector2i(World.W / 2 + 38, 30)
	World.set_tile(cell.x, cell.y + 1, IDs.T.GRASS)
	var piano := put_machine("Piano", cell, 2) as MeowPiano
	if not is_instance_valid(piano):
		return
	stand_at_cell(cell + Vector2i.RIGHT)
	aim(piano.global_position)
	ok("подсказка даёт имя, ноту и число нажатий", piano.logic_hint().contains("Ми-ми-ми")
			and piano.logic_hint().contains("МИ × 3"))
	await wait_until(func() -> bool: return echo._left == 0 and echo.echo_pulse == 0.0, 3.0)
	for i in 3:
		piano.play()
	ok("автоматическая мелодия не заводит рощу", piano.plays == 3 and echo._keys == 0 and echo._left == 0)
	piano.dir = 1
	piano.interact(player)
	ok("другая нота звучит как обычно", piano.plays == 4 and echo._keys == 0)
	piano.dir = 2
	await _tap_e()
	ok("одна звезда над клавишами, ещё нет ответа", echo._keys == 1 and echo._left == 0)
	piano.dir = 1
	await wait(0.1)
	ok("перенастроили инструмент — можно начать заново", echo._keys == 0)
	piano.dir = 2
	await _tap_e()
	await wait(1.0)
	await _tap_e()
	ok("две ноты с паузой, роща ждёт третью", echo._keys == 2 and echo.echo_pulse == 0.0)
	await _tap_e()
	var plays := piano.plays
	ok("третье нажатие заканчивает зов, в дневнике один дуэт", echo._keys == 3
			and echo._left == 3 and echo.echo_pulse == 0.0 and _story("grove_piano") == 1)
	ok("после паузы отвечает роща, без второго нажатия клавиш", await wait_until(func() -> bool:
		return echo.echo_pulse > 0.0, 2.0) and echo._left == 2 and piano.plays == plays)
	ok("после ответа звёзды гаснут, имя и лепестки целы", await wait_until(func() -> bool:
		return echo._keys == 0 and echo.echo_pulse == 0.0, 3.0) and _named())


func _done() -> void:
	_diary.stop()
	clear_input()
	Game.raid_active = false
	for b in Biomes.ORDER:
		Save.remove(Game.voyage.park_slot(b))
	Save.remove(SLOT)
	Save.slot = _slot0
	finish()
