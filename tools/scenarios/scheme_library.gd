extends ScenarioBase
## Каталог схем (docs/schemes/README.md) и код схемы (SchemeCode).
##  * код: схема → строка «murschema1:…» → та же схема; мусор, обрывок и чужой текст — отказ
##    со словами; выученный нейрон уносит веса и порог;
##  * тетрадь: «Код» кладёт код открытой страницы, «+ Вставить схему по коду» добавляет
##    страницу «Мои схемы»; та же схема второй раз не добавляется, тёзка получает номер;
##  * каждая из двадцати четырёх схем каталога: собирается напрямую, снимается в код, по коду
##    ставится призрак, в призраки кладутся блоки «как из рюкзака» — призрак сам поворачивает
##    и настраивает их; собранное проходит проверку схемы (двери, лампы, салют, счёт);
##  * коды в docs/schemes/README.md — те же схемы, что в каталоге (блоки, направления, режимы).

var _o: Vector2i = Vector2i.ZERO
var _profile0: String = ""


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	_o = Vector2i(World.W / 2 - 90, 4)
	for y in range(_o.y - 2, _o.y + 16):
		for x in range(_o.x - 2, _o.x + 30):
			World.set_tile(x, y, IDs.T.AIR)
	await wait(0.2)
	_code_basics()
	_book()
	var lib: Array = SchemeLibrary.all()
	ok("в каталоге двадцать четыре схемы, у каждой свой id и название", lib.size() == 24 and _unique(lib, "id") and _unique(lib, "title"))
	var published: Dictionary = _published()
	for s in lib:
		await _one(s, published)
	SchemeLibrary.clear(_o)
	clear_input()
	finish()


func _unique(lib: Array, key: String) -> bool:
	var seen: Dictionary = {}
	for s in lib:
		if seen.has(String(s[key])):
			return false
		seen[String(s[key])] = true
	return true


# ------------------------------------------------------------------ КОД

func _code_basics() -> void:
	var s: Dictionary = SchemeBook.clean(SchemeBook.PAGES[2])   # «Кодовый замок»
	var code: String = SchemeCode.encode(s)
	var back: Dictionary = SchemeCode.decode(code)
	ok("код схемы — одна строка без пробелов, начинается с «%s»" % SchemeCode.PREFIX, code.begins_with(SchemeCode.PREFIX)
			and not code.contains(" ") and not code.contains("\n") and not code.contains("+") and not code.contains("/")
			and not code.contains("="), "%d знаков" % code.length())
	ok("код читается обратно: те же блоки, лучи, шаги и название", back["cells"] == s["cells"] and back["beams"] == s["beams"]
			and back["steps"] == s["steps"] and back["title"] == s["title"] and back["line"] == s["line"])
	ok("код находится и внутри сообщения", SchemeCode.decode("Смотри, что я собрал: %s\nкруто?" % code)["cells"] == s["cells"])
	var glued: Array = ["A", "Ab", "xyz", "2026", "_-_-_-_"].filter(func(tail: String) -> bool:
		return SchemeCode.decode(code + tail).get("cells") != s["cells"])
	ok("буквы, которые прилипли к коду, не мешают и не вешают игру", glued.is_empty(), str(glued))
	var junk: Dictionary = SchemeCode.decode("привет")
	var why_junk: String = SchemeCode.last_error
	var cut: Dictionary = SchemeCode.decode(code.left(code.length() / 2))
	var why_cut: String = SchemeCode.last_error
	var alien: Dictionary = SchemeCode.decode(SchemeCode.PREFIX + "AAAAAAAAAAAAAAAA")
	ok("чужой текст, обрывок и мусор — отказ со словами", junk.is_empty() and cut.is_empty() and alien.is_empty()
			and why_junk.contains(SchemeCode.PREFIX) and why_cut != "" and SchemeCode.last_error != "",
			"%s | %s | %s" % [why_junk, why_cut, SchemeCode.last_error])
	var w: PackedInt32Array = PackedInt32Array([3, -5, 0, 5])
	var got: Array = Neuron.unpacked(Neuron.pack(w, -2))
	ok("веса и порог нейрона — одним числом схемы и обратно", got.size() == 2 and got[0] == w and int(got[1]) == -2
			and Neuron.unpacked(7).is_empty() and Neuron.unpacked(-1).is_empty())


