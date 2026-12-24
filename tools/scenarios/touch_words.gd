extends ScenarioBase
## Телефон: слова клавиатуры и мыши в ленте и на плашке (плейтест новичка, декабрь 2026:
## срубил первое дерево — «Посади семечко (ПКМ)»; у лианы — «W / S — лезть»). Сообщение
## собирает тот, кто считает мир (в сети — хост), а читает игрок со своего устройства, поэтому
## лента и плашка меняют слова при показе.
##  * срубил дерево, как в игре (Game.chop_plant): в ленте телефона «тапни по траве» и нет
##    «ПКМ»; на компьютере строка прежняя;
##  * остальные сообщения с клавишами — пирог, трамплин, гондола, элитры, канат — в ленте
##    телефона без «ПКМ», «пробел», «W —» и «S —»;
##  * плашка телефона: лесенка в домике, лиана, вода, канат без гондолы — про джойстик и тап;
##  * таблицы замен сами не оставляют слов клавиатуры;
##  * клавиши в скобках и репликах — «(J)», «(F9 — загрузить)», «клавишей X», «наведи на
##    воду», «(пауза → «Навыки котика»)» — на телефоне названы кнопками («меню»); на
##    компьютере строки прежние;
##  * обучение «1/4 … 4/4» и короткая подсказка этапа на телефоне не называют клавишу I
##    (раньше «Крафт: I — „Горелка“»), на компьютере — Tab, как карточка начала игры;
##  * подсказки главы «Первый полёт» (их собирает хост, читают с любого устройства), реплика
##    кузнеца облачком, шаги тетради схем и строки навыков — без клавиш и мыши;
##  * шаги «как пользоваться» в карточках журнала (улитка, мячик) на телефоне — без клавиш, на
##    компьютере — прежние.

## Сообщения ленты, в которых игра называет клавиши и мышь (как они написаны в коде).
const FEED: Array = [
	"Пирог готов! Вишнёвый, с хрустящей корочкой. Ешь (ПКМ) или неси на праздник.",
	"Трамплин! Пробел в воздухе — раскрыть элитры",
	"Ты в гондоле! Едет до конца каната и стоит у площадок по пути. E — выйти на остановке, пробел — выпрыгнуть",
	"Гондола едет — выйти можно на опоре. Пробел — выпрыгнуть",
	"Элитры! В прыжке нажми пробел ещё раз — полетишь. W — вверх, S — пике",
	"Канат натянут: 24 клетки. Теперь гондола — ПКМ ею у опоры",
	"Ты улитка! Ползи в стену — поползёшь по ней и по потолку. S — отцепиться. Полминуты.",
	"На этом канате нет гондолы — повесь её: ПКМ гондолой у опоры",
]
## Строки с клавишами в скобках и в репликах: [как написано в коде, что должно быть на телефоне].
const KEYED: Array = [
	["Забег сохранён (F9 — загрузить).", "Забег сохранён."],
	["Журнал: глава «Потеря связи» (J)", "кнопка «журнал»"],
	["Шкатулка: внутри записка для дневника (J).", "кнопка «журнал»"],
	["Гондолу вешают у опоры с канатом: наведи на опору", "тапни по опоре"],
	["Ведром черпают воду: наведи на воду.", "тапни по воде"],
	["Резина — батут! Держи прыжок — выше, S — сесть", "джойстик вниз — сесть"],
	["Ячейка заперта: рюкзак шире с навыком «Большой рюкзак» (пауза → «Навыки котика»).", "(«рюкзак» → «Навыки котика»)"],
]
const DESKTOP: Array = ["ПКМ", "ЛКМ", "пробел", "Пробел", "W —", "S —", "W / S", "A / D", "F9", "(J", "(I)", "(Q)",
		"(Tab)", "Tab —", "I —", "Крафт I", "клавиш", "аведи", "Щёлк", " щёлк", "кнопкой мыши", "держи W", "Shift",
		"импульс Q", "ауза →"]


func run() -> void:
	player.invuln = 1.0e9
	var hud: HUD = UI.hud
	ok("HUD на месте", hud != null)
	if hud == null:
		finish()
		return
	var was: bool = UI.touch_on
	_chop(hud)
	UI.touch_on = true
	var left: Array = []
	for line in FEED:
		hud.clear_notes()
		Game.notify(String(line))
		var shown: String = _last_note(hud)
		if _desktop_in(shown) != "" or shown == String(line):
			left.append("«%s» → «%s»" % [line, shown])
	ok("телефон: в сообщениях ленты нет слов клавиатуры и мыши", left.is_empty(), "; ".join(left))
	var plates: Array = []
	for hint in ["W / S — лезть по лесенке", HUD.HINT_LIANA, HUD.HINT_SWIM, HUD.HINT_RIDE,
			Pylon.HINT_NO_CABIN]:
		var plate: String = hud._touch_hint(String(hint))
		if plate == "" or _desktop_in(plate) != "":
			plates.append("«%s» → «%s»" % [hint, plate])
	ok("телефон: плашка про лесенку, лиану, воду, горку и канат — про джойстик и тап", plates.is_empty(),
			"; ".join(plates))
	var tables: Array = []
	for pair in HUD.TOUCH_NOTE_WORDS + HUD.TOUCH_HINT_WORDS:
		if _desktop_in(String(pair[1])) != "" or _desktop_in(String(pair[0])) == "":
			tables.append(String(pair[0]))
	ok("таблицы замен: слева слова клавиатуры, справа их нет", tables.is_empty(), "; ".join(tables))
	_keyed(hud)
	_tutorial(hud)
	_campaign()
	_voices()
	UI.touch_on = was
	hud.clear_notes()
	finish()


