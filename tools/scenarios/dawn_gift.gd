extends ScenarioBase
## Подарок рассвета (Perks, docs/adr/0021-dawn-gift.md): пережил ночь — выбери одно из трёх.
##  * правила: семь подарков, в мире собирают четыре — после 1-й, 3-й, 6-й и 10-й ночи; три
##    карточки разные, из не взятых, у того же героя в том же мире — те же;
##  * рассвет: подарок ждёт, строка зовёт; не взял — второй не копится; кто рассвет не
##    встретил, остаётся без подарка; в мастерской подарков нет;
##  * страница: клавиша P и кнопка паузы, три карточки, «Потом»; на рассвете страница
##    открывается сама и первые мгновения нажатий не слушает;
##  * каждый подарок делает то, что обещает: прыжок, падение, подбор вещей, вода, еда,
##    обзор в пещере, «Девять жизней»;
##  * подарки переживают сохранение и загрузку.
## Замеры идут в коробах, вырезанных в камне под землёй: ни рельефа, ни деревьев.

var _cx: int = 0
var _floor: int = 0
var _pm: PauseMenu = null


func run() -> void:
	await wait(0.3)
	_pm = UI.pause
	_cx = World.W / 2 + 70
	# Глубоко под самой низкой точкой рельефа над коробами: там обзор подземный, а не «с поверхности».
	var low: int = 0
	for x in range(_cx - 4, _cx + 100):
		low = maxi(low, World.surface[x])
	_floor = mini(low + 30, World.H - 8)
	_rules()
	await _dawn()
	await _page()
	await _popup()
	await _fits()
	await _jump()
	await _fall()
	await _magnet()
	await _water()
	await _food()
	await _lives()
	await _eyes()
	await _saved()
	_pm.close()
	Game.gifts_in_scenario = false
	UI.gift_popup_in_tests = false
	_perks(0)
	player.gift_pending = false
	player.gift_fresh = false
	player.life_day = -1
	player.hp = Player.MAX_HP
	clear_input()
	finish()


# ------------------------------------------------------------------ ПРАВИЛА

