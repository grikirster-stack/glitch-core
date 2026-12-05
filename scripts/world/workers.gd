class_name Workers
extends RefCounted
## Хозяйство, этап 1 (docs/workers.md): работники. Расколдованный котик-ниндзя остаётся
## работать, если у того, кто его расколдовал, есть свободное рабочее место — корзина
## или тележка. Работу задаёт постройка: никаких окон с расписанием. Работник живёт в
## постройке (Workplace): она считает таймер, носит предметы и сама рисует котика —
## как нора рисует червя. Ни поиска пути, ни мобов, ни строки в сети.
##
## Зарплата — рыбка за смену из ведёрка рядом (FishPail). Нет рыбки — работник отдыхает
## и не уходит. Ночью работники спят.

## Имена работников: по номеру (у расколдованного — от клетки, где его расколдовали).
const NAMES: Array[String] = ["Уголёк", "Тишка", "Шорох", "Сумрак", "Плюш", "Мурзик", "Кексик", "Пончик",
		"Дымок", "Лапка", "Черныш", "Барсик", "Орешек", "Сверчок", "Топтыжка", "Ниндзюк"]


static func worker_name(i: int) -> String:
	return NAMES[posmod(i, NAMES.size())]


## Все рабочие места мира.
static func places() -> Array:
	var out: Array = []
	for m in World.machines.values():
		if m is Workplace and is_instance_valid(m) and not m.is_queued_for_deletion():
			out.append(m)
	return out


## Сколько работников у героя с таким uid в этом мире.
static func count_of(hero) -> int:
	var n: int = 0
	for m in places():
		if (m as Workplace).worker > 0 and (m as Workplace).is_owner(hero):
			n += 1
	return n


static func count_world() -> int:
	var n: int = 0
	for m in places():
		if (m as Workplace).worker > 0:
			n += 1
	return n


## Ближайшее к точке свободное рабочее место героя (не дальше WORKER_HIRE_CELLS клеток).
static func free_place(hero, at: Vector2) -> Workplace:
	var best: Workplace = null
	var best_d: float = float(Balance.WORKER_HIRE_CELLS * World.TILE)
	for m in places():
		var w: Workplace = m
		if w.worker > 0 or not w.is_owner(hero):
			continue
		var d: float = w.global_position.distance_to(at)
		if d <= best_d:
			best_d = d
			best = w
	return best


## Котика расколдовал hero в точке at (хост): есть свободное место — остаётся работать.
## Возвращает строку герою ("" — не нанят: мест нет или предел).
static func try_hire(hero, at: Vector2) -> String:
	if not Net.is_authority() or hero == null or not is_instance_valid(hero):
		return ""
	var place: Workplace = free_place(hero, at)
	if place == null:
		return ""
	if count_of(hero) >= Balance.WORKERS_PER_HERO:
		return "У тебя уже %d работника — больше котиков хозяйству не прокормить." % Balance.WORKERS_PER_HERO
	if count_world() >= Balance.WORKERS_PER_WORLD:
		return "В этом мире уже работают %d котиков — новым места нет." % Balance.WORKERS_PER_WORLD
	var c: Vector2i = World.world_to_cell(at)
	place.hire(hero, c.x * 31 + c.y * 17 + Game.ninjas_freed)
	return "%s остался работать: %s. Первая смена — даром, дальше — рыбка за смену из ведёрка." % [
			place.worker_name(), place.job_text()]
