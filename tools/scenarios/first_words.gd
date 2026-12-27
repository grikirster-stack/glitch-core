extends ScenarioBase
## У берега уже названа роща. Пробу можно унести только в памяти, а имена
## прилетают вместе с котиком даже в край, где таких машин никогда не было.

const SLOT := "first_words_test"
var _previous := ""
var echo: StarEcho
var song: StarEchoSong


func run() -> void:
	_previous = Save.slot
	Save.slot = SLOT
	player.invuln = 1.0e9
	echo = Game.star_echo
	song = Game.star_song
	Game.time_of_day = 0.3
	_bad_data()
	song.load_state({"color": 4, "beats": 3}, false)
	ok("старая роща без новых имён", song.words.is_empty() and song.shape_for(4) == 0
			and StarEchoSong.title(song.tune(4)) == "Ми-ми-ми")
	if not await wait_until(func() -> bool: return echo.bank != StarEcho.NO_BANK, 3.0):
		ok("нашёлся берег", false)
		_done()
		return
	var inland := Vector2i.LEFT if World.cell_to_world(echo.bank).x < echo.global_position.x else Vector2i.RIGHT
	var far := echo.bank + inland * 2
	stand_at_cell(far)
	await wait(0.25)
	_select(1)
	await _press()
	ok("без работы форма не рождается", echo.preview == 0 and song.words.is_empty())
	song.remember(1)
	song.remember(2)
	await _press()
	ok("проба озера с двумя голосами", echo.preview == 1 and echo.choir.shape == 1
			and echo.hint(player).contains("Лу-ми") and song.words.is_empty())
	ok("пока не спели, в файле только выполненные дела", not song.save_state().has("words"))
	await _press(Vector2(-51, -42))
	ok("нажали на рисунок — примерили домик", echo.choir.shape == 2 and song.words.is_empty())
	await _press(Vector2(-51, -42))
	ok("снова озеро", echo.choir.shape == 1)
	await _press(Vector2(26, -85))
	ok("нажали красную голову — Лу-лу", echo.choir.second == 1 and StarEchoSong.title(echo._melody) == "Лу-лу")
	await _press(Vector2(-6, -85))
	ok("синяя голова возвращает Ми", echo.choir.second == 4)
	player.global_position = echo.global_position + Vector2(220, -60)
	await wait(0.15)
	ok("ушли с берега, все лепестки целы", echo.preview == 0 and song.words.is_empty()
			and player.inv.count_of(Herbarium.petal(1)) == 3)
	stand_at_cell(far)
	await _press()
	await _press()
	ok("озеро получило имя, мелодия отличается от рощи", song.shape_for(1) == 1
			and StarEchoSong.title(song.tune(1)) == "Лу-ми" and echo.voice_shape == 1)
	ok("роща не потеряла ни одного слога", song.color == 4 and song.beats == 3)
	await _press()
	ok("тот же лепесток поёт знакомое имя", song.words.size() == 1 and echo.preview == 0)
	await _empty_paws()
	await _press(Vector2(-16, -85))
	ok("по нажатию на голову можно позвать рощу", echo.voice_shape == 0)
	_select(2)
	stand_at_cell(echo.bank)
	await _press()
	await _press()
	ok("домик выучил трёхсложное имя", song.shape_for(2) == 2
			and StarEchoSong.title(song.tune(2)) == "На-лу-на")
	ok("днём Гость не прилетает", echo._guest_time == 0.0 and song.dream == 0)
	Game.time_of_day = 0.75
	var ninja: NinjaCat = NinjaCat.create(player.global_position + Vector2(140.0, -20.0), 5)
	World.add_world_node(ninja)
	await wait(2.5)
	ok("рядом заколдованный ниндзя — Гость ждёт", echo._guest_time == 0.0 and song.dream == 0)
	Game.time_of_day = 0.95
	var late: bool = StarEcho._noisy(player)
	Game.time_of_day = Balance.NIGHT_START + 0.005
	var early: bool = StarEcho._noisy(player)
	Game.time_of_day = 0.75
	ok("под утро прилетит и при ниндзя, а в первые секунды ночи — нет: отряд ещё только идёт", early and not late)
	ninja._free_cat(player)
	ok("ниндзя расколдован — Гость сам зовёт первую рощу", await wait_until(func() -> bool:
		return echo._guest_started and echo._guest_time > 0.0 and echo.voice_shape == 0, 9.0))
	ok("только после песни помнит этот сон", await wait_until(func() -> bool: return song.dream == 3, 5.0))
	ok("домик ответил роще своим именем", echo.voice_shape == 2 and echo._melody == song.tune(2))
	Game.time_of_day = 0.3
	_piano(far + inland)
	for i in 4:
		var mask: int = [3, 6, 5, 7][i]
		song.remember(i + 3)
		_select(mask)
		stand_at_cell(echo.bank)
		await _press()
		if i == 3:
			await _pad_reaches()
		await _press()
		ok("новая форма %d, лепестки целы" % (i + 3), song.shape_for(mask) == i + 3
				and player.inv.count_of(Herbarium.petal(mask)) == 3)
	song.remember(7)
	song.remember(8)
	ok("семь голосов выбрали семь из девяти форм", song.words.size() == 6 and song.next_shape() == 0)
	var original := song.save_state()
	ok("сохранение", Save.save_game(SLOT), Save.last_error)
	song.load_state({}, false)
	ok("в новом мире хор пуст", song.words.is_empty() and song.worked == 0)
	ok("загрузка восстанавливает голоса и сон", Save.load_game(SLOT) and song.save_state() == original)
	var joined: Dictionary = original.duplicate(true)
	joined.erase("dream")
	ok("вошедший друг получает все имена в снимке мира, а Гостя во сне увидит сам",
			Save.gather_join()["game"].get("star_echo") == joined)
	var wire: Dictionary = NetCodec.decode_coop(NetCodec.encode_coop_song(original)).get("song", {})
	wire["dream"] = original["dream"]
	song.load_state(wire, false)
	ok("кадр SONG несёт те же имена", song.save_state() == original, str(wire))
	ok("семь имён перелетели в Снег", Game.voyage.travel(Biomes.SNOW) and song.save_state() == original)
	ok("обратно в Мурград со всеми именами", Game.voyage.travel(Biomes.MEADOW) and song.save_state() == original)
	_done()