func _rules() -> void:
	ok("подарков семь, в одном мире собирают четыре: после 1-й, 3-й, 6-й и 10-й ночи",
			Perks.LIST.size() == 7 and Perks.MAX == 4 and Perks.NIGHTS == [1, 3, 6, 10], str(Perks.NIGHTS))
	var came: Array = []
	var mask: int = 0
	for night in range(1, 30):
		if Perks.due(mask, night):
			came.append(night)
			mask |= 1 << Perks.count(mask)
	ok("по рассветам: подарок приходит после ночей 1, 3, 6 и 10 — и больше не приходит",
			came == [1, 3, 6, 10] and Perks.nights_left(mask, 29) == -1, str(came))
	var bits: Dictionary = {Perks.SPRING: Perks.B_SPRING, Perks.PADS: Perks.B_PADS, Perks.MAGNET: Perks.B_MAGNET,
			Perks.FISHTAIL: Perks.B_FISHTAIL, Perks.BELLY: Perks.B_BELLY, Perks.EYES: Perks.B_EYES, Perks.LIVES: Perks.B_LIVES}
	var bits_ok: bool = bits.size() == Perks.LIST.size()
	for id in bits:
		bits_ok = bits_ok and int(bits[id]) == 1 << Perks.index_of(String(id))
	ok("бит каждого подарка стоит на его месте в списке", bits_ok)
	var all: int = (1 << Perks.LIST.size()) - 1
	ok("маска подарков и «подарок ждёт» — один байт, туда и обратно",
			Perks.pack(all, true) == 0xFF and Perks.mask_of(Perks.pack(0x55, true)) == 0x55
			and Perks.pending_of(Perks.pack(0x55, true)) and not Perks.pending_of(Perks.pack(0x55, false)))
	var first: PackedInt32Array = Perks.offer(31337, 5, 0)
	var differ: bool = first.size() == Perks.CARDS
	for i in first.size():
		for j in i:
			differ = differ and first[i] != first[j]
	ok("в подарке три разные карточки, у того же героя в том же мире — те же",
			differ and first == Perks.offer(31337, 5, 0), str(first))
	var after: PackedInt32Array = Perks.offer(31337, 5, 1 << first[0])
	ok("взятый подарок среди карточек больше не встречается", after.size() == Perks.CARDS and not after.has(first[0]),
			str(after))
	var heroes: Dictionary = {}
	var worlds: Dictionary = {}
	var met: Dictionary = {}
	for k in 40:
		heroes[str(Perks.offer(31337, k, 0))] = true
		var cards: PackedInt32Array = Perks.offer(1000 + k, 0, 0)
		worlds[str(cards)] = true
		for i in cards:
			met[i] = true
	ok("у разных героев и в разных мирах карточки разные, каждый подарок кому-то выпадает",
			heroes.size() >= 8 and worlds.size() >= 8 and met.size() == Perks.LIST.size(),
			"наборов у героев %d, у миров %d, подарков встретилось %d" % [heroes.size(), worlds.size(), met.size()])
	var three: int = 0b0000111
	ok("перед четвёртым подарком свободных четыре — карточек всё равно три",
			Perks.offer(31337, 5, three).size() == Perks.CARDS)
	ok("«Магнитный хвост» тянет ближе, чем надо отойти от выброшенной вещи",
			ItemEntity.MAGNET_DIST * Perks.MAGNET_K < float(Balance.DROP_LEAVE_CELLS * World.TILE),
			"%.0f px против %d px" % [ItemEntity.MAGNET_DIST * Perks.MAGNET_K, Balance.DROP_LEAVE_CELLS * World.TILE])
	ok("строка «когда следующий»: через две ночи, на ближайшем рассвете, собраны все",
			PauseMenu.gift_next_text(1, 1) == "Следующий подарок — через 2 ночи."
			and PauseMenu.gift_next_text(1, 3) == "Следующий подарок — на ближайшем рассвете."
			and PauseMenu.gift_next_text(0b1111, 50) == "Все подарки этого мира собраны: 4 из 7.",
			PauseMenu.gift_next_text(1, 1))


# ------------------------------------------------------------------ РАССВЕТ

## Рассвет: часы сценария стоят — переводим их сами, как идёт Game._process.
func _dawn_now() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001)


func _dawn() -> void:
	Game.day_number = 1
	_dawn_now()
	ok("в сценариях подарка нет, пока сценарий сам не разрешит", not player.gift_pending and Game.day_number == 2)
	Game.gifts_in_scenario = true
	Game.creative = true
	var workshop: bool = Game.gifts_on()
	Game.creative = false
	ok("в мастерской подарков рассвета нет, в обычной игре — есть", not workshop and Game.gifts_on())
	Game.day_number = 1
	player.dead = true
	_dawn_now()
	player.dead = false
	ok("кто рассвет не встретил — без подарка", not player.gift_pending)
	Game.day_number = 1
	UI.hud.clear_notes()
	_dawn_now()
	ok("первый рассвет: подарок ждёт выбора", player.gift_pending and player.gift_fresh and Game.day_number == 2)
	await _frames(3)
	ok("строка зовёт выбрать: клавиша P", note_has("Подарок рассвета ждёт") and note_has("[P]"), _notes())
	ok("окно само в сценарии не открылось: сценарий не разрешал", not _pm.visible and not player.gift_fresh)
	var cards: PackedInt32Array = player.gift_offer()
	UI.hud.clear_notes()
	Game.day_number = 1
	_dawn_now()
	await _frames(3)
	ok("ещё рассвет, а подарок не взят: ждёт тот же, второй не копится",
			player.gift_pending and player.gift_offer() == cards and player.perks == 0, str(player.gift_offer()))
	ok("и строка напоминает о нём снова", note_has("Подарок рассвета ждёт"), _notes())


# ------------------------------------------------------------------ СТРАНИЦА

