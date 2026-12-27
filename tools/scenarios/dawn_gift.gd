extends ScenarioBase
## Подарок рассвета (Perks, docs/adr/0021-dawn-gift.md): пережил ночь — выбери одно из трёх.
##  * правила (ADR-021, § 8): семь подарков, носит котик не больше трёх; подарок приходит не
##    чаще раза в десять минут игры героя и на девять рассветов; три карточки разные, из тех,
##    что не с котиком, у того же героя в том же мире — те же;
##  * рассвет: подарок ждёт, строка зовёт; не взял — второй не копится; кто рассвет не
##    встретил, остаётся без подарка; в мастерской подарков нет;
##  * срок и замена: девять рассветов на лапах — и подарок уходит, за рассвет до этого котику
##    сказано; четвёртый подарок встаёт на место самого давнего; старое сохранение получает
##    сроки на первом рассвете;
##  * страница: клавиша P и кнопка паузы, три карточки, «Потом»; на рассвете страница
##    открывается сама и первые мгновения нажатий не слушает;
##  * каждый подарок делает то, что обещает: прыжок, падение, подбор вещей, вода, еда,
##    обзор в пещере, «Девять жизней»;
##  * подарки переживают сохранение и загрузку;
##  * свой мир с правилом «подарки выключены» (rules.gifts, #1265): рассвет подарков не
##    приносит, взятые раньше не действуют и уходят, страницы и кнопки подарка нет; без ключа и
##    после снятия файла — как было;
##  * значки на экране (#1267): ряд справа от импульса — подарки со сроками и коробочка, если
##    подарок ждёт; подсказка мыши, клик — страница подарка; телефон — тот же ряд в верхней
##    полосе, тап по нему не копает; подарков нет, мастерская, мир без подарков — ряда нет.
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
	await _terms()
	await _fits()
	await _jump()
	await _fall()
	await _magnet()
	await _water()
	await _food()
	await _lives()
	await _eyes()
	await _lava()
	await _saved()
	_world_rule()
	await _hud_row()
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
	ok("подарков восемь, носит котик не больше трёх; подарок — на девять рассветов, между подарками — десять минут игры",
			Perks.LIST.size() == 8 and Perks.HOLD == 3 and Perks.LIFE == 9 and is_equal_approx(Perks.GAP, 600.0),
			"носит %d, срок %d, пауза %.0f с" % [Perks.HOLD, Perks.LIFE, Perks.GAP])
	# Новый мир, сутки — шесть минут, подарок берут сразу: на каких рассветах он приходит и
	# сколько подарков с котиком одновременно.
	var came: Array = []
	var taken_at: float = -Perks.GAP
	var terms: Array = []
	var most: int = 0
	for dawn in range(1, 31):
		var clock: float = float(dawn) * Game.cycle_seconds()
		terms = terms.filter(func(until: int) -> bool: return until > dawn)
		if Perks.due(dawn, clock - taken_at):
			came.append(dawn)
			taken_at = clock
			if terms.size() == Perks.HOLD:
				terms.pop_front()   # старый подарок уступает место, как в Perks.leaving
			terms.append(dawn + Perks.LIFE)
		most = maxi(most, terms.size())
	ok("по рассветам: первый подарок — на первом же, дальше раз в два рассвета (двенадцать минут), и они не кончаются; с котиком при этом не больше трёх",
			came.slice(0, 5) == [1, 3, 5, 7, 9] and came.size() == 15 and most == Perks.HOLD, "%s, сразу не больше %d" % [str(came), most])
	ok("ночь не пережита или десяти минут не прошло — подарка нет", not Perks.due(0, 5000.0) and not Perks.due(5, Perks.GAP - 1.0)
			and Perks.due(1, Perks.GAP) and is_equal_approx(Perks.wait_left(100.0), 500.0) and Perks.wait_left(9999.0) == 0.0)
	var until: PackedInt32Array = PackedInt32Array([12, 0, 9, 0, 15, 0, 0])
	ok("три подарка с котиком — новому уступит место самый давний; места хватает — никто",
			Perks.leaving(0b0010101, until) == 2 and Perks.leaving(0b0000101, until) == -1 and Perks.leaving(0b0010111, until) == 1,
			"%d, %d, %d" % [Perks.leaving(0b0010101, until), Perks.leaving(0b0000101, until), Perks.leaving(0b0010111, until)])
	var bits: Dictionary = {Perks.SPRING: Perks.B_SPRING, Perks.PADS: Perks.B_PADS, Perks.MAGNET: Perks.B_MAGNET,
			Perks.FISHTAIL: Perks.B_FISHTAIL, Perks.BELLY: Perks.B_BELLY, Perks.EYES: Perks.B_EYES, Perks.LIVES: Perks.B_LIVES,
			Perks.FIREPROOF: Perks.B_FIREPROOF}
	var bits_ok: bool = bits.size() == Perks.LIST.size()
	for id in bits:
		bits_ok = bits_ok and int(bits[id]) == 1 << Perks.index_of(String(id))
	ok("бит каждого подарка стоит на его месте в списке", bits_ok)
	var all: int = (1 << Perks.LIST.size()) - 1
	ok("маска подарков и «подарок ждёт» — два байта, туда и обратно; места — на пятнадцать подарков",
			Perks.pack(all, true) == (0x8000 | all) and Perks.mask_of(Perks.pack(0xD5, true)) == 0xD5
			and Perks.pending_of(Perks.pack(0xD5, true)) and not Perks.pending_of(Perks.pack(0xD5, false))
			and Perks.pack(0x7FFF, true) == 0xFFFF and Perks.LIST.size() <= 15)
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
	ok("строка «когда следующий»: пауза выдержана или кончится до рассвета — на ближайшем; иначе — через сколько ночей",
			PauseMenu.gift_next_text(0.0, 100.0, 240.0) == "Следующий подарок — на ближайшем рассвете."
			and PauseMenu.gift_next_text(90.0, 100.0, 240.0) == "Следующий подарок — на ближайшем рассвете."
			and PauseMenu.gift_next_text(250.0, 240.0, 240.0) == "Следующий подарок — через 2 ночи."
			and PauseMenu.gift_next_text(600.0, 240.0, 240.0) == "Следующий подарок — через 3 ночи."
			and PauseMenu.gift_next_text(600.0, 100.0, 240.0) == "Следующий подарок — через 4 ночи.",
			PauseMenu.gift_next_text(600.0, 240.0, 240.0))
	ok("строка подарка называет, сколько рассветов он ещё пробудет; срок неизвестен — молчит",
			PauseMenu.gift_row_text(0, 9).ends_with(" · ещё 9 рассветов") and PauseMenu.gift_row_text(0, 1).ends_with(" · ещё 1 рассвет")
			and PauseMenu.gift_row_text(0, 3).ends_with(" · ещё 3 рассвета") and not PauseMenu.gift_row_text(0, -1).contains("ещё"),
			PauseMenu.gift_row_text(0, 9))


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
	ok("первый подарок: под карточками сказано, на сколько он приходит",
			_pm.gift_note.visible and _pm.gift_note.text == "Подарок приходит на 9 рассветов.", _pm.gift_note.text)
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
	var row_label: Label = _pm.gift_list.get_child(0).get_child(1) as Label if _pm.gift_list.get_child_count() == 1 else null
	ok("страница без подарка: что уже с котиком, на сколько рассветов и когда следующий — не раньше чем через десять минут",
			_pm.gift_list.visible and not _pm.gift_cards_box.visible and row_label != null
			and row_label.text.ends_with(" · ещё 9 рассветов") and _pm.title_label.text == "ПОДАРКИ РАССВЕТА"
			and _pm.gift_note.text == "Следующий подарок — через 2 ночи.",
			"%s | %s" % [row_label.text if row_label != null else "", _pm.gift_note.text])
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
	player.gift_at = player.gift_clock   # подарок взят только что
	stand_in_corridor(4)
	await wait(0.4)
	Game.day_number = 2
	_dawn_now()
	ok("подарок взят только что — на следующем рассвете нового нет: не чаще раза в десять минут",
			not player.gift_pending and Game.day_number == 3)
	player.gift_at = player.gift_clock - Perks.GAP + 30.0
	_dawn_now()
	ok("до десяти минут игры не хватает полминуты — ещё нет", not player.gift_pending)
	UI.gift_popup_in_tests = true
	player.gift_at = player.gift_clock - Perks.GAP
	_dawn_now()
	ok("десять минут игры прошло — на рассвете второй подарок", player.gift_pending and player.gift_fresh)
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
	ok("строка под карточками помнит взятое и называет срок нового",
			_pm.gift_note.text == "Уже с котиком: %s. Подарок приходит на 9 рассветов." % Perks.name_of(0), _pm.gift_note.text)
	ok("и подарок берётся", _pm.choose_gift(0) and Perks.count(player.perks) == 2 and (player.perks & (1 << cards[0])) != 0
			and not _pm.visible and not get_tree().paused, "маска %d" % player.perks)
	UI.gift_popup_in_tests = false
	_perks(0)
	await _frames(2)


