class_name Beams
extends RefCounted
## Лучи света (ADR-005 § 4–5, #164). Цвет — битовая маска: R=1, G=2, B=4.
## Смешение — побитовое ИЛИ. Источник даёт beam_emit(), постройка на пути —
## beam_pass(); в C1 базовая постройка луч гасит.
##
## Трассировка по клеткам, как копка: воздух и жидкость пропускают, твёрдая
## клетка без постройки останавливает. Длина — Balance.
## Зеркало и призма стоят ровно свою клетку: отдельной платы за поворот нет.
## Смеситель задаёт бюджет выхода сам (beam_out_budget).
## Перестроение не чаще раза в кадр: World ставит dirty, rebuild() — в _process.

## Маски цвета. Смеси: Y = R|G, C = G|B, M = R|B, W = 7.
const R: int = 1
const G: int = 2
const B: int = 4
const Y: int = 3
const C: int = 6
const M: int = 5
const W: int = 7

## Имена на русском — для подсказок и карточек. Индекс — маска цвета.
const NAME: Array[String] = ["", "Красный", "Зелёный", "Жёлтый", "Синий", "Пурпурный", "Голубой", "Белый"]   # i18n: таблица

## Цвет луча совпадает с его названием (аудит декабря 2026, docs/audit-2026-12.md § 4).
## Раньше цвета брались из палитры мира: «красный» был lava_hi (жёлтый), «зелёный» и «синий» —
## bio и crystal (оба бирюзовые, различие ΔE 8), а смеси считались суммой каналов и уходили
## в белёсое. Плашка «НОВЫЙ ЦВЕТ: КРАСНЫЙ» показывала жёлтый квадрат. Теперь у каждого цвета
## свой чистый тон, самая близкая пара — голубой и белый, ΔE 43. Шейдер эмиссии берёт цвета
## отсюда (Emission.glow_colors), поэтому линия луча светится ночью сама.
const COLOR: Array[Color] = [
	Color(0, 0, 0, 0),
	Color("#FF5A52"),                       ## R — красный
	Color("#5BE07A"),                       ## G — зелёный
	Color("#FFE14D"),                       ## Y — жёлтый, R+G
	Color("#4D9BFF"),                       ## B — синий
	Color("#F06BE8"),                       ## M — пурпурный, R+B
	Color("#5CF2F2"),                       ## C — голубой, G+B
	Color.WHITE,                            ## W — белый
]
## Порядок радуги — для шлейфа и хвоста Радужного кота: красный, жёлтый, зелёный, голубой,
## синий, пурпурный. По маскам (1…7) цвета шли вразнобой, и радуга на радугу не походила.
const RAINBOW: Array[int] = [R, Y, G, C, B, M]

## Страховка от безумной постройки, не правило игры: одинаковые лучи второй раз в очередь не
## встают (_seen), поэтому кольцо зеркал и смеситель, что кормит сам себя, кончаются сами.
## Раньше предел был 64 на весь мир: шестьдесят четвёртый огонёк — свой или соседский — занимал
## очередь целиком, и гасли все лампы, двери и нейроны сразу (сумматор на 4 бита — уже 90 лучей).
const MAX_RAYS: int = 2048
const MAX_STEPS: int = 65536
## Полей луча в очереди: x, y, dir, color, left, len, budget, faint, src.
## faint — тонкий сигнальный луч огонька (docs/logic.md): логика его видит, а
## свет, маяк, ядро, грядка и накопитель — нет. src — номер источника в _emitters:
## луч после зеркала, призмы и смесителя помнит, от кого он пошёл (hit_sources).
const RAY: int = 9
## Два прохода мало, если цепочка преобразователей кормит саму себя цветом.
## Повторяем, пока карта клеток не успокоится. Смеситель копит входы между
## проходами и отдаёт смесь только со второго — поэтому одного мало. Заслонка
## (логика) решает по прошлому проходу: каждый уровень схемы — ещё проход.
const MAX_PASSES: int = 12

## Направления: 0 вправо, 1 вниз, 2 влево, 3 вверх, затем четыре диагонали.
## 4 вправо-вниз, 5 влево-вниз, 6 влево-вверх, 7 вправо-вверх.
## Шаг в соседнюю клетку — и в диагональную — стоит 1 клетку длины.
const DIR: Array[Vector2i] = [
	Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(-1, 1), Vector2i(-1, -1), Vector2i(1, -1),
]