func _page() -> void:
	var cards: PackedInt32Array = player.gift_offer()
	_pm.open()
	ok("в паузе — кнопка «Подарок рассвета!»", _pm.gift_button.visible and _pm.gift_button.text == "Подарок рассвета!",
			_pm.gift_button.text)
	_pm.close()
	await _frames(2)
	await _press(KEY_P)
	ok("P — страница подарка: три карточки", _pm.visible and _pm.gift_box.visible and _pm.gift_cards_box.visible
			and _shown_cards() == Perks.CARDS, "пауза %s, карточек %d" % [str(_pm.visible), _shown_cards()])
	if not _pm.gift_box.visible:
		_pm.show_gift(true)
	var named: bool = true
	for k in cards.size():
		var card: Dictionary = _pm.gift_cards[k]
		named = named and (card["name"] as Label).text == Perks.name_of(cards[k]) \
				and (card["line"] as Label).text == Perks.line_of(cards[k]) and (card["icon"] as TextureRect).texture != null
	ok("на карточках — название, что даёт и картинка; подарки — те, что предложены герою", named,
			"%s" % (_pm.gift_cards[0]["name"] as Label).text)
	ok("заголовок и строка: выбери одно из трёх", _pm.title_label.text == "ПОДАРОК РАССВЕТА"
			and _pm.hint_label.text.contains("одно из трёх") and _pm.gift_back.text == "Потом", _pm.hint_label.text)
	ok("первый подарок: под карточками сказано, что он останется с котиком в этом мире",
			_pm.gift_note.visible and _pm.gift_note.text == "Подарок останется с котиком в этом мире.", _pm.gift_note.text)
	ok("в одиночной игре мир под страницей стоит", get_tree().paused)
	_pm.back()
	ok("«Потом»: страница закрыта, подарок ждёт дальше", not _pm.visible and player.gift_pending and not get_tree().paused)
	await _frames(2)
	_pm.show_gift(true)
	UI.hud.clear_notes()
	var took: bool = _pm.choose_gift(1)
	await _frames(3)
	ok("выбрал карточку: подарок с котиком, страница закрыта", took and player.perks == 1 << cards[1]
			and not player.gift_pending and not _pm.visible, "маска %d" % player.perks)
	ok("строка называет подарок и что он даёт", note_has("Подарок рассвета: «%s»" % Perks.name_of(cards[1]))
			and note_has(Perks.line_of(cards[1])), _notes())
	ok("второй раз тот же подарок не взять: его не предлагают", player.gift_take(cards[1]) != "" and Perks.count(player.perks) == 1)
	# Список взятых.
	_pm.open()
	ok("в паузе теперь «Подарки рассвета»", _pm.gift_button.visible and _pm.gift_button.text == "Подарки рассвета",
			_pm.gift_button.text)
	_pm.show_gift(false)
	ok("страница без подарка: что уже с котиком и когда следующий", _pm.gift_list.visible and not _pm.gift_cards_box.visible
			and _pm.gift_list.get_child_count() == 1 and _pm.title_label.text == "ПОДАРКИ РАССВЕТА"
			and _pm.gift_note.text == PauseMenu.gift_next_text(player.perks, Game.day_number - 1), _pm.gift_note.text)
	_pm.back()
	ok("«Назад» со страницы, открытой из паузы, — к пунктам паузы", _pm.visible and not _pm.gift_box.visible)
	_pm.close()
	await _frames(2)
	_perks(0)
	_pm.open()
	ok("подарков нет и не ждут — кнопки в паузе нет", not _pm.gift_button.visible)
	_pm.close()
	await _frames(2)


func _shown_cards() -> int:
	var n: int = 0
	for card in _pm.gift_cards:
		if (card["button"] as Button).visible:
			n += 1
	return n


# ------------------------------------------------------------------ САМО НА РАССВЕТЕ

