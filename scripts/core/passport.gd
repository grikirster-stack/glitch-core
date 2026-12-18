class_name Passport
extends RefCounted
## Паспорт котика (docs/adr/0009-living-universe.md, § 9 и этап К6; #1346): штампы миров созвездия.
## Гость прилетел в мир — в паспорте его штамп. «Есть зачем облететь все миры»: на экране «Наши
## миры» у мира, где котик уже был, на карточке — штемпель с датой, над карточками — сколько
## штампов из скольких.
##
## Штамп ставится, когда клиент вошёл в мир сервера и получил его снимок (NetWorld.joined), а мир
## — из списка меню «Наши миры» (WorldList.current: миры игры и соседи, которых они назвали). Свой
## мир, игра друга по сети и мир мастерской штампа не дают: в паспорт идут только миры созвездия.
## Штамп живёт в профиле игрока, как рыбки и ателье: из мира в мир.
##
## Класс к автозагрузкам не обращается: его грузят меню и тесты в режиме --script. Кто в каком
## мире и когда — решает Game (_on_net_joined).

## Раздел профиля и ключ: словарь {id мира: unix-время первого прилёта}.
const SECTION: String = "passport"
const KEY: String = "stamps"
## Штампов в паспорте — не больше (миров в списке меню тоже не больше двенадцати).
const MAX_STAMPS: int = 32


static func _path(path: String) -> String:
	return path if path != "" else Profile.default_path()


## Все штампы: {id мира: unix-время}. Битая запись — пустой паспорт.
static func stamps(path: String = "") -> Dictionary:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return {}
	var v: Variant = cfg.get_value(SECTION, KEY, {})
	if not (v is Dictionary):
		return {}
	var out: Dictionary = {}
	for k in (v as Dictionary):
		var t: Variant = (v as Dictionary)[k]
		if k is String and String(k) != "" and (t is int or t is float) and int(t) > 0:
			out[String(k)] = int(t)
	return out


## Когда котик впервые прилетел в мир id (unix-время); 0 — штампа нет.
static func stamp_of(id: String, path: String = "") -> int:
	return int(stamps(path).get(id, 0))


static func has(id: String, path: String = "") -> bool:
	return stamp_of(id, path) > 0


## Поставить штамп мира id в момент unix. true — штамп новый; false — уже был (или id пустой,
## или паспорт полон).
static func stamp(id: String, unix: int, path: String = "") -> bool:
	if id == "" or unix <= 0:
		return false
	var all: Dictionary = stamps(path)
	if all.has(id) or all.size() >= MAX_STAMPS:
		return false
	all[id] = unix
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path(path))
	cfg.set_value(SECTION, KEY, all)
	Profile.store(cfg, _path(path))
	return true


## Мир из списка worlds (записи WorldList) с этим id; {} — такого в списке нет.
static func world_in(worlds: Array, id: String) -> Dictionary:
	for w in worlds:
		if w is Dictionary and String((w as Dictionary).get("id", "")) == id:
			return w
	return {}


## Сколько миров списка worlds уже в паспорте.
static func count_in(worlds: Array, path: String = "") -> int:
	var all: Dictionary = stamps(path)
	var n: int = 0
	for w in worlds:
		if w is Dictionary and all.has(String((w as Dictionary).get("id", ""))):
			n += 1
	return n


## Прилёт в мир id, когда в списке меню миры worlds: штамп, если мир из списка и штампа ещё
## нет. Итог — слова для ленты ("" — штампа не прибавилось).
static func arrive(id: String, worlds: Array, unix: int, path: String = "") -> String:
	var w: Dictionary = world_in(worlds, id)
	if w.is_empty() or not stamp(id, unix, path):
		return ""
	return arrival_note(String(w.get("title", id)), count_in(worlds, path), worlds.size())


## Слова о новом штампе: мир title, штампов n из total.
static func arrival_note(title: String, n: int, total: int) -> String:
	if n >= total:
		return Tr.f("Штамп мира «{title}» — в паспорте! Паспорт полон: ты побывал во всех мирах — {n} из {all}.",
				{"title": Tr.s(title), "n": n, "all": total})
	return Tr.f("Штамп мира «{title}» — в паспорте! Штампов: {n} из {all}. Облети все миры!",
			{"title": Tr.s(title), "n": n, "all": total})


## Строка над карточками «Наших миров»: сколько штампов из скольких.
static func line(n: int, total: int) -> String:
	if n <= 0:
		return Tr.s("Паспорт пуст: прилетай в мир — и в паспорте появится его штамп.")
	if n >= total:
		return Tr.f("Паспорт полон: штампы всех миров — {n} из {all}!", {"n": n, "all": total})
	return Tr.f("Паспорт: штампов {n} из {all}. Облети все миры!", {"n": n, "all": total})


## Дата штампа на штемпеле по часам устройства: «18.12».
static func date_text(unix: int) -> String:
	var bias: int = int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var d: Dictionary = Time.get_datetime_dict_from_unix_time(unix + bias)
	return "%02d.%02d" % [int(d.get("day", 1)), int(d.get("month", 1))]
