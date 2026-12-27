extends "res://tools/scenarios/campaign_common.gd"
## Финал «Первого рейса» (#1492): экран «ГЛАВА 5 ПРОЙДЕНА» с выбором «Остаться на планете».
##  * пока экран итога открыт, HUD не рисует ленту и плашку: у победы с «Остаться» затемнение
##    лёгкое (мир просвечивает), и строки «+15 рыбок…» ложились прямо на звёзды;
##  * у выбора две кнопки — «Остаться на планете» и «Ещё раз»: рядом, не друг на друге, в
##    экране и не меньше пальца;
##  * тап мимо кнопок ничего не делает (раньше — глава 5 начиналась сначала, и остаться было
##    уже нельзя), «Ещё раз» — заново, «Остаться» — котик снова в мире, и лента рисуется;
##  * последняя глава ведёт к истории свободной игры (docs/adr/0039-answer-me.md): на сигнал с
##    маяка отвечают и снизу — слова в итоге, а после звёзд тот же стук и свет под снегом; свет
##    не уходит за край экрана ни с земли, ни с площадки маяка, а два абзаца с открыткой и
##    кнопками помещаются на самом низком холсте на всех языках;
##  * после «Остаться» карточка «Сейчас» не пустая (#1572): целей у главы больше нет, и она
##    говорит, что дальше, — свободная игра в меню; в ленте — строка о том же; на телефоне
##    полоса цели — те же слова без номера этапа; слов в карточке не больше шести — и в
##    переводах.

## Самый низкий холст экрана итога и сколько клеток мира видно под котиком, стоящим посередине.
const LOW := Vector2(960, 540)
const SEEN_BELOW: int = 9
## Что говорит лента, когда котик остался на планете.
const STAYED: String = "Все главы пройдены! Дальше — свободная игра: узнай, кто стучит снизу!"

var _restarts: int = 0


func run() -> void:
	await get_tree().process_frame
	var m: Mission = start_chapter("post_snow")
	var es = scene.get("end_screen")
	var hud = UI.hud
	if m == null or es == null or hud == null:
		ok("глава 5, экран итога и HUD на месте", false)
		finish()
		return
	hud.clear_notes()
	hud.notify("+15 рыбок — всего 15 (лавка героя в меню)", Color.WHITE)
	var hides: bool = hud.has_method("under_end_screen")
	ok("до финала лента рисуется", hides and not hud.under_end_screen())
	await wait(0.3)
	var goal_card: String = String(hud.card_text)
	ok("до финала карточка ведёт по главе", goal_card != "" and goal_card != tr(HUD.CARD_AFTER_FLIGHT) and not hud.after_flight(),
			"«%s»" % goal_card)

	# Как Mission.win(): цели и подсказка главы сняты. Сам win() сценарий не зовёт — тот пишет в
	# профиль пройденную главу и звёзды.
	m.goals = []
	m.hint = ""
	m.result = Mission.Result.WON
	m.result_text = m.outro()
	# Глава кончается на площадке маяка: котик отправляет сигнал оттуда.
	var deck: Vector2i = m.positions.reply
	m._stairs(deck, m._toward_start(deck))
	stand_at_cell(deck)
	Game.set_state(Game.State.WON)
	await wait(1.8)
	ok("глава 5 пройдена: экран итога с выбором «Остаться»", es.visible and es.can_stay, es.title)
	ok("пока экран итога открыт, лента и плашка не рисуются — на звёзды ничего не ложится",
			hides and hud.under_end_screen())

	await _knock_below(m, es, deck)
	_every_language(m, es)
	var stay: Rect2 = es.stay_rect
	var again = es.get("again_rect")
	var screen: Rect2 = Rect2(Vector2.ZERO, es.size)
	var two: bool = again is Rect2 and again.has_area() and stay.has_area()
	ok("две кнопки: «Остаться на планете» и «Ещё раз» — рядом, не друг на друге, в экране, не меньше пальца",
			two and not stay.intersects(again) and screen.encloses(stay) and screen.encloses(again)
			and minf(stay.size.y, again.size.y) >= EndScreen.STAY_MIN_HIT and absf(stay.position.y - again.position.y) < 0.5,
			"«Остаться» %s, «Ещё раз» %s, экран %s" % [str(stay), str(again), str(es.size)])

	# Перезапуск сцены сценарию не нужен: вместо него считаем нажатия.
	var restart_calls: Array = []
	for c in es.restart_requested.get_connections():
		restart_calls.append(c["callable"])
		es.restart_requested.disconnect(c["callable"])
	es.restart_requested.connect(_count_restart)
	_tap(es, Vector2(es.size.x * 0.5, 12.0))
	_tap(es, Vector2(8.0, es.size.y * 0.5))
	ok("тап мимо кнопок ничего не делает: глава не начинается заново", _restarts == 0 and es.visible,
			"перезапусков %d" % _restarts)
	if two:
		_tap(es, again.get_center())
	ok("«Ещё раз» — глава заново", _restarts == 1, "перезапусков %d" % _restarts)
	es.restart_requested.disconnect(_count_restart)
	for callable in restart_calls:
		es.restart_requested.connect(callable)

	_tap(es, stay.get_center())
	await wait(0.2)
	ok("«Остаться на планете» — котик снова в мире, экран закрыт", not es.visible and Game.state == Game.State.PLAYING,
			"экран %s, состояние %d" % [str(es.visible), Game.state])
	ok("экран закрыт — лента снова рисуется", hides and not hud.under_end_screen())
	# Целей у главы больше нет: карточка не пустеет, а говорит, что дальше (#1572).
	await wait(0.3)
	ok("после «Остаться» карточка не пустая: ведёт в свободную игру", hud.after_flight()
			and String(hud.card_text) == tr(HUD.CARD_AFTER_FLIGHT), "«%s»" % hud.card_text)
	ok("в ленте — что все главы пройдены и что дальше: узнать, кто стучит", note_has(STAYED) and fits_feed(STAYED), _notes())
	var was_touch: bool = UI.touch_on
	UI.touch_on = true
	ok("на телефоне полоса цели — те же слова, без номера этапа", hud._card_line_text() == tr(HUD.CARD_AFTER_FLIGHT),
			"«%s»" % hud._card_line_text())
	UI.touch_on = was_touch
	ok("слов в карточке не больше, чем она вмещает", HUD.CARD_AFTER_FLIGHT.split(" ", false).size() <= HUD.CARD_WORDS)
	# Карточка режет текст по словам уже после перевода: длинный перевод остался бы без конца.
	var long: Array = []
	for lang in ["en", "es", "pt", "id", "tr"]:
		Tr.set_language(String(lang), false)
		var shown: String = tr(HUD.CARD_AFTER_FLIGHT)
		if shown == HUD.CARD_AFTER_FLIGHT or shown.split(" ", false).size() > HUD.CARD_WORDS:
			long.append("%s: «%s»" % [lang, shown])
	Tr.set_language(Tr.SOURCE, false)
	ok("и в переводах на пять языков — тоже", long.is_empty(), "; ".join(long))
	finish()