# ------------------------------------------------------------------ ТЕТРАДЬ

func _book() -> void:
	_profile0 = Profile.default_path()
	var mine0: Array = Profile.read_schemes()
	Profile.write_schemes([])
	var book: SchemeBook = UI.schemes
	book.open(2)
	book.press("code")
	ok("«Код» у любой страницы: код открытой схемы", book.last_code.begins_with(SchemeCode.PREFIX)
			and String(SchemeCode.decode(book.last_code)["title"]) == "Кодовый замок" and book.last_note.contains("скопирован"),
			book.last_note)
	var has_code: bool = false
	var has_paste: bool = false
	for b in book._buttons():
		has_code = has_code or String(b["id"]) == "code"
	for r in book._rows():
		has_paste = has_paste or String(r["kind"]) == "paste"
	ok("кнопка «Код» на странице и строка «+ Вставить схему по коду» в списке", has_code and has_paste)
	var pages0: int = SchemeBook.pages().size()
	ok("вставил код — новая страница «Мои схемы», она открыта", book.paste_code(book.last_code)
			and SchemeBook.pages().size() == pages0 + 1 and String(book.current()["src"]) == "mine"
			and String(book.current()["s"]["title"]) == "Кодовый замок", book.last_note)
	ok("та же схема второй раз не добавляется", book.paste_code(book.last_code) and SchemeBook.pages().size() == pages0 + 1
			and book.last_note.contains("уже есть"), book.last_note)
	var other: Dictionary = SchemeBook.clean(SchemeBook.PAGES[0]).duplicate(true)
	other["title"] = "Кодовый замок"
	ok("другая схема с тем же названием получает номер", book.paste_code(SchemeCode.encode(other))
			and String(book.current()["s"]["title"]) == "Кодовый замок 2" and SchemeBook.pages().size() == pages0 + 2,
			String(book.current()["s"]["title"]))
	ok("не код — тетрадь говорит почему и ничего не добавляет", not book.paste_code("просто слова")
			and SchemeBook.pages().size() == pages0 + 2 and book.last_note.contains("не вставилась"), book.last_note)
	# Имя в сорок букв: номеру тоже нужно место, иначе свободное имя искали бы вечно.
	var long: String = "Дверь на код от нижнего амбара до мельницы".left(SchemeBook.NAME_MAX)
	var names: Array = []
	for n in 3:
		var door: Dictionary = SchemeBook.clean(SchemeBook.PAGES[n]).duplicate(true)
		door["title"] = long
		book.paste_code(SchemeCode.encode(door))
		names.append(String(book.current()["s"]["title"]))
	ok("и с самым длинным названием — тоже", names == [long, long.left(-2) + " 2", long.left(-2) + " 3"], str(names))
	book.close()
	Profile.write_schemes(mine0)


# ------------------------------------------------------------------ СХЕМЫ КАТАЛОГА

## Коды из docs/schemes/README.md: название → схема.
func _published() -> Dictionary:
	var out: Dictionary = {}
	var path: String = "res://docs/schemes/README.md"
	if not FileAccess.file_exists(path):
		return out
	var text: String = FileAccess.get_file_as_string(path)
	var at: int = text.find(SchemeCode.PREFIX)
	while at >= 0:
		var s: Dictionary = SchemeCode.decode(text.substr(at, SchemeCode.MAX_CHARS + 32))
		if not s.is_empty():
			out[String(s["title"])] = s
		at = text.find(SchemeCode.PREFIX, at + SchemeCode.PREFIX.length())
	return out


## Клетки схемы без подписей: [x, y, предмет, направление, режим] по порядку клеток.
func _plain(cells: Array) -> Array:
	var out: Array = []
	for c in cells:
		out.append([int(c[0]), int(c[1]), int(c[2]), int(c[4]), int(c[5])])
	out.sort()
	return out