## Клетка → маска цвета (битовое ИЛИ всех лучей, прошедших клетку).
## Публичный вид — словарь; внутри прохода маска лежит в плоском массиве мира,
## чтобы 20 горелок укладывались в 1 мс (порог сценария, не 300 мкс CI).
var cells: Dictionary = {}
## Клетки, где прошёл хоть один «сильный» луч (не тонкий огонька): только они светят.
var strong_cells: Dictionary = {}
## Индексы клеток (y * W + x) дверей на луче, в которые попал луч последнего
## перестроения: закрытая — упёрся, открытая — прошёл насквозь. World открывает створку.
var lit_doors: Dictionary = {}
var _lit_doors_pass: Dictionary = {}
## Приёмник вплотную к источнику или к постройке на пути (маяк у смесителя, у заслонки,
## у горелки): отрезка нулевой длины нет в списке, и маяк не загорался. Индекс клетки →
## маска цвета за проход; _deliver добавляет её к концам отрезков (ролик «Страж рассвета 2»).
var _adj_hits: Dictionary = {}
## Кто светит в постройку, где луч кончается (сильные лучи последнего перестроения): индекс
## клетки → [источники]. Луч через смеситель несёт источник того входа, что его породил, —
## у приёмника за смесителем в списке все горелки, чьи лучи в нём сошлись. По списку отдых
## мира (AwayLight) узнаёт, какие горелки растят росток света, — не трогая сами лучи.
var hit_sources: Dictionary = {}
var _hit_src_pass: Dictionary = {}
## Сейчас трассируется тонкий луч (обрывы для него не пишутся).
var _tracing_faint: bool = false
## Подпись входов в постройки за проход (клетка, откуда, цвет) — см. rebuild().
var _hit_sig: int = 0
## Лучи, что в этом проходе уже вышли из построек: ключ (клетка, куда, цвет, тонкий, источник) →
## сколько клеток им оставалось. Такой же луч не длиннее прежнего ничего нового не осветит.
var _seen: Dictionary = {}
## Сегменты для отрисовки: {from, to, color, strength}. strength — доля длины
## у начала сегмента (1 у источника, меньше к концу).
## Сегмент нулевой длины или нулевой силы не кладётся.
var segments: Array = []
## Обрывы последнего rebuild: {cell, color, reason, marker}. У белого луча
## на стене reach хранит оставшуюся дальность по направлениям для подсказки.
## reason — "wall" (порода, край мира, угол двух стен) или "budget"
## (после зеркала/призмы не осталось клеток). cell — клетка, где луч кончился:
## стена или последняя освещённая. marker — короткая подпись для рисунка.
var break_points: Array[Dictionary] = []
## Кто-то изменил мир или источник. World перестроит в ближайшем _process.
var dirty: bool = false
## Вырос на 1 после каждого rebuild(), в котором карта или сегменты сменились.
## WorldFX смотрит на него и не рисует луч заново в покое.
var changed: int = 0
## Последний rebuild(), мкс. Печатает сценарий beam_burner.
var last_rebuild_us: int = 0

var _sig: int = 0
## Кто стоит в клетке, на время прохода: 0 пусто, 1 глушит луч, 2+ пропускает
## (beam_pass). Словарь машин в горячем цикле не трогаем. Число, не байт: в байт влезало
## 254 постройки, и луч 255-й попадал в чужую.
var _occ: PackedInt32Array = PackedInt32Array()
var _occ_used: PackedInt32Array = PackedInt32Array()
var _occ_nodes: Array = []
## Приёмники луча (есть beam_receive): маяк. Сообщаем им цвет после прохода,
## только если карта реально сменилась.
var _receivers: Array = []
## Источники луча: ищем один раз при постройке, а не по всем машинам мира.
var _emitters: Array = []
## Сколько построек на карте пропускают луч. 0 — одного прохода хватает (C1).
var _passers: int = 0
## Постройки менялись, а списки выше ещё прежние (note_machines → _sync_machines).
var _stale: bool = false
## Такт логики (docs/logic.md, пакет 3): номер — floor(game_time · LOGIC_HZ), у хоста и
## клиентов один и тот же (часы забега приходят от хоста). Защёлка, задержка и мигалка
## делают logic_step(такт) раз в такт и читают вход последнего перестроения луча.
var logic_tick: int = -1
## Сколько тактов сделано (проверки).
var logic_steps: int = 0
## Гирлянды (#1525): огоньки бегут по ниткам фонариков в такт логики — от фонариков на луче.
var garlands: Garlands = Garlands.new()
var _clocked: Array = []
## Больше стольких тактов за кадр не догоняем: часы клиента прыгнули по пакету хоста —
## дальше просто идём с нового места.
const LOGIC_CATCHUP: int = 3


