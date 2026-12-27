class_name LetterGoal
extends RefCounted
## Следующий кусочек письма Первой семёрки для карточки «Сейчас» (ADR-039, глава 2). Зовёт FarmGoal.early: раз в день
## на минуту и к каждому кусочку не больше пяти раз. А пока котик идёт туда, карточка ведёт до самого терминала.
##
## Два терминала стоят у котолёта, и конверты над ними (LetterMarks) видно с посадки. А третий кусочек — в старой
## мастерской под землёй, и где она, не говорил никто: журнал писал «в терминале края «Снег»», конверт из-под земли не
## виден. Замер 27.12.2026 (четыре сида, семь краёв): до ближней мастерской 33–110 клеток вбок, но 22–87 вглубь, а до
## мелкой — 8–19 вглубь, зато 160–290 вбок. Не сложено письмо — автор молчит на перекличке, не сложены все семь — нет
## дороги в новый мир.

# TRANSLATORS: карточка «Сейчас» ведёт к терминалу, где ждёт кусочек письма: над ним прыгает конверт. Обе строки — под
# TRANSLATORS: карточкой, в одну плашку: лучше не длиннее 58 знаков
const CAMP: String = "Письмо Первой семёрки · над терминалом — конверт"   # i18n: таблица
# TRANSLATORS: то же, но терминал под землёй, в старой мастерской; {n} — сколько клеток вглубь
const RUIN: String = "Старая мастерская под землёй, глубина {n} · ищи конверт"   # i18n: таблица
## По траве котик пробегает столько клеток, пока под землёй прокопает одну.
const STRIDE: float = 6.0
## Глубже Balance.WORM_DEPTH ждёт большой червь: такая дорога считается длиннее на столько клеток.
const WORM: float = 60.0
## Дорога стала короче на столько клеток копки — дело сдвинулось: карточка ведёт ещё минуту.
const STEP: float = 3.0
const FAR: float = 900.0
## Прочитанный кусочек важнее любой дороги.
const PIECE: int = 1000


## Шаг героя p к письму края, как у FarmGoal. {} — писем тут нет, письмо сложено или терминалов не осталось.
static func step(p) -> Dictionary:
	if p == null or not is_instance_valid(p) or not RollCall.enabled() or Tech.next_letter_page() < 0:
		return {}
	var here: Vector2i = World.world_to_cell(p.global_position)
	var cell := Vector2i(-1, -1)
	var way: float = FAR
	for t: Vector2i in World.terminals:
		var w: float = _way(here, t)
		if w < way:
			way = w
			cell = t
	if cell.x < 0:
		return {}
	var land: int = Lore.letter_land()
	var got: int = Tech.letter_parts(land)
	var camp: bool = int(World.terminal_chapters.get(cell, Lore.BASE_TERMINALS)) < Lore.BASE_TERMINALS
	return {"item": IDs.I.NONE, "title": SevenLetters.TITLES[land], "icon": HUD.ICON_LETTER, "at": World.cell_to_world(cell),
			"text": "Прочитай терминал" if camp else "Найди кусочек письма",   # i18n: таблица
			"have": got, "need": SevenLetters.PARTS, "done": got * PIECE + int((FAR - way) / STEP),
			"part": "letter%d.%d" % [land, got],
			"detail": Tr.s(CAMP) if camp else Tr.f(RUIN, {"n": FarmGoal._depth(cell)})}


## Дорога из клетки here до терминала cell в клетках копки: по траве и вниз или напрямик под землёй — что короче.
static func _way(here: Vector2i, cell: Vector2i) -> float:
	var side: float = float(absi(cell.x - here.x))
	var deep: int = FarmGoal._depth(cell)
	var under: int = maxi(0, FarmGoal._depth(here))
	var way: float = minf(side / STRIDE + float(maxi(0, deep) + under), side + float(absi(cell.y - here.y)))
	return way + WORM if deep > Balance.WORM_DEPTH and under <= Balance.WORM_DEPTH else way