# ------------------------------------------------------------------ СРОК И ЗАМЕНА

func _terms() -> void:
	# Срок: девять рассветов, которые котик встретил на лапах.
	_perks(0)
	player.gift_dawns = 20
	player.gift_pending = true
	var cards: PackedInt32Array = player.gift_offer()
	var took: String = player.gift_take(cards[0])
	ok("взятый подарок — на девять рассветов", took == "" and player.gift_left(cards[0]) == Perks.LIFE
			and player.perk_until[cards[0]] == 20 + Perks.LIFE and is_equal_approx(player.gift_wait(), Perks.GAP),
			"осталось %d, пауза %.0f с" % [player.gift_left(cards[0]), player.gift_wait()])
	UI.hud.clear_notes()
	for k in Perks.LIFE - 2:
		_dawn_now()
	await _frames(2)
	var early: bool = note_has("с котиком до следующего рассвета")
	UI.hud.clear_notes()
	_dawn_now()
	await _frames(2)
	ok("за рассвет до ухода подарка котику сказано, что он — до следующего рассвета; раньше об этом молчат", not early
			and note_has("Подарок «%s» с котиком до следующего рассвета." % Perks.name_of(cards[0])), _notes())
	var before: bool = (player.perks & (1 << cards[0])) != 0 and player.gift_left(cards[0]) == 1
	player.dead = true
	_dawn_now()
	player.dead = false
	var kept: bool = (player.perks & (1 << cards[0])) != 0 and player.gift_left(cards[0]) == 1
	UI.hud.clear_notes()
	_dawn_now()
	await _frames(2)
	ok("восемь рассветов подарок с котиком; рассвет, который котик не встретил, срок не трогает; на девятом подарок уходит, и котику сказано",
			before and kept and player.perks == 0 and player.gift_left(cards[0]) == -1
			and note_has("Подарок «%s» ушёл с рассветом" % Perks.name_of(cards[0])), "маска %d | %s" % [player.perks, _notes()])
	# Три подарка с котиком: четвёртый встаёт на место самого давнего.
	_perks(0)
	player.gift_pending = false
	player.gift_dawns = 40
	var order: Array = []
	for n in Perks.HOLD:
		player.gift_pending = true
		var offer: PackedInt32Array = player.gift_offer()
		player.gift_take(offer[0])
		order.append(offer[0])
		player.gift_dawns += 3
	var full: bool = Perks.count(player.perks) == Perks.HOLD and player.gift_leaving() == int(order[0])
	player.gift_pending = true
	var fourth: PackedInt32Array = player.gift_offer()
	_pm.show_gift(true)
	await _frames(2)
	var warned: String = _pm.gift_note.text
	_pm.close()
	await _frames(2)
	UI.hud.clear_notes()
	var swapped: String = player.gift_take(fourth[0])
	await _frames(2)
	ok("три подарка с котиком — страница говорит, какой уступит место новому", full and not fourth.has(int(order[0]))
			and warned == "С котиком не больше трёх подарков: новый заменит «%s»." % Perks.name_of(int(order[0])), warned)
	ok("четвёртый подарок: самый давний уступил ему место, с котиком по-прежнему три — и об этом сказано", swapped == ""
			and Perks.count(player.perks) == Perks.HOLD and (player.perks & (1 << int(order[0]))) == 0
			and (player.perks & (1 << fourth[0])) != 0 and note_has("Подарок «%s» уступил место новому" % Perks.name_of(int(order[0])))
			and note_has("Подарок рассвета: «%s»" % Perks.name_of(fourth[0])), "маска %d | %s" % [player.perks, _notes()])
	ok("ушедший подарок снова может выпасть: карточки — из тех, что сейчас не с котиком", not player.gift_pending
			and Perks.offer(World.world_seed, 7, player.perks).size() == Perks.CARDS)
	# Сохранение до сроков: четыре старых подарка получают сроки на первом рассвете.
	_perks(0b1111)
	for i in Perks.LIST.size():
		player.perk_until[i] = 0
	player.gift_dawns = 0
	player.gift_pending = true   # новый пока ждёт выбора: смотрим только на сроки
	_dawn_now()
	var lefts: Array = []
	for i in 4:
		lefts.append(player.gift_left(i))
	ok("мир до сроков: старые подарки получают сроки на первом же рассвете и уходят по одному, а не разом",
			player.perks == 0b1111 and lefts == [9, 7, 5, 3], str(lefts))
	_perks(0)
	player.gift_pending = false
	player.gift_fresh = false
	player.gift_dawns = 0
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
	var want: float = (9.0 - Balance.FALL_SAFE_TILES) * Balance.FALL_DMG_PER_TILE * WorldPack.fall_damage()
	ok("без подарка с 9 клеток — ушибся", player.last_fall_damage == want and want > 0.0,
			"клеток %.1f, урон %.0f" % [player.last_fall_tiles, player.last_fall_damage])
	_only(Perks.PADS)
	await _drop(x0, 9)
	ok("«Мягкие подушечки»: с 9 клеток — не ушибся, и котику об этом сказано",
			player.last_fall_damage == 0.0 and player.hp == Player.MAX_HP
			and note_has("Мягкие подушечки: с 9 клеток — и ни царапинки!"), "урон %.0f, %s" % [player.last_fall_damage, _notes()])
	await _drop(x0, 4)
	ok("с 4 клеток подушечки молчат: там и без них не больно", not note_has("Мягкие подушечки"), _notes())
	await _drop(x0, 13)
	var soft: float = (13.0 - Perks.FALL_SAFE) * Balance.FALL_DMG_PER_TILE * WorldPack.fall_damage()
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