## Клавиши в скобках и репликах: на телефоне — кнопки, на компьютере — как написано.
func _keyed(hud: HUD) -> void:
	var bad: Array = []
	for pair in KEYED:
		UI.touch_on = true
		hud.clear_notes()
		Game.notify(String(pair[0]))
		var phone: String = _last_note(hud)
		UI.touch_on = false
		hud.clear_notes()
		Game.notify(String(pair[0]))
		var desk: String = _last_note(hud)
		if _desktop_in(phone) != "" or not phone.contains(String(pair[1])) or desk != String(pair[0]):
			bad.append("«%s» → телефон «%s», компьютер «%s»" % [pair[0], phone, desk])
	UI.touch_on = true
	ok("клавиши в скобках и репликах: на телефоне — кнопки, на компьютере строка прежняя", bad.is_empty(), "; ".join(bad))
	ok("строки навыков клавиш не называют", _desktop_in(Skills.effect_text(Skills.PULSE, 1)) == ""
			and _desktop_in(Skills.step_text(Skills.PULSE, 0)) == "", Skills.effect_text(Skills.PULSE, 1))


## Обучение «1/4 … 4/4» и короткая подсказка этапа: на телефоне — без клавиш.
func _tutorial(hud: HUD) -> void:
	var phone: Array = []
	var desk: Array = []
	for step in [HUD.Tut.DIG, HUD.Tut.CRAFT, HUD.Tut.PLACE, HUD.Tut.TERMINAL]:
		for touch in [true, false]:
			UI.touch_on = touch
			(phone if touch else desk).append(hud.tutorial_line(int(step), 2, 1))
	UI.touch_on = true
	var left: Array = []
	for line in phone:
		if _desktop_in(String(line)) != "":
			left.append(String(line))
	ok("обучение на телефоне: четыре шага, клавиш и мыши в них нет", phone.size() == 4 and left.is_empty(),
			"шагов %d; %s" % [phone.size(), "; ".join(left)])
	ok("шаг «Крафт»: на телефоне — «рюкзак», на компьютере — Tab", phone.size() == 4 and desk.size() == 4
			and String(phone[1]).contains("«рюкзак»") and String(desk[1]).contains("Tab")
			and not String(desk[1]).contains("I —"), "телефон «%s», компьютер «%s»" % [
			phone[1] if phone.size() > 1 else "", desk[1] if desk.size() > 1 else ""])
	ok("обучение обращается на «ты»: «держи», а не «держите»", not String(phone[3]).contains("держите")
			and not String(desk[3]).contains("держите") and String(desk[3]).contains("держи [E]"), String(desk[3]))
	var stages: Array = []
	var stage0: int = Game.objective_stage
	var relay0: bool = Game.relay_active
	Game.relay_active = false
	for st in range(1, Game.OBJECTIVE_STAGES + 1):
		Game.objective_stage = st
		var line: String = hud._touch_stage_help()
		if line == "" or _desktop_in(line) != "" or not hud._touch_has_action(line):
			stages.append("%d: «%s»" % [st, line])
	Game.objective_stage = stage0
	Game.relay_active = relay0
	ok("короткая подсказка этапа на телефоне: с действием и без клавиш", stages.is_empty(), "; ".join(stages))


## Подсказки главы собирает хост, а читают их с любого устройства: показ переводит сам.
func _campaign() -> void:
	var flight: Script = load("res://scripts/campaign/first_flight.gd")
	var book: Script = load("res://scripts/campaign/flight_script.gd")
	var lines: Array = (flight.get_script_constant_map()["INSTRUCTION"] as Dictionary).values()
	for route in (book.get_script_constant_map()["ROUTES"] as Dictionary).values():
		lines.append_array(route)
	lines.append("Тень рядом! Щёлкай по ней — бей лапой. Импульс (Q) её оглушит.")
	lines.append("Щёлкни по зеркалу правой кнопкой мыши — оно повернётся. Красный луч должен дойти до лампы.")
	var keyed: int = 0
	var left: Array = []
	for line in lines:
		if _desktop_in(String(line)) != "":
			keyed += 1
		var shown: String = HUD.device_words(String(line))
		if _desktop_in(shown) != "":
			left.append("«%s»" % shown)
	ok("«Первый полёт» на телефоне: в подсказках главы нет клавиш и мыши", keyed >= 4 and left.is_empty(),
			"строк %d, с клавишами %d; %s" % [lines.size(), keyed, "; ".join(left)])
	UI.touch_on = false
	ok("на компьютере подсказка главы прежняя", HUD.device_words("Лезь по лиане у фонтана: держи W.")
			== "Лезь по лиане у фонтана: держи W.")
	UI.touch_on = true


