class_name OrderBox
extends Chest
## Ящик заказа (docs/workers.md § 3, docs/adr/0007-farm-orders.md): сундук с числами. В окне под
## ячейками — ряд «что держать»: до ROWS вещей, у каждой число. Работники рядом (не дальше
## WORK_CHEST_CELLS клеток) кладут в ящик только заказанное и не больше числа: мастер у
## верстака делает вещь, пока её меньше, чем заказано, корзина собирает плод, тележка везёт
## груз — и встают: «заказ выполнен». Так у хозяйства появилось слово «сколько»: раньше каждый
## работал до упора, пока есть сырьё и место, и резерв делали расстоянием (разбор хозяйства,
## декабрь 2026: «можно указать количество — сколько и чего мы хотим там иметь, и работники
## сами это делают», владелец).
##
##   * Образец заказа — вещь из рюкзака или из самого ящика: её кладут в ячейку ряда, вещь
##     остаётся у хозяина. Или из списка: тап по пустой ячейке с пустой лапой — поверх окна
##     ящика окно образца (SamplePanel) с тем, что герой держал в лапах, умеет делать лапками
##     и что лежит в ящике (order_choices); второй тап по выбранной ячейке — тот же список с
##     «убрать заказ».
##   * Число — кнопками «−» и «+» по лесенке STEPS; «−» на единице снимает заказ.
##   * Берут из ящика, как из сундука: покупатель у прилавка, ракета, мастер (припасы),
##     тележка за спиной, хозяин. Руками хозяин кладёт что угодно: лишнее просто лежит.
##   * Над ящиком — значок первой ненабранной вещи и «6/10».
## Считает хост; клиенту — хвост net_state: заказы и сколько каждой вещи уже лежит (ячейки
## закрытого сундука клиенту не идут).
##
## При ящике — место носильщика (WorkCarrier, ADR-007, этап 2): не постройка, его держит сам
## ящик, как прилавок — продавца. Носильщик несёт нехватку из сундуков всей зоны копилки.
##
## Нехватка мастера — тоже заказ (ADR-007, этап 3): у мастера рядом заказ в этом ящике, а припаса
## на него не хватает — ящик сам дописывает строку на припас в свободную ячейку ряда (auto_row).
## Её подхватывают те, кто и так работает с ящиком: носильщик несёт припас из зоны копилки,
## верстак, который этот припас делает, делает его по заказу, тележка и гондола везут. Заказ набран
## — строка уходит сама. Своя строка хозяина главнее: её не трогают, а «−» и «+» делают
## автоматическую строку своей. Табличка над ящиком и датчик «ЯЩИК» смотрят на заказы хозяина.

## Сколько вещей можно заказать в одном ящике.
const ROWS: int = 4
## Самое большое число заказа: одна стопка.
const MAX_COUNT: int = 99
## Число нового заказа.
const DEFAULT_COUNT: int = 10
## Лесенка чисел: «+» ставит следующее, «−» — предыдущее.
const STEPS: Array[int] = [1, 2, 3, 4, 5, 6, 8, 10, 12, 15, 20, 25, 30, 40, 50, 60, 80, 99]
## Команды окна (InvOp.NEURON: клетка, действие u8, аргумент u8). Номер ячейки ряда — в самом
## действии: ACT_PICK + ряд, ACT_MORE + ряд, ACT_LESS + ряд.
const ACT_PICK: int = 1    ## образец — вещь из ячейки arg (бит ARG_FROM_BOX — ячейка этого ящика, иначе рюкзака)
const ACT_MORE: int = 5
const ACT_LESS: int = 9
const ARG_FROM_BOX: int = 0x80
## Вещь заказа из списка: действие ACT_LIST + ряд × LIST_HI + старшие биты номера вещи, аргумент —
## младшие восемь (list_act, list_arg). Номер IDs.I.NONE — убрать заказ ряда.
const ACT_LIST: int = 16
const LIST_HI: int = 16
## Запись ряда в хвосте сети: вещь u16 · число u8 · лежит u8.
const NET_ROW: int = 4
## Раз в столько секунд ящик сверяет, сколько заказанного в нём лежит (табличка над ним).
const LOOK_EVERY: float = 0.25
## Раз в столько секунд хост пересчитывает автоматические строки (нехватка мастеров рядом).
const DERIVE_EVERY: float = 1.0
## Сколько звеньев цепочки идёт назад: припас мастера (1) и припас того, кто этот припас делает (2).
const AUTO_DEPTH: int = 2
## Бит «строка автоматическая» в байте числа записи ряда (число заказа — до MAX_COUNT, 7 бит).
const NET_AUTO: int = 0x80