# ------------------------------------------------------------------ ОГНЕУПОРНЫЕ УСЫ

## Самое широкое лавовое море Адского края на сорока мирах, клеток (ADR-001, § 4.11).
const WIDEST_SEA: int = 52


## Жёлоб лавы в каменном коробе: в нём котик стоит и идёт по каменному дну. Без подарка лава
## жжёт порциями по Balance.LAVA_BITE, с «Огнеупорными усами» — вдвое слабее, так же часто; подарок
## называет себя вместо «Горячо!». И расчёт: сколько клеток лавы котик проходит вброд.
func _lava() -> void:
	var x0: int = _cx + 100
	var len: int = 16
	_carve_box(x0, x0 + len - 1, _floor - 4, _floor)
	for x in range(x0, x0 + len):
		World.set_tile(x, _floor - 1, IDs.T.LAVA)
	await wait(0.3)
	# --- Без подарка.
	_perks(0)
	var plain: Array[float] = await _lava_bites(x0 + 1, 3.0)
	ok("без подарка лава жжёт по Balance.LAVA_BITE и говорит «Горячо!»", _all_equal(plain, Balance.LAVA_BITE) and plain.size() >= 5
			and note_has("Горячо! Выпрыгивай из лавы!") and not note_has("Огнеупорные усы"), "%s | %s" % [str(plain), _notes()])
	# Скорость вброд: две секунды шагом по дну жёлоба.
	_reset_hero()
	player.invuln = 1.0e9
	player.global_position = _stand_at(x0 + 1, _floor)
	player.vel = Vector2.ZERO
	await wait(0.2)
	var from: float = player.global_position.x
	hold(KEY_D)
	await wait(2.0)
	release_all()
	var speed: float = (player.global_position.x - from) / 2.0
	await wait(0.2)
	# --- С подарком.
	_only(Perks.FIREPROOF)
	var cool: Array[float] = await _lava_bites(x0 + 1, 3.0)
	ok("«Огнеупорные усы»: порция ожога вдвое меньше, порции идут так же часто",
			_all_equal(cool, Balance.LAVA_BITE * Perks.LAVA_K) and is_equal_approx(Perks.LAVA_K, 0.5)
			and absi(cool.size() - plain.size()) <= 1 and is_equal_approx(Perks.lava_k(0), 1.0), "%s против %s" % [str(cool), str(plain)])
	ok("подарок называет себя вместо «Горячо!»", note_has("Огнеупорные усы: лава жжёт вдвое слабее")
			and not note_has("Горячо! Выпрыгивай из лавы!"), _notes())
	# Вброд: здоровья хватает на столько секунд, а шагом по дну это столько клеток.
	var secs_plain: float = Player.MAX_HP / Balance.LAVA_BITE * Balance.LAVA_BITE_GAP
	var secs_cool: float = Player.MAX_HP / (Balance.LAVA_BITE * Perks.LAVA_K) * Balance.LAVA_BITE_GAP
	var cells_plain: float = speed * secs_plain / float(World.TILE)
	var cells_cool: float = speed * secs_cool / float(World.TILE)
	print("  [усы] вброд по лаве %.0f px/с; ста здоровья хватает без подарка на %.0f с — %.0f клеток, с подарком на %.0f с — %.0f клеток" % [
			speed, secs_plain, cells_plain, secs_cool, cells_cool])
	ok("вброд: без подарка самое широкое море Адского края не перейти, с подарком — можно",
			speed > 20.0 and cells_plain < float(WIDEST_SEA) and cells_cool > float(WIDEST_SEA),
			"без подарка %.0f клеток, с подарком %.0f, море %d" % [cells_plain, cells_cool, WIDEST_SEA])
	_perks(0)
	_reset_hero()
	stand_in_corridor(4)
	for x in range(x0, x0 + len):
		World.set_tile(x, _floor - 1, IDs.T.STONE)
	await wait(0.2)