func _popup() -> void:
	_perks(1)
	stand_in_corridor(4)
	await wait(0.4)
	Game.day_number = 2
	_dawn_now()
	ok("подарок есть, прошло две ночи — на рассвете нового нет (следующий после третьей)",
			not player.gift_pending and Game.day_number == 3)
	UI.gift_popup_in_tests = true
	_dawn_now()
	ok("после третьей ночи — второй подарок", player.gift_pending and player.gift_fresh)
	# Игрок успел открыть страницу сам и отложил выбор: сама она уже не откроется.
	_pm.show_gift(true)
	_pm.back()
	var again: bool = false
	for i in 240:
		await await_frame()
		again = again or _pm.visible
	ok("открыл страницу сам и нажал «Потом» — сама она больше не выскакивает", not again and not player.gift_fresh
			and player.gift_pending)
	player.gift_fresh = true
	var opened: bool = false
	for i in 400:
		await await_frame()
		if _pm.visible:
			opened = true
			break
	ok("в одиночной игре страница подарка открывается сама — в спокойную минуту",
			opened and _pm.gift_box.visible and get_tree().paused and not player.gift_fresh)
	if not opened:
		_pm.show_gift(true, true)
	ok("первые мгновения карточки нажатий не слушают: палец, занятый игрой, подарок не выберет",
			_pm.gift_guarded() and (_pm.gift_cards[0]["button"] as Button).disabled and not _pm.choose_gift(0)
			and player.gift_pending)
	ok("в фокусе — «Потом», а не карточка", _pm.gift_back.has_focus())
	for i in 120:
		await await_frame()
		if not _pm.gift_guarded():
			break
	await _frames(2)
	var cards: PackedInt32Array = player.gift_offer()
	ok("потом карточки оживают", not _pm.gift_guarded() and not (_pm.gift_cards[0]["button"] as Button).disabled)
	ok("строка под карточками помнит взятое", _pm.gift_note.text == "Уже с котиком: %s." % Perks.name_of(0), _pm.gift_note.text)
	ok("и подарок берётся", _pm.choose_gift(0) and Perks.count(player.perks) == 2 and (player.perks & (1 << cards[0])) != 0
			and not _pm.visible and not get_tree().paused, "маска %d" % player.perks)
	UI.gift_popup_in_tests = false
	_perks(0b1111)
	Game.day_number = 40
	_dawn_now()
	ok("четыре подарка собраны — пятого не будет", not player.gift_pending)
	_perks(0)
	await _frames(2)


# ------------------------------------------------------------------ ЭКРАНЫ

## Холст, «Размер интерфейса», палец ли, подпись, язык.
const SCREENS: Array = [[Vector2(1280, 720), 1.0, false, "монитор 16:9", "ru"], [Vector2(1280, 960), 1.0, false, "монитор 4:3", "ru"],
		[Vector2(1280, 720), 2.0, true, "телефон лёжа 16:9", "ru"], [Vector2(1600, 720), 2.0, true, "телефон лёжа 20:9", "ru"],
		[Vector2(1280, 2844), 2.5, true, "телефон стоя", "ru"], [Vector2(1280, 720), 2.0, true, "телефон лёжа 16:9, английский", "en"]]


## Самая высокая страница: три карточки и строка «уже с котиком» в две строчки.
func _fits() -> void:
	var scale0: float = UI.ui_scale
	var touch0: bool = UI.touch_on
	_perks(Perks.B_SPRING | Perks.B_PADS | Perks.B_MAGNET)
	player.gift_pending = true
	var fails: Array = []
	var tallest: float = 0.0
	for screen in SCREENS:
		UI.touch_on = bool(screen[2])
		UI.set_ui_scale(float(screen[1]), false)
		UI.force_canvas = screen[0]
		Tr.set_language(String(screen[4]), false)
		_pm.show_gift(true)
		await _frames(3)
		var plate: Control = _pm.title_label.get_parent().get_parent() as Control
		tallest = maxf(tallest, plate.size.y)
		# Место на экране этого устройства в px страницы: холст, делённый на её коэффициент.
		var room: Vector2 = (screen[0] as Vector2) / _pm.scale.x
		print("  [замер] %s: страница %s, места %s, коэффициент %.2f" % [screen[3], str(plate.size), str(room), _pm.scale.x])
		if plate.size.x > room.x + 0.5 or plate.size.y > room.y + 0.5:
			fails.append("%s: страница %s не влезает в %s" % [screen[3], str(plate.size), str(room)])
		for card in _pm.gift_cards:
			var button: Button = card["button"]
			var text: Control = (card["name"] as Label).get_parent() as Control
			if button.visible and text.size.y > button.size.y + 0.5:
				fails.append("%s: «%s» не влезает в карточку (%.0f из %.0f px)" % [screen[3], (card["name"] as Label).text,
						text.size.y, button.size.y])
		_pm.close()
		await _frames(2)
	UI.force_canvas = Vector2.ZERO
	UI.set_ui_scale(scale0, false)
	UI.touch_on = touch0
	Tr.set_language(Tr.SOURCE, false)
	ok("пять экранов и два языка: страница с тремя карточками и «Потом» влезает целиком, пояснения — в карточках",
			fails.is_empty(), "выше всего %.0f px из %.0f; %s" % [tallest, PauseMenu.DESIGN_H, "; ".join(PackedStringArray(fails))])
	_perks(0)
	player.gift_pending = false
	await _frames(2)