const C_WOOD: Color = Color("#A86E44")
const C_WOOD_D: Color = Color("#7A4A2C")
const C_BAND: Color = Color("#5E8A5A")
const C_BAND_HI: Color = Color("#86B07C")
const C_PAPER: Color = Color("#FFF2D8")
const C_INK: Color = Color("#6A5646")
const C_TICK: Color = Color("#3FAE5A")
const C_PLATE: Color = Color(0.13, 0.10, 0.13, 0.88)
const C_GOLD: Color = Color("#FFD24A")
const C_DONE: Color = Color("#7BE08A")

## Заказы по ячейкам ряда: вещь (IDs.I.NONE — ячейка пуста) и сколько держать.
var want_id: PackedInt32Array = PackedInt32Array()
var want_n: PackedInt32Array = PackedInt32Array()
## Ячейка ряда занята автоматической строкой (1): её дописал ящик — припас для мастера рядом
## (derive). Хозяин такую строку не ставил; в сохранение она не идёт, клиенту — бит NET_AUTO.
var auto_row: PackedByteArray = PackedByteArray()
## Хост: что уже делают для этого ящика (вещь → сколько): мастер взял припасы и стучит.
## Пока вещь в работе, второй мастер за ту же не берётся. В сохранение не идёт.
var _promised: Dictionary = {}
## Клиент: сколько заказанного лежит, по ячейкам ряда (из хвоста сети).
var _net_have: PackedInt32Array = PackedInt32Array()
var _look_t: float = 0.0
var _look_sig: int = -1
var _derive_t: float = 0.0
## Место носильщика при ящике (WorkCarrier): в World.machines его нет, в рабочие места мира его
## добавляет Workers.places().
var carrier: WorkCarrier = null


func _init() -> void:
	super()   # слоты сундука: свой _init базовый сам не зовёт
	kind = "OrderBox"
	beam_passer = true   # луч доходит до beam_pass: это приказ носильщику
	beam_logic = true
	carrier = WorkCarrier.new()
	carrier.box = self
	add_child(carrier)
	want_id.resize(ROWS)
	want_n.resize(ROWS)
	auto_row.resize(ROWS)
	_net_have.resize(ROWS)
	for k in ROWS:
		want_id[k] = IDs.I.NONE
		want_n[k] = 0
		auto_row[k] = 0
		_net_have[k] = 0


# ------------------------------------------------------------------ СВЕТ (ADR-036)

## Луч у ящика — приказ его носильщику: красный — «стой», зелёный — «сюда», сильный белый —
## ночная смена. Мастера, корзину и тележку у ящика он не трогает: у них свой свет.
func beam_reset_inputs() -> void:
	carrier.beam_reset_inputs()


func beam_pass(in_dir: int, color: int) -> Array:
	return carrier.beam_pass(in_dir, color)


# ------------------------------------------------------------------ ЗАКАЗЫ

## Ячейка ряда, где заказана вещь id (−1 — не заказана).
func row_of(id: int) -> int:
	if id == IDs.I.NONE:
		return -1
	for k in ROWS:
		if want_id[k] == id:
			return k
	return -1


func ordered(id: int) -> bool:
	return row_of(id) >= 0


## Сколько вещи id заказано держать (0 — не заказана).
func target(id: int) -> int:
	var k: int = row_of(id)
	return want_n[k] if k >= 0 else 0


## Сколько вещи id лежит в ящике. Клиент знает это только про заказанное — из хвоста сети.
func have(id: int) -> int:
	if Net.is_client():
		var k: int = row_of(id)
		return _net_have[k] if k >= 0 else 0
	var n: int = 0
	for s in slots:
		if not s.is_empty() and s.id == id:
			n += s.count
	return n


