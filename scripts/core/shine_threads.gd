class_name ShineThreads
extends RefCounted
## Блестящие нитки за рыбки (docs/adr/0010-atelier.md, А3б, § 7б; #1340): слова ателье.
##
## Нитка — на три цвета палитры (Atelier.SHINE_COLORS): клетки этих цветов блестят — по рисунку
## пробегает блик и вспыхивают искорки. Покупают её на экране «Ателье» кнопкой с блёсткой у котика:
## кнопка — про цвет, выбранный на палитре. Первое нажатие называет нитку, её цвета и цену, второе
## покупает. Цена растёт с числом купленных (Atelier.shine_price_for), а не с номером нитки: первая
## — та, какую хочется, а не та, что дешевле.
##
## Что стоит и как рисуется — Atelier; кнопки и экран — MainMenu. Здесь только слова: их проверяет
## сценарий shine_threads без меню.

const FISH_TIP: String = "Рыбки дают за задания котиков, птиц и ночи."   # i18n: таблица


static func _cap(s: String) -> String:
	return Tr.cap(s)


## Подпись под кнопкой: сколько блестящих ниток у котика.
static func label(owned: int) -> String:
	var n: int = Atelier.shine_count(owned)
	if n == 0:
		return Tr.s("Блёстки")
	if n >= Atelier.SHINE_KINDS:
		return Tr.s("Блёстки: все")
	return Tr.f("Блёстки: {n} из {all}", {"n": n, "all": Atelier.SHINE_KINDS})


## Подсказка кнопки для выбранного цвета color: какая у него нитка и что она стоит.
static func tooltip(color: int, owned: int, price: int) -> String:
	var kind: int = Atelier.shine_of_color(color)
	if kind == 0:
		return Tr.s("Блестящие нитки за рыбки: выбери цвет на палитре")
	if Atelier.shine_has(owned, kind):
		return Tr.f("{name} нитка твоя: {colors} блестят", {"name": _cap(Atelier.shine_name(kind)),
				"colors": Atelier.shine_colors_text(kind)})
	return Tr.f("{name} нитка — {n} рыбок: {colors} заблестят", {"name": _cap(Atelier.shine_name(kind)), "n": price,
			"colors": Atelier.shine_colors_text(kind)})


## Нажали кнопку, а на палитре ластик: нитки у пустой клетки нет.
static func pick_text() -> String:
	return Tr.s("Блестящие нитки — за рыбки, у каждого цвета есть своя. Выбери цвет на палитре и нажми блёстку.")


## Первое нажатие: нитка kind ещё не куплена, стоит price, рыбок у котика fish. Слова — не длиннее
## трёх строк подписи ателье: какие цвета заблестят, говорит и подсказка кнопки.
static func offer_text(kind: int, price: int, fish: int) -> String:
	if fish >= price:
		return Tr.f("{name} нитка — {n} рыбок: {colors} заблестят. Нажми ещё раз — и она твоя.",
				{"name": _cap(Atelier.shine_name(kind)), "n": price, "colors": Atelier.shine_colors_text(kind)})
	return Tr.f("{name} нитка — {n} рыбок, а у тебя {have}. {tip}",
			{"name": _cap(Atelier.shine_name(kind)), "n": price, "have": fish, "tip": Tr.s(FISH_TIP)})


## Нитка цвета уже куплена — покупать нечего.
static func owned_text(kind: int) -> String:
	return Tr.f("{name} нитка уже твоя: {colors} блестят.", {"name": _cap(Atelier.shine_name(kind)),
			"colors": Atelier.shine_colors_text(kind)})


## Нитка kind куплена; на носимом наряде — cells. Если этих цветов в рисунке нет — сказано, что ими
## вышить: иначе рыбки ушли, а котик тот же. Сколько ниток всего, говорит подпись под кнопкой.
static func granted_text(kind: int, cells: PackedByteArray) -> String:
	var head: String = Tr.f("{name} нитка твоя! {colors} блестят.", {"name": _cap(Atelier.shine_name(kind)),
			"colors": _cap(Atelier.shine_colors_text(kind))})
	var tip: String = "" if shines(kind, cells) else Tr.s("Вышей этими цветами — и рисунок заблестит.")
	return " ".join(PackedStringArray([head, tip])).strip_edges()


## Есть ли в рисунке cells клетки, которые блестят с ниткой kind.
static func shines(kind: int, cells: PackedByteArray) -> bool:
	var shiny: int = Atelier.shiny_colors(Atelier.shine_bit(kind))
	for v in cells:
		if ((shiny >> int(v)) & 1) != 0:
			return true
	return false
