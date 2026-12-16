extends ScenarioBase
## Язык игры, этап Л2р (docs/adr/0013-localization.md): цели сигнала, ядро, рассвет и сосед
## по миру — по-английски.
##  * строка цели («GOAL 1/6: PLACE A BURNER») и все названия этапов;
##  * ядро по E: сколько дуг горит, какая следующая и как её зажечь — каждой дуги; строка
##    упакована (Tr.pack), её переводит тот, кому её скажут;
##  * рассвет («Day 3. …»), часы мастерской, подсказка, где искать Мурград;
##  * табличка соседа без устава: подсказка, строка по E, «не забрать», чем он занят;
##  * по-русски строки прежние, снова по-русски — те же.

const EN: String = "en"


func run() -> void:
	player.invuln = 1.0e9
	var ru: Array = _texts()
	Tr.set_language(EN, false)
	var en: Array = _texts()
	Tr.set_language(Tr.SOURCE, false)
	var back: Array = _texts()
	ok("по-русски строки прежние: «%s», «%s»" % [_first(ru, "goal"), _first(ru, "dawn")],
			_first(ru, "goal") == "ЦЕЛЬ 1/6: ПОСТАВЬ ГОРЕЛКУ" and _first(ru, "dawn").begins_with("Смена 3. "))
	var bad: PackedStringArray = PackedStringArray()
	for t in en:
		if has_cyrillic(String(t[1])):
			bad.append("%s: «%s»" % [t[0], t[1]])
	ok("цели, ядро, рассвет и сосед по-английски: строк %d, без кириллицы" % en.size(), bad.is_empty() and en.size() >= 18,
			" | ".join(bad.slice(0, 6)))
	ok("строка цели и этапы: «%s»" % _first(en, "goal"), _first(en, "goal") == "GOAL 1/6: PLACE A BURNER"
			and _all(en, "stage") == PackedStringArray(["PLACE A BURNER", "MINE ORE", "SURVIVE THE NIGHT", "LIGHT THE ARCS",
				"LAUNCH THE CORE", "HOLD THE SIGNAL"]), " | ".join(_all(en, "stage")))
	var arcs: PackedStringArray = _all(en, "arc")
	ok("ядро по E: «%s»" % (arcs[0] if not arcs.is_empty() else ""), arcs.size() == 6
			and arcs[0] == "Arcs: 0 of 6. Next — red: place a burner nearby, load coal and aim the beam at the core. A lit arc never goes out."
			and arcs[2].contains("a mixer") and arcs[2].ends_with("A terminal will give you the mixer blueprint: hold E at it."),
			" | ".join(arcs))
	ok("рассвет и часы мастерской: «%s», «%s»" % [_first(en, "dawn"), _first(en, "clock")], _first(en, "dawn").begins_with("Day 3. ")
			and _first(en, "clock") == "Time: morning, the clock is stopped.")
	ok("табличка без соседа: «%s»" % _first(en, "sign"), _first(en, "sign") == "Sign: nobody lives here yet"
			and _first(en, "denied") == "You can't take this sign" and _first(en, "now") == "keeping things in order")
	ok("снова по-русски — те же строки", back == ru, "%d → %d строк" % [ru.size(), back.size()])
	finish()


## Строки целей, ядра, рассвета и таблички соседа: [что, текст]; упакованные — так, как их покажут.
func _texts() -> Array:
	var out: Array = []
	var stage0: int = Game.objective_stage
	var arcs0: int = Game.core_arcs
	var bp0: PackedStringArray = Game.blueprints.duplicate()
	Game.objective_stage = 1
	out.append(["goal", Game.objective_text()])
	for s in range(1, Game.OBJECTIVE_STAGES + 1):
		out.append(["stage", tr(String(Game.OBJECTIVE_TITLES[s]))])
	# Дуги по порядку: следующая — каждая из шести; смесителя ещё нет — совет про терминал.
	var mixer: int = Game.blueprints.find("MIXER")
	if mixer >= 0:
		Game.blueprints.remove_at(mixer)
	Game.core_arcs = 0
	for i in 6:
		out.append(["arc", Tr.shown(Game.core_arc_help())])
		var nxt: int = Game.core_next_arc()
		if nxt < 0:
			break
		Game.core_arcs |= 1 << nxt
	Game.core_arcs = arcs0
	Game.blueprints = bp0
	Game.objective_stage = stage0
	out.append(["dawn", Tr.shown(Game.dawn_line(3))])
	# Часы мастерской: из «идёт само» в «утро» и обратно.
	var creative0: bool = Game.creative
	var clock0: int = Game.clock_mode
	var t0: float = Game.time_of_day
	Game.creative = true
	Game.set_clock(Creative.CLOCK_RUN)
	out.append(["clock", Tr.shown(Game.cycle_clock())])
	Game.set_clock(clock0)
	Game.creative = creative0
	Game.time_of_day = t0
	var hint: String = Tr.shown(Game.village_hint_text(World.spawn_point + Vector2(-4000.0, 0.0)))
	if hint != "":
		out.append(["village", hint])
	var post: KeeperPost = KeeperPost.new()
	out.append(["sign", post.logic_hint()])
	out.append(["sign_e", post.status_line()])
	out.append(["denied", post.pickup_denied()])
	out.append(["now", post.now_line()])
	post.free()
	return out


func _first(texts: Array, kind: String) -> String:
	for t in texts:
		if String(t[0]) == kind:
			return String(t[1])
	return ""


func _all(texts: Array, kind: String) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	for t in texts:
		if String(t[0]) == kind:
			out.append(String(t[1]))
	return out
