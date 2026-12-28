class_name SchemeCode
extends RefCounted
## Код схемы (docs/schemes/README.md): схема тетради одной строкой текста. Её копируют из
## игры, из каталога в репозитории или из сообщения друга и вставляют в тетрадь —
## получается страница «Мои схемы» и призрак «Построить по схеме».
##
## Вид: «murschema1:» и дальше буквы, цифры, «-» и «_» (base64 без «+», «/» и «=» — такую
## строку не портят мессенджеры и ссылки). Внутри — сжатый JSON:
##   {t: название, l: что делает, c: клетки, b: лучи, s: шаги, a: автор};
##   клетка — [x, y, блок, подпись, направление, режим]. Блок записан словом (вид постройки:
##   «Ember», «Lever», … или «door» — дверь на луче), а не номером предмета: код переживёт
##   новые версии игры. Незнакомый блок пропускается.
## Всё прочитанное проходит SchemeBook.tame — пределы схем из профиля и сети и фильтр чата:
## название, строка и шаги в коде — чужой текст.

const PREFIX: String = "murschema1:"
## Длиннее — не код схемы: сорок восемь блоков с подписями занимают около двух тысяч знаков.
const MAX_CHARS: int = 12000
const MAX_RAW: int = 64 * 1024
const DOOR: String = "door"

## Почему decode вернул пусто (для строки тетради).
static var last_error: String = ""


## Схема → строка кода ("" — в схеме нет блоков).
static func encode(s: Dictionary) -> String:
	var c: Dictionary = SchemeBook.clean(s)
	if c.is_empty():
		return ""
	var cells: Array = []
	for cell in c["cells"]:
		cells.append([int(cell[0]), int(cell[1]), _word(int(cell[2])), String(cell[3]), int(cell[4]), int(cell[5])])
	var body: Dictionary = {"t": String(c["title"]), "l": String(c["line"]), "c": cells, "b": c["beams"],
			"s": c["steps"], "a": String(c["by"])}
	var packed: PackedByteArray = JSON.stringify(body).to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP)
	return PREFIX + Marshalls.raw_to_base64(packed).replace("+", "-").replace("/", "_").replace("=", "")


## Строка (или любой текст, в котором есть код) → схема тетради. {} — не получилось,
## last_error — почему. Код пришёл из чужих рук: его слова проходят фильтр чата, чужие
## подписи клеток не показываются (SchemeBook.tame).
static func decode(text: String) -> Dictionary:
	return SchemeBook.tame(raw(text))


## То же, но слова и подписи — как записаны в коде, без фильтра: только для проверок
## («наш каталог фильтр не портит») и инструментов. В тетрадь такую схему не кладут.
static func raw(text: String) -> Dictionary:
	last_error = ""
	var at: int = text.find(PREFIX)
	if at < 0:
		last_error = Tr.s("это не код схемы — он начинается с «%s»") % PREFIX
		return {}
	var body: String = ""
	for i in range(at + PREFIX.length(), text.length()):
		var u: int = text.unicode_at(i)
		var ok: bool = (u >= 0x30 and u <= 0x39) or (u >= 0x41 and u <= 0x5A) or (u >= 0x61 and u <= 0x7A) \
				or u == 0x2D or u == 0x5F
		if not ok:
			break
		body += text[i]
		if body.length() > MAX_CHARS:
			last_error = "код слишком длинный"   # i18n: таблица — причину переводит тетрадь
			return {}
	if body.length() < 8:
		last_error = "код оборван"   # i18n: таблица
		return {}
	body = body.replace("-", "+").replace("_", "/")
	if body.length() % 4 == 1:
		body = body.left(-1)   # такой длины не бывает: к коду прилипла буква из сообщения
	while body.length() % 4 != 0:
		body += "="
	var packed: PackedByteArray = Marshalls.base64_to_raw(body)
	# Не decompress_dynamic: на байтах после конца потока он крутится вечно, и лишняя буква за кодом вешала игру.
	var raw: PackedByteArray = packed.decompress(MAX_RAW, FileAccess.COMPRESSION_GZIP) if packed.size() > 0 \
			else PackedByteArray()
	if raw.is_empty():
		last_error = "код повреждён — скопируй его целиком"   # i18n: таблица
		return {}
	var v = JSON.parse_string(raw.get_string_from_utf8())
	if not (v is Dictionary):
		last_error = "код повреждён — скопируй его целиком"   # i18n: таблица
		return {}
	var cells: Array = []
	var src = v.get("c", [])
	if src is Array:
		for c in src:
			if not (c is Array) or (c as Array).size() < 3:
				continue
			var item: int = _item(String(c[2]))
			if item == IDs.I.NONE:
				continue
			cells.append([int(c[0]), int(c[1]), item, String(c[3]) if c.size() > 3 else "",
					int(c[4]) if c.size() > 4 else -1, int(c[5]) if c.size() > 5 else -1])
	var s: Dictionary = SchemeBook.clean({"title": String(v.get("t", "")), "line": String(v.get("l", "")),
			"cells": cells, "beams": v.get("b", []) if v.get("b", []) is Array else [],
			"steps": v.get("s", []) if v.get("s", []) is Array else [], "by": String(v.get("a", ""))})
	if s.is_empty():
		last_error = "в коде нет блоков, которые знает эта версия игры"   # i18n: таблица
	return s


## Предмет → слово кода.
static func _word(item: int) -> String:
	if item == IDs.I.LIGHT_DOOR:
		return DOOR
	var kind: String = GhostPlan.kind_of(item)
	return kind if kind != "" else "#%d" % item


## Слово кода → предмет (NONE — незнакомое).
static func _item(word: String) -> int:
	if word == DOOR:
		return IDs.I.LIGHT_DOOR
	if word.begins_with("#"):
		var id: int = int(word.substr(1)) if word.substr(1).is_valid_int() else IDs.I.NONE
		return id if DB.item_defs.has(id) else IDs.I.NONE
	if not GhostPlan.LOGIC_KINDS.has(word):
		return IDs.I.NONE
	return MachineBase.machine_item_id(word)
