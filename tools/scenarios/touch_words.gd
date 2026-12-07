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
##  * таблицы замен сами не оставляют слов клавиатуры.

## Сообщения ленты, в которых игра называет клавиши и мышь (как они написаны в коде).
const FEED: Array = [
	"Пирог готов! Вишнёвый, с хрустящей корочкой. Ешь (ПКМ) или неси на праздник.",
	"Трамплин! Пробел в воздухе — раскрыть элитры",
	"Ты в гондоле! Едет до конца каната и стоит у площадок по пути. E — выйти на остановке, пробел — выпрыгнуть",
	"Гондола едет — выйти можно на опоре. Пробел — выпрыгнуть",
	"Элитры! В прыжке нажми пробел ещё раз — полетишь. W — вверх, S — пике",
	"Канат натянут: 24 клетки. Теперь гондола — ПКМ ею у опоры",
	"На этом канате нет гондолы — повесь её: ПКМ гондолой у опоры",
]
const DESKTOP: Array = ["ПКМ", "ЛКМ", "пробел", "Пробел", "W —", "S —", "W / S", "A / D"]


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
			"Канат готов: повесь гондолу — ПКМ ею у опоры"]:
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
	UI.touch_on = was
	hud.clear_notes()
	finish()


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
