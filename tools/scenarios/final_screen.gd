extends "res://tools/scenarios/campaign_common.gd"
## Финал «Первого рейса» (#1492): экран «ГЛАВА 5 ПРОЙДЕНА» с выбором «Остаться на планете».
##  * пока экран итога открыт, HUD не рисует ленту и плашку: у победы с «Остаться» затемнение
##    лёгкое (мир просвечивает), и строки «+15 рыбок…» ложились прямо на звёзды;
##  * у выбора две кнопки — «Остаться на планете» и «Ещё раз»: рядом, не друг на друге, в
##    экране и не меньше пальца;
##  * тап мимо кнопок ничего не делает (раньше — глава 5 начиналась сначала, и остаться было
##    уже нельзя), «Ещё раз» — заново, «Остаться» — котик снова в мире, и лента рисуется;
##  * после «Остаться» карточка «Сейчас» не пустая (#1572): целей у главы больше нет, и она
##    говорит, что дальше, — свободная игра в меню; в ленте — строка о том же; на телефоне
##    полоса цели — те же слова без номера этапа; слов в карточке не больше шести — и в
##    переводах.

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
	Game.set_state(Game.State.WON)
	await wait(1.8)
	ok("глава 5 пройдена: экран итога с выбором «Остаться»", es.visible and es.can_stay, es.title)
	ok("пока экран итога открыт, лента и плашка не рисуются — на звёзды ничего не ложится",
			hides and hud.under_end_screen())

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
	ok("в ленте — что все главы пройдены и что дальше", note_has("Все главы пройдены! Дальше — свободная игра"), _notes())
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