func _init() -> void:
	dirty = true


## Цвет в клетке (0 — луча нет).
func color_at(cell: Vector2i) -> int:
	return int(cells.get(cell, 0))


## Пометить луч устаревшим. Само перестроение — в World._process, не чаще кадра.
func mark_dirty() -> void:
	dirty = true


## Забыть картину луча (загрузка забега): клетки, сегменты и подпись. Без сброса
## подписи перестроение того же самого мира (F5 и сразу F9) решило бы, что ничего не
## изменилось, и оставило бы карту пустой.
func clear() -> void:
	cells.clear()
	strong_cells.clear()
	garlands.clear()
	lit_doors.clear()
	segments.clear()
	break_points.clear()
	hit_sources.clear()
	_sig = 0
	changed += 1
	dirty = true


## Источники, чьи сильные лучи кончаются в постройке клетки cell (пусто — никто не светит).
func sources_of(cell: Vector2i) -> Array:
	return hit_sources.get(cell.y * World.W + cell.x, [])


## Часы логики: догнать такт по времени забега. Первый раз, новый забег, загрузка и
## большой скачок вперёд — встать на нужный такт без шагов. Часы чуть отстали назад
## (поправка клиента по пакету хоста, ≤ LOGIC_BACK тактов) — подождать, чтобы не
## считать такт дважды; дальше назад — это уже новые часы, встать на них.
const LOGIC_BACK: int = 2


func clock(game_time: float) -> void:
	_sync_machines()
	var want: int = int(floor(game_time * float(Balance.LOGIC_HZ)))
	if logic_tick < 0 or want < logic_tick - LOGIC_BACK or want > logic_tick + 4 * Balance.LOGIC_HZ:
		logic_tick = want
		return
	var n: int = 0
	while logic_tick < want and n < LOGIC_CATCHUP:
		logic_tick += 1
		n += 1
		logic_steps += 1
		for m in _clocked:
			if is_instance_valid(m) and not m.is_queued_for_deletion():
				m.logic_step(logic_tick)
		# Гирлянды читают луч последнего перестроения — как задержка и защёлка.
		garlands.step(logic_tick, cells, changed)
	if logic_tick < want:
		logic_tick = want


## Перестроить карту и сегменты. Повторяет проход, пока карта цветов меняется,
## не больше MAX_PASSES. Без преобразователей хватает одного прохода.
## Смеситель видит все входы только после полного прохода, поэтому перед
## каждым проходом его inputs сбрасывается, а выход стабилен со второго.
## Возвращает мкс. Лишний вызов без изменений карты changed не растит.
func rebuild() -> int:
	_sync_machines()
	var t0: int = Time.get_ticks_usec()
	dirty = false
	var next_cells: Dictionary = {}
	var next_segs: Array = []
	var next_breaks: Array[Dictionary] = []
	var prev_sig: int = -1
	# Все проходы одного rebuild синхронны. Меняются входы смесителей,
	# координаты машин и их занятость за это время остаются теми же.
	_fill_occ()
	var passes: int = MAX_PASSES if _passers > 0 else 1
	var kept: Array = []
	for _pass in passes:
		_reset_pass_inputs()
		next_segs = []
		next_breaks = []
		_lit_doors_pass = {}
		_adj_hits = {}
		_hit_src_pass = {}
		_hit_sig = 0
		_trace(next_segs, next_breaks)
		# Вход в соседнюю постройку — сегмент нулевой длины, его в списке нет. Без _hit_sig
		# «смеситель → задержка» вплотную давал ту же подпись, проходы кончались рано, и
		# задержка так и не видела вход.
		var sig: int = _seg_sig(next_segs) ^ _break_sig(next_breaks) ^ _hit_sig
		kept = next_segs
		if sig == prev_sig:
			break
		prev_sig = sig
	hit_sources = _hit_src_pass
	# Карта не изменилась — словарь клеток и сегменты те же. Горячий путь кадра
	# не собирает 500 ключей Vector2i заново.
	if prev_sig == _sig:
		last_rebuild_us = Time.get_ticks_usec() - t0
		return last_rebuild_us
	_sig = prev_sig
	changed += 1
	_cells_from_segs(next_cells, kept)
	cells = next_cells
	lit_doors = _lit_doors_pass
	segments = kept
	break_points = next_breaks
	_deliver(kept)
	last_rebuild_us = Time.get_ticks_usec() - t0
	return last_rebuild_us


