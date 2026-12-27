extends ScenarioBase
## Точка сбора (ADR-039). Котёнок уже спел у ядра. В телескопе можно
## навестить семёрку и оставить один цвет, не меняя маршрут котолёта.

var view: TelescopeView


func run() -> void:
	var names := _names()
	_records(names)
	player.invuln = 1.0e9
	await wait(0.3)
	var house: VillageHouse = World.house_of(TelescopeView.STARGAZER)
	ok("есть обсерватория Звёздочки", house != null)
	if house == null:
		finish()
		return
	player.call("_enter_house", house)
	await wait(0.3)
	view = UI.telescope
	var told: Dictionary = view._told.duplicate()
	var pages: Array = Tech.read_chapters.duplicate()
	var song: Dictionary = Game.star_song.save_state()
	var heard: int = Game.signal_heard
	var sends: int = Game.signal_sends
	var hour: float = Game.time_of_day
	var scale0: float = UI.ui_scale
	var touch0: bool = UI.touch_on
	var insets0: Vector4 = UI.force_insets
	var canvas0: Vector2 = UI.force_canvas
	var staged: bool = RollCall.staged

	RollCall.staged = true
	Game.time_of_day = Balance.NIGHT_START + 0.05
	Game.signal_sends = 1
	Game.signal_heard = RollCall.ALL
	Tech.read_chapters.clear()
	for land in SevenLetters.LANDS.size():
		for part in SevenLetters.PARTS:
			Tech.read_chapters.append(SevenLetters.page(land, part))
	Game.star_song.load_state(names, false)
	var bag := _bag()
	var target: String = Game.voyage.target_biome()
	var route: String = Game.voyage.target
	_keyboard()
	_phone(Vector2(1600, 720), Vector4(90, 0, 0, 40), names)
	_phone(Vector2(1280, 2844), Vector4(0, 100, 0, 60), names)
	ok("маршрут котолёта и рюкзак не изменились", target == Game.voyage.target_biome()
			and route == Game.voyage.target and bag == _bag())
	ok("новый сигнал не нужен", Game.signal_sends == 1 and Game.signal_heard == (RollCall.ALL | RollCall.SANG))
	view.close()
	view._told = told
	UI.touch_on = touch0
	UI.force_insets = insets0
	UI.set_ui_scale(scale0, false)
	UI.force_canvas = canvas0
	player.call("_leave_house")
	_save(names)
	RollCall.staged = staged
	Tech.read_chapters.assign(pages)
	Game.star_song.load_state(song, false)
	Game.signal_heard = heard
	Game.signal_sends = sends
	Game.time_of_day = hour
	clear_input()
	finish()


func _bag() -> Array:
	var bag: Array = [player.inv.selected]
	for slot: ItemStack in player.inv.slots:
		bag.append([slot.id, slot.count, slot.dna, slot.garden_crop])
	return bag


## У этой семёрки озеро и домик ещё без имени.
func _names() -> Dictionary:
	var song := StarEchoSong.new()
	song.load_state({"color": 1, "beats": 2, "worked": StarEchoSong.ALL_WORK}, false)
	for seat in range(1, RollCall.SEATS):
		var mask := RollCall.mask_at(seat)
		song.learn(seat + 2, mask, StarEchoSong.compose(mask, song.color, 2 + seat % 2))
	ok("семь имён, среди них нет озера и домика", song.words.size() == StarEchoSong.EXTRA)
	song.dream = 7
	return song.save_state()


func _records(names: Dictionary) -> void:
	var song := StarEchoSong.new()
	var raw := names.duplicate(true)
	raw["gift"] = 1
	raw.words.pop_back()
	song.load_state(raw, false)
	ok("даже знакомый цвет ждёт седьмого имени", song.gift == 0 and not song.plant(1)
			and not song.save_state().has("gift"))
	raw = names.duplicate(true)
	raw["gift"] = 1
	raw.words[-1].notes[0] = 9
	song.load_state(raw, false)
	ok("битое имя не считается седьмым", song.gift == 0 and not song.plant(1) and song.words.size() == 5)
	raw = names.duplicate(true)
	for bad in [null, true, "3", 3.0, -1, 0, 8, 255]:
		raw["gift"] = bad
		song.load_state(raw, false)
		ok("неверный цвет отброшен, имена целы", song.gift == 0 and song.save_state() == names, str(bad))
	ok("не посадить пустоту, радугу или чужую маску", not song.plant(0) and not song.plant(8) and not song.plant(-1))
	for mask in range(1, 8):
		song.load_state(names, false)
		var sky: int = song.sky_key
		var expected := names.duplicate(true)
		expected["gift"] = mask
		ok("цвет %d остаётся навсегда, небо и имена прежние" % mask, song.plant(mask)
				and not song.plant(mask) and not song.plant(mask % 7 + 1)
				and song.sky_key == sky and song.save_state() == expected)
	song.load_state(names, false)
	ok("старый файл с семью именами не получает цвет сам", song.gift == 0 and song.save_state() == names)
	song.plant(2)
	song.load_state({}, false)
	ok("новая игра начинается без подарка", song.gift == 0 and song.save_state().is_empty())


