extends ScenarioBase
## Одна цель (#781): пока карточку «Сейчас» ведёт котолёт, игра не зовёт вторым голосом к сигналу.
##  * новый мир (стартовые чертежи, как в настоящей игре): горелка, руда, ночь и шесть дуг двигают
##    этап сигнала 1 → 5 молча — «Цель N/6» в ленте нет, карточка всё время про котолёт; дуги при
##    этом объявлены («Пурпурная дуга зажглась (6/6)»);
##  * ядро запустил сам игрок — «Цель 6/6» в ленте, карточка «Держись у ядра»;
##  * котолёту некуда лететь (все края облетели, склада нет) — ведёт сигнал, лента говорит;
##  * старый мир без стартовых чертежей — «Цель 2/6» и карточка «Накопай руды», как раньше; с
##    доской склада и в нём ведёт котолёт, этап наступает молча;
##  * клиент сети берёт этап из пакета хоста (Game.net_apply_global) — правило то же;
##  * телефон, пять экранов: под карточкой котолёта плашка — его строка, её начало или слова
##    карточки, а не подсказка этапа сигнала («Держи [E] у ядра» под «Защищай котолёт!»).

## Чертежи стартового набора (main.gd, _grant_starter_blueprints): сценарию их не выдают.
const STARTER: Array = ["COLLECTOR", "SPORE_BED"]
const ARCS: Array = [Beams.R, Beams.G, Beams.B, Beams.Y, Beams.C, Beams.M]
## Экраны телефона, как в phone_plate: холст, масштаб интерфейса, во сколько раз крупнее кнопки.
const SCREENS: Array = [[Vector2(1280, 720), 1.0, 1.0, "лёжа 16:9"], [Vector2(1600, 720), 1.0, 1.1, "лёжа 20:9"],
		[Vector2(1600, 720), 1.0, 1.3, "лёжа 20:9, маленький телефон"],
		[Vector2(1280, 720), 1.0, 1.3, "лёжа 16:9, маленький телефон"], [Vector2(1280, 2844), 2.5, 1.0, "стоя"]]
## Шаги котолёта с длинной строкой: [слова карточки, строка под ней] (Voyage.card).
const VOYAGE_STEPS: Array = [
	["Поставь ядро у котолёта", "Радужное ядро — не дальше 16 клеток · крепость 30 — Деревянный форт"],
	["Защищай котолёт!", "заправка 35% — пауза! · крепость 150 — Хрустальная цитадель"],
	["Зажги зелёную дугу", "луч горелки с медной рудой · потом последняя ночь"],
	["Зажги дуги — заправка", "дуг 3/6 · потом последняя ночь · крепость 80 — Каменный замок"],
	["Поверни горелку к ядру", "Щёлкай по горелке правой кнопкой мыши, пока луч не попадёт в ядро"],
	["Положи медную руду в горелку", "Зелёная дуга: возьми топливо в лапу и нажми E у горелки"],
	["Рейса пока нет", "мир «Грибной лес» сейчас закрыт · выбери другой на доске склада"],
	["Неси груз на склад", "Открой доску · Медный слиток ×12, Железная руда ×8"],
	["Собери груз · Железная руда", "Жилы — с глубины 37, ты на 12 · собрано 6/7"],
	["Накопай кристалл в глубине", "Синяя дуга: жилы — с глубины 74, ты на 12"],
]

var hud: HUD = null
var _lines: Array = []
var _burner: Vector2i = Vector2i.ZERO
var _core: Vector2i = Vector2i.ZERO
var _board: Vector2i = Vector2i.ZERO