# ------------------------------------------------------------------ ПРЫЖОК

func _jump() -> void:
	var x0: int = _cx
	_carve_box(x0 - 2, x0 + 2, _floor - 9, _floor)
	_perks(0)
	var plain: float = await _jump_height(x0)
	_only(Perks.SPRING)
	var spring: float = await _jump_height(x0)
	print("  [замер] прыжок: без подарка %.1f px, с «Пружинными лапками» %.1f px" % [plain, spring])
	ok("«Пружинные лапки»: прыжок выше на клетку", spring - plain > float(World.TILE) * 0.9
			and spring - plain < float(World.TILE) * 1.4, "%.1f против %.1f px" % [spring, plain])
	# С резины прыжок и так выше: подарок его не умножает, иначе посадка рядом с батутом ушибала бы.
	_perks(0)
	var rubber: float = await _jump_speed(x0, IDs.T.RUBBER)
	_only(Perks.SPRING)
	var both: float = await _jump_speed(x0, IDs.T.RUBBER)
	var ground: float = await _jump_speed(x0, IDs.T.STONE)
	ok("с резины подарок прыжку не добавляет: толчок тот же, что без него", absf(both - rubber) < 1.0 and rubber > ground,
			"с резины %.0f и %.0f px/с, с земли с подарком %.0f" % [rubber, both, ground])
	_perks(0)


## Прыжок с места: насколько поднялся центр героя, px.
func _jump_height(x: int) -> float:
	_reset_hero()
	player.global_position = _stand_at(x, _floor)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.2)
	var y0: float = player.global_position.y
	var top: float = y0
	hold(KEY_SPACE)
	for i in 70:
		await wait(0.016)
		top = minf(top, player.global_position.y)
		if i == 3:
			release(KEY_SPACE)
	clear_input()
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	return y0 - top


## Толчок прыжка с пола из блока under, px/с вверх. Пол потом снова каменный: посадка обычная.
func _jump_speed(x: int, under: int) -> float:
	_reset_hero()
	World.set_tile(x, _floor, under)
	player.global_position = _stand_at(x, _floor)
	player.vel = Vector2.ZERO
	await wait_until(func() -> bool: return player.on_ground, 2.0)
	await wait(0.2)
	var up: float = 0.0
	hold(KEY_SPACE)
	for i in 6:
		await wait(0.016)
		up = maxf(up, -player.vel.y)
	clear_input()
	World.set_tile(x, _floor, IDs.T.STONE)
	await wait_until(func() -> bool: return player.on_ground and player.vel.y >= 0.0, 3.0)
	await wait(0.2)
	return up


# ------------------------------------------------------------------ ПАДЕНИЕ

