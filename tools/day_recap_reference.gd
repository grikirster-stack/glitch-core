extends SceneTree
## Счёт смены и строки карточки до сокращения под высоту экрана.
## python3 -B tools/engine_check.py day_recap

const OUTPUT := "res://engine/target/day_recap.bin"


## Шаг проекта уже известен. Остальное заполняет настоящая карточка HUD.
class Tracker:
	var player = null
	var card_text: String
	var card_have: int
	var card_need: int

	func _compute_tracker() -> void:
		pass


var _game: Node
var _world: Node
var _farm: GDScript
var _card: Control
var _hud := Tracker.new()
var _steps: Array = []
var _heard := ""


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	TranslationServer.set_locale("ru")
	_game = root.get_node("Game")
	_world = root.get_node("World")
	_farm = load("res://scripts/world/farm.gd")
	_card = root.get_node("UI").hud.day_recap
	_game.scenario_mode = true
	_game.shift_in_scenario = true
	_game.connect("notification", _hear)

	# Накопительные: выкопано, руда, сделано, тени, открыто. За смену: поставлено, рыбки.
	_step("reset", 0, [0, 0, 0, 0, 0, 0, 0])
	_step("dawn", 1, [0, 0, 0, 0, 0, 0, 0])
	_step("dawn", 2, [0, 0, 0, 0, 0, 0, 3], 3, 0, ["Собери брёвна", 0, 4])
	_step("dawn", 3, [0, 0, 0, 0, 0, 0, 2], 5, -2, ["", 2, 5])
	_step("dawn", 4, [0, 0, 0, 0, 0, 0, 8], 3, 7, ["Найди лагерь", 0, 1])
	_step("dawn", 5, [7, 2, 1, 1, 43, 9, 15], 3, 18, ["Поставь фонари", 2, 4])
	_step("dawn", 6, [7, 2, 1, 1, 43, 0, 3], 3, 0, ["Поставь фонари", 4, 4])
	# Уменьшение счётчиков, затем рост уже от меньших значений.
	_step("dawn", 7, [1, 0, 0, 0, 8, 1, 1], 3, -9, ["Собери камень", 6, 3])
	_step("dawn", 8, [2, 1, 2, 1, 10, 0, 0], 0, 6, ["Зажги ядро", 0, 0])
	# При загрузке незаконченная смена забывается. В мастерской и главе отчёта нет.
	_step("reset", 30, [100, 19, 40, 20, 2000, 7, 50])
	_step("dawn", 31, [100, 19, 40, 20, 2000, 0, 0], 3)
	_step("dawn", 32, [101, 19, 41, 20, 2100, 3, 4], 0, 0, ["", 0, 0], "creative")
	_step("dawn", 33, [105, 21, 41, 24, 2150, 1, 6], 3, 0, ["", 0, 0], "mission")
	_step("dawn", 34, [105, 21, 41, 24, 2150, 0, 0])
	_step("dawn", 35, [105, 21, 41, 24, 2151, 0, 0], 0, 0, ["Вернись домой", 0, 1])

	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT.get_base_dir()))
	var file := FileAccess.open(OUTPUT, FileAccess.WRITE)
	if file == null:
		printerr("Не удалось создать ", OUTPUT)
		quit(1)
		return
	file.store_buffer(var_to_bytes(_steps))
	var ok := file.get_error() == OK
	file.close()
	print("Итоги смены — %d шагов" % _steps.size())
	quit(0 if ok else 1)


func _hear(text: String, _color: Color) -> void:
	_heard = text


func _step(op: String, day: int, values: Array, bonus: int = 0, net: int = 0,
		goal: Array = ["", 0, 0], mode: String = "") -> void:
	_game.day_number = day + 1
	_game.creative = mode == "creative"
	_game.mission = _hud if mode == "mission" else null
	_game.stats_mined = values[0]
	_game.stats_ore = values[1]
	_game.stats_crafted = values[2]
	_game.stats_kills = values[3]
	_world.explore_cells = values[4]
	_game.day_placed = values[5]
	_game.shift_fish = values[6]
	var marks: Dictionary = _game._shift_marks()
	marks["fish"] = _game.shift_fish
	var counts: Dictionary = _game.shift_counts()
	_heard = ""
	var line := ""
	if op == "reset":
		_game.shift_reset()
	else:
		line = _game.shift_summary(bonus)
	assert(line == _heard)
	var report: Dictionary = _game.day_report
	var step := {"op": op, "day": day, "marks": marks, "bonus": bonus,
			"creative": _game.creative, "mission": _game.in_mission(), "net": net,
			"text": goal[0], "have": goal[1], "need": goal[2], "counts": counts,
			"line": line, "report": report, "after": _game.shift_counts(),
			"title": "", "reward": "", "facts": "", "goal": ""}
	if not report.is_empty():
		# В одиночной игре даже без узла героя книга принадлежит игроку 0.
		var ledger: Dictionary = _farm.ledger(0, _game.day_number)
		ledger["was"][_farm.LED_STALL] = maxi(net, 0)
		ledger["was"][_farm.LED_PAY] = maxi(-net, 0)
		_hud.card_text = goal[0]
		_hud.card_have = goal[1]
		_hud.card_need = goal[2]
		_card._report = report
		_card._fill(_hud)
		step.title = _card.title.text
		step.reward = _card.reward.text if _card.reward.visible else ""
		step.facts = _card.facts.text if _card.facts.visible else ""
		step.goal = _card.goal.text if _card.goal.visible else ""
	_steps.append(step)