func _open() -> bool:
	view.close()
	view.closed_ms = -100000
	UI.open_telescope(player)
	var opened := view.open_answers()
	ok("перекличка открыта", opened and view.answers != null)
	return opened and view.answers != null


func _keyboard() -> void:
	if not _open():
		return
	var answers = view.answers
	ok("семь голосов слышны, котёнок ещё не пел", RollCall.gathered() and not view.open_meeting())
	Game.signal_heard |= RollCall.SANG
	var last_page: int = Tech.read_chapters.pop_back()
	ok("потерянный кусочек письма не заменяет отметка о песне", not view.open_meeting())
	Tech.read_chapters.append(last_page)
	RollCall.staged = false
	ok("вне истории прогулка закрыта", not view.open_meeting())
	RollCall.staged = true
	RollCallFx.play(RollCall.answers())
	ok("дожидаемся конца песни", not view.open_meeting())
	RollCallFx.stop()
	var sel: int = view.sel
	view.key(KEY_1)
	view.key(KEY_UP)
	var m = view.meeting
	ok("вверх ведёт к семёрке без повтора имён", m != null and view.answers == answers and answers.completed == 0)
	if m == null:
		return
	m.tick(4.0)
	ok("по прилёте цвет ещё не выбран", m.chosen == -1)
	ok("прогулка не перехватывает сохранение", not view.key(KEY_F5))
	var selected: int = player.inv.selected
	var number := KEY_2 if selected == 0 else KEY_1
	hold(number)
	player.call("_handle_input", 1.0 / 60.0)
	release(number)
	ok("цифры не выбирают ячейку под поляной", player.inv.selected == selected)
	for seat in RollCall.SEATS:
		view.key(KEY_1 + seat)
		m.tick(4.0)
		ok("выбран котик %d" % (seat + 1), m.chosen == seat)
	view.key(KEY_ENTER)
	m.tick(4.0)
	ok("дойти до грядки мало", Game.star_song.gift == 0)
	view.key(KEY_ENTER)
	m.tick(4.0)
	ok("второе подтверждение оставляет цвет седьмого котика", Game.star_song.gift == RollCall.mask_at(6))
	ok("мир помнит, что в новом мире посажено семечко", " | ".join(Chronicle.lines()).contains("В новом мире посажено семечко"),
			" | ".join(Chronicle.lines()))
	for i in 30:
		m.tick(0.1)
	ok("посадили — сначала тихо: котёнок спрашивает, не ищет ли их кто-то ещё", m.knocks == 0
			and String(m._line()).contains("Вдруг кто-то тоже ищет нас?"), "%d, %s" % [m.knocks, m._line()])
	for i in 70:
		m.tick(0.1)
	ok("и снизу отвечают сами, даже если не петь", m.knocks == 3 and String(m._line()).contains("На этот раз стучу не я"),
			"%d, %s" % [m.knocks, m._line()])
	view.key(KEY_ENTER)
	ok("спеть вместе можно и после", m.knocks == 0)
	for i in 45:
		m.tick(0.1)
	ok("после дуэта два коротких и один длинный стук", m.knocks == 3 and Game.signal_sends == 1)
	view.key(KEY_2)
	ok("ответ затихает, как только подошли к другу", m.knocks == 0 and m.clearing.reply == 0.0)
	view.key(KEY_ESCAPE)
	ok("Esc возвращает к недопетому имени", view.meeting == null and view.answers == answers and answers.expected == 0)
	if view.open_meeting():
		m = view.meeting
		m.tick(4.0)
		for code in [KEY_1, KEY_ENTER, KEY_ENTER]:
			view.key(code)
			m.tick(4.0)
		ok("при новой встрече цвет не заменить", Game.star_song.gift == RollCall.mask_at(6))
		view.key(KEY_ESCAPE)
	else:
		ok("в гости можно вернуться", false)
	view.key(KEY_ESCAPE)
	ok("ещё Esc возвращает на карту", view.visible and view.answers == null and view.meeting == null and view.sel == sel)