## Сколько вещи id можно положить по заказу прямо сейчас: число минус то, что уже лежит.
func room(id: int) -> int:
	return maxi(0, target(id) - have(id))


## Сколько вещи id ещё нужно принести или сделать: без того, что уже в работе у мастера.
func wants(id: int) -> int:
	return maxi(0, room(id) - int(_promised.get(id, 0)))


## Мастер взялся сделать n штук id для этого ящика (хост).
func promise(id: int, n: int) -> void:
	if n > 0:
		_promised[id] = int(_promised.get(id, 0)) + n


## Мастер закончил или бросил работу: обещанное снято.
func unpromise(id: int, n: int) -> void:
	var left: int = int(_promised.get(id, 0)) - n
	if left > 0:
		_promised[id] = left
	else:
		_promised.erase(id)


## Сколько вещей заказано — вместе с автоматическими строками (их тоже несут и делают).
func order_count() -> int:
	var n: int = 0
	for k in ROWS:
		if want_id[k] != IDs.I.NONE:
			n += 1
	return n


## Ячейка k занята строкой хозяина (не автоматической).
func own_row(k: int) -> bool:
	return k >= 0 and k < ROWS and want_id[k] != IDs.I.NONE and auto_row[k] == 0


## Ячейка k занята автоматической строкой — припасом для мастера рядом (derive).
func auto_at(k: int) -> bool:
	return k >= 0 and k < ROWS and want_id[k] != IDs.I.NONE and auto_row[k] != 0


## Сколько вещей заказал сам хозяин.
func own_count() -> int:
	var n: int = 0
	for k in ROWS:
		if own_row(k):
			n += 1
	return n


## Первая ячейка ряда с заказом хозяина, которого ещё не хватает (−1 — всё набрано или заказов
## нет). Автоматические строки — помощь мастеру, а не заказ: на табличку и датчик они не влияют.
func first_open() -> int:
	for k in ROWS:
		if own_row(k) and have(want_id[k]) < want_n[k]:
			return k
	return -1


## Все заказы хозяина набраны (и хоть один есть).
func done() -> bool:
	return own_count() > 0 and first_open() < 0


## «ПУСТО» для датчика вплотную: заказ хозяина есть, но не набран.
func sense_low() -> bool:
	return own_count() > 0 and first_open() >= 0


## Ячейка ряда для таблички и подсказки: первая ненабранная строка хозяина, а всё набрано —
## первая строка хозяина. Автоматические строки на табличку не попадают.
func shown_row() -> int:
	var k: int = first_open()
	if k >= 0:
		return k
	for i in ROWS:
		if own_row(i):
			return i
	return -1


## «стекло 6/10» — заказ ячейки k ("" — ячейка пуста).
func row_text(k: int) -> String:
	if k < 0 or k >= ROWS or want_id[k] == IDs.I.NONE:
		return ""
	return "%s %d/%d" % [Tr.lower(tr(DB.item_name(want_id[k]))), have(want_id[k]), want_n[k]]


## Положить заказанное: не больше, чем не хватает до числа. Возвращает, сколько не взяли.
## Так кладут работники и постройки; хозяин руками кладёт мимо этого правила — в ячейки.
func put(id: int, n: int) -> int:
	var take: int = mini(n, room(id))
	if take <= 0:
		return n
	var left: int = Inventory.stack_into(slots, id, take)
	if left != take:
		queue_redraw()
	return n - (take - left)


## Постройки (пресс, грядка, тележка) кладут в ящик заказа по тому же правилу.
func receive_item(item_id: int, count: int) -> int:
	return put(item_id, count)


## Можно ли заказать вещь id: настоящая, не снятая и не прокатная (прокатное живёт в рюкзаке).
static func can_order(id: int) -> bool:
	return id != IDs.I.NONE and DB.item_defs.has(id) and not DB.item_legacy(id) and not Balance.rented(id)


