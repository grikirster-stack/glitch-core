class_name FashionShow
extends RefCounted
## Показ в Мурграде (docs/adr/0010-atelier.md, А5, § 7г; #1361): «спасибо» зрителей и наряд мира.
## ADR-009 § 9: «Модельер — рисует наряд, выходит на показ в Мурграде — «спасибо» зрителей, наряд
## мира».
##
## Котик в наряде (на грудке вышито хотя бы MIN_CELLS клеток) проходит мимо жителя Мурграда —
## житель замечает наряд, хвалит его облачком и говорит «спасибо». Каждый житель — раз в смену.
## Все жители увидели наряд за одну смену — наряд мира: в ателье открывается схема этого края
## (Atelier.WORLD_GUIDES). «Спасибо» копятся в профиле — это счёт модельера.
##
## Жители у каждого игрока свои и смотрят на его героя (VillageCat) — по сети ничего не
## передаётся. Кто из жителей уже видел наряд в эту смену — память этого процесса (seen): мир
## сменился — она пустая (reset).

## Житель замечает наряд, когда герой ближе стольких px.
const SEE: float = 44.0
## Наряд — когда на грудке вышито хотя бы столько клеток: пара стежков — ещё не наряд.
const MIN_CELLS: int = 6
## Похвала жителя (по номеру жителя Village.NPCS; лишним — по кругу).
# i18n: таблица
const PRAISE: Array[String] = [
	"Ой, какой наряд! Сама бы такой вышила. Спасибо, что показал!",
	"Клац! Красота, как из кузни. Спасибо, что показал!",
	"Тс-с… вот это узор! В пещерах такого не видал. Спасибо!",
	"Мур-мур, как цветочек! Спасибо, что показал!",
	"Звёзды так не сияют, как твой наряд! Спасибо!",
	"Бип-мяу! На моей звезде такого нет. Спасибо, что показал!",
]
## Раздел профиля и ключ счёта «спасибо».
const SECTION: String = "atelier"
const KEY_THANKS: String = "thanks"

## Кто из жителей видел наряд: номер жителя → смена (Game.day_number).
static var seen: Dictionary = {}


static func _path(path: String) -> String:
	return path if path != "" else Profile.default_path()


## Новый мир — память показа пустая.
static func reset() -> void:
	seen.clear()


## Наряд ли это: на грудке cells вышито хотя бы MIN_CELLS клеток.
static func wears(cells) -> bool:
	return cells is PackedByteArray and (cells as PackedByteArray).size() == Atelier.CELLS \
			and Atelier.used(cells) >= MIN_CELLS


## Житель i увидел героя в наряде cells в смену day. true — новый зритель: в эту смену он наряд
## ещё не видел (и теперь запомнил).
static func notice(i: int, cells, day: int) -> bool:
	if not wears(cells) or int(seen.get(i, -1)) == day:
		return false
	seen[i] = day
	return true


## Сколько жителей видели наряд в смену day.
static func seen_on(day: int) -> int:
	var n: int = 0
	for i in seen:
		if int(seen[i]) == day:
			n += 1
	return n


## Сколько жителей в Мурграде этого мира — зрителей показа: npcs — World.village_npcs, без тех,
## что уходят вместе со старым миром. Список — параметром: меню (счёт «спасибо») мира не знает.
static func audience(npcs: Array) -> int:
	var n: int = 0
	for c in npcs:
		if is_instance_valid(c) and not (c as Node).is_queued_for_deletion():
			n += 1
	return n


## Похвала жителя i на языке игрока.
static func praise(i: int) -> String:
	return Tr.s(PRAISE[posmod(i, PRAISE.size())])


## «Спасибо» за показы в профиле — счёт модельера.
static func thanks(path: String = "") -> int:
	var cfg: ConfigFile = ConfigFile.new()
	if Profile.fetch(cfg, _path(path)) != OK:
		return 0
	var v: Variant = cfg.get_value(SECTION, KEY_THANKS, 0)
	return maxi(0, int(v)) if v is int else 0


static func add_thanks(n: int, path: String = "") -> int:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path(path))
	var v: Variant = cfg.get_value(SECTION, KEY_THANKS, 0)
	var total: int = maxi(0, int(v) if v is int else 0) + maxi(0, n)
	cfg.set_value(SECTION, KEY_THANKS, total)
	Profile.store(cfg, _path(path))
	return total


## Житель с именем name сказал «спасибо» за наряд: в смену его видели seen_n жителей из all.
## Строка ленты — не длиннее HUD.NOTE_LONG при самом длинном имени жителя.
static func thanks_note(name: String, seen_n: int, all: int) -> String:
	if seen_n >= all:
		return Tr.f("{name}: «Спасибо!» Наряд видел весь Мурград", {"name": name})
	return Tr.f("{name}: «Спасибо за показ!» Видели {n} из {all}", {"name": name, "n": seen_n, "all": all})


## Наряд мира края biome открыт в ателье (fresh — только что; иначе он уже был).
static func world_note(biome: String, fresh: bool) -> String:
	var g: Dictionary = Atelier.WORLD_GUIDES.get(biome, {})
	if g.is_empty():
		return ""
	if fresh:
		return Tr.f("Наряд мира «{name}» — в ателье, среди схем", {"name": Tr.s(String(g["name"]))})
	return Tr.f("Наряд мира «{name}» у тебя уже есть", {"name": Tr.s(String(g["name"]))})