## Котик secs секунд стоит в лаве в столбце x жёлоба: порции ожога по порядку.
func _lava_bites(x: int, secs: float) -> Array[float]:
	_reset_hero()
	player._lava_said = -1.0e9
	player.global_position = _stand_at(x, _floor - 4)
	player.vel = Vector2.ZERO
	await wait(Balance.LAVA_BITE_GAP + 0.4)   # неуязвимость после прошлого ожога вышла
	_reset_hero()
	player.global_position = _stand_at(x, _floor)
	player.vel = Vector2.ZERO
	var out: Array[float] = []
	var hp: float = player.hp
	var t0: float = now()
	while now() - t0 < secs:
		await get_tree().physics_frame
		if player.hp < hp - 0.001:
			out.append(hp - player.hp)
		hp = player.hp
	return out


func _all_equal(bites: Array[float], want: float) -> bool:
	if bites.is_empty():
		return false
	for b in bites:
		if not is_equal_approx(b, want):
			return false
	return true


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func _saved() -> void:
	_reset_hero()
	stand_in_corridor(4)
	await wait(0.3)
	var mask: int = (1 << Perks.index_of(Perks.SPRING)) | (1 << Perks.index_of(Perks.LIVES))
	_perks(mask)
	player.gift_pending = true
	player.life_day = 7
	player.gift_dawns = 12
	player.perk_until[Perks.index_of(Perks.SPRING)] = 15
	player.perk_until[Perks.index_of(Perks.LIVES)] = 21
	player.gift_clock = 3000.0
	player.gift_at = 2900.0
	var data: Dictionary = Save.decode(Save.encode(Save.gather()))
	_perks(0)
	player.gift_pending = false
	player.life_day = -1
	player.gift_dawns = 0
	player.gift_clock = 0.0
	Save.apply(data)
	await wait(0.3)
	ok("подарки переживают сохранение и загрузку: маска, «ждёт» и смена «Девяти жизней»",
			player.perks == mask and player.gift_pending and player.life_day == 7 and not player.gift_fresh,
			"маска %d, ждёт %s, день %d" % [player.perks, str(player.gift_pending), player.life_day])
	ok("и сроки с паузой: сколько рассветов осталось каждому подарку и сколько ждать следующего",
			player.gift_dawns == 12 and player.gift_left(Perks.index_of(Perks.SPRING)) == 3
			and player.gift_left(Perks.index_of(Perks.LIVES)) == 9 and player.gift_clock >= 3000.0 and player.gift_clock < 3010.0
			and is_equal_approx(player.gift_at, 2900.0) and player.gift_wait() > 480.0 and player.gift_wait() <= 500.0,
			"рассветов %d, осталось %d и %d, ждать %.0f с" % [player.gift_dawns, player.gift_left(Perks.index_of(Perks.SPRING)),
			player.gift_left(Perks.index_of(Perks.LIVES)), player.gift_wait()])
	# Мир, записанный до «Огнеупорных усов»: сроков в записи героя семь, а подарков теперь восемь.
	var seven: Array = []
	seven.resize(7)
	seven.fill(0)
	seven[Perks.index_of(Perks.SPRING)] = 15
	seven[Perks.index_of(Perks.LIVES)] = 21
	player.load_state({"pos": player.global_position, "perks": mask, "perk_until": seven, "gift_dawns": 12})
	ok("мир, записанный с семью подарками, читается: маска и сроки на месте, восьмого подарка у котика нет",
			player.perks == mask and player.perk_until.size() == Perks.LIST.size()
			and player.gift_left(Perks.index_of(Perks.SPRING)) == 3 and player.gift_left(Perks.index_of(Perks.LIVES)) == 9
			and player.perk_until[Perks.index_of(Perks.FIREPROOF)] == 0 and is_equal_approx(Perks.lava_k(player.perks), 1.0),
			"маска %d, сроков %d: %s" % [player.perks, player.perk_until.size(), str(Array(player.perk_until))])
	player.load_state({"pos": player.global_position})
	ok("сохранение прежней версии — без подарков: герой как был до них; первый подарок ему придёт на ближайшем рассвете",
			player.perks == 0 and not player.gift_pending and player.gift_wait() == 0.0 and player.gift_dawns == 0)