## На сигнал с маяка ответили не только из Мурграда: слова в итоге главы, а после звёзд — тот же
## позывной снизу. Свет толкается под снегом и виден на экране.
func _knock_below(m, es, deck: Vector2i) -> void:
	ok("итог последней главы ведёт к истории: снизу ответили тем же сигналом",
			String(es.epilogue).ends_with("\n" + tr(m.ANSWER_BELOW)), String(es.epilogue))
	var knocked: bool = await wait_until(func() -> bool: return KnockFx.playing(), 2.0)
	var calls: Array = KnockFx.live.score.map(func(hit: Array) -> bool: return hit[2]) if knocked else []
	ok("звёзды упали — снизу стучат: два коротких, один длинный", calls == [false, false, true], str(calls))
	var from_deck: Vector2i = World.world_to_cell(KnockFx.live._pool_at) if knocked else Vector2i(-1, -1)
	var ground: Vector2i = Vector2i(deck.x, World.surface[deck.x] - 1)
	stand_at_cell(ground)
	scene._knock_below()
	var from_ground: Vector2i = World.world_to_cell(KnockFx.live._pool_at)
	ok("свет — под снегом, прямо под котиком, и в экране: и с площадки маяка, и с земли",
			from_deck.x == deck.x and from_deck.y > ground.y and from_deck.y - deck.y <= SEEN_BELOW
			and from_ground == ground + Vector2i(0, KnockFx.UNDER),
			"площадка %s, земля %s, свет %s и %s" % [str(deck), str(ground), str(from_deck), str(from_ground)])


## Два абзаца рядом с открыткой, итоги и кнопки помещаются над подсказкой клавиш на любом языке —
## с каким бы третьим ящиком ни прилетели.
func _every_language(m, es) -> void:
	var font: Font = ThemeDB.fallback_font
	var kept: Array = [es.size, es.epilogue, m.cargo]
	var wrong: Array = []
	es.size = LOW
	for lang in [Tr.SOURCE, "en", "es", "pt", "id", "tr"]:
		Tr.set_language(String(lang), false)
		for cargo in ["bridge", "light"]:
			m.cargo = cargo
			es.epilogue = m.outro()
			var bottom: float = es.victory_top(font) + es.victory_height(font) - 8.0   # под кнопками 8 px воздуха
			if bottom > LOW.y - EndScreen.VICTORY_BOTTOM:
				wrong.append("%s, %s: низ кнопок на %.0f px" % [lang, cargo, bottom])
			if lang != Tr.SOURCE and has_cyrillic(es.epilogue):
				wrong.append("%s: не переведено — «%s»" % [lang, es.epilogue])
	Tr.set_language(Tr.SOURCE, false)
	es.size = kept[0]
	es.epilogue = kept[1]
	m.cargo = kept[2]
	ok("итог с двумя абзацами помещается на 960×540 на всех языках", wrong.is_empty(), "; ".join(PackedStringArray(wrong)))


func _count_restart() -> void:
	_restarts += 1


func _notes() -> String:
	var out: PackedStringArray = PackedStringArray()
	for n in UI.hud.notes:
		out.append(String(n.get("text", "")))
	return " | ".join(out)


## Тап пальцем по экрану итога в его координатах — как приходит с телефона.
func _tap(es: Control, at: Vector2) -> void:
	var touch := InputEventScreenTouch.new()
	touch.index = 0
	touch.position = at
	touch.pressed = true
	es._on_pointer(touch)