## Позвал рощу с пустыми лапками: что лапа посоветует. Раньше загадка Мудреца отправляла растить цвет, который
## уже лежит в рюкзаке.
func _empty_paws() -> void:
	player.inv.selected = empty_slot()
	await _press()
	ok("новых лепестков нет — загадка Мудреца про ещё не спетый цвет", note_has("Мудрец: какой голос"), str(note_texts()))
	player.inv.add(Herbarium.petal(2), 1)
	player.inv.selected = empty_slot()
	await _press()
	ok("новый лепесток в рюкзаке — «возьми его в лапку»", note_has(StarEcho.Choir.TAKE_PETAL) and echo.preview == 0,
			str(note_texts()))
	var worked: int = song.worked
	song.worked = 1 << 1
	await _press()
	ok("а новой формы нет — какое дело двора её откроет", note_has(StarEcho.Choir.NEED_WORK), str(note_texts()))
	song.worked = worked


func _select(mask: int) -> void:
	var petal := Herbarium.petal(mask)
	player.inv.add(petal, 3)
	player.inv.selected = slot_of(petal)


func _press(offset: Vector2 = Vector2(0, -32)) -> void:
	aim(echo.global_position + offset)
	await wait(0.05)
	if offset != Vector2(0, -32):
		ok("тап выбирает часть хора %s" % str(offset), player.use_target(echo.global_position + offset).get("kind") == Player.ET_STAR_ECHO)
	hold(KEY_E)
	await wait(0.12)
	release(KEY_E)
	await wait(0.15)