func _fall() -> void:
	var x0: int = _cx + 12
	_carve_box(x0 - 1, x0 + 1, _floor - 16, _floor)
	_perks(0)
	await _drop(x0, 9)
	var want: float = (9.0 - Balance.FALL_SAFE_TILES) * Balance.FALL_DMG_PER_TILE
	ok("без подарка с 9 клеток — ушибся", player.last_fall_damage == want and want > 0.0,
			"клеток %.1f, урон %.0f" % [player.last_fall_tiles, player.last_fall_damage])
	_only(Perks.PADS)
	await _drop(x0, 9)
	ok("«Мягкие подушечки»: с 9 клеток — не ушибся, и котику об этом сказано",
			player.last_fall_damage == 0.0 and player.hp == Player.MAX_HP
			and note_has("Мягкие подушечки: упал с 9 клеток и не ушибся!"), "урон %.0f, %s" % [player.last_fall_damage, _notes()])
	await _drop(x0, 4)
	ok("с 4 клеток подушечки молчат: там и без них не больно", not note_has("Мягкие подушечки"), _notes())
	await _drop(x0, 13)
	var soft: float = (13.0 - Perks.FALL_SAFE) * Balance.FALL_DMG_PER_TILE
	ok("с 13 клеток ушибается и с подушечками — но как без них с девяти", player.last_fall_damage == soft and soft == want,
			"урон %.0f" % player.last_fall_damage)
	_perks(0)


## Уронить героя с n клеток над полом шахты в столбце x и дождаться приземления.
func _drop(x: int, n: int) -> void:
	_reset_hero()
	player.global_position = _stand_at(x, _floor - n)
	player.vel = Vector2.ZERO
	player.on_ground = false
	await wait_until(func() -> bool: return player.on_ground, 4.0)
	await wait(0.3)


# ------------------------------------------------------------------ ПОДБОР ВЕЩЕЙ

func _magnet() -> void:
	var x0: int = _cx + 20
	_carve_box(x0, x0 + 16, _floor - 3, _floor)
	_perks(0)
	_reset_hero()
	player.global_position = _stand_at(x0 + 1, _floor)
	await wait(0.4)
	var have: int = player.inv.count_of(IDs.I.CRYSTAL)
	var far: float = ItemEntity.MAGNET_DIST + 40.0
	var e: ItemEntity = ItemEntity.drop(IDs.I.CRYSTAL, 1, player.global_position + Vector2(far, 0.0))
	e.vel = Vector2.ZERO
	await wait(1.2)
	var lies: bool = is_instance_valid(e) and not e.magnet and player.inv.count_of(IDs.I.CRYSTAL) == have
	ok("без подарка вещь в %d px от котика лежит (летит с %d px)" % [int(far), int(ItemEntity.MAGNET_DIST)], lies)
	_only(Perks.MAGNET)
	var got: bool = await wait_until(func() -> bool: return player.inv.count_of(IDs.I.CRYSTAL) == have + 1, 3.0)
	ok("«Магнитный хвост»: та же вещь сама летит в лапы", got and ItemEntity.magnet_dist(player) == ItemEntity.MAGNET_DIST * Perks.MAGNET_K,
			"кристаллов %d (было %d)" % [player.inv.count_of(IDs.I.CRYSTAL), have])
	while player.inv.count_of(IDs.I.CRYSTAL) > have:
		player.inv.remove_id(IDs.I.CRYSTAL, 1)
	if is_instance_valid(e):
		e.queue_free()
	_perks(0)


# ------------------------------------------------------------------ ВОДА

func _water() -> void:
	var x0: int = _cx + 44
	_carve_box(x0, x0 + 12, _floor - 5, _floor)
	for x in range(x0, x0 + 13):
		for y in range(_floor - 5, _floor):
			World.set_tile(x, y, IDs.T.WATER)
	_perks(0)
	var slow: float = await _swim_speed(x0 + 2)
	var air0: float = await _air_after(x0 + 6, 1.0)
	_only(Perks.FISHTAIL)
	var fast: float = await _swim_speed(x0 + 2)
	var air1: float = await _air_after(x0 + 6, 1.0)
	print("  [замер] вода: плывёт %.0f → %.0f px/с, воздуха через секунду %.1f → %.1f с" % [slow, fast, air0, air1])
	ok("«Рыбий хвост»: плывёт быстрее (в 1,4 раза)", fast > slow * 1.3 and fast < slow * 1.5, "%.0f против %.0f px/с" % [fast, slow])
	ok("и воздуха вдвое больше: 20 секунд вместо 10", absf(player.max_air() - Player.MAX_AIR * 2.0) < 0.01
			and air1 > Player.MAX_AIR + 8.0 and air0 < Player.MAX_AIR, "через секунду под водой %.1f и %.1f с" % [air0, air1])
	# На берегу воздух набирается за те же секунды: полный запас — и с подарком полный.
	player.global_position = _stand_at(_cx, _floor)
	player.air = 0.0
	await wait(Player.MAX_AIR / Player.AIR_REFILL + 0.4)
	ok("на воздухе запас набирается так же быстро", absf(player.air - player.max_air()) < 0.01, "%.1f из %.1f" % [player.air, player.max_air()])
	_perks(0)
	ok("подарка нет — воздуха снова 10 секунд, лишнего не осталось", absf(player.max_air() - Player.MAX_AIR) < 0.01
			and player.air <= Player.MAX_AIR + 0.01, "%.1f" % player.air)