# ------------------------------------------------------------------ ПРАВИЛО МИРА

## Свой мир с правилом «подарки выключены» (docs/world-packs.md, rules.gifts; #1265).
func _world_rule() -> void:
	_reset_hero()
	_pm.close()
	Game.gifts_in_scenario = true
	var plain: Dictionary = WorldPack.parse('{"format": "glitch-world/1", "title": "С подарками"}')
	var off_src: String = '{"format": "glitch-world/1", "title": "Без подарков", "rules": {"gifts": false}}'
	var off: Dictionary = WorldPack.parse(off_src)
	ok("правило файла «gifts»: без ключа — подарки есть, false — нет", bool(plain["ok"]) and bool(off["ok"])
			and bool(plain["pack"]["rules"]["gifts"]) and not bool(off["pack"]["rules"]["gifts"]), str(off["errors"]))
	# Котик с двумя подарками и третьим, который ждёт выбора, — а автор выключил подарки и
	# перезапустил мир: запись героя читается уже по новым правилам.
	var mask: int = (1 << Perks.index_of(Perks.SPRING)) | (1 << Perks.index_of(Perks.PADS))
	_perks(mask)
	player.gift_pending = true
	var record: Dictionary = player.save_state()
	ok("файл мира без подарков применён", WorldPack.apply_text(off_src) == "" and not WorldPack.gifts() and not Game.gifts_on())
	player.load_state(record)
	ok("взятые до правила подарки не действуют и уходят, ждавший — тоже: сроки без подарков не идут",
			player.perks == 0 and not player.gift_pending and is_equal_approx(Perks.jump_k(player.perks), 1.0)
			and player.gift_left(Perks.index_of(Perks.SPRING)) == -1, "маска %d, ждёт %s" % [player.perks, str(player.gift_pending)])
	player.gift_at = player.gift_clock - Perks.GAP
	Game.day_number = 4
	_dawn_now()
	ok("рассвет в мире без подарков подарка не приносит", not player.gift_pending and Game.day_number == 5)
	player.call("_set_perks", mask)
	ok("и подарок к котику не прилипнет, откуда бы ни пришёл", player.perks == 0)
	_pm._refresh_gift_button()
	ok("кнопки подарка в паузе нет, клавиша P страницу не открывает", not _pm.gift_button.visible
			and not _pm.show_gift(true) and not _pm.visible)
	WorldPack.clear()
	player.call("_set_perks", mask)
	ok("файл снят — подарки снова есть", WorldPack.gifts() and Game.gifts_on() and player.perks == mask)
	_perks(0)