func _break_sig(points: Array) -> int:
	var h: int = points.size() * 53
	for p in points:
		var c: Vector2i = p["cell"]
		h = (h * 33) ^ (c.x * 73856093) ^ (c.y * 19349663) ^ (int(p["color"]) << 4)
		h ^= 1 if str(p["reason"]) == "budget" else 2
		if p.has("reach"):
			h ^= hash(p["reach"])
	return h


func _seg_sig(segs: Array) -> int:
	var h: int = segs.size() * 97
	for s in segs:
		h = (h * 33) ^ (int(s["from"].x) * 73856093) ^ (int(s["from"].y) * 19349663)
		h ^= (int(s["to"].x) * 83492791) ^ int(s["to"].y) ^ (int(s["color"]) << 8) ^ int(s["air"])
		if bool(s.get("faint", false)):
			h ^= 0x5A5A5A
	return h


## Клетки луча — прямые отрезки сегментов, не список индексов из горячего цикла.
func _cells_from_segs(into: Dictionary, segs: Array) -> void:
	into.clear()
	strong_cells = {}
	for s in segs:
		var step: Vector2i = DIR[int(s["dir"]) & 7]
		var x: int = int(s["from"].x) + step.x
		var y: int = int(s["from"].y) + step.y
		var col: int = int(s["color"])
		var strong: bool = not bool(s.get("faint", false))
		for _i in int(s["air"]):
			var c: Vector2i = Vector2i(x, y)
			into[c] = int(into.get(c, 0)) | col
			if strong:
				strong_cells[c] = int(strong_cells.get(c, 0)) | col
			x += step.x
			y += step.y


## Постройка появилась или исчезла: список источников обновит _sync_machines, когда он понадобится.
## Сразу собирать его нельзя: кто ставит или убирает сотни построек разом (заливка области, цепь
## бомб, загрузка), тот платил бы полным проходом по всем постройкам за каждую.
func note_machines() -> void:
	_stale = true
	dirty = true


## Обновить список источников, если постройки менялись.
func _sync_machines() -> void:
	if not _stale:
		return
	_stale = false
	_emitters.clear()
	_receivers.clear()
	_clocked.clear()
	_passers = 0
	for m in World.machines.values():
		if not is_instance_valid(m) or m.is_queued_for_deletion():
			continue
		if m.has_method("beam_emit"):
			_emitters.append(m)
		if m.has_method("logic_step"):
			_clocked.append(m)
		if m.has_method("beam_receive"):
			_receivers.append(m)
		# Зеркало, смеситель, призма: beam_pass и проход, пока карта не успокоится.
		# Маяк beam_pass имеет, но луч гасит — в _passers его не кладём. Горелку (beam_end) — тоже.
		if m.has_method("beam_pass") and bool(m.get("beam_passer")) and not bool(m.get("beam_end")):
			_passers += 1
	_fill_occ()


func _fill_occ() -> void:
	var n: int = World.W * World.H
	# Стираем ровно то, что записали в прошлый раз (_occ_used), а не по списку машин:
	# generate() и смена сцены сносят машины через queue_free, и словарь уже пуст — клетки
	# снятых построек остались бы, и луч обрывался бы на воздухе.
	if _occ.size() != n:
		_occ = PackedInt32Array()
		_occ.resize(n)
	else:
		for at in _occ_used:
			_occ[at] = 0
	_occ_used.clear()
	_occ_nodes = [null, null]
	for m in World.machines.values():
		if not is_instance_valid(m) or m.is_queued_for_deletion():
			continue
		var c: Vector2i = m.cell
		if not World.in_bounds(c.x, c.y):
			continue
		# Постройка без beam_passer гасит луч (код 1). Маяк — тоже: башня конец линии.
		# Пропускающая — код ≥ 2 и узел в _occ_nodes: горячий цикл не ищет машину в словаре.
		var passer: bool = m.get("beam_passer") == true
		_occ_used.append(c.y * World.W + c.x)
		if m.has_method("beam_pass") and passer:
			_occ_nodes.append(m)
			_occ[c.y * World.W + c.x] = _occ_nodes.size() - 1
		else:
			_occ[c.y * World.W + c.x] = 1


