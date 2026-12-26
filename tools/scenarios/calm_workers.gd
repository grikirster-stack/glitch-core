extends ScenarioBase
## Мир без ниндзя: котики приходят работать сами (docs/workers.md, § 3; `Workers.dawn_guests`). В «Космосклоне»,
## «Резиновом лесу» и «Заводном дворе» расколдовывать некого: рецепты хозяйства не открывались никогда, а доска
## велела ждать ниндзя ночью (сквозная проверка, 26.12.2026).
##  * первый рассвет — заглянул котик: рецепты корзины, тележки, копилки, верстака, поста, ящика заказа и пенька
##    открыты, об этом одна строка; места нет — следующий рассвет молчит;
##  * место есть — котик остался, первая смена даром; два места — по одному за рассвет; хозяин далеко — тоже;
##  * работников предел — молчит; ночь проспали без живых — никто не приходит;
##  * обычный мир и мастерская — всё как было: рецепт ждёт ниндзя, на рассвете никого;
##  * слова мест, доски, справки и рецепта — про рассвет, а не про ниндзя; раздела «ЧЕРВИ», где червей нет, — нет;
##    строки — на шести языках.

const STEP: int = 4
const MOBS_OFF: Dictionary = {"ninja": false, "worm": false, "birds": false, "giant": false}

var _o: Vector2i = Vector2i.ZERO
var _said: PackedStringArray = []
var _places: Array = []


func run() -> void:
	Game.fish_in_scenario = false
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	var seen: Dictionary = player.inv.seen_items
	var day: int = Game.day_number
	_o = Vector2i(World.W / 2 - 70, 14)
	for x in range(_o.x - 4, _o.x + 40):
		for y in range(_o.y - 6, _o.y + 5):
			World.set_tile(x, y, IDs.T.STONE if y > _o.y else IDs.T.AIR)
			World.set_fluid(Vector2i(x, y), 0)
	stand_at_cell(_o)
	Game.workers_waiting.clear()
	Game.notification.connect(_hear)
	_usual()
	ok("файл мира без ниндзя и червей применён", WorldPack.apply_text(JSON.stringify({"format": WorldPack.FORMAT, "id": "calm",
			"title": "Тихий мир", "rules": {"phantoms": false, "mobs": MOBS_OFF}})) == "" and Workers.come_alone())
	_first()
	await _hire()
	_nobody()
	_words()
	WorldPack.clear()
	for w: Workplace in _places:
		w.worker = 0
		remove_machine(w.cell)
	Game.notification.disconnect(_hear)
	Game.workers_waiting.clear()
	player.inv.seen_items = seen
	Game.day_number = day
	stand_at_cell(_o)
	finish()


func _hear(text: String, _color: Color) -> void:
	_said.append(Tr.shown(text))


## Рассвет: часы перешли границу ночи.
func _dawn(skipped: bool = false) -> void:
	_said.clear()
	Game.time_of_day = Balance.NIGHT_END - 0.002
	Game.advance_clock(0.004, skipped)
	Game.time_of_day = 0.3


func _heard(start: String) -> int:
	var n: int = 0
	for line in _said:
		n += int(line.begins_with(start))
	return n


## Рецепты, которые в обычном мире открывает первый расколдованный котик: сколько всего и сколько открыто.
func _recipes() -> Vector2i:
	var out: Vector2i = Vector2i.ZERO
	for r in DB.recipes:
		if String(r.get("reveal", "")) == "worker":
			out += Vector2i(1, int(DB.recipe_unlocked(r, player)))
	return out


func _hired() -> int:
	return _places.filter(func(w) -> bool: return (w as Workplace).worker > 0).size()


func _place() -> Workplace:
	var w: Workplace = put_machine("Basket", _o + Vector2i(STEP * (_places.size() + 1), 0), 0) as Workplace
	w.stamp(player)
	_places.append(w)
	return w


func _where(id: int) -> String:
	return " ".join(PackedStringArray(ItemNotes.where_lines(id, player)))


# ------------------------------------------------------------------ КАК БЫЛО

func _usual() -> void:
	player.inv.seen_items = {}
	_dawn()
	ok("обычный мир: рассвет рецептов не открывает, котик не приходит", not Workers.come_alone() and _heard("Утром") == 0
			and _recipes().y == 0 and _recipes().x >= 7, str(_recipes()))
	ok("обычный мир: рецепт ждёт ниндзя", _where(IDs.I.FISH_PAIL).contains("котик-ниндзя"), _where(IDs.I.FISH_PAIL))
	Game.creative = true
	WorldPack.peaceful = true
	ok("мастерская: гостей рассвета нет", not Workers.come_alone() and Workers.dawn_guests([player]).is_empty())
	WorldPack.peaceful = false
	Game.creative = false


