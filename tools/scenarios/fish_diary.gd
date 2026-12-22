extends ScenarioBase
## Рыбки в записи прогона (#1516): баланс первых дней сверяют с тем, как играет ребёнок. Рыбки —
## настоящими путями игры: Пушок, падающая звезда, рассвет, копилка туда и обратно, навык.
##  * каждая начисленная и потраченная рыбка — в дневнике: кошелёк сходится с ним до рыбки;
##  * рассвет — строка о дне: откуда, на что, сколько в кошельке, что с хозяйством;
##  * возврат снимает трату; загрузили другой день — рыбки до загрузки не пропали;
##  * сводка: заработал, потратил, копилка отдельно, таблица дней;
##  * ни один источник рыбок в скриптах не забыл сказать, откуда они.

var _log: PlaytestLog = null


func run() -> void:
	player.invuln = 1.0e9
	Game.fish_in_scenario = true
	await wait(0.3)
	Profile.add_fish(200)
	_log = PlaytestLog.new()
	scene.add_child(_log)
	await wait(0.3)
	var start: int = Game.wallet()
	await _first_day(start)
	await _second_day(start)
	await _summary()
	_sources()
	Game.fish_in_scenario = false
	clear_input()
	finish()


func _text() -> String:
	return FileAccess.get_file_as_string(_log.path) if _log != null else ""


func _line_with(part: String) -> String:
	for l in _text().split("\n"):
		if l.contains(part):
			return l
	return ""


func _sum(kind: String) -> int:
	var n: int = 0
	for v in (_log.diary.totals.get(kind, {}) as Dictionary).values():
		n += int(v)
	return n


func _dawn() -> void:
	Game.time_of_day = Balance.NIGHT_END - 0.0005
	Game.advance_clock(0.001)


func _first_day(start: int) -> void:
	var d: PlayDiary = _log.diary
	var day: int = Game.day_number
	# Пушок: знакомство, яблоко — рыбки.
	Game.neighbour_state = YardNeighbour.St.ASKED
	player.inv.add(IDs.I.APPLE, 1)
	Game.neighbour_talk(player)
	var scope := TelescopeView.new()
	scope._on_shooting_star()
	scope.free()
	ok("рыбки Пушка и звезды — в дневнике по имени", int(d.totals.get("fish", {}).get("Пушок", 0)) == Balance.NEIGHBOUR_FISH
			and int(d.totals.get("fish", {}).get("падающая звезда", 0)) == 1, str(d.totals.get("fish", {})))
	# Навык: трата — строкой сразу.
	var price: int = Skills.next_price(Skills.load_profile(), "dig")
	UI.pause.buy_skill("dig")
	await wait(0.1)
	ok("навык — строка «потратил рыбок» сразу", _text().contains("потратил рыбок: %d — навыки" % price), UI.pause.skills_status.text)
	# Копилка: вложил и разобрал.
	var base: int = stand_in_corridor(5)
	var cell := Vector2i(World.world_to_cell(player.global_position).x + 2, base - 1)
	var box := put_machine("Pail", cell, 0) as FishPail
	box.stamp(player)
	player._pail_put(box)
	ok("в копилку — ушло, но не строкой: это перекладывание", int(d.totals.get("spend", {}).get("в копилку", 0)) == Balance.PAIL_STEP
			and not _text().contains("— в копилку"), str(d.totals.get("spend", {})))
	# Возврат снимает трату.
	Profile.spend_fish(3, "", Game.fish_account())
	PlayDiary.paid(3, "shop")
	player._fish_back(3, Game.fish_account(), "shop")
	ok("лавка не выдала — траты в дневнике нет", not d.totals.get("spend", {}).has("лавки города"), str(d.totals.get("spend", {})))
	# Хозяйство: книга за день.
	var uid: int = WormPets.uid_of(player)
	Farm.note(uid, "stall", 14)
	Farm.note(uid, "pay", 8)
	_dawn()
	await wait(PlaytestLog.DAY_HOLD + 1.0)
	var line: String = _line_with("день %d кончился" % day)
	ok("рассвет — строка о дне: пришло, ушло, кошелёк", line.contains("рассвет %d" % Game.FISH_DAWN)
			and line.contains("навыки %d" % price) and line.contains("в кошельке %d" % Game.wallet()), line)
	ok("и хозяйство: прилавок, работникам, в копилках", line.contains("прилавок 14, работникам 8; в копилках %d" % Balance.PAIL_STEP), line)
	ok("кошелёк сходится с дневником до рыбки", Game.wallet() == start + _sum("fish") - _sum("spend"),
			"было %d, пришло %d, ушло %d, стало %d" % [start, _sum("fish"), _sum("spend"), Game.wallet()])
	ok("копилку разобрали — рыбки «из копилки»", player._try_pickup(cell)
			and int(d.totals.get("fish", {}).get("из копилки", 0)) == Balance.PAIL_STEP, str(d.totals.get("fish", {})))


