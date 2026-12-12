class_name LightThreads
extends RefCounted
## Нитки света за лепестки (docs/light-flower.md, ADR-018 § 4.9, этап Ц2в): мост «мир → профиль».
## Лепестки лежат в рюкзаке героя в мире, а нашивка — в профиле игрока, как окрас и рыбки. Герой
## берёт лепестки в лапу и жмёт правую кнопку (на телефоне — тап в режиме «строить»): шесть
## лепестков цвета (радужных — девять) уходят, и в нашивку вшивается нитка света этого цвета —
## насовсем и во всех мирах. Клетки её цветов ночью и в шахте не темнеют.
##
## Здесь — цена, проверки и слова. Какие цвета палитры зажигает нитка и как это рисуется —
## Atelier; кто считает рюкзак и кому писать профиль — Player (_thread_press) и UI.net_event.
## Рыбок нитка не даёт и не стоит: у лепестков появляется долгий расход, а новой дороги к
## рыбкам — нет (ADR-018 § 4.2).

## «Вшить красную нитку» и «шесть красных лепестков» (индекс — номер нитки, Atelier).
# i18n: таблица
const WHICH: Array[String] = ["", "красную", "зелёную", "жёлтую", "синюю", "пурпурную", "голубую", "белую", "радужную"]
# i18n: таблица
const OF_PETALS: Array[String] = ["", "красных", "зелёных", "жёлтых", "синих", "пурпурных", "голубых", "белых",
		"радужных"]


## Нитка, которую дают лепестки item (0 — это не лепесток): номер нитки — маска цвета лепестка.
static func kind_of(item: int) -> int:
	return Herbarium.mask_of(item)


## Лепесток, которым платят за нитку kind.
static func petal(kind: int) -> int:
	return Herbarium.petal(kind)


## Сколько лепестков стоит нитка kind.
static func price(kind: int) -> int:
	return Balance.LIGHT_THREAD_RAINBOW if kind == Atelier.LIGHT_RAINBOW else Balance.LIGHT_THREAD_PETALS


## Сколько лепестков стоят все нитки вместе.
static func price_all() -> int:
	var n: int = 0
	for kind in range(1, Atelier.LIGHT_KINDS + 1):
		n += price(kind)
	return n


static func _cap(s: String) -> String:
	return s.left(1).to_upper() + s.substr(1)


static func _which(kind: int) -> String:
	return Tr.s(WHICH[clampi(kind, 0, Atelier.LIGHT_KINDS)])


static func _of_petals(kind: int) -> String:
	return Tr.s(OF_PETALS[clampi(kind, 0, Atelier.LIGHT_KINDS)])


## Почему герою с нитками owned и have лепестками нитку kind не вшить ("" — можно).
static func denial(kind: int, owned: int, have: int, creative: bool = false) -> String:
	if Atelier.light_bit(kind) == 0:
		return Tr.s("Из этого нитку света не сделать.")
	if creative:
		return Tr.s("Нитки света вшивают в настоящей игре: мастерская нашивку не трогает.")
	if Atelier.light_has(owned, kind):
		return Tr.f("{name} нитка света у тебя уже есть — лепестки целы. Вложи их в фонарик-цветок.",
				{"name": _cap(Atelier.light_name(kind))})
	if have < price(kind):
		return Tr.f("На {which} нитку света нужно {n} {petals} лепестков, а у тебя {have}. Лепестки растут на цветке света.",
				{"which": _which(kind), "n": price(kind), "petals": _of_petals(kind), "have": have})
	return ""


## Вопрос перед тем, как лепестки уйдут: первое нажатие спрашивает, второе вшивает.
static func ask_text(kind: int) -> String:
	if kind == Atelier.LIGHT_RAINBOW:
		return Tr.f("Вшить в нашивку радужную нитку света? Уйдут {n} радужных лепестков. С ней весь рисунок светится в темноте и переливается. Повтори — и нитка твоя.",
				{"n": price(kind)})
	return Tr.f("Вшить в нашивку {which} нитку света? Уйдут {n} {petals} лепестков. Что вышито такой ниткой ({colors}), светится в темноте. Повтори — и нитка твоя.",
			{"which": _which(kind), "n": price(kind), "petals": _of_petals(kind), "colors": Atelier.light_colors_text(kind)})