func _one(s: Dictionary, published: Dictionary) -> void:
	var title: String = String(s["title"])
	var sz: Vector2i = SchemeLibrary.size_of(s)
	# 1. Напрямую — и в код.
	SchemeLibrary.clear(_o)
	await wait(0.1)
	SchemeLibrary.build(s, _o)
	await wait(0.3)
	var shot: Dictionary = SchemeLibrary.snapshot(s, _o)
	var code: String = SchemeCode.encode(shot)
	var back: Dictionary = SchemeCode.decode(code)
	var whole: bool = not shot.is_empty() and (shot["cells"] as Array).size() == (s["cells"] as Array).size()
	ok("«%s»: снята целиком (%d блоков), тексты не обрезаны, код читается обратно" % [title, (s["cells"] as Array).size()],
			whole and not back.is_empty() and _plain(back["cells"]) == _plain(shot["cells"])
			and String(back["title"]) == title and String(back["line"]) == String(s["line"])
			and back["steps"] == s["steps"], "%d знаков" % code.length())
	if published.has(title):
		ok("«%s»: код в каталоге — та же схема" % title, _plain(published[title]["cells"]) == _plain(shot["cells"]))
	else:
		ok("«%s»: код есть в docs/schemes/README.md" % title, false)
	if back.is_empty():
		return
	# 2. По коду — призрак; блоки «как из рюкзака»: без поворота и настройки.
	SchemeLibrary.clear(_o)
	await wait(0.1)
	var anchor: Vector2i = _o + Vector2i(0, sz.y - 1)
	var ghost: GhostPlan = GhostPlan.start(back, anchor)
	for e in ghost.cells:
		var c: Vector2i = e["c"]
		if String(e["kind"]) == "":
			World.set_tile(c.x, c.y, IDs.T.LIGHT_DOOR)
		else:
			MachineBase.place_machine(String(e["kind"]), c)
	ghost._check()
	SchemeLibrary.fuel(s, _o)
	ok("«%s»: призрак собран — блоки повернулись и настроились сами" % title, ghost.pending() == 0
			and _plain(SchemeLibrary.snapshot(s, _o).get("cells", [])) == _plain(shot["cells"]))
	GhostPlan.stop()
	await wait(0.6)
	# 3. Проверка схемы.
	var fails: Array = await _run_test(s)
	ok("«%s»: работает, как написано" % title, fails.is_empty(), "; ".join(fails))


func _m(x: int, y: int):
	return World.machines.get(_o + Vector2i(x, y))


