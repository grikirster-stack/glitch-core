class_name Workers
extends RefCounted
## Хозяйство, этап 1 (docs/workers.md): работники. Расколдованный котик-ниндзя остаётся
## работать, если у того, кто его расколдовал, есть свободное рабочее место — корзина
## или тележка. Работу задаёт постройка: никаких окон с расписанием. Работник живёт в
## постройке (Workplace): она считает таймер, носит предметы и сама рисует котика —
## как нора рисует червя. Ни поиска пути, ни мобов, ни строки в сети.
##
## Зарплата — рыбка за смену из копилки рядом (FishPail). Нет рыбки — работник отдыхает
## и не уходит. Ночью работники спят.

## Имена работников: по номеру (у расколдованного — от клетки, где его расколдовали).
const NAMES: Array[String] = ["Уголёк", "Тишка", "Шорох", "Сумрак", "Плюш", "Мурзик", "Кексик", "Пончик",
		"Дымок", "Лапка", "Черныш", "Барсик", "Орешек", "Сверчок", "Топтыжка", "Ниндзюк"]

## Вид работника (просьба детей): тот же котик, что был ниндзя, — та же голова, ушки и
## повязка клана, — только шубка белая («Снежок»), маски нет, на нём фартук, а над
## головой табличка с именем. Голова, одёжка и «за спиной» — как у NinjaCat.LOOK_PARTS
## (равенство сторожит сценарий workers).
const LOOK_PARTS: Array = [5, 4, 2, 3]
## Фартуки по номеру имени: своих работников видно издали.
const APRONS: Array[Color] = [Color("#E8954A"), Color("#5CC870"), Color("#4A90E8"), Color("#E05A7A"),
		Color("#B48CFF")]
const NAME_FONT: int = 8
const C_NAME_BG: Color = Color(0.13, 0.10, 0.13, 0.88)
const C_NAME: Color = Color(1.0, 0.97, 0.86)

## Почему расколдованный котик не остался (строки герою).
const NOTE_NO_PLACE: String = "Поставь корзину, тележку, удочку или верстак — и следующий расколдованный котик останется работать."
const NOTE_BUSY: String = "Все твои рабочие места заняты — поставь ещё корзину, тележку, удочку или верстак, и следующий котик останется."
## Первому работнику вслед: где видно всё хозяйство сразу (доска, FarmBoard).
const NOTE_BOARD: String = "Кто чем занят и где затор — в журнале, вкладка «Хозяйство»."
const NOTE_FAR: String = "Свободное рабочее место слишком далеко — расколдуй котика поближе к нему, и он останется."


static func worker_name(i: int) -> String:
	return NAMES[posmod(i, NAMES.size())]


## Вид работника для Avatar (Profile.Look).
static func look() -> int:
	return Profile.Look.pack(PackedInt32Array(LOOK_PARTS))


static func apron(i: int) -> Color:
	return APRONS[posmod(i, APRONS.size())]


## Работник номер i (номер имени) на canvas: lay — раскладка Avatar под его позу,
## flash — вспышка 0…1. Повязку клана поверх рисует NinjaCat.draw_band.
static func draw_cat(canvas: CanvasItem, lay: Dictionary, i: int, breath: float, flash: float = 0.0) -> void:
	var st: Dictionary = {"breath": breath, "outfit": {"body": "apron", "apron": apron(i)}}
	if flash > 0.0:
		st["flash"] = flash
	Avatar.draw(canvas, lay, look(), st)


