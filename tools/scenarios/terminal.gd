extends ScenarioBase
## Терминал без ТЭЦ (ADR-005 § 7, #170): подойти к терминалу базы и удерживать E.
## Питания больше нет — задание засчитывается, глава журнала прочитана и сразу раскрывается на листках над
## терминалом (LetterMarks): дочитал — следующий, ушёл — остальное ждёт в журнале.

var _hints: Array = []


func run() -> void:
	ok("в мире есть терминалы", World.terminals.size() > 0, "n=%d" % World.terminals.size())
	var t: Vector2i = terminal_of_chapter(0)
	ok("есть терминал базы (глава 1)", t.x >= 0, str(t))
	if t.x < 0:
		finish()
		return
	if not await stand_at_terminal(t):
		finish()
		return

	Game.notification.connect(_on_hint)
	var done_before: int = Game.tasks_done
	var bp_before: int = Game.blueprints.size()
	hold(KEY_E)
	var done: bool = await wait_until(func() -> bool: return Game.tasks_done > done_before, 4.0)
	release(KEY_E)
	Game.notification.disconnect(_on_hint)
	var no_power: int = 0
	for h in _hints:
		if String(h).contains("нет питания"):
			no_power += 1
	ok("подсказки «нет питания» нет", no_power == 0, str(_hints))
	ok("задание засчитано без генератора", done and Game.tasks_done == done_before + 1,
			"%d → %d" % [done_before, Game.tasks_done])
	ok("чертёж выдан", Game.blueprints.size() == bp_before + 1, str(Game.blueprints))
	ok("глава прочитана", Tech.is_chapter_read(0))
	ok("терминал отработал", not World.terminals.has(t))
	await _on_sheets()
	finish()


func _on_sheets() -> void:
	var paper: LetterMarks.Paper = null
	for n in get_tree().current_scene.get_children():
		if n is LetterMarks:
			paper = n.paper
	var wrong: Array = []
	for i in Lore.chapter_count():
		var lines: PackedStringArray = []
		for sheet in LetterMarks.chapter_sheets(i):
			lines.append(String(sheet[1]))
			if lines[-1].length() > SevenLetters.MAX_LEN and HUD.sentences(lines[-1]).size() > 1:
				wrong.append("%d: «%s»" % [i + 1, lines[-1]])
		if " ".join(lines) != Lore.chapter(i) or lines.size() > 5:
			wrong.append("%d: листков %d" % [i + 1, lines.size()])
	ok("каждая глава ложится на листки целиком и по порядку, предложения не рвутся", wrong.is_empty(), " | ".join(PackedStringArray(wrong)))
	var sheets: Array = LetterMarks.chapter_sheets(0)
	ok("глава раскрылась прямо над терминалом", paper != null and paper.visible and paper.title == String(sheets[0][0])
			and paper.title.begins_with("Глава 1. ")
			and paper.text == HUD.device_words(String(sheets[0][1])), "" if paper == null else "%s: %s" % [paper.title, paper.text])
	if paper == null or sheets.size() < 3:
		return
	paper.left = 0.01
	await wait(0.2)
	ok("дочитал — следующий листок, уже без заголовка", paper.visible and paper.title == ""
			and paper.text == HUD.device_words(String(sheets[1][1])), paper.text)
	stand_at_cell(World.world_to_cell(player.global_position) + Vector2i(40, 0))
	ok("ушёл — листка нет, остальное ждёт в журнале", await wait_until(func() -> bool: return not paper.visible, 3.0))
	stand_at_cell(World.beacon_cell)
	paper.close()
	Tech.read_chapter(1)
	await wait(0.2)
	ok("главу прочли без терминала рядом — хватит строки в ленте", not paper.visible and note_has("глава «Звоночки»"), paper.title)


func _on_hint(text: String, _color: Color) -> void:
	_hints.append(text)


## Терминал, который выдаёт главу i; (-1, -1) — нет такого.
func terminal_of_chapter(i: int) -> Vector2i:
	for t in World.terminals:
		if int(World.terminal_chapters.get(t, -1)) == i:
			return t
	return Vector2i(-1, -1)


## Встать у терминала (радиус E — 42 px от клетки терминала).
func stand_at_terminal(t: Vector2i) -> bool:
	var spot: Vector2 = World.cell_to_world(t)
	var placed: bool = place_near(spot, [Vector2(0, -24), Vector2(24, 0), Vector2(-24, 0),
			Vector2(24, -24), Vector2(-24, -24), Vector2(0, -40)])
	ok("герой встал рядом с терминалом", placed, str(t))
	if not placed:
		return false
	await wait(0.5)
	var d: float = player.global_position.distance_to(spot)
	ok("герой рядом с терминалом", d < 42.0, "%.1f px" % d)
	return d < 42.0