## Поставить образец id в ячейку ряда row (хост и одиночная). Возвращает строку для окна —
## ключ или Tr.pack: что теперь заказано — или почему так нельзя.
func set_order(row: int, id: int) -> String:
	if row < 0 or row >= ROWS:
		return ""
	# Ответ — ключ или Tr.pack: заказ меняет и герой клиента (InvOp.NEURON) — переведёт он сам,
	# окно рюкзака показывает Tr.shown (ADR-013, Л3з).
	if not can_order(id):
		return "Такую вещь заказать нельзя."   # i18n: таблица
	var name: String = Tr.word(DB.item_name(id), true)
	var other: int = row_of(id)
	if other >= 0 and other != row:
		if not auto_at(other):
			return Tr.pack("Вещь «%s» уже заказана в соседней ячейке: число меняй там.", [name])
		# Ту же вещь ящик заказал сам: теперь её заказывает хозяин — автоматическая строка уходит.
		_clear_row(other)
	if want_id[row] != id or auto_row[row] != 0:
		want_id[row] = id
		want_n[row] = DEFAULT_COUNT
		auto_row[row] = 0
	_look_sig = -1
	queue_redraw()
	# Обещать «несут и делают» можно, только если есть кому: иначе окно сразу называет причину.
	var trouble: String = FarmBoard.order_trouble(self, id) if have(id) < want_n[row] else ""
	if trouble != "":
		return Tr.join([Tr.pack("Заказ: %s × %d.", [name, want_n[row]]), Tr.pack("Пока не несут: %s.", [trouble])], " ")
	return Tr.pack("Заказ: %s × %d. Работники рядом несут и делают, пока не станет столько.", [name, want_n[row]])


## Изменить число заказа в ячейке row по лесенке STEPS: up — больше, иначе меньше; «меньше» на
## единице снимает заказ. Возвращает строку для окна — ключ или Tr.pack.
func step(row: int, up: bool) -> String:
	if row < 0 or row >= ROWS:
		return ""
	if want_id[row] == IDs.I.NONE:
		return "Сначала положи в ячейку ряда вещь из рюкзака: это образец заказа."   # i18n: таблица
	var name: String = Tr.word(DB.item_name(want_id[row]), true)
	# Автоматическая строка, которую хозяин тронул, становится его: дальше число держит он.
	auto_row[row] = 0
	var n: int = want_n[row]
	if up:
		if n >= MAX_COUNT:
			return Tr.pack("Больше %d в один ящик не заказать.", [MAX_COUNT])
		for v in STEPS:
			if v > n:
				n = v
				break
	else:
		var lower: int = 0
		for v in STEPS:
			if v < n:
				lower = v
		if lower <= 0:
			want_id[row] = IDs.I.NONE
			want_n[row] = 0
			_look_sig = -1
			queue_redraw()
			return Tr.pack("Заказ снят: %s.", [name])
		n = lower
	want_n[row] = n
	_look_sig = -1
	queue_redraw()
	return Tr.pack("Заказ: %s × %d.", [name, n])


# ------------------------------------------------------------------ НЕХВАТКА МАСТЕРА — ТОЖЕ ЗАКАЗ

## Хост: пересчитать автоматические строки (ADR-007, этап 3). Мастер рядом делает вещь, заказанную
## в этом ящике, а припаса на неё не хватает — ящик заказывает припас сам: столько, сколько нужно
## на весь оставшийся заказ, минус то, что уже лежит у мастера в других сундуках рядом. Второе
## звено: мастер рядом делает такой припас, а ему самому чего-то не хватает, — заказывается и это.
## Строки хозяина ящик не трогает; свободных ячеек нет — новой строки нет. Зовут _process раз в
## DERIVE_EVERY секунд и хозяйство на бумаге (AwayFarm) перед каждым шагом.
func derive() -> void:
	if not Net.is_authority() or is_queued_for_deletion():
		return
	var need: Dictionary = {}     # припас → сколько держать в ящике
	var order: Array = []         # припасы в том порядке, в каком нашлись: так встают в ячейки
	var asked: Dictionary = {}    # вещи, ради которых ищем мастеров: сначала заказы хозяина
	for k in ROWS:
		if own_row(k):
			asked[want_id[k]] = true
	var benches: Array = _benches_near()
	for depth in AUTO_DEPTH:
		if asked.is_empty():
			break
		var found: Dictionary = {}
		for b in benches:
			var bench: WorkBench = b
			# Мастер делает всё из своей очереди образцов (WorkBench.queue).
			for q in bench.queue:
				var s: int = int(q)
				if not asked.has(s):
					continue
				# Заказ хозяина мастер выполняет для ближнего ящика, где эту вещь ждут: нехватку
				# заказывает тот же ящик, а не каждый ящик вокруг.
				if depth == 0:
					var boxes: Array = bench.order_boxes(s)
					if boxes.is_empty() or boxes[0] != self:
						continue
				var r: Dictionary = WorkBench.recipe_for(s, null)
				if r.is_empty():
					continue
				var left: int = wants(s) if depth == 0 else maxi(0, int(need.get(s, 0)) - have(s) - int(_promised.get(s, 0)))
				if left <= 0:
					continue
				var batches: int = ceili(float(left) / float(maxi(1, int(r["amount"]))))
				for key in r["in"].keys():
					var x: int = int(key)
					if x == s or (row_of(x) >= 0 and not auto_at(row_of(x))):
						continue   # вещь, которую делают, и то, что хозяин заказал сам, — не трогаем
					if not can_order(x):
						continue
					var elsewhere: int = maxi(0, bench.supply_near(x) - have(x))
					var n: int = batches * int(r["in"][key]) - elsewhere
					if n <= 0:
						continue
					if not need.has(x):
						order.append(x)
					need[x] = mini(MAX_COUNT, int(need.get(x, 0)) + n)
					found[x] = true
		asked = found
	_place_auto(need, order)