# ------------------------------------------------------------------ МИР БЕЗ НИНДЗЯ

func _first() -> void:
	ok("рецепт ждёт котика на рассвете", _where(IDs.I.FISH_PAIL).contains("на рассвете") and not _where(IDs.I.FISH_PAIL).contains("ниндзя"),
			_where(IDs.I.FISH_PAIL))
	_dawn(true)
	ok("ночь проспали без живых — никто не заглянул", _heard("Утром") == 0 and _recipes().y == 0)
	_dawn()
	ok("первый рассвет — заглянул котик, рецепты хозяйства открыты", _heard("Утром заглянул котик") == 1
			and _recipes().y == _recipes().x, "%s, строки: %s" % [_recipes(), " | ".join(_said)])
	_dawn()
	ok("места нет — следующий рассвет молчит", _heard("Утром") == 0, " | ".join(_said))
	var board: Dictionary = FarmBoard.build(player)
	var titles: Array = (board["sections"] as Array).map(func(s) -> String: return String(s["title"]))
	ok("доска зовёт ждать котика, а червей, которых нет, не обещает", str(board).contains("на рассвете придёт котик")
			and not str(board).contains("ниндзя") and not titles.has("ЧЕРВИ") and titles.has("РАБОТНИКИ"), str(titles))


func _hire() -> void:
	var one: Workplace = _place()
	var two: Workplace = _place()
	ok("свободное место ждёт рассвета, а не ниндзя", one.status_line().contains("На рассвете придёт котик")
			and not one.logic_hint().contains("ниндзя"), "%s | %s" % [one.status_line(), one.logic_hint()])
	_dawn()
	ok("два места — за рассвет один котик, об этом одна строка", _hired() == 1 and _heard("Утром пришёл котик") == 1,
			"работников %d: %s" % [_hired(), " | ".join(_said)])
	var first: Workplace = one if one.worker > 0 else two
	ok("первая смена — даром", first.paid_day == Game.day_number, "оплачена %d, смена %d" % [first.paid_day, Game.day_number])
	player.global_position = World.cell_to_world(_o + Vector2i(Balance.WORKER_HIRE_CELLS + 60, -4))
	_dawn()
	ok("хозяин далеко — котик всё равно нашёл место", _hired() == 2 and _heard("Утром пришёл котик") == 1, "работников %d" % _hired())
	stand_at_cell(_o)
	await wait(0.1)


func _nobody() -> void:
	while _places.size() <= Workers.limit_of(player):
		_place()
	for i in _places.size():
		_dawn()
	ok("работников предел — больше никто не приходит, и ленту это не занимает", _hired() == Workers.limit_of(player)
			and _heard("Утром") == 0, "работников %d из %d мест" % [_hired(), _places.size()])


# ------------------------------------------------------------------ СЛОВА

func _words() -> void:
	var wrong: PackedStringArray = []
	for id: int in [IDs.I.WORK_BASKET, IDs.I.GUARD_POST]:
		var steps: String = " ".join(ItemNotes.howto(id))
		if steps.contains("ниндзя") or not steps.contains("рассвет"):
			wrong.append(steps)
	if ItemNotes.about(IDs.I.WORK_BASKET).contains("расколдован"):
		wrong.append(ItemNotes.about(IDs.I.WORK_BASKET))
	for kind: String in ["Rod", "Bench", "Guard"]:
		var w: Workplace = put_machine(kind, _o + Vector2i(-2, 0), 0) as Workplace
		w.owner_uid = WormPets.uid_of(player) + 7   # чужое: своих работников у хозяина нет, и позвать некого
		if (w.status_line() + w.logic_hint()).contains("ниндзя") or not w.status_line().contains("рассвете"):
			wrong.append("%s: %s | %s" % [kind, w.status_line(), w.logic_hint()])
		remove_machine(w.cell)
	ok("справка, удочка, верстак и пост говорят про рассвет", wrong.is_empty(), " || ".join(wrong))
	var bad: PackedStringArray = []
	var language: String = Tr.language()
	for lang in Tr.languages():
		Tr.set_language(lang, false)
		var lines: PackedStringArray = [Tr.s(Workers.GUEST_FIRST), Tr.shown(Tr.pack("Утром пришёл котик: «Мур! Помогу?» %s", [""])),
				Tr.s(FarmBoard.HINT_GUESTS), Tr.s("котик придёт на рассвете"), Tr.s(String(ItemNotes.REVEAL_HOW["guest"]))]
		for line in lines:
			if lang != "ru" and has_cyrillic(line):
				bad.append("%s: %s" % [lang, line])
	Tr.set_language(language, false)
	ok("строки переведены на все языки", bad.is_empty(), " | ".join(bad))