## Тонкий ли луч, что сейчас входит в постройку (спрашивают из beam_pass): тонким огонёк подаёт
## знак, а силы в нём нет — ночную смену (Workplace) он не освещает.
func thin_now() -> bool:
	return _tracing_faint


## Смеситель копит входы за проход. Перед следующим — чистый лист,
## иначе цвет прошлого прохода останется в смеси навсегда.
func _reset_pass_inputs() -> void:
	for i in range(2, _occ_nodes.size()):
		var m = _occ_nodes[i]
		if is_instance_valid(m) and m.has_method("beam_reset_inputs"):
			m.beam_reset_inputs()


func _trace(next_segs: Array, breaks: Array[Dictionary]) -> void:
	# Луч — RAY чисел: x, y, dir, color, left, len, budget, faint, src.
	# budget — длина у источника этого луча (24 или 32). Зеркало и призма
	# стоят свою клетку и отдельной платы не берут: left после них — остаток.
	# Смеситель смотрит на budget, не на left: белый выход — всегда 32.
	var q: PackedInt32Array = PackedInt32Array()
	var break_index: Dictionary = {}
	var steps: int = 0
	var solid: PackedByteArray = World._solid_tbl
	var tiles: PackedByteArray = World.tiles
	var w: int = World.W
	var h: int = World.H
	if _emitters.is_empty() and not World.machines.is_empty():
		_stale = true
		_sync_machines()
	for ei in _emitters.size():
		var m = _emitters[ei]
		if not is_instance_valid(m) or m.is_queued_for_deletion():
			continue
		var emitted: Array = m.beam_emit()
		for e in emitted:
			if not (e is Array) or e.size() < 3:
				continue
			var length: int = int(e[2])
			if length <= 0:
				continue
			q.append(m.cell.x)
			q.append(m.cell.y)
			q.append(int(e[0]) & 7)
			q.append(int(e[1]) & 7)
			q.append(length)
			q.append(length)
			q.append(length)
			q.append(1 if e.size() >= 4 and bool(e[3]) else 0)
			q.append(ei)
			if q.size() >= MAX_RAYS * RAY:
				break
		if q.size() >= MAX_RAYS * RAY:
			break
	_seen.clear()
	var ri: int = 0
	while ri < q.size() and steps < MAX_STEPS:
		var x: int = q[ri]
		var y: int = q[ri + 1]
		var dir: int = q[ri + 2]
		var color: int = q[ri + 3]
		var left: int = q[ri + 4]
		var length: int = q[ri + 5]
		# Нулевая сила не маскируется: такой луч в очередь не кладут.
		if length <= 0 or left <= 0:
			continue
		var budget: int = q[ri + 6]
		var faint: int = q[ri + 7]
		var src: int = q[ri + 8]
		ri += RAY
		if color == 0:
			continue

		var step: Vector2i = DIR[dir & 7]
		var sx: int = step.x
		var sy: int = step.y
		var thin: bool = faint != 0
		_tracing_faint = thin

		var fx: int = x
		var fy: int = y
		var seg_left: int = left
		var walked: int = 0
		while left > 0 and steps < MAX_STEPS:
			steps += 1
			var nx: int = x + sx
			var ny: int = y + sy
			if nx < 0 or ny < 0 or nx >= w or ny >= h:
				# Край мира — та же стена: искра на последней освещённой клетке.
				if walked > 0:
					_add_break(breaks, break_index, Vector2i(x, y), color, "wall")
				_close_seg(next_segs, Vector2i(fx, fy), Vector2i(x, y), dir, color, seg_left, length, walked, thin)
				break
			var nidx: int = ny * w + nx
			# Наискосок сквозь угол двух стен не идём: обе боковые клетки
			# должны быть воздухом. Одна стена на углу — луч ещё проходит.
			if sx != 0 and sy != 0 and _corner_blocked(x, y, sx, sy, w, h, solid, tiles):
				if walked > 0:
					_add_break(breaks, break_index, Vector2i(x, y), color, "wall")
				_close_seg(next_segs, Vector2i(fx, fy), Vector2i(x, y), dir, color, seg_left, length, walked, thin)
				break
			var occ: int = _occ[nidx]
			if occ != 0:
				_close_seg(next_segs, Vector2i(fx, fy), Vector2i(x, y), dir, color, seg_left, length, walked, thin)
				if occ >= 2 and q.size() < MAX_RAYS * RAY:
					var node = _occ_nodes[occ]
					# Тонкий луч огонька — только логике и оптике (beam_logic): накопитель
					# его не копит, он гаснет в корпусе, как в глушителе.
					if is_instance_valid(node) and (not thin or bool(node.get("beam_logic"))):
						_hit_sig = (_hit_sig * 31) ^ (nidx * 8 + (dir & 7)) ^ (color << 24) ^ (int(thin) << 28)
						var outs: Array = node.beam_pass(dir, color)
						# Клетка зеркала/призмы — и есть плата. Остаток left
						# ещё не вычел шаг в эту клетку: вычитаем его здесь.
						# Смеситель задаёт бюджет сам (белый — 32 минус его плата).
						var out_left: int = left - 1
						var out_budget: int = budget
						if node.has_method("beam_out_budget"):
							out_budget = int(node.beam_out_budget(budget))
							out_left = out_budget
						elif not thin and node.has_method("beam_halves") and node.beam_halves():
							out_left = (out_left + 1) >> 1
						if out_left <= 0:
							# Честный обрыв: в очередь луч с нулём не кладём.
							_add_break(breaks, break_index, Vector2i(nx, ny), color, "budget")
						else:
							var span: int = out_left
							for o in outs:
								if q.size() >= MAX_RAYS * RAY or not (o is Array) or o.size() < 2:
									break
								if int(o[1]) == 0:
									continue
								var ray_key: int = (((nidx * 8 + (int(o[0]) & 7)) * 8 + (int(o[1]) & 7)) * 2 + faint) * 65536 + src
								if int(_seen.get(ray_key, 0)) >= out_left:
									continue
								_seen[ray_key] = out_left
								q.append(nx)
								q.append(ny)
								q.append(int(o[0]) & 7)
								q.append(int(o[1]) & 7)
								q.append(out_left)
								q.append(span)
								q.append(out_budget)
								q.append(faint)
								q.append(src)
				elif occ == 1:
					# Глушитель (маяк, горелка): конец линии, не обрыв в воздухе. Приёмнику
					# вплотную отрезка нет — цвет ему запоминаем отдельно (тонкий не кормит).
					if not thin:
						_adj_hits[nidx] = int(_adj_hits.get(nidx, 0)) | color
						_hit_sig = (_hit_sig * 31) ^ (nidx * 8 + (dir & 7)) ^ (color << 24) ^ (1 << 30)
						# Кто дотянулся: источник этого луча — в список приёмника.
						if src >= 0 and src < _emitters.size():
							var from: Array = _hit_src_pass.get(nidx, [])
							if not from.has(_emitters[src]):
								from.append(_emitters[src])
							_hit_src_pass[nidx] = from
				break
			var tid: int = tiles[nidx]
			if solid[tid] != 0:
				# Упирается в породу: линия доходит до стены, сквозь неё не идёт.
				# Искра — на клетке стены, у грани, куда пришёл луч. Закрытая дверь
				# на луче — не искра, а «позвонил в дверь»: World её откроет.
				if tid == IDs.T.LIGHT_DOOR:
					_lit_doors_pass[nidx] = true
					# Источник вплотную к двери — отрезок нулевой длины, в подписи его нет:
					# без этого задержка у самой двери её не открывала (ролик «Страж рассвета»).
					_hit_sig = (_hit_sig * 31) ^ (nidx * 8 + (dir & 7)) ^ (1 << 29)
				else:
					_add_break(breaks, break_index, Vector2i(nx, ny), color, "wall", dir, left - 1)
				_close_seg(next_segs, Vector2i(fx, fy), Vector2i(nx, ny), dir, color, seg_left, length, walked, thin)
				break
			# Открытая дверь на луче держится, пока луч идёт сквозь неё.
			if tid == IDs.T.LIGHT_DOOR_OPEN:
				_lit_doors_pass[nidx] = true
			# Воздух и жидкость. Клетка источника в карту не пишется — луч из носика.
			x = nx
			y = ny
			left -= 1
			walked += 1
		if walked > 0 and left <= 0:
			# Бюджет кончился в воздухе: маркер в последней освещённой клетке.
			_add_break(breaks, break_index, Vector2i(x, y), color, "budget")
			next_segs.append(_seg(fx, fy, x, y, dir, color, seg_left, length, walked, thin))