func run() -> void:
	hud = UI.hud
	if hud == null or Game.voyage == null:
		ok("есть HUD и котолёт", false)
		finish()
		return
	player.invuln = 1.0e9
	Game.help_hidden = true
	Game.time_of_day = 0.3
	var base: int = stand_in_corridor(2)
	_burner = Vector2i(World.beacon_cell.x + 5, base - 1)
	_core = Vector2i(World.beacon_cell.x + 9, base - 1)
	_board = Vector2i(World.beacon_cell.x + 13, base - 1)
	Game.notification.connect(_on_note)
	await wait(0.3)
	_new_world()
	_nowhere_to_fly()
	_old_world()
	_client()
	_phone()
	Game.notification.disconnect(_on_note)
	Game.relay_active = false
	Game.relay_timer = 0.0
	player.invuln = 0.0
	finish()


func _on_note(text: String, _color: Color) -> void:
	_lines.append(text)


func _said(part: String) -> bool:
	for line in _lines:
		if String(line).contains(part):
			return true
	return false


func _heard() -> String:
	return " | ".join(PackedStringArray(_lines)) if not _lines.is_empty() else "лента молчит"


func _card() -> String:
	hud._compute_tracker()
	return "«%s» · %s" % [hud.card_text, "котолёт" if hud._voyage_card_active else "сигнал"]


## Этап 1: руды нет, ночь не прожита, удержание снято. Горелка стоит — пересчёт даст этап 2,
## с рудой — этап 3.
func _rewind() -> void:
	Game.relay_active = false
	Game.relay_timer = 0.0
	Game.stats_ore = 0
	Game.nights_survived = 0
	Game.set_objective_stage(1)
	_lines.clear()


# ------------------------------------------------------------------ НОВЫЙ МИР

func _new_world() -> void:
	for name in STARTER:
		if not Game.blueprints.has(name):
			Game.blueprints.append(name)
	_lines.clear()
	ok("новый мир: карточку ведёт котолёт", _card().ends_with("котолёт") and Game.voyage_card_always()
			and not Game.signal_leads(), _card())
	var title: String = hud.card_text
	var burner: Burner = put_burner(_burner, IDs.I.COAL, 0)
	Game.update_objective()
	var s2: bool = burner != null and Game.objective_stage == 2
	Game.stats_ore = Balance.FREE_ORE_NEED
	Game.update_objective()
	var s3: bool = Game.objective_stage == 3
	Game.nights_survived = maxi(Game.nights_survived, Balance.FREE_NIGHTS_NEED)
	Game.update_objective()
	var s4: bool = Game.objective_stage == 4
	ok("горелка, руда и ночь двигают этап сигнала 1 → 4, как раньше", s2 and s3 and s4, "этап %d" % Game.objective_stage)
	ok("лента при этом молчит: «Цель 2/6», «3/6» и «4/6» не объявлены", not _said("Цель "), _heard())
	Game.core_arcs = 0
	var core: MachineBase = put_machine("RainbowCore", _core, 0)
	for color in ARCS:
		Game.core_feed(int(color))
	ok("шесть дуг — этап 5: дуги объявлены, а «Цель 5/6: удерживай E у ядра» — нет", core != null
			and Game.objective_stage == 5 and _said("зажглась (6/6)") and not _said("Цель ") and not _said("удерживай"),
			_heard())
	ok("карточка всё это время про котолёт — та же, что на старте", _card().ends_with("котолёт")
			and hud.card_text == title and not Game.signal_leads(), _card())
	_lines.clear()
	ok("ядро запустил сам игрок — «Цель 6/6» в ленте", Game.core_launch() and Game.objective_stage == 6
			and _said("Цель 6/6"), _heard())
	ok("и карточка про сигнал: «Держись у ядра»", Game.signal_leads() and _card() == "«Держись у ядра» · сигнал", _card())


# ------------------------------------------------------------------ КОТОЛЁТУ НЕКУДА ЛЕТЕТЬ

func _nowhere_to_fly() -> void:
	var visited0: PackedStringArray = Game.voyage.visited
	Game.voyage.visited = PackedStringArray(Biomes.ORDER)
	_rewind()
	Game.update_objective()
	ok("все края облетели, склада нет — ведёт сигнал: «Цель 2/6» в ленте, карточка «Накопай руды»", Game.signal_leads()
			and Game.objective_stage == 2 and _said("Цель 2/6") and _card() == "«Накопай руды» · сигнал",
			"%s; %s" % [_heard(), _card()])
	Game.voyage.visited = visited0