## Геймпад: с берега правый стик доводит крестик до каждой из семи голов и до рисунка формы, а кнопка их выбирает.
## Имя дано — крестик снова не дальше лап.
func _pad_reaches() -> void:
	var wanted: Array = echo.choir._colors.duplicate()
	wanted.append(StarEcho.Choir.CHANGE)
	clear_input()
	var seen: Dictionary = {}
	for turn in 120:
		for tilt in [0.32, 0.38, 0.45, 0.6, 0.75, 0.9, 1.0]:
			_stick(Vector2.from_angle(TAU * float(turn) / 120.0) * float(tilt))
			seen[echo._pointed(player)] = Vector2.from_angle(TAU * float(turn) / 120.0) * float(tilt)
	var lost: Array = wanted.filter(func(voice) -> bool: return not seen.has(voice))
	ok("геймпад: крестик достаёт до каждой головы и до рисунка формы", GamePad.active and lost.is_empty(), "мимо %s из %s" % [
			str(lost), str(wanted)])
	var far: int = wanted[0]
	_stick(seen.get(far, Vector2.ZERO))
	var button := InputEventJoypadButton.new()
	button.button_index = JOY_BUTTON_X
	for down in [true, false]:
		button.pressed = down
		Input.parse_input_event(button.duplicate())
		await wait(0.15)
	ok("геймпад: кнопка выбрала дальний голос", echo.choir.second == far and echo.preview != 0, "%d, нужен %d" % [echo.choir.second, far])
	_stick(Vector2.ZERO)
	var near: float = StarEcho.pad_far(null)
	GamePad.reset()
	ok("геймпад: не у лапы крестик не дальше лап", near == GamePad.AIM_FAR and StarEcho.pad_far(player) == StarEcho.PAD_FAR)
	aim(echo.global_position + Vector2(0, -32))
	await wait(0.05)


func _stick(at: Vector2) -> void:
	for axis in [JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y]:
		var ev := InputEventJoypadMotion.new()
		ev.axis = axis
		ev.axis_value = at.x if axis == JOY_AXIS_RIGHT_X else at.y
		Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _piano(at: Vector2i) -> void:
	var piano := put_machine("Piano", at, 0) as MeowPiano
	if not is_instance_valid(piano):
		return
	piano.interact(player)
	ok("на клавишах начался мотив озера", echo._keys == 1 and piano.logic_hint().contains("Лу-ми"))
	piano.dir = 2
	piano.interact(player)
	ok("две клавиши разной высоты зовут озеро", echo.voice_shape == 1 and echo._keys == 2 and echo._left == 2)
	remove_machine(at)


func _bad_data() -> void:
	var copy := StarEchoSong.new()
	copy.load_state({"worked": 2}, false)
	ok("дело до цветения не будит лапу", not copy.awake and copy.next_shape() == 1)
	var raw := {"color": 4, "beats": 2, "worked": 6, "dream": 7, "words": [
			{"shape": 1, "color": 1, "notes": [1, 4]}, {"shape": 1, "color": 3, "notes": [3, 1]},
			{"shape": 2, "color": 2, "notes": [2, "Лу"]}, {"shape": 99, "color": 3, "notes": [3, 1]},
			{"shape": 2, "color": 4, "notes": [4, 4]}, {"shape": 2, "color": 5, "notes": [5, 7]}]}
	copy.load_state(raw, false)
	ok("порченые, чужие и повторные слова отсеяны", copy.words.size() == 1 and copy.dream == 0 and copy.next_shape() == 2)
	ok("после загрузки сохраняется мелодия", StarEchoSong.title(copy.tune(1)) == "Лу-ми")
	ok("нежелательная пара превращается в трёхсложное имя", StarEchoSong.compose(4, 2, 2).size() == 3)


func _done() -> void:
	clear_input()
	for b in Biomes.ORDER:
		Save.remove(Game.voyage.park_slot(b))
	Save.remove(SLOT)
	Save.slot = _previous
	finish()