## Хост: автоматические строки — как в need (припас → число): лишние уходят, нужные остаются в
## своих ячейках с новым числом, новые встают в свободные ячейки по порядку order.
func _place_auto(need: Dictionary, order: Array) -> void:
	var changed: bool = false
	var left: Dictionary = need.duplicate()
	for k in ROWS:
		if auto_row[k] == 0:
			continue
		var id: int = want_id[k]
		if left.has(id):
			if want_n[k] != int(left[id]):
				want_n[k] = int(left[id])
				changed = true
			left.erase(id)
		else:
			_clear_row(k)
			changed = true
	for id in order:
		if not left.has(id):
			continue
		var k: int = _free_row()
		if k < 0:
			break
		want_id[k] = int(id)
		want_n[k] = int(left[id])
		auto_row[k] = 1
		left.erase(id)
		changed = true
	if changed:
		_look_sig = -1
		queue_redraw()


## Первая свободная ячейка ряда (−1 — все заняты).
func _free_row() -> int:
	for k in ROWS:
		if want_id[k] == IDs.I.NONE:
			return k
	return -1


func _clear_row(k: int) -> void:
	want_id[k] = IDs.I.NONE
	want_n[k] = 0
	auto_row[k] = 0


## Верстаки, с которыми ящик работает «рядом»: он стоит не дальше WORK_CHEST_CELLS клеток от них
## и они берут из него припасы (Workplace.chests — с правилом ушедшего хозяина).
func _benches_near() -> Array:
	var out: Array = []
	var r: int = Balance.WORK_CHEST_CELLS
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var m = World.machines.get(cell + Vector2i(dx, dy))
			if m == null or not is_instance_valid(m) or m.is_queued_for_deletion() or not (m is WorkBench):
				continue
			if not (m as WorkBench).queue.is_empty() and (m as WorkBench).chests().has(self):
				out.append(m)
	return out


## Хозяйство на бумаге (AwayFarm): автоматические строки всех ящиков — перед шагом счёта.
static func derive_all(boxes: Array) -> void:
	for b in boxes:
		if is_instance_valid(b):
			(b as OrderBox).derive()


## Команда окна от героя клиента (InvOps, как у ящика червя): образец или число.
func net_cmd(p, act: int, arg: int) -> String:
	# Ящик хозяина, которого нет в мире, заперт: заказы в нём гость не меняет — иначе работники
	# и тележка хозяина встали бы или делали не то (Chest.settings_denied).
	var denied: String = settings_pack(p)
	if denied != "":
		return denied
	if act >= ACT_PICK and act < ACT_PICK + ROWS:
		var src = slots if (arg & ARG_FROM_BOX) != 0 else (p.inv.slots if p != null and p.get("inv") != null else null)
		var i: int = arg & (ARG_FROM_BOX - 1)
		if src == null or i >= src.size() or (src[i] as ItemStack).is_empty():
			return "В лапе пусто: возьми вещь из рюкзака и положи в ячейку ряда."   # i18n: таблица
		return set_order(act - ACT_PICK, int((src[i] as ItemStack).id))
	if act >= ACT_MORE and act < ACT_MORE + ROWS:
		return step(act - ACT_MORE, true)
	if act >= ACT_LESS and act < ACT_LESS + ROWS:
		return step(act - ACT_LESS, false)
	if act >= ACT_LIST and act < ACT_LIST + ROWS * LIST_HI:
		var k: int = (act - ACT_LIST) / LIST_HI
		return list_pick(p, k, (((act - ACT_LIST) % LIST_HI) << 8) | (arg & 0xFF))
	return ""