func _second_day(start: int) -> void:
	var day: int = Game.day_number
	ok("новый день считает заново", _log.diary.day_has_fish())
	# Загрузили сохранение другого дня: рыбки до загрузки — своей строкой.
	Game.day_number = day + 7
	await wait(0.3)
	var line: String = _line_with("**день %d**" % day)
	ok("загрузили другой день — рыбки до загрузки не пропали", line.contains("из копилки"), line)
	_dawn()
	await wait(PlaytestLog.DAY_HOLD + 1.0)
	line = _line_with("день %d кончился" % (day + 7))
	ok("после загрузки дни считаются дальше: только рассвет", line.contains("пришло %d (рассвет %d)" % [Game.FISH_DAWN, Game.FISH_DAWN]), line)
	ok("кошелёк всё ещё сходится", Game.wallet() == start + _sum("fish") - _sum("spend"))


func _summary() -> void:
	var path: String = _log.path
	var earned: int = _sum("fish") - Balance.PAIL_STEP
	var spent: int = _sum("spend") - Balance.PAIL_STEP
	_log.queue_free()
	_log = null
	await wait(0.3)
	var text: String = FileAccess.get_file_as_string(path)
	var from: int = text.find("### Рыбки")
	ok("сводка: заработал и потратил — без копилки, копилка отдельно", from >= 0 and text.contains("- заработал: %d (" % earned)
			and text.contains("- потратил: %d (" % spent) and text.contains("- переложил: ")
			and text.contains("| день | пришло | ушло | в кошельке | хозяйство |") and text.contains("(не кончен) |"),
			text.substr(maxi(0, from), 700))
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path.get_basename() + "_map.png")


## Каждый вызов give_fish / fish_local / PlayDiary.paid в скриптах игры называет известный источник.
func _sources() -> void:
	var call_re := RegEx.create_from_string("(?:give_fish|fish_local|PlayDiary\\.paid|_fish_back)\\(.*\"([a-z_]+)\"\\)")
	var bad: PackedStringArray = PackedStringArray()
	var seen: int = 0
	for file in _scripts("res://scripts"):
		var n: int = 0
		for l in FileAccess.get_file_as_string(file).split("\n"):
			n += 1
			var code: String = l.strip_edges()
			if code.begins_with("#") or code.begins_with("func ") or code.begins_with("return fish_local("):
				continue
			if not (code.contains("give_fish(") or code.contains("fish_local(") or code.contains("PlayDiary.paid(") or code.contains("_fish_back(")):
				continue
			if code == "PlayDiary.paid(-n, what)":
				continue
			seen += 1
			var m: RegExMatch = call_re.search(code)
			if m == null or not PlayDiary.FISH_WORDS.has(m.get_string(1)):
				bad.append("%s:%d" % [file.get_file(), n])
	ok("каждый источник рыбок в скриптах назван", seen >= 30 and bad.is_empty(), "мест %d, без имени: %s" % [seen, ", ".join(bad)])


func _scripts(dir: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for sub in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(sub)))
	return out