## Скорость вплавь по дну бассейна, px/с: лучшая за полсекунды.
func _swim_speed(x: int) -> float:
	_reset_hero()
	player.global_position = _stand_at(x, _floor)
	player.vel = Vector2.ZERO
	await wait(0.3)
	hold(KEY_D)
	var top: float = 0.0
	for i in 12:
		await wait(0.05)
		top = maxf(top, absf(player.vel.x))
	clear_input()
	await wait(0.2)
	return top


## Полный запас воздуха, secs секунд под водой — сколько осталось.
func _air_after(x: int, secs: float) -> float:
	_reset_hero()
	player.global_position = _stand_at(x, _floor)
	player.vel = Vector2.ZERO
	player.air = player.max_air()
	hold(KEY_S)
	await wait(secs)
	clear_input()
	return player.air


# ------------------------------------------------------------------ ЕДА

func _food() -> void:
	_perks(0)
	var plain: float = await _eat_apple()
	_only(Perks.BELLY)
	var full: float = await _eat_apple()
	ok("«Сытый животик»: яблоко лечит в полтора раза сильнее", plain > 0.0 and absf(full - plain * Perks.FOOD_K) < 0.01,
			"%.1f против %.1f" % [full, plain])
	_perks(0)


## Съесть яблоко правой кнопкой мыши с 30 здоровья: на сколько оно вылечило.
func _eat_apple() -> float:
	_reset_hero()
	player.global_position = _stand_at(_cx, _floor)
	await wait(0.3)
	var slot: int = empty_slot()
	player.inv.slots[slot] = ItemStack.new(IDs.I.APPLE, 1)
	player.inv.selected = slot
	player.hp = 30.0
	aim(player.global_position + Vector2(0.0, -40.0))
	await wait(0.1)
	press_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.12)
	release_mouse(MOUSE_BUTTON_RIGHT)
	await wait(0.1)
	var healed: float = player.hp - 30.0
	player.inv.slots[slot] = ItemStack.new()
	return healed


# ------------------------------------------------------------------ ДЕВЯТЬ ЖИЗНЕЙ

func _lives() -> void:
	_reset_hero()
	_perks(0)
	ok("без подарка котика ничто не выручит", not bool(player.call("_spare_life")))
	_only(Perks.LIVES)
	Game.day_number = 5
	player.hp = 12.0
	player.invuln = 0.0
	player.damage(60.0, Vector2.ZERO, "shadow")
	await _frames(2)
	ok("«Девять жизней»: удар, который свалил бы котика, оставил его на лапах",
			not player.dead and absf(player.hp - Perks.LIFE_HP) < 0.01 and player.invuln > 1.0
			and note_has("Девять жизней"), "здоровье %.0f, %s" % [player.hp, _notes()])
	ok("второй раз за смену подарок не выручит", not bool(player.call("_spare_life")))
	Game.day_number = 6
	ok("на новую смену — снова выручит", bool(player.call("_spare_life")) and player.life_day == 6)
	player.invuln = 0.0
	player.hp = Player.MAX_HP
	player.life_day = -1
	_perks(0)


# ------------------------------------------------------------------ НОЧНЫЕ ГЛАЗА