# ------------------------------------------------------------------ ВЕЩЬ ЗАКАЗА ИЗ СПИСКА

## Команда окна «вещь id из списка в ячейку row» (клиент → хост, InvOp.NEURON).
static func list_act(row: int, id: int) -> int:
	return ACT_LIST + row * LIST_HI + ((id >> 8) & (LIST_HI - 1))


static func list_arg(id: int) -> int:
	return id & 0xFF


## Что можно выбрать в списке для ячейки row (окно образца поверх окна ящика): у ячейки с заказом
## первая клетка — «убрать заказ» (IDs.I.NONE), дальше по порядку номеров — то, что герой hero
## уже держал в лапах (рюкзак помнит: Inventory.seen_items), что он умеет делать лапками и что
## лежит в самом ящике. Заказать можно только настоящую вещь (can_order).
func order_choices(hero, row: int = -1) -> Array:
	var known: Dictionary = {}
	if hero != null and is_instance_valid(hero) and hero.get("inv") is Inventory:
		for id in (hero.inv as Inventory).seen_items:
			known[int(id)] = true
	for r in DB.recipes:
		if String(r.get("station", "hand")) == "hand" and DB.recipe_unlocked(r, hero):
			known[int(r["out"])] = true
	for s in slots:
		if not (s as ItemStack).is_empty():
			known[int((s as ItemStack).id)] = true
	var ids: Array = []
	for id in known:
		if can_order(int(id)):
			ids.append(int(id))
	ids.sort()
	if row < 0 or row >= ROWS or want_id[row] == IDs.I.NONE:
		return ids
	# Нынешняя вещь ячейки — в списке, даже если герой её не знает: её заказал другой игрок или
	# дописал сам ящик.
	if not ids.has(want_id[row]):
		ids.append(want_id[row])
		ids.sort()
	return [IDs.I.NONE] + ids


## Выбор в списке (хост и одиночная): заказ ячейки row — вещь id из того, что герой p может
## выбрать (order_choices); IDs.I.NONE — убрать заказ. Ответ — ключ или Tr.pack.
func list_pick(p, row: int, id: int) -> String:
	if row < 0 or row >= ROWS:
		return ""
	if id == IDs.I.NONE:
		return drop_order(row)
	if p != null and not order_choices(p, row).has(id):
		return "Такую вещь заказать нельзя."   # i18n: таблица
	return set_order(row, id)


## Убрать заказ ячейки row (хост и одиночная). Ответ — ключ или Tr.pack.
func drop_order(row: int) -> String:
	if row < 0 or row >= ROWS or want_id[row] == IDs.I.NONE:
		return ""
	var name: String = Tr.word(DB.item_name(want_id[row]), true)
	_clear_row(row)
	_look_sig = -1
	queue_redraw()
	return Tr.pack("Заказ снят: %s.", [name])


## Строка окна списка: что заказано в ящике сейчас («стекло 6/10, уголь 0/20»).
func orders_line() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for k in ROWS:
		if want_id[k] != IDs.I.NONE:
			parts.append(row_text(k))
	if parts.is_empty():
		return tr("В этом ящике пока нет заказов.")
	return tr("Заказано: %s.") % ", ".join(parts)


# ------------------------------------------------------------------ ХОЗЯИН И ПОДСКАЗКИ

## Свой ли ящик герою hero (доска хозяйства).
func mine(hero) -> bool:
	return owner_uid >= 0 and owned_by(WormPets.uid_of(hero))