## Табличка с именем: тёмная плашка и светлые буквы (кегль — как у ников товарищей,
## на светлом небе читается). at — середина нижней кромки букв.
static func draw_name(canvas: CanvasItem, at: Vector2, text: String) -> void:
	var font: Font = ThemeDB.fallback_font
	var w: float = ceilf(font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_FONT).x)
	var x: float = roundf(at.x - w * 0.5)
	canvas.draw_rect(Rect2(x - 2.0, at.y - 8.0, w + 4.0, 10.0), C_NAME_BG)
	canvas.draw_string(font, Vector2(x, at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, NAME_FONT, C_NAME)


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
## Итог: {"place": рабочее место, куда он нанялся (null — не остался), "text": строка
## герою — кто остался и чем занят или почему не остался ("" — сказать нечего)}.
static func hire(hero, at: Vector2) -> Dictionary:
	var res: Dictionary = {"place": null, "text": ""}
	if not Net.is_authority() or hero == null or not is_instance_valid(hero):
		return res
	var place: Workplace = free_place(hero, at)
	if place == null:
		res["text"] = _why_no_place(hero)
		return res
	if count_of(hero) >= limit_of(hero):
		res["text"] = _note_limit(hero)
		return res
	if count_world() >= Balance.WORKERS_PER_WORLD:
		res["text"] = "В этом мире уже работают %d котиков — новым места нет." % Balance.WORKERS_PER_WORLD
		return res
	var c: Vector2i = World.world_to_cell(at)
	place.hire(hero, free_name(hero, c.x * 31 + c.y * 17 + Game.ninjas_freed))
	res["place"] = place
	res["text"] = "%s остался работать: %s. Первая смена — даром, дальше — рыбка за смену из копилки." % [
			place.worker_name(), place.job_text()]
	# Первый работник: где смотреть за хозяйством.
	if count_of(hero) == 1:
		res["text"] += " " + NOTE_BOARD
	return res


## Номер имени новому работнику: по seed, но не тот, что уже носит работник этого хозяина
## (и тот, что ждёт переезда). Без этого два котика, расколдованные рядом, выходили тёзками:
## 31 ≡ −1 по модулю числа имён, и клетка правее со следующим счётом давала тот же номер (#593).
static func free_name(hero, seed: int) -> int:
	var n: int = NAMES.size()
	var taken: Dictionary = {}
	for m in places():
		var w: Workplace = m
		if w.worker > 0 and w.is_owner(hero):
			taken[w.worker - 1] = true
	var waiting = Game.workers_waiting.get(WormPets.uid_of(hero))
	if waiting is Array and not (waiting as Array).is_empty():
		taken[posmod(int(waiting[0]), n)] = true
	for k in n:
		var i: int = posmod(seed + k, n)
		if not taken.has(i):
			return i
	return posmod(seed, n)


## То же одной строкой — что сказать герою.
static func try_hire(hero, at: Vector2) -> String:
	return String(hire(hero, at)["text"])


## Сколько работников может держать hero: WORKERS_PER_HERO и ещё по одному за третью и
## пятую звезду его прилавка (Farm, docs/workers.md § 8).
static func limit_of(hero) -> int:
	return Balance.WORKERS_PER_HERO + Farm.worker_bonus(Farm.stars_of(WormPets.uid_of(hero)))


static func _note_limit(hero) -> String:
	var n: int = limit_of(hero)
	var stars: int = Farm.stars_of(WormPets.uid_of(hero))
	var more: String = ""
	if stars < int(Farm.WORKER_STARS[0]):
		more = " Четвёртого откроет третья звезда прилавка."
	elif stars < int(Farm.WORKER_STARS[1]):
		more = " Пятого откроет пятая звезда прилавка."
	return "У тебя уже %d %s — больше котиков хозяйству не прокормить.%s" % [n,
			Lore._plural(n, PackedStringArray(["работник", "работника", "работников"])), more]


## Свободного места в досягаемости нет: своих мест нет вовсе, все заняты или свободное
## дальше WORKER_HIRE_CELLS клеток. Все заняты и работников уже предел — про предел.
static func _why_no_place(hero) -> String:
	var own: int = 0
	var free: int = 0
	for m in places():
		var w: Workplace = m
		if not w.is_owner(hero):
			continue
		own += 1
		if w.worker <= 0:
			free += 1
	if own == 0:
		return NOTE_NO_PLACE
	if free > 0:
		return NOTE_FAR
	return _note_limit(hero) if own - free >= limit_of(hero) else NOTE_BUSY
