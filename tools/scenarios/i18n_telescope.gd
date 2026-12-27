extends ScenarioBase
## Язык игры, этап Л2е (docs/adr/0013-localization.md): телескоп, могилки и ночной налёт по-английски.
##  * телескоп: название и описание края, «мы здесь», «ещё не разглядеть», «уже были», груз для
##    котолёта, подсказки Звёздочки днём и ночью, падающая звезда, кнопка и строка клавиш, редкость
##    в лавках Города (#1323) — по-английски (причины «закрыт» и груз склада дают voyage.gd — это
##    часть Л1 про котолёт);
##  * надпись на могилке каждого вида места и каждой причины — по-английски, девятая жизнь тоже;
##  * строки налёта: откуда и к какой постройке, не дошёл, отбит, сломал участок или постройку;
##    сторона — русский ключ («востока»), показ переводит;
##  * снова по-русски — те же строки, что в начале.

const EN: String = "en"

var _bad: PackedStringArray = PackedStringArray()


func run() -> void:
	player.invuln = 1.0e9
	Game.time_of_day = 0.3
	await wait(0.3)
	var v = Game.voyage
	ok("у мира есть котолёт и телескоп", v != null and UI.telescope != null)
	if v == null or UI.telescope == null:
		finish()
		return
	v.reset_world()
	v.visited = PackedStringArray([Biomes.MEADOW])
	v.target = ""
	v._recount()
	var target: Vector2i = Game.raid_target
	Game.raid_target = Vector2i(-1, -1)
	var ru: Dictionary = _lines()
	ok("по-русски строки прежние: «%s», «%s»" % [ru.get("телескоп/мы здесь"), ru.get("налёт/откуда")],
			String(ru.get("телескоп/мы здесь", "")).begins_with("Мы здесь — луга")
			and String(ru.get("налёт/откуда", "")) == "Налёт с востока, цель — споровая грядка")
	Tr.set_language(EN, false)
	var en: Dictionary = _lines()
	_check(ru, en)
	_wish()
	Tr.set_language(Tr.SOURCE, false)
	var back: Dictionary = _lines()
	ok("снова по-русски — строки те же", back == ru, _diff(ru, back))
	Threat.raid_side = ""
	Threat.raid_broken = ""
	Game.raid_damage = ""
	Game.raid_target = target
	finish()


## Все строки, что можно собрать без окна на экране. Ключ — «что/случай».
func _lines() -> Dictionary:
	var out: Dictionary = {}
	var view: TelescopeView = UI.telescope
	var v = Game.voyage
	out["телескоп/мы здесь"] = view.status_line(Biomes.MEADOW)
	out["телескоп/далёкий"] = view.status_line(Biomes.HELL)
	out["телескоп/край"] = tr(Biomes.name_of(Biomes.SNOW))
	out["телескоп/кнопка"] = tr("ЛЕТИМ ТУДА!")
	# Груз «на складе» пишет voyage.gd (часть Л1 про котолёт) — берём строку груза без склада.
	if v.can_fly_to(Biomes.SNOW) and v.board_cell.x < 0:
		out["телескоп/груз"] = view.cargo_line(Biomes.SNOW)
	v.visited = PackedStringArray([Biomes.MEADOW, Biomes.SNOW])
	out["телескоп/уже были"] = view.status_line(Biomes.SNOW)
	v.visited = PackedStringArray([Biomes.MEADOW])
	view.wish_day = -1
	Game.time_of_day = 0.3
	out["Звёздочка/днём"] = view.stargazer_line()
	# Редкость в лавках Города (#1323) — у планеты Города: сегодня, завтра, через 2 и 3 смены.
	for day in [4, 3, 6, 5]:
		out["Город/редкость, смена %d" % day] = CityShop.rare_line(int(day))
	for i in Graves.KINDS.size():
		for cause in Graves.CAUSES.keys():
			var rec: Dictionary = {"kind": Graves.KINDS[i], "cause": cause, "nick": "Murzik", "day": 3, "life": 2,
					"flowers": 1, "seed": i * 7 + String(cause).length(), "depth": 12}
			out["могилка/%s/%s" % [Graves.KINDS[i], cause]] = "\n".join(Graves.epitaph(rec))
	out["могилка/девятая жизнь"] = "\n".join(Graves.epitaph({"kind": "meadow", "cause": "", "nick": "Murzik", "day": 9,
			"life": 9, "seed": 5}))
	out["налёт/откуда"] = Threat._raid_line("востока", "SporeBed")
	out["налёт/откуда, база"] = Threat._raid_line("севера", "")
	out["налёт/сторона не ясна"] = Threat._raid_line("", "")
	Threat.raid_side = "запада"
	out["налёт/не дошёл"] = Threat._raid_result_line(false)
	for damage in ["", "section", "device"]:
		Game.raid_damage = damage
		out["налёт/итог %s" % damage] = Threat._raid_result_line(true)
	Threat.raid_broken = "Chest"
	out["налёт/помят сундук"] = Threat._raid_result_line(true)
	Threat.raid_broken = ""
	Game.raid_damage = ""
	Threat.raid_side = ""
	out["налёт/итог, сторона не ясна"] = Threat._raid_result_line(true)
	return out


## По-английски каждая строка — без кириллицы и не та, что по-русски.
func _check(ru: Dictionary, en: Dictionary) -> void:
	_bad = PackedStringArray()
	for key in en:
		var line: String = String(en[key])
		if line == "" or has_cyrillic(line) or line == String(ru.get(key, "")):
			_bad.append("%s: «%s»" % [key, line])
	ok("телескоп, могилки и налёт (%d строк) — по-английски, без кириллицы" % en.size(), _bad.is_empty() and en.size() >= 100,
			" | ".join(_bad.slice(0, 6)))
	ok("надпись на могилке: «%s»" % String(en.get("могилка/lava/lava", "")).replace("\n", " / "),
			String(en.get("могилка/девятая жизнь", "")).ends_with(
			"That was the ninth life — kitties start counting again!") and String(en.get("могилка/cave/fall", "")).contains("12 squares underground"))
	ok("налёт: «%s», «%s»" % [en.get("налёт/откуда"), en.get("налёт/помят сундук")], String(en.get("налёт/откуда", "")) == "Raid from the east, target — spore bed"
			and String(en.get("налёт/помят сундук", "")) == "Raid from the west. Fix: chest"
			and String(en.get("налёт/итог device", "")) == "Raid from the west: repair with stone or scrap"
			and String(en.get("налёт/итог, сторона не ясна", "")) == "The raid from the unknown side is beaten off")
	ok("телескоп: «%s», «%s»" % [en.get("телескоп/мы здесь"), en.get("Звёздочка/днём")],
			String(en.get("телескоп/мы здесь", "")) == "We're here — meadows, cherry blossoms and Murgrad"
			and String(en.get("телескоп/край", "")) == "Snow" and String(en.get("телескоп/кнопка", "")) == "FLY THERE!")


## Падающая звезда ночью — желание и рыбка: строка Звёздочки по-английски.
func _wish() -> void:
	var view: TelescopeView = UI.telescope
	view.wish_day = -1
	view._on_shooting_star()
	ok("падающая звезда: «%s»" % view.note, view.note == "A shooting star! Make a wish… +1 fish")
	view.note = ""


## Ключи, где строки разошлись (для сообщения о провале).
func _diff(a: Dictionary, b: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray()
	for key in a:
		if a[key] != b.get(key):
			out.append("%s: «%s» → «%s»" % [key, a[key], b.get(key)])
	return " | ".join(out.slice(0, 4))