func _eyes() -> void:
	var x0: int = _cx + 80
	var row: int = _floor - 1
	_carve_box(x0 - 1, x0 + 2, _floor - 3, _floor)
	_perks(0)
	_reset_hero()
	var near: int = Balance.FOG_RADIUS - 1
	var wide: int = Balance.FOG_RADIUS + Perks.SIGHT - 1
	player.global_position = _stand_at(x0, _floor)
	await wait(0.3)
	ok("без подарка под землёй обзор — %d клеток: дальше темно" % Balance.FOG_RADIUS,
			World.is_explored(Vector2i(x0 + near, row)) and not World.is_explored(Vector2i(x0 + wide, row))
			and World.explore_radius_of(player, Vector2i(x0, row)) == Balance.FOG_RADIUS)
	_only(Perks.EYES)
	player.global_position = _stand_at(x0 + 1, _floor)
	await wait(0.3)
	ok("«Ночные глаза»: обзор шире на %d клетки" % Perks.SIGHT, World.is_explored(Vector2i(x0 + 1 + wide, row))
			and World.explore_radius_of(player, Vector2i(x0, row)) == Balance.FOG_RADIUS + Perks.SIGHT)
	var top: Vector2i = Vector2i(x0, World.surface[x0] - 1)
	ok("на поверхности и так видно далеко — там подарок ничего не добавляет",
			World.explore_radius_of(player, top) == Balance.FOG_RADIUS_SURFACE)
	_perks(0)


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saved() -> void:
	_reset_hero()
	stand_in_corridor(4)
	await wait(0.3)
	var mask: int = (1 << Perks.index_of(Perks.SPRING)) | (1 << Perks.index_of(Perks.LIVES))
	_perks(mask)
	player.gift_pending = true
	player.life_day = 7
	var data: Dictionary = Save.decode(Save.encode(Save.gather()))
	_perks(0)
	player.gift_pending = false
	player.life_day = -1
	Save.apply(data)
	await wait(0.3)
	ok("подарки переживают сохранение и загрузку: маска, «ждёт» и смена «Девяти жизней»",
			player.perks == mask and player.gift_pending and player.life_day == 7 and not player.gift_fresh,
			"маска %d, ждёт %s, смена %d" % [player.perks, str(player.gift_pending), player.life_day])
	player.load_state({"pos": player.global_position})
	ok("сохранение прежней версии — без подарков: герой как был до них", player.perks == 0 and not player.gift_pending)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Подарки героя — ровно эти (маска).
func _perks(mask: int) -> void:
	player.call("_set_perks", mask)


func _only(id: String) -> void:
	_perks(1 << Perks.index_of(id))


func _reset_hero() -> void:
	clear_input()
	player.gliding = false
	player.hp = Player.MAX_HP
	player.invuln = 0.0
	player.last_fall_damage = 0.0
	player.last_fall_tiles = 0.0
	player._regen = 0.0   # обычное восстановление (+6 раз в 6 с) замерам здоровья не мешает
	UI.hud.clear_notes()


## Точка, где герой стоит ногами на верхней грани клетки floor_row в столбце x.
func _stand_at(x: int, floor_row: int) -> Vector2:
	return Vector2(float(x * World.TILE) + 8.0, float(floor_row * World.TILE) - Player.SIZE.y * 0.5 - 0.5)


## Пустой короб из воздуха [x0..x1] × [y0..y1) в каменной рамке, пол — y1.
func _carve_box(x0: int, x1: int, y0: int, y1: int) -> void:
	for x in range(x0 - 1, x1 + 2):
		for y in range(y0 - 1, y1 + 1):
			var edge: bool = x == x0 - 1 or x == x1 + 1 or y == y0 - 1 or y == y1
			World.set_tile(x, y, IDs.T.STONE if edge else IDs.T.AIR)


## Нажать и отпустить клавишу настоящим событием ввода (как в pause_menu).
func _press(code: int) -> void:
	for pressed in [true, false]:
		var ev: InputEventKey = InputEventKey.new()
		ev.keycode = code
		ev.physical_keycode = code
		ev.pressed = pressed
		Input.parse_input_event(ev)
		await get_tree().process_frame
		await get_tree().process_frame


func _frames(n: int) -> void:
	for _i in n:
		await get_tree().process_frame


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)