## Цвет, который упёрся в постройку: OR всех входов. Сообщаем только если карта
## реально сменилась — иначе маяк сбрасывал бы перезарядку на каждом кадре.
## Диагональный шаг сквозь угол: обе боковые клетки твёрдые — щели нет.
## Одна стена на углу луч не закрывает (как копка: касание угла — не стена).
func _corner_blocked(x: int, y: int, sx: int, sy: int, w: int, h: int, solid: PackedByteArray, tiles: PackedByteArray) -> bool:
	var ax: int = x + sx
	var ay: int = y
	var bx: int = x
	var by: int = y + sy
	if ax < 0 or ay < 0 or ax >= w or ay >= h:
		return true
	if bx < 0 or by < 0 or bx >= w or by >= h:
		return true
	return solid[tiles[ay * w + ax]] != 0 and solid[tiles[by * w + bx]] != 0


func _deliver(segs: Array) -> void:
	if _receivers.is_empty():
		return
	var hit: Dictionary = {}
	var w: int = World.W
	var hgt: int = World.H
	for s in segs:
		# Тонкий луч огонька маяк, ядро и грядку не кормит: он только для логики.
		if bool(s.get("faint", false)):
			continue
		# Конец линии для рисования может лежать в стене. За её дальней
		# гранью приёмник света уже не получает.
		if World.is_solid_cell(s["to"]):
			continue
		var step: Vector2i = DIR[int(s["dir"]) & 7]
		var x: int = int(s["to"].x) + step.x
		var y: int = int(s["to"].y) + step.y
		if x < 0 or y < 0 or x >= w or y >= hgt:
			continue
		var key: int = y * w + x
		hit[key] = int(hit.get(key, 0)) | int(s["color"])
	for key in _adj_hits:
		hit[key] = int(hit.get(key, 0)) | int(_adj_hits[key])
	for m in _receivers:
		if not is_instance_valid(m) or m.is_queued_for_deletion():
			continue
		var c: Vector2i = m.cell
		if not World.in_bounds(c.x, c.y):
			continue
		m.beam_receive(int(hit.get(c.y * w + c.x, 0)))