# ------------------------------------------------------------------ СТАРЫЙ МИР

func _old_world() -> void:
	Game.blueprints = PackedStringArray()
	_rewind()
	Game.update_objective()
	ok("старый мир без стартовых чертежей: «Цель 2/6» и карточка «Накопай руды», как раньше", Game.signal_leads()
			and not Game.voyage_card_always() and Game.objective_stage == 2 and _said("Цель 2/6")
			and _card() == "«Накопай руды» · сигнал", "%s; %s" % [_heard(), _card()])
	var board: MachineBase = put_machine("Storage", _board, 0)
	Game.voyage._recount()
	_lines.clear()
	Game.stats_ore = Balance.FREE_ORE_NEED
	Game.update_objective()
	ok("с доской склада и в старом мире ведёт котолёт: этап 3 наступил молча", board != null
			and Game.voyage.board_cell == _board and Game.objective_stage == 3 and not _said("Цель ")
			and _card().ends_with("котолёт") and not Game.signal_leads(), "%s; %s" % [_heard(), _card()])
	remove_machine(_board)
	Game.voyage._recount()


# ------------------------------------------------------------------ КЛИЕНТ СЕТИ

## Этап клиенту приходит в пакете хоста: Game.net_apply_global зовёт тот же _enter_stage.
func _client() -> void:
	for name in STARTER:
		Game.blueprints.append(name)
	_rewind()
	var packet: Dictionary = Game.net_global()
	packet["stage"] = 3
	Game.net_apply_global(packet)
	ok("клиент, новый мир: этап от хоста вырос — лента молчит, карточка про котолёт", Game.objective_stage == 3
			and not _said("Цель ") and _card().ends_with("котолёт"), "%s; %s" % [_heard(), _card()])
	Game.blueprints = PackedStringArray()
	_rewind()
	packet = Game.net_global()
	packet["stage"] = 3
	Game.net_apply_global(packet)
	ok("клиент, старый мир: «Цель 3/6» от хоста объявлена", Game.objective_stage == 3 and _said("Цель 3/6")
			and _card().ends_with("сигнал"), "%s; %s" % [_heard(), _card()])


# ------------------------------------------------------------------ ТЕЛЕФОН