## Шаги проверки схемы. Возвращает список несошедшегося.
func _run_test(s: Dictionary) -> Array:
	var fails: Array = []
	var n: int = 0
	for st in s.get("test", []):
		n += 1
		var op: String = String(st[0])
		var tag: String = "шаг %d %s" % [n, str(st)]
		match op:
			"set":
				SchemeLibrary.set_input(_o, int(st[1]), int(st[2]), int(st[3]) != 0)
			"wait":
				World.beams.mark_dirty()
				await wait(float(st[1]))
			"pulse":
				SchemeLibrary.set_input(_o, int(st[1]), int(st[2]), true)
				await wait(float(st[3]))
				SchemeLibrary.set_input(_o, int(st[1]), int(st[2]), false)
				await wait(float(st[4]))
			"fill":
				var chest = _m(int(st[1]), int(st[2]))
				if chest is Chest:
					(chest as Chest).receive_item(int(st[3]), int(st[4]))
			"door":
				var c: Vector2i = _o + Vector2i(int(st[1]), int(st[2]))
				if (World.get_tile(c.x, c.y) == IDs.T.LIGHT_DOOR_OPEN) != (int(st[3]) != 0):
					fails.append(tag)
			"lamp":
				var lamp = _m(int(st[1]), int(st[2]))
				if not (lamp is SignalLamp) or ((lamp as SignalLamp).lit_color != 0) != (int(st[3]) != 0):
					fails.append(tag)
			"hue":
				# Лампа горит ровно этим цветом (маска Beams): цветная память, регистр (#1332).
				var lit = _m(int(st[1]), int(st[2]))
				if not (lit is SignalLamp) or (lit as SignalLamp).lit_color != int(st[3]):
					fails.append("%s — цвет %s" % [tag, str((lit as SignalLamp).lit_color) if lit is SignalLamp else "?"])
			"glass":
				var pane = _m(int(st[1]), int(st[2]))
				if not (pane is ColorGlass) or ((pane as ColorGlass).passed() != 0) != (int(st[3]) != 0):
					fails.append(tag)
			"fire":
				var nr = _m(int(st[1]), int(st[2]))
				if not (nr is Neuron) or (nr as Neuron).firing != (int(st[3]) != 0):
					fails.append(tag)
			"shots":
				var la = _m(int(st[1]), int(st[2]))
				if not (la is FireworkLauncher) or (la as FireworkLauncher).shots != int(st[3]):
					fails.append("%s — выстрелов %s" % [tag, str(la.shots) if la is FireworkLauncher else "?"])
			"plays":
				var pi = _m(int(st[1]), int(st[2]))
				if not (pi is MeowPiano) or (pi as MeowPiano).plays < int(st[3]):
					fails.append(tag)
			"given":
				var di = _m(int(st[1]), int(st[2]))
				if not (di is Dispenser) or (di as Dispenser).given != int(st[3]):
					fails.append("%s — выдано %s" % [tag, str(di.given) if di is Dispenser else "?"])
			"plays_sum":
				var want: int = int(st[1])
				var all_played: bool = await wait_until(func() -> bool: return _plays_sum(s) >= want, float(st[2]))
				await wait(0.5)
				if not all_played or _plays_sum(s) != want:
					fails.append("%s — сыграно %d" % [tag, _plays_sum(s)])
			"blink":
				var seen: Dictionary = await _watch([[int(st[1]), int(st[2])]], float(st[3]))
				if not (seen["on"][0] and seen["off"][0]):
					fails.append(tag)
			"xor":
				var both: Dictionary = await _watch([[int(st[1]), int(st[2])], [int(st[3]), int(st[4])]], float(st[5]))
				# Обе лампы видели и горящими, и тёмными; вместе горят или вместе тёмные — только на стыке.
				if not (both["on"][0] and both["off"][0] and both["on"][1] and both["off"][1]) \
						or float(both["same"]) > float(both["samples"]) * 0.2:
					fails.append("%s — одинаковых кадров %d из %d" % [tag, int(both["same"]), int(both["samples"])])
			"colors":
				var col: Dictionary = await _watch([[int(st[1]), int(st[2])]], float(st[3]))
				if (col["colors"] as Dictionary).size() < int(st[4]):
					fails.append("%s — цветов %d" % [tag, (col["colors"] as Dictionary).size()])
			_:
				fails.append("неизвестный шаг %s" % op)
	return fails


func _plays_sum(s: Dictionary) -> int:
	var n: int = 0
	for c in s["cells"]:
		var m = _m(int(c[0]), int(c[1]))
		if m is MeowPiano:
			n += (m as MeowPiano).plays
	return n


## Смотреть на лампы sec секунд: кто горел, кто был тёмным, сколько кадров первые две
## были в одном состоянии и какие цвета видела первая.
func _watch(lamps: Array, sec: float) -> Dictionary:
	var out: Dictionary = {"on": [], "off": [], "same": 0, "samples": 0, "colors": {}}
	for l in lamps:
		out["on"].append(false)
		out["off"].append(false)
	var t0: float = runner.sim_time
	while runner.sim_time - t0 < sec:
		var state: Array = []
		for i in lamps.size():
			var m = _m(int(lamps[i][0]), int(lamps[i][1]))
			var lit: int = (m as SignalLamp).lit_color if m is SignalLamp else 0
			state.append(lit != 0)
			if lit != 0:
				out["on"][i] = true
			else:
				out["off"][i] = true
			if i == 0:
				out["colors"][lit] = true
		out["samples"] = int(out["samples"]) + 1
		if state.size() >= 2 and state[0] == state[1]:
			out["same"] = int(out["same"]) + 1
		await await_frame()
	return out