## Реплика облачком, шаги тетради схем.
func _voices() -> void:
	var cat: VillageCat = VillageCat.new()
	var said: Array = []
	for tip in HouseInterior.SMITH_TIPS:
		cat.say(String(tip))
		if _desktop_in(cat.say_text) != "":
			said.append(cat.say_text)
	cat.say(Game.LOCK_QUEST_OFFER)
	if _desktop_in(cat.say_text) != "" or not cat.say_text.contains("«журнал» → «Тетрадь схем»"):
		said.append(cat.say_text)
	cat.free()
	ok("облачко жителя на телефоне: «кнопкой „забрать“», «журнал → Тетрадь схем»", said.is_empty(), "; ".join(said))
	var steps: Array = []
	var keyed: int = 0
	for page in SchemeBook.PAGES:
		for st in (page as Dictionary).get("steps", []):
			if _desktop_in(String(st)) != "":
				keyed += 1
			if _desktop_in(HUD.device_words(String(st))) != "":
				steps.append(String(st))
	ok("тетрадь схем на телефоне: в шагах нет «ПКМ»", keyed >= 4 and steps.is_empty(),
			"шагов с мышью %d; %s" % [keyed, "; ".join(steps)])
	_journal_steps()


## Шаги «как пользоваться» в карточках «Находок»: на телефоне — без клавиш (улитка: «S —
## отцепиться», мячик: «держи пробел — выше, S — катится»), на компьютере — как написано.
func _journal_steps() -> void:
	var keyed: Array = []
	var left: Array = []
	for id in ItemNotes.HOWTO:
		for step in ItemNotes.howto(int(id)):
			if _desktop_in(String(step)) != "":
				keyed.append(int(id))
			if _desktop_in(HUD.device_words(String(step))) != "":
				left.append(String(step))
	ok("шаги «как пользоваться» на телефоне — без клавиш", keyed.has(IDs.I.MUSHROOM_POTION)
			and keyed.has(IDs.I.CITY_POTION) and left.is_empty(), "; ".join(left))
	var card: Array = []
	for id in [IDs.I.MUSHROOM_POTION, IDs.I.CITY_POTION]:
		var seen: bool = player.inv.has_seen(int(id))
		player.inv.mark_seen(int(id))
		for row in UI.journal.find_lines(int(id)):
			if _desktop_in(String(row[0])) != "":
				card.append(String(row[0]))
		if not seen:
			player.inv.seen_items.erase(int(id))
	UI.touch_on = false
	var desk_ok: bool = HUD.device_words("Ползи в стену. S — отцепиться") == "Ползи в стену. S — отцепиться"
	UI.touch_on = true
	ok("карточки улитки и мячика в журнале на телефоне — без клавиш; на компьютере шаги прежние",
			card.is_empty() and desk_ok, "; ".join(card))


## Срубить настоящее дерево и прочитать, что сказала лента — на компьютере и на телефоне.
func _chop(hud: HUD) -> void:
	var lines: Array = []
	for touch in [false, true]:
		var index: int = -1
		for i in World.plants.size():
			var p = World.plants[i]
			if is_instance_valid(p) and (p as Plant).grown() and not (p as Plant).no_chop \
					and int(Plant.info((p as Plant).kind)["logs"]) > 0:
				index = i
				break
		if index < 0:
			ok("в мире есть дерево, чтобы срубить", false)
			return
		UI.touch_on = touch
		hud.clear_notes()
		Game.notify(Game.chop_plant(player, index))
		lines.append(_last_note(hud))
	ok("срубил дерево на компьютере: «Посади семечко (ПКМ)»", String(lines[0]).contains("Срублено")
			and String(lines[0]).contains("(ПКМ)"), String(lines[0]))
	ok("срубил дерево на телефоне: «тапни по траве», без «ПКМ»", String(lines[1]).contains("Срублено")
			and String(lines[1]).contains("тапни по траве") and _desktop_in(String(lines[1])) == "", String(lines[1]))


func _last_note(hud: HUD) -> String:
	return String(hud.notes[hud.notes.size() - 1]["text"]) if not hud.notes.is_empty() else ""


## Первое слово клавиатуры или мыши в строке ("" — нет).
func _desktop_in(line: String) -> String:
	for word in DESKTOP:
		if line.contains(String(word)):
			return String(word)
	return ""