func _phone(canvas: Vector2, insets: Vector4, names: Dictionary) -> void:
	UI.touch_on = true
	UI.force_insets = insets
	UI.set_ui_scale(2.5, false)
	UI.force_canvas = canvas
	Game.star_song.load_state(names, false)
	if not _open():
		return
	var room: Rect2 = view._room().grow(1.0)
	var board: Rect2 = view.answers.sky.board_rect()
	ok("кнопка полёта в безопасной области", board.has_area() and room.encloses(board), str([canvas, room, board]))
	for seat in [1, 6]:
		var aim: Vector2 = view.answers.seat_at(seat)
		var radius: float = view.answers.sky.touch_radius()
		view.click(aim.move_toward(board.get_center(), radius - 1))
		ok("у края кнопки полёта звучит нужный голос", view.meeting == null and view.answers.selected == seat)
	view.click(board.get_center())
	var m = view.meeting
	ok("тап по кнопке открывает прогулку", m != null, str(canvas))
	if m == null:
		return
	m.tick(4.0)
	var start_x: float = m.hero_x
	var cat: Vector2 = m.place_at(3)
	ok("четвёртый котик виден", room.has_point(cat), str([canvas, room, cat]))
	view.click(cat)
	m.tick(4.0)
	ok("тап выбирает четвёртого котика", m.chosen == 3)
	for step in 2:
		var action: Rect2 = m.action_rect()
		ok("кнопка у грядки доступна", action.has_area() and room.encloses(action), str([canvas, room, action]))
		view.click(action.get_center())
		m.tick(4.0)
		ok("тап %d у грядки" % (step + 1), Game.star_song.gift == (0 if step == 0 else RollCall.mask_at(3)))
	ok("после посадки семечка герой стоит там же, где встретил котёнка", m.hero_x == start_x)
	var area: Rect2 = view._room()
	var origin: Vector2 = m.clearing._origin(area, m.hero_x)
	var zoom: float = m.clearing._zoom(area)
	for x: float in [m.hero_x, m.clearing.KITTEN_X]:
		var face := origin + Vector2(x, -14) * zoom
		ok("у цветка обе мордочки видны и попадают в область касания грядки", area.has_point(face)
				and m.clearing.near(area, face, m.hero_x) == m.BED, str([canvas, face]))
	view.click(view.close_rect().get_center())
	ok("крестик закрывает и прогулку, и телескоп", not view.visible and view.meeting == null and view.answers == null)


func _save(names: Dictionary) -> void:
	var expected := names.duplicate(true)
	expected["gift"] = RollCall.mask_at(3)
	ok("после прогулки к именам добавился только цвет", Game.star_song.save_state() == expected)
	var plain: PackedByteArray = NetCodec.encode_coop_song(names)
	var grown: PackedByteArray = NetCodec.encode_coop_song(expected)
	ok("по сети цвет семечка едет в свободных битах: кадр той же длины, а без цвета прежний", plain.size() == grown.size()
			and not (NetCodec.decode_coop(plain)["song"] as Dictionary).has("gift")
			and NetCodec.decode_coop(grown)["song"].get("gift") == RollCall.mask_at(3), "%s | %s" % [plain, grown])
	var previous: String = Save.slot
	var title: String = Save.title
	var slot := "meeting_place_test_%d" % OS.get_process_id()
	Save.slot = slot
	var saved := Save.save_game(slot)
	ok("сохранение прогулки", saved, Save.last_error)
	if saved:
		Game.star_song.load_state({}, false)
		ok("после загрузки все имена и тот же цвет", Save.load_game(slot) and Game.star_song.save_state() == expected
				and RollCall.heard_song() and not Game.star_song.plant(1), Save.last_error)
		var keep: Dictionary = Game.voyage._keep_global()
		Game.star_song.load_state({}, false)
		Game.voyage._restore_global(keep)
		ok("имена и цвет летят между краями вместе", Game.star_song.save_state() == expected)
	Save.remove(slot)
	Save.slot = previous
	Save.title = title