# ------------------------------------------------------------------ ЗНАЧКИ НА ЭКРАНЕ

## Значки подарков на HUD (#1267).
func _hud_row() -> void:
	_reset_hero()
	_pm.close()
	var hud: HUD = UI.hud
	_perks(0)
	player.gift_pending = false
	hud._lay_sig = -1
	ok("подарков нет и ничего не ждёт — ряда значков нет", not hud.layout_rect("gifts").has_area()
			and not hud._gift_btn.visible)
	var spring: int = Perks.index_of(Perks.SPRING)
	var magnet: int = Perks.index_of(Perks.MAGNET)
	_perks((1 << spring) | (1 << magnet))
	player.perk_until[magnet] = player.gift_dawns + 1   # последний рассвет с котиком
	player.gift_pending = true
	var row: Rect2 = hud.layout_rect("gifts")
	var emp: Rect2 = hud.layout_rect("emp")
	ok("два подарка и третий ждёт — ряд из трёх значков справа от импульса, по его середине, мимо усталости и карточки",
			hud._gift_count() == 3 and row.has_area() and is_equal_approx(row.size.x, hud._gift_w())
			and row.position.x > emp.end.x and absf(row.get_center().y - emp.get_center().y) < 0.5
			and not row.intersects(hud.layout_rect("rest")) and not row.intersects(hud.layout_rect("card")),
			"ряд %s, импульс %s, карточка %s" % [str(row), str(emp), str(hud.layout_rect("card"))])
	ok("кнопка ряда стоит на нём и ловит мышь", hud._gift_btn.visible and hud._gift_btn.position == row.position
			and hud._gift_btn.size == row.size and hud._gift_btn.mouse_filter == Control.MOUSE_FILTER_STOP,
			"кнопка %s %s" % [str(hud._gift_btn.position), str(hud._gift_btn.size)])
	var tip: String = hud._gift_btn.tooltip_text
	ok("подсказка мыши: что даёт каждый подарок и сколько ему осталось, и что подарок ждёт — клавиша P",
			tip.contains(Perks.name_of(spring)) and tip.contains(Perks.line_of(magnet)) and tip.contains("ещё 1 рассвет")
			and tip.contains("[P]"), tip)
	hud._gift_btn.pressed.emit()
	await _frames(2)
	ok("клик по ряду открывает страницу подарка", _pm.visible and _pm.gift_box.visible)
	_pm.close()
	await _frames(2)
	# Телефон: тот же ряд в верхней полосе, справа от импульса; тап по нему — не по миру.
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	if tc != null:
		var touch0: bool = UI.touch_on
		tc.set_enabled(true)
		UI.touch_on = true
		hud._lay_sig = -1
		var trow: Rect2 = hud.layout_rect("gifts")
		var temp: Rect2 = hud.layout_rect("emp")
		var on_top: bool = trow.has_area() and trow.position.x > temp.end.x and trow.end.y <= hud.size.y * HUD.TOUCH_TOP
		var covered: bool = on_top and hud.covers_screen(trow.get_center() * UI.ui_scale)
		tc.set_enabled(touch0)
		UI.touch_on = touch0
		hud._lay_sig = -1
		ok("телефон: ряд в верхней полосе справа от импульса, тап по нему не копает мир", on_top and covered,
				"ряд %s, импульс %s" % [str(trow), str(temp)])
	Game.creative = true
	hud._lay_sig = -1
	var workshop: bool = hud.layout_rect("gifts").has_area()
	Game.creative = false
	var off_src: String = '{"format": "glitch-world/1", "title": "Без подарков", "rules": {"gifts": false}}'
	WorldPack.apply_text(off_src)
	hud._lay_sig = -1
	var no_gifts_world: bool = hud.layout_rect("gifts").has_area()
	WorldPack.clear()
	ok("в мастерской и в мире без подарков ряда нет", not workshop and not no_gifts_world)
	_perks(0)
	player.gift_pending = false
	hud._lay_sig = -1
	ok("подарки ушли — ряд пропал", not hud.layout_rect("gifts").has_area() and not hud._gift_btn.visible)


# ------------------------------------------------------------------ ПОМОЩНИКИ

## Подарки героя — ровно эти (маска): срок у каждого полный, пауза между подарками выдержана.
func _perks(mask: int) -> void:
	player.call("_set_perks", mask)
	for i in Perks.LIST.size():
		player.perk_until[i] = player.gift_dawns + Perks.LIFE if (mask & (1 << i)) != 0 else 0
	player.gift_at = player.gift_clock - Perks.GAP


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
