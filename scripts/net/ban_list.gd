class_name BanList
extends RefCounted
## Кому вход в наши миры закрыт (docs/adr/0014-kids-safety.md, слой 6 и § 3.9).
##
## Игра никого не выгоняет сама: слова она обезвреживает, а «выгнать и не пускать» решает
## человек. Его решение — файл в общей папке созвездия:
##
##   <папка созвездия>/moderation/bans.json
##   {"version": 1, "bans": {"<метка>": {"until": 1790000000, "why": "травля", "t": 1789990000}}}
##
## Пишет файл владелец сервера командой constellation.py ban; читают все миры созвездия
## (Net: раз в несколько секунд). Метка — PlayerTag: одна во всех наших мирах, ника и uid в
## файле нет. Срок вышел — запись не действует. У игры из меню списка нет: там хозяин — игрок.
##
## От автозагрузок не зависит: таблицу проверяет tools/net_test.gd.

const FILE: String = "bans.json"
const VERSION: int = 1


## Текст файла → {метка: до какого времени, unix} — только годные и ещё действующие записи.
## Мусор вместо файла — пусто: мир работает, как без списка.
static func parse(text: String, now: float) -> Dictionary:
	var out: Dictionary = {}
	var j: JSON = JSON.new()
	if j.parse(text) != OK or not (j.data is Dictionary):
		return out
	var raw = (j.data as Dictionary).get("bans", {})
	if not (raw is Dictionary):
		return out
	for tag in raw:
		var entry = raw[tag]
		if not PlayerTag.valid(String(tag)) or not (entry is Dictionary):
			continue
		var until = (entry as Dictionary).get("until", 0)
		if (until is float or until is int) and float(until) > now:
			out[String(tag)] = float(until)
	return out


## Список из файла path ({} — файла нет или он не читается).
static func load(path: String, now: float) -> Dictionary:
	if path == "" or not FileAccess.file_exists(path):
		return {}
	return parse(FileAccess.get_file_as_string(path), now)


## Закрыт ли вход игроку с такой меткой. У игрока без метки (профиль без uid) запрета нет.
static func banned(bans: Dictionary, tag: String, now: float) -> bool:
	return tag != "" and bans.has(tag) and float(bans[tag]) > now