## Слова хозяину новой нитки kind: у него теперь нитки owned, нашивка — cells (клетки холста
## ателье; пусто — не вышита). Нашивки нет или на ней нет цветов нитки — сказано, где их вышить:
## иначе шесть лепестков ушли бы, а на котике ничего не изменилось.
static func granted_text(kind: int, owned: int, cells: PackedByteArray) -> String:
	var head: String
	if kind == Atelier.LIGHT_RAINBOW:
		head = Tr.s("Радужная нитка света — твоя! Весь рисунок на нашивке светится в темноте и переливается.")
	else:
		head = Tr.f("{name} нитка света — твоя! В темноте на нашивке светится: {colors}.",
				{"name": _cap(Atelier.light_name(kind)), "colors": Atelier.light_colors_text(kind)})
	var count: String = Tr.f("Ниток света: {n} из {all}.", {"n": Atelier.light_count(owned), "all": Atelier.LIGHT_KINDS})
	var tip: String = ""
	if cells.size() != Atelier.CELLS or Atelier.used(cells) == 0:
		tip = Tr.s("Вышей нашивку в ателье (главное меню) — и она засветится.")
	elif not lights(kind, cells):
		tip = Tr.s("На твоей нашивке таких цветов пока нет — вышей ими в ателье (главное меню).")
	return " ".join(PackedStringArray([head, count, tip])).strip_edges()


## Есть ли на нашивке cells клетки, которые зажигает нитка kind.
static func lights(kind: int, cells: PackedByteArray) -> bool:
	var lit: int = Atelier.lit_colors(Atelier.light_bit(kind))
	for v in cells:
		if ((lit >> int(v)) & 1) != 0:
			return true
	return false


## Подсказка плашки для лепестков в лапе: что сделает правая кнопка. have — сколько таких
## лепестков в рюкзаке. Нитка уже есть — подсказки нет: лепесткам остаётся фонарик-цветок.
## touch — игрок за сенсорным экраном: правой кнопки у пальца нет, ставят тапом в режиме «строить».
static func hint(kind: int, owned: int, have: int, touch: bool = false) -> String:
	if Atelier.light_bit(kind) == 0 or Atelier.light_has(owned, kind):
		return ""
	if have < price(kind):
		return Tr.f("Нитка света: нужно {n} {petals} лепестков, у тебя {have}",
				{"n": price(kind), "petals": _of_petals(kind), "have": have})
	if touch:
		# Плашка телефона уже: без числа лепестков — его назовёт вопрос после тапа.
		return Tr.f("Режим «строить» и тап — вшить {which} нитку света", {"which": _which(kind)})
	return Tr.f("ПКМ — вшить {which} нитку света ({n} лепестков)", {"which": _which(kind), "n": price(kind)})


## Слова сорвавшему лепестки цветка kind: сколько их уже есть на нитку света — или что хватает
## и что с ними сделать. Цель видна в ту минуту, когда лепестки в лапах, а не в справочнике.
## Нитка уже вшита — молчим: лепесткам остаётся фонарик-цветок.
static func harvest_note(kind: int, owned: int, have: int) -> String:
	if Atelier.light_bit(kind) == 0 or Atelier.light_has(owned, kind):
		return ""
	if have >= price(kind):
		return Tr.f("Лепестков хватает на {which} нитку света: возьми их в лапу и поставь, как блок.",
				{"which": _which(kind)})
	return Tr.f("На {which} нитку света: {have} из {n} лепестков.", {"which": _which(kind), "have": have, "n": price(kind)})


## Строка ателье в меню: сколько ниток света у котика и откуда они берутся. Стоит и у того,
## кто цветка света ещё не видел: это цель, а не секрет.
static func menu_line(owned: int) -> String:
	if Atelier.light_count(owned) == 0:
		return Tr.s("Нитки света: пока нет. Вырасти цветок света — лепестки зажгут рисунок.")
	if Atelier.light_count(owned) >= Atelier.LIGHT_KINDS:
		return Tr.s("Нитки света: все восемь — рисунок светится целиком и переливается.")
	var names: PackedStringArray = PackedStringArray()
	for kind in range(1, Atelier.LIGHT_KINDS + 1):
		if Atelier.light_has(owned, kind):
			names.append(Atelier.light_name(kind))
	return Tr.f("Нитки света: {n} из {all} — {names}.", {"n": names.size(), "all": Atelier.LIGHT_KINDS,
			"names": ", ".join(names)})
