class_name Herbarium
extends RefCounted
## Гербарий света (docs/light-flower.md, ADR-018 § 4, этапы Ц2а и Ц2б): восемь цветков света —
## семь цветов луча и радужный — и какие из них герой уже вырастил. Цветок в гербарии, когда его лепесток побывал в рюкзаке, — тот же
## счёт, что у «Находок» журнала (Inventory.has_seen): своего сохранения у гербария нет.
## Страница — в карточке ростка и каждого лепестка (JournalPanel.find_lines).

## Цветки по порядку страницы — маски цвета луча (Beams): красный, зелёный, синий, потом смеси
## (жёлтый, голубой, пурпурный), белый и радужный (LightBud.RAINBOW).
const ORDER: Array[int] = [1, 2, 4, 3, 6, 5, 7, 8]
## Как вырастить цветок (индекс — маска цвета луча).
# i18n: таблица
const HOW: Array[String] = ["", "горелка с углём", "горелка с медной рудой", "красный и зелёный лучи в смеситель",
		"горелка с кристаллом", "красный и синий лучи в смеситель", "зелёный и синий лучи в смеситель",
		"все три цвета в смеситель — или коллектор днём",
		"три разных луча по очереди, каждый — не меньше четверти роста"]
## Салют в честь собранного гербария: столько фейерверков дарят герою.
const GIFT_FIREWORKS: int = 7


## Лепесток цветка цвета mask.
static func petal(mask: int) -> int:
	if mask == 8:
		return IDs.I.PETAL_RAINBOW
	return IDs.I.PETAL_R + clampi(mask, 1, 7) - 1


## Маска цвета по лепестку (0 — это не лепесток).
static func mask_of(item: int) -> int:
	if item == IDs.I.PETAL_RAINBOW:
		return 8
	return item - IDs.I.PETAL_R + 1 if item >= IDs.I.PETAL_R and item <= IDs.I.PETAL_W else 0


## В карточке каких предметов стоит гербарий: росток и лепестки.
static func shows(item: int) -> bool:
	return item == IDs.I.LIGHT_BUD or mask_of(item) != 0


## Вырастил ли хозяин рюкзака inv цветок цвета mask.
static func has(inv, mask: int) -> bool:
	return inv != null and bool(inv.has_seen(petal(mask)))


## Сколько цветков в гербарии.
static func count(inv) -> int:
	var n: int = 0
	for mask in ORDER:
		if has(inv, mask):
			n += 1
	return n


static func full(inv) -> bool:
	return count(inv) >= ORDER.size()


## Заголовок страницы: «ГЕРБАРИЙ СВЕТА: 2 ИЗ 8».
static func title(inv) -> String:
	return Tr.s("ГЕРБАРИЙ СВЕТА: %d ИЗ %d") % [count(inv), ORDER.size()]


## Имя цветка цвета mask: «жёлтый».
static func flower_name(mask: int) -> String:
	return Tr.s(LightBud.BLOOM[clampi(mask, 0, 8)])


## Чего в гербарии ещё нет: [[маска, «жёлтый — красный и зелёный лучи в смеситель»], …].
static func missing(inv) -> Array:
	var out: Array = []
	for mask in ORDER:
		if not has(inv, mask):
			out.append([mask, "%s — %s" % [flower_name(mask), Tr.s(HOW[mask])]])
	return out


## Строка герою о новом цветке в гербарии: had — был ли цветок цвета mask до того, как лепестки
## легли в рюкзак. "" — цветок не новый (или лепестки не влезли в рюкзак). Говорит хост, переводит герой (Tr.pack).
static func news(inv, mask: int, had: bool) -> String:
	if had or not has(inv, mask):
		return ""
	return Tr.pack("В гербарии света новый цветок: {name}. Собрано {n} из {all}.",
			{"name": Tr.word(LightBud.BLOOM[clampi(mask, 0, 8)]), "n": count(inv), "all": ORDER.size()})
