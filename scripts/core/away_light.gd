class_name AwayLight
extends RefCounted
## Цветок света на бумаге (docs/light-flower.md, ADR-018 § 4.4, этап Ц1б): пока игрока нет,
## ростки растут под лучами горелок.
##
## Правила — как при игроке: секунда луча — секунда роста, секунда горения — секунда топлива.
## Картина лучей — та, что была, когда мир записали; меняет её только то, что случилось бы и
## при игроке: горелка догорела и погасла (или взяла из топки другое топливо — и сменила цвет).
## Чего на бумаге нет:
##   * солнца: росток, в чей луч подмешан коллектор или накопитель, без хозяина не растёт —
##     иначе мир, записанный днём, давал бы бесплатный свет на весь отдых;
##   * лишнего расхода: топливо жгут только горелки, чей луч сейчас растит росток. Горелка
##     маяка или ядра без хозяина не горит, как и раньше: ничего не пропадает;
##   * второго цветка: раскрылся — ждёт хозяина, и его горелки больше не горят.
## Кто кому светит, говорит Beams (hit_sources). Гасить горелки по одной, чтобы это выяснить,
## нельзя: у построек на луче есть память (раздатчик, счётчик, салютница), и мигнувший луч они
## приняли бы за настоящий.
## Считает тот, кто считает мир (одиночная игра, хост).

## Сколько событий (единица догорела, цветок раскрылся) разбирается за один проход, не больше.
const EVENTS: int = 4096
## Проход отдыха делится на шаги не длиннее стольких секунд: червь успевает донести уголь до
## сундука горелки раньше, чем она простоит погасшей лишнее (Away._pass).
const STEP: float = 20.0

## Ростки, что не раскрылись к началу отдыха. Пусто — растить нечего или нечем (нет горелок).
var buds: Array = []
## Сколько цветков раскрылось за отдых.
var opened: int = 0
## Сколько секунд ростки росли на бумаге, суммой по росткам, и сколько секунд горели их
## горелки, суммой по горелкам (сценарии сверяют одно с другим и с топливом).
var grown_sec: float = 0.0
var burnt_sec: float = 0.0

## Горелки мира: погасшую спрашиваем снова, когда в сундук рядом мог прийти уголь.
var _burners: Array = []
## Росток (номер узла) рос на бумаге: погас — это его зов «темно».
var _grew: Dictionary = {}
## Горелка погасла, зажглась или сменила цвет: картину лучей пора пересчитать.
var _stale: bool = false


## Ростки мира, которым ещё есть куда расти.
static func buds_of_world() -> Array:
	var out: Array = []
	for m in World.machines.values():
		if m is LightBud and is_instance_valid(m) and not m.is_queued_for_deletion() and (m as LightBud).bloom == 0:
			out.append(m)
	return out


## Горелки, чьи лучи растят росток bud. Пусто — темно, или в луч подмешано то, что без хозяина
## не светит (коллектор, накопитель), или росток уже раскрылся.
static func feeders(bud: LightBud) -> Array:
	if World.beams == null or bud.lit == 0 or bud.bloom != 0 or bud.raid_stopped:
		return []
	var from: Array = World.beams.sources_of(bud.cell)
	for m in from:
		if not is_instance_valid(m) or not (m is Burner) or not (m as Burner).burning():
			return []
	return from


## Сколько ростков мира подрастёт без хозяина: под лучом горелок, пока в них горит топливо.
static func promised() -> int:
	var n: int = 0
	for bud in buds_of_world():
		if not feeders(bud).is_empty():
			n += 1
	return n


## Мир только что загружен: картина лучей — первая, как в первом кадре игры.
func begin() -> void:
	buds = buds_of_world()
	opened = 0
	grown_sec = 0.0
	burnt_sec = 0.0
	_grew = {}
	_burners = []
	_stale = false
	if buds.is_empty() or World.beams == null:
		buds = []
		return
	for m in World.machines.values():
		if m is Burner and is_instance_valid(m) and not m.is_queued_for_deletion():
			_burners.append(m)
	if _burners.is_empty():
		buds = []
		return
	World.beams.note_machines()
	World.beams.rebuild()


## Есть ли ещё росток, которому горелка может светить: пока есть, отдых идёт мелкими шагами.
func active() -> bool:
	for b in buds:
		if is_instance_valid(b) and (b as LightBud).bloom == 0:
			return true
	return false


## Прошло dt секунд отдыха мира: ростки растут, их горелки жгут топливо.
func advance(dt: float) -> void:
	if buds.is_empty() or dt <= 0.0:
		return
	# Червь мог донести уголь до сундука погасшей горелки: при игроке она взяла бы его сама.
	for m in _burners:
		if is_instance_valid(m) and not (m as Burner).burning() and (m as Burner).paper_ignite():
			_stale = true
	var left: float = dt
	var events: int = 0
	while left > 0.0001 and events < EVENTS:
		events += 1
		if _stale:
			World.beams.rebuild()
			_stale = false
		var step: float = left
		var growing: Array = []
		var burning: Dictionary = {}
		for b in buds:
			if not is_instance_valid(b):
				continue
			var bud: LightBud = b
			var from: Array = feeders(bud)
			if from.is_empty():
				continue
			growing.append(bud)
			step = minf(step, bud.seconds_left())
			for m in from:
				burning[m] = true
		if growing.is_empty():
			return
		for m in burning:
			step = minf(step, (m as Burner).burn_left)
		step = maxf(step, 0.001)
		for m in burning:
			var burner: Burner = m
			var was: int = burner.color
			burner.burn_left = maxf(0.0, burner.burn_left - step)
			burnt_sec += step
			if burner.burn_left <= 0.0001:
				burner.burn_left = 0.0
				# Единица догорела: следующая — из топки и сундука вплотную. Погасла или сменила
				# цвет — лучи уже другие.
				if not burner.paper_ignite() or burner.color != was:
					_stale = true
		for b in growing:
			var bud: LightBud = b
			_grew[bud.get_instance_id()] = true
			grown_sec += step
			if bud.shine(step):
				opened += 1
		left -= step
	if _stale:
		World.beams.rebuild()
		_stale = false


## Итог отдыха: {"buds": сколько ростков ждало цветка, "opened": раскрылось, "starved": росли и
## остались без луча — в горелке кончилось топливо, "growing": росли и растут дальше,
## "grown_sec", "burnt_sec": секунды роста и горения}. Пусто — ростков под горелкой не было.
func end() -> Dictionary:
	if buds.is_empty():
		return {}
	var starved: int = 0
	var growing: int = 0
	for b in buds:
		if not is_instance_valid(b):
			continue
		var bud: LightBud = b
		bud.queue_redraw()
		if bud.bloom != 0 or not _grew.has(bud.get_instance_id()):
			continue
		if feeders(bud).is_empty():
			starved += 1
		else:
			growing += 1
	# Первый кадр игры перестроит лучи сам: погасшие горелки и раскрывшиеся цветки он увидит.
	World.beams.mark_dirty()
	return {"buds": buds.size(), "opened": opened, "starved": starved, "growing": growing,
			"grown_sec": grown_sec, "burnt_sec": burnt_sec}