## Подсказка HUD у ящика (вместо «открыть сундук»): коротко — вместе с « · [X] — забрать» она
## должна войти в плашку ПК (сценарий hint_fit меряет её с самым длинным именем вещи).
func chest_hint() -> String:
	var k: int = shown_row()
	if k < 0:
		return tr("[E] — выбрать заказ")
	var more: int = order_count() - 1
	return tr("[E] — заказ · %s%s") % [row_text(k), (" +%d" % more) if more > 0 else ""]


## То же для телефона: одна фраза без « · » (плашка телефона режет подсказку по нему).
func touch_hint() -> String:
	var k: int = shown_row()
	if k < 0:
		return tr("[E] — ящик заказа: выбери в окне, что держать")
	var more: int = order_count() - 1
	return tr("[E] — ящик заказа: %s%s") % [row_text(k), (tr(" и ещё %d") % more) if more > 0 else ""]


# ------------------------------------------------------------------ РИСУНОК

## Клавиша «E» рисуется над табличкой заказа (HUD), а не поверх неё; табличка поднята лесенкой
## (MachinePlates) — и клавиша выше.
func mark_lift() -> float:
	return 15.0 + MachinePlates.lift(self) if shown_row() >= 0 else 0.0


## Табличка над ящиком показывает, сколько заказанного лежит: сверяем изредка — ячейки меняют
## и хозяин в окне, и покупатель, и мастер.
func _process(delta: float) -> void:
	super(delta)
	if Net.is_authority():
		_derive_t -= delta
		if _derive_t <= 0.0:
			_derive_t = DERIVE_EVERY
			derive()
	_look_t -= delta
	if _look_t > 0.0:
		return
	_look_t = LOOK_EVERY
	var sig: int = 0
	for k in ROWS:
		if want_id[k] != IDs.I.NONE:
			sig = sig * 131 + want_id[k] * 7 + want_n[k] * 3 + have(want_id[k]) + 1 + auto_row[k] * 17
	if sig != _look_sig:
		_look_sig = sig
		queue_redraw()


func _draw() -> void:
	# Деревянный ящик с зелёной крышкой, на боку — листок заказа с галочками.
	draw_rect(Rect2(-8.0, -6.0, 16.0, 14.0), C_WOOD_D)
	draw_rect(Rect2(-7.0, -5.0, 14.0, 12.0), C_WOOD)
	draw_rect(Rect2(-7.0, -5.0, 14.0, 3.0), C_BAND)
	draw_rect(Rect2(-7.0, -5.0, 14.0, 1.0), C_BAND_HI)
	draw_rect(Rect2(-5.0, -1.0, 10.0, 8.0), C_WOOD_D)
	draw_rect(Rect2(-4.0, 0.0, 8.0, 6.0), C_PAPER)
	for k in 3:
		var y: float = 1.0 + float(k) * 2.0
		draw_rect(Rect2(-3.0, y, 1.0, 1.0), C_TICK)
		draw_rect(Rect2(-1.0, y, 4.0, 1.0), C_INK)
	if locked_to(Game.player):
		# Ящик другого игрока на выделенном сервере (хозяин в мире или нет): взять из него нельзя —
		# замок в углу.
		_draw_padlock(Vector2(-5.0, -3.0))
	if has_meta("icon") or not PixelCanvas.can_draw():
		return
	refresh_plate()


## Табличка: значок вещи и «лежит/заказано», зелёные цифры — всё набрано (слой таблички,
## MachineBase.draw_plate). Ящики рядом — таблички лесенкой (MachinePlates): поднятая стоит без
## ножки, над своим ящиком.
func draw_plate(ci: CanvasItem, r: Rect2, lift: float) -> void:
	var row: int = shown_row()
	if row < 0:
		return
	var x0: float = r.position.x
	var y0: float = r.position.y - lift
	ci.draw_rect(Rect2(x0, y0, r.size.x, r.size.y), C_PLATE)
	if lift <= 0.0:
		ci.draw_rect(Rect2(-1.0, -8.0, 2.0, 2.0), C_PLATE)
	var tex: Texture2D = DB.item_texture(want_id[row])
	if tex != null:
		ci.draw_texture_rect(tex, Rect2(x0 + 1.0, y0 + 2.0, 10.0, 10.0), false)
	PixelCanvas.draw_glyphs(ci, Vector2(x0 + 12.0, y0 + 2.0), _plate_text(row), C_DONE if done() else C_GOLD, 2.0)