func _add_break(breaks: Array[Dictionary], index: Dictionary, cell: Vector2i, color: int, reason: String,
		dir: int = -1, remaining: int = 0) -> void:
	if color == 0:
		return
	# Тонкий луч огонька кончается в воздухе по своей природе: это не обрыв, о котором
	# надо кричать, — без искры и без «Свет не дотянулся».
	if _tracing_faint:
		return
	var key := Vector3i(cell.x, cell.y, color if reason == "wall" else -color)
	if index.has(key):
		if color == W and dir >= 0:
			var existing: Dictionary = index[key]
			var reach: Dictionary = existing.get("reach", {})
			reach[dir] = maxi(remaining, int(reach.get(dir, 0)))
			existing["reach"] = reach
		return
	var point := {
		"cell": cell,
		"color": color,
		"reason": reason,
		"marker": "искра" if reason == "wall" else "обрыв",   # i18n: нет — метка точки для проверок (beam_turns), на экран не выходит
	}
	if color == W and dir >= 0:
		point["reach"] = {dir: remaining}
	index[key] = point
	breaks.append(point)


func _close_seg(segs: Array, from: Vector2i, to: Vector2i, dir: int, color: int, seg_left: int, length: int, air: int,
		thin: bool = false) -> void:
	# Нулевая длина и нулевая сила не рисуются и в карту не входят.
	if air <= 0 or length <= 0 or seg_left <= 0:
		return
	segs.append(_seg(from.x, from.y, to.x, to.y, dir, color, seg_left, length, air, thin))


func _seg(fx: int, fy: int, tx: int, ty: int, dir: int, color: int, seg_left: int, length: int, air: int,
		thin: bool = false) -> Dictionary:
	var s: Dictionary = {
		"from": Vector2i(fx, fy),
		"to": Vector2i(tx, ty),
		"dir": dir,
		"color": color,
		"air": air,
		"strength": clampf(float(seg_left) / float(maxi(1, length)), 0.0, 1.0),
	}
	if thin:
		s["faint"] = true
	return s