func _phone() -> void:
	var tc: TouchControls = get_tree().get_first_node_in_group("touch_controls")
	if tc == null:
		ok("есть сенсорное управление", false)
		return
	var scale0: float = UI.ui_scale
	var k0: float = tc.force_k
	var touch0: bool = bool(tc.get("enabled"))
	tc.set_enabled(true)
	clear_input()
	Game.relay_active = false
	# Подсказки этапов сигнала — все шесть: ни одной из них под карточкой котолёта быть не должно.
	var signal_help: Array = []
	for st in range(1, Game.OBJECTIVE_STAGES + 1):
		Game.objective_stage = st
		signal_help.append(hud._touch_stage_help())
	var wrong: Array = []
	var cut: Dictionary = {}
	var seen: int = 0
	for st in [1, 3, 5]:
		Game.objective_stage = st
		for step in VOYAGE_STEPS:
			var card: String = String(step[0])
			var detail: String = String(step[1])
			for screen in SCREENS:
				var shown: String = _shown_on(tc, card, detail, screen[0], float(screen[1]), float(screen[2]))
				seen += 1
				if shown != detail:
					cut[String(screen[3])] = int(cut.get(String(screen[3]), 0)) + 1
				if signal_help.has(shown) or not _voyage_words(shown, card, detail):
					wrong.append("этап %d, %s, «%s»: «%s»" % [st, screen[3], card, shown])
	ok("телефон, пять экранов: под карточкой котолёта плашка — его строка, её начало или слова карточки (%d проб)" % seen,
			wrong.is_empty() and seen == 3 * VOYAGE_STEPS.size() * SCREENS.size(),
			" | ".join(PackedStringArray(wrong.slice(0, 4))))
	for screen in SCREENS:
		print("  ЗАМЕР %s: строка котолёта сокращена в %d пробах из %d" % [screen[3], int(cut.get(String(screen[3]), 0)),
				3 * VOYAGE_STEPS.size()])
	# Правило сжатия — по ширине щели, без раскладки экрана.
	var fs: int = hud._slot_font()
	var guard: String = "Защищай котолёт!"
	var fuel: String = "заправка 35% — пауза! · крепость 150 — Хрустальная цитадель"
	var fuel_head: String = "заправка 35% — пауза!"
	Game.objective_stage = 5
	_as_voyage(guard, fuel)
	var wide: String = hud._touch_plate_fit(fuel, fs, 2000.0)
	var mid: String = hud._touch_plate_fit(fuel, fs, hud._tw(fuel_head, fs) + 1.0)
	var narrow: String = hud._touch_plate_fit(fuel, fs, hud._tw(guard, fs) + 1.0)
	ok("строка котолёта: влезла — целиком; уже — без хвоста после « · »; ещё уже — слова карточки",
			wide == fuel and mid == fuel_head and narrow == guard, "«%s» | «%s» | «%s»" % [wide, mid, narrow])
	# Щель под плашку меряют до трёх раз, каждый раз уже: сокращённая строка сокращается дальше.
	var three: String = "дуг 3/6 · потом последняя ночь · крепость 80 — Каменный замок"
	_as_voyage("Зажги дуги — заправка", three)
	var two: String = hud._touch_plate_fit(three, fs, hud._tw("дуг 3/6 · потом последняя ночь", fs) + 1.0)
	var one: String = hud._touch_plate_fit(two, fs, hud._tw("дуг 3/6", fs) + 1.0)
	ok("три части через « · » уходят по одной: сначала крепость, потом «потом последняя ночь»",
			two == "дуг 3/6 · потом последняя ночь" and one == "дуг 3/6", "«%s» | «%s»" % [two, one])
	hud._voyage_card_active = false
	var other: String = hud._touch_plate_fit(fuel, fs, hud._tw(guard, fs) + 1.0)
	ok("ведёт сигнал — в узкой щели по-прежнему подсказка его этапа", other == String(signal_help[4])
			and other == "Держи [E] у ядра", "«%s»" % other)
	UI.ui_scale = scale0
	hud.size = get_viewport().get_visible_rect().size / scale0
	tc.force_k = k0
	tc._relayout()
	hud._lay_sig = -1
	tc.set_enabled(touch0)
	clear_input()
	hud._compute_tracker()


## HUD считает, что карточку ведёт котолёт с такими словами и строкой. Раскладку зовут в том
## же кадре: пересчёт карточки (раз в четверть секунды) вернул бы настоящие.
func _as_voyage(card: String, detail: String) -> void:
	hud._voyage_card_active = true
	hud.card_text = card
	hud.tracker_detail = detail
	hud.hint_text = ""


## Что нарисовано в плашке на экране canvas под карточкой котолёта card со строкой detail.
func _shown_on(tc: TouchControls, card: String, detail: String, canvas: Vector2, scale: float, k: float) -> String:
	UI.ui_scale = scale
	hud.size = canvas / scale
	tc.force_k = k
	tc._layout_team = tc._team_rows()
	tc._layout(canvas)
	_as_voyage(card, detail)
	hud._lay_sig = -1
	hud.layout_rect("hint")
	return String(hud._lay.get("hint_text", ""))


## Плашка говорит словами котолёта: вся строка, её начало до « · » или слова карточки.
func _voyage_words(shown: String, card: String, detail: String) -> bool:
	return shown != "" and (shown == detail or shown == card or detail.begins_with(shown + " · "))