## Табличка над ящиком: значок вещи и «лежит/заказано» (MachineBase.plate_rect).
func plate_rect() -> Rect2:
	if has_meta("icon"):
		return Rect2()
	var row: int = shown_row()
	if row < 0:
		return Rect2()
	var pw: float = 12.0 + PixelCanvas.glyphs_width(_plate_text(row), 2.0) + 3.0
	return Rect2(roundf(-pw * 0.5), -22.0, pw, 14.0)


func _plate_text(row: int) -> String:
	return "%d/%d" % [have(want_id[row]), want_n[row]]


# ------------------------------------------------------------------ НОСИЛЬЩИК

## Хозяин не вернулся в срок (NetLapse): ящик станет ничьим, носильщик уходит ждать хозяина.
func lapse() -> void:
	carrier.follow_box()
	carrier.lapse()


## Сняли ящик — носильщик идёт на свободное место хозяина или ждёт новое; то, что нёс, — на землю.
func _on_destroyed() -> void:
	carrier.follow_box()
	carrier._drop_carry()
	carrier.rehome_worker()
	super()


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

func save_state() -> Dictionary:
	var d: Dictionary = super()
	var rows: Array = []
	for k in ROWS:
		# Автоматические строки не сохраняются: после загрузки ящик дописывает их снова (derive).
		if own_row(k):
			rows.append([k, want_id[k], want_n[k]])
	if not rows.is_empty():
		d["orders"] = rows
	var who: Dictionary = carrier.carrier_save()
	if not who.is_empty():
		d["carrier"] = who
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	for k in ROWS:
		_clear_row(k)
	var rows = d.get("orders", [])
	if rows is Array:
		for e in rows:
			if not (e is Array) or (e as Array).size() < 3:
				continue
			var k: int = int(e[0])
			var id: int = int(e[1])
			if k < 0 or k >= ROWS or not can_order(id) or row_of(id) >= 0:
				continue
			want_id[k] = id
			want_n[k] = clampi(int(e[2]), 1, MAX_COUNT)
	_promised.clear()
	_look_sig = -1
	carrier.follow_box()
	carrier.carrier_load(d.get("carrier"))
	queue_redraw()


## После хвоста сундука — ROWS записей по NET_ROW байт: вещь u16 · число u8 (бит NET_AUTO —
## строка автоматическая) · лежит u8; за ними — носильщик (WorkCarrier.NET_CARRIER байт).
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + ROWS * NET_ROW + WorkCarrier.NET_CARRIER)
	for k in ROWS:
		var id: int = want_id[k]
		b.encode_u16(o + k * NET_ROW, clampi(id, 0, 0xFFFF))
		b[o + k * NET_ROW + 2] = clampi(want_n[k], 0, MAX_COUNT) | (NET_AUTO if auto_at(k) else 0)
		b[o + k * NET_ROW + 3] = clampi(have(id), 0, 255) if id != IDs.I.NONE else 0
	carrier.carrier_net(b, o + ROWS * NET_ROW)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + ROWS * NET_ROW + WorkCarrier.NET_CARRIER:
		return -1 if o >= 0 else o
	var changed: bool = false
	for k in ROWS:
		var id: int = b.decode_u16(o + k * NET_ROW)
		id = id if DB.item_defs.has(id) else IDs.I.NONE
		var raw: int = int(b[o + k * NET_ROW + 2]) if id != IDs.I.NONE else 0
		var n: int = raw & (NET_AUTO - 1)
		var auto: int = 1 if (raw & NET_AUTO) != 0 else 0
		var lying: int = int(b[o + k * NET_ROW + 3])
		if id != want_id[k] or n != want_n[k] or lying != _net_have[k] or auto != auto_row[k]:
			want_id[k] = id
			want_n[k] = n
			auto_row[k] = auto
			_net_have[k] = lying
			changed = true
	if changed:
		queue_redraw()
	carrier.carrier_apply(b, o + ROWS * NET_ROW)
	return o + ROWS * NET_ROW + WorkCarrier.NET_CARRIER
