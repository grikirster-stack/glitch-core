class_name WorkBench
extends Workplace
## Верстак (docs/workers.md § 3, этап 6 хозяйства): рабочее место мастера. Хозяин выбирает
## образец — E у верстака открывает окно со всем, что он умеет делать лапками (SamplePanel,
## ADR-007, этап 0), а E с такой вещью в лапе ставит её сразу, — и котик делает такие же из
## того, что лежит в сундуке рядом; готовое кладёт туда же. «Без образца» в окне — мастер ждёт.
##
##   * Нет образца, нет сундука, в сундуке чего-то не хватает или готовое некуда положить —
##     мастер ждёт и говорит почему; чего не хватает — видно в подсказке и на доске хозяйства.
##   * Одна вещь — BENCH_EVERY секунд: припасы мастер берёт из сундука в начале, готовое
##     кладёт в конце.
##   * Два верстака у одного сундука работают цепочкой: первый плавит слитки, второй делает
##     из них зеркала.
##   * Образец заказан в ящике заказа рядом (OrderBox) — мастер делает ровно под заказ и
##     встаёт: «заказ выполнен». Готовое кладёт в этот ящик. Вещь рядом не заказана —
##     делает про запас, как раньше.
##   * Дальний заказ: сундук рядом с верстаком стоит и у опоры канатки, а образец заказан в
##     ящике заказа другой станции линии — мастер делает его, пока гондоле есть что везти
##     (Cableway.far_orders), и кладёт готовое в этот сундук: оттуда его заберёт гондола.
##   * Очередь образцов (до QUEUE вещей): в окне нажал на вещь — она встала в очередь, нажал
##     ещё раз — ушла. Заказанное и ещё не набранное мастер делает раньше, по порядку очереди;
##     остальное — по кругу, по одной вещи. Так один мастер ведёт и цепочку: очередь «зеркало,
##     стекло» — нет стекла на зеркало, он делает стекло. E с вещью в лапе ставит её одну.
## Считает хост; клиенту — хвост net_state (образец, чего не хватает и очередь).

## Хвост net_state: образец u16 · чего не хватает u16, за ними очередь — число u8 и QUEUE вещей u16.
const NET_BENCH: int = 4
## Сколько образцов в очереди верстака.
const QUEUE: int = 4
const NET_QUEUE: int = 1 + 2 * QUEUE
const C_TOP: Color = Color("#D8A66C")
const C_WOOD: Color = Color("#B07A48")
const C_WOOD_D: Color = Color("#7A5230")
const C_IRON: Color = Color("#9AA4B4")
const C_IRON_D: Color = Color("#6B7486")
const C_PLATE: Color = Color(0.13, 0.10, 0.13, 0.88)

## Очередь образцов: что мастер делает у этого верстака, по порядку (без повторов).
var queue: PackedInt32Array = PackedInt32Array()
## Образец: что мастер делает сейчас, а стоит — о чём его забота (табличка, подсказка). Записать
## в него — поставить очередь из одной вещи (IDs.I.NONE — убрать очередь).
var sample: int = IDs.I.NONE:
	get:
		return _now
	set(value):
		_set_queue([value] if value != IDs.I.NONE else [])
var _now: int = IDs.I.NONE
## Хост: заказан ли нынешний образец (выбор work_why) и какой образец без заказа мастер делал в
## прошлый раз — образцы без заказа идут по кругу.
var _now_ordered: bool = false
var _turn: int = IDs.I.NONE
## Чего сейчас не хватает в сундуке (IDs.I.NONE — всего хватает).
var missing: int = IDs.I.NONE
## Хост: что мастер взял из сундука на вещь в работе ({предмет: сколько}), сколько выйдет и
## что это за вещь. Вещь помнится с начала работы: сменили образец посреди неё — выйдет то,
## на что брали припасы (раньше из двух песчинок выходило зеркало).
var _taken: Dictionary = {}
var _making: int = 0
var _make_id: int = IDs.I.NONE
## Хост: ящик заказа, которому обещана вещь в работе (клетка; _for_n = 0 — никому).
var _for_cell: Vector2i = Vector2i.ZERO
var _for_n: int = 0
## Хост: вещь в работе — по дальнему заказу: готовое ляжет в этот сундук у опоры канатки
## (NO_CELL — заказ рядом или про запас).
const NO_CELL: Vector2i = Vector2i(-99999, -99999)
var _far_cell: Vector2i = NO_CELL


func _init() -> void:
	super()   # слушает луч
	kind = "Bench"
	z_index = 3


func job_key() -> String:
	return "мастерит у верстака"   # i18n: таблица


func place_key() -> String:
	return "верстак"   # i18n: таблица


## Верстаку нужен сундук рядом: мастер берёт припасы из всех сундуков и ящиков червя не
## дальше WORK_CHEST_CELLS клеток, а готовое кладёт в ближний сундук, где есть место.
func setup_word() -> String:
	return no_chest_word() if linked_chest() == null else ""


## Откуда мастер берёт припасы: сундуки рядом и ящики червя (в них — груз червя).
func stores() -> Array:
	var out: Array = []
	for m in chests(true):
		# Сундук ушедшего хозяина чужому верстаку припасы не отдаёт (Chest.gives_to).
		if (m as Chest).gives_to(self):
			out.append(m)
	return out


## Сколько предмета id во всех хранилищах рядом.
func _count_near(id: int) -> int:
	var n: int = 0
	for m in stores():
		n += _count_in(m, id)
	return n


## Сколько припаса id у мастера под рукой — во всех хранилищах рядом, вместе с ящиками заказа.
## По этому счёту ящик заказа решает, сколько припаса заказать мастеру сам (OrderBox.derive).
func supply_near(id: int) -> int:
	return _count_near(id)


## Взять n предметов id из хранилищ рядом, ближние первыми.
func _take_near(id: int, n: int) -> void:
	var left: int = n
	for m in stores():
		if left <= 0:
			break
		var have: int = mini(left, _count_in(m, id))
		if have <= 0:
			continue
		_take_from(m, id, have)
		InvOps.chest_changed(m)
		left -= have


# ------------------------------------------------------------------ ОБРАЗЕЦ

## Рецепт предмета id, если hero умеет делать его лапками ({} — нет).
static func recipe_for(id: int, hero) -> Dictionary:
	var r: Dictionary = ItemNotes.recipe_of(id)
	if r.is_empty() or String(r.get("station", "hand")) != "hand":
		return {}
	return r if hero == null or DB.recipe_unlocked(r, hero) else {}


## «песок × 2» или «медный слиток × 2 и стекло» — из чего делается образец.
static func needs_text(r: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for k in r.get("in", {}).keys():
		var n: int = int(r["in"][k])
		parts.append(Tr.lower(Tr.s(DB.item_name(int(k)))) + (" × %d" % n if n > 1 else ""))
	if parts.size() <= 1:
		return "".join(parts)
	return ", ".join(parts.slice(0, parts.size() - 1)) + Tr.s(" и ") + parts[parts.size() - 1]


## То же для Tr.pack: названия и связку переведёт тот, кому строку покажут.
static func needs_word(r: Dictionary) -> String:
	var parts: Array = []
	for k in r.get("in", {}).keys():
		var n: int = int(r["in"][k])
		var item: String = Tr.word(DB.item_name(int(k)), true)
		parts.append(Tr.pack("%s × %d", [item, n]) if n > 1 else item)
	if parts.size() <= 1:
		return Tr.join(parts)
	# TRANSLATORS: перечисление: «песок × 2, глина и стекло» — последнее через «и»
	return Tr.pack("%s и %s", [Tr.join(parts.slice(0, parts.size() - 1)), parts[parts.size() - 1]])


## Вещь в лапе героя, которая годится в образец (IDs.I.NONE — в лапе пусто или не то).
func _shown_by(p) -> int:
	if p == null or not is_instance_valid(p) or p.get("inv") == null:
		return IDs.I.NONE
	var st: ItemStack = p.inv.selected_stack()
	return IDs.I.NONE if st == null or st.is_empty() else int(st.id)


## E у верстака (хост и одиночная): вещь в лапе хозяина — новый образец; иначе — что тут
## происходит (и погладить мастера). Свой герой хозяина без годной вещи в лапе по E видит окно
## образца (SamplePanel) — сюда это нажатие не доходит.
func interact(p) -> void:
	if not Net.is_authority() or p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	var shown: int = _shown_by(p)
	if shown == IDs.I.NONE or queue.has(shown) or (owner_uid >= 0 and not mine(p)):
		super(p)
		return
	if recipe_for(shown, p).is_empty():
		# Не образец: пока его нет — объяснить, каким он бывает; иначе E — как с пустой лапой.
		if queue.is_empty():
			p.tell(Tr.pack("%s на верстаке не сделать: образец — вещь, которую ты умеешь делать лапками.", [Tr.word(DB.item_name(shown))]),
					Color(1.0, 0.85, 0.6))
		else:
			super(p)
		return
	p.tell(_take_only(p, shown), Color(0.75, 1.0, 0.7))


func takes_sample() -> bool:
	return true


func sample_now() -> int:
	return _now


## Место вещи id в очереди: 1, 2, … (0 — её там нет). Окно рисует номер на клетке.
func sample_rank(id: int) -> int:
	return queue.find(id) + 1 if id != IDs.I.NONE else 0


## Делает ли мастер вещь id — есть ли она в очереди.
func makes(id: int) -> bool:
	return id != IDs.I.NONE and queue.has(id)


## Очередь словами для Tr.pack: «стекло, зеркало» — переведёт тот, кому строку покажут.
func queue_words() -> String:
	var words: Array = []
	for id in queue:
		words.append(Tr.word(DB.item_name(id), true))
	return Tr.join(words)


## Окно образца: «без образца» и всё, что hero умеет делать лапками, — по порядку рецептов.
## Образцы очереди, рецепт которых герою закрыт (поставил другой хозяин мира), — тоже в списке.
func sample_choices(hero) -> Array:
	var out: Array = [IDs.I.NONE]
	for r in DB.recipes:
		var id: int = int(r["out"])
		if String(r.get("station", "hand")) == "hand" and not out.has(id) and DB.recipe_unlocked(r, hero):
			out.append(id)
	var at: int = 1
	for id in queue:
		if not out.has(id):
			out.insert(at, id)
			at += 1
	return out


## E с вещью в лапе ставит её образцом сразу: вещь делается лапками и её ещё нет в очереди.
func quick_sample(hero) -> bool:
	var shown: int = _shown_by(hero)
	return shown != IDs.I.NONE and not queue.has(shown) and not recipe_for(shown, hero).is_empty()


## Поставить очередь items (вещи, которые делаются лапками, без повторов, не больше QUEUE).
## Нынешний образец остаётся, если он в очереди, иначе — первый в ней.
func _set_queue(items: Array) -> void:
	var q: PackedInt32Array = PackedInt32Array()
	for v in items:
		var id: int = int(v)
		if id != IDs.I.NONE and q.size() < QUEUE and not q.has(id) and not recipe_for(id, null).is_empty():
			q.append(id)
	queue = q
	if not queue.has(_now):
		_now = queue[0] if not queue.is_empty() else IDs.I.NONE
		missing = IDs.I.NONE
	queue_redraw()


## Хост и одиночная: окно образца (и клиент — командой). Вещь id, которой нет в очереди, встаёт
## в её конец, а та, что уже в очереди, уходит из неё; IDs.I.NONE — очередь пуста. Образец ставит
## хозяин; годится вещь, которую он умеет делать лапками. Ответ — ключ или Tr.pack.
func set_sample_by(p, id: int) -> String:
	if owner_uid >= 0 and not mine(p):
		return Tr.pack("Образец выбирает хозяин верстака — %s.", [owner_nick if owner_nick != "" else Tr.word("другой игрок")])
	if id == IDs.I.NONE:
		if queue.is_empty():
			return Tr.word("Образца и так нет: мастер ждёт.")
		var many: bool = queue.size() > 1
		_set_queue([])
		_sound("pickup", -12.0, 0.9)
		return Tr.word("Очередь пуста: мастер ждёт, пока не выберешь образец.") if many \
				else Tr.word("Образец снят: мастер ждёт, пока не выберешь новый.")
	if queue.has(id):
		var rest: Array = Array(queue)
		rest.erase(id)
		_set_queue(rest)
		_sound("pickup", -12.0, 0.9)
		if queue.is_empty():
			return Tr.word("Образец снят: мастер ждёт, пока не выберешь новый.")
		return Tr.pack("Из очереди убрано: %s. В очереди: %s.", [Tr.word(DB.item_name(id), true), queue_words()])
	var r: Dictionary = recipe_for(id, p)
	if r.is_empty():
		return Tr.pack("%s на верстаке не сделать: образец — вещь, которую ты умеешь делать лапками.", [Tr.word(DB.item_name(id))])
	if queue.size() >= QUEUE:
		return Tr.pack("В очереди уже %d вещи: нажми на любую из них — она уйдёт из очереди.", [QUEUE])
	var more: Array = Array(queue)
	more.append(id)
	_set_queue(more)
	_sound("pickup", -10.0, 1.2)
	if state == St.IDLE:
		_timer = minf(_timer, 0.2)
	if queue.size() == 1:
		return Tr.pack("Образец — %s. Мастеру нужно: %s — клади в сундук рядом, готовое появится там же.", [
				Tr.word(DB.item_name(id)), needs_word(r)])
	return Tr.pack("%s — в очереди под номером %d (нужно: %s). Заказанное мастер делает раньше, остальное — по очереди.", [
			Tr.word(DB.item_name(id)), queue.size(), needs_word(r)])


## Хост и одиночная: E с вещью id в лапе — очередь из неё одной (как раньше: образец сразу).
func _take_only(p, id: int) -> String:
	if owner_uid >= 0 and not mine(p):
		return Tr.pack("Образец выбирает хозяин верстака — %s.", [owner_nick if owner_nick != "" else Tr.word("другой игрок")])
	var r: Dictionary = recipe_for(id, p)
	if r.is_empty():
		return Tr.pack("%s на верстаке не сделать: образец — вещь, которую ты умеешь делать лапками.", [Tr.word(DB.item_name(id))])
	var many: bool = queue.size() > 1
	_set_queue([id])
	_sound("pickup", -10.0, 1.2)
	if state == St.IDLE:
		_timer = minf(_timer, 0.2)
	if many:
		return Tr.pack("Образец — %s, вместо очереди. Мастеру нужно: %s — клади в сундук рядом, готовое появится там же.", [
				Tr.word(DB.item_name(id)), needs_word(r)])
	return Tr.pack("Образец — %s. Мастеру нужно: %s — клади в сундук рядом, готовое появится там же.", [
			Tr.word(DB.item_name(id)), needs_word(r)])


# ------------------------------------------------------------------ РАБОТА

## Дело есть, когда в очереди есть образец, для которого в хранилищах рядом хватает припасов,
## а в сундуке есть место под готовое. Образец заказан в ящике заказа рядом или дальним заказом:
## дело есть, только пока его там меньше, чем просили. Из очереди мастер берёт заказанное и ещё
## не набранное — первое по порядку, а нет такого — образец без заказа, по кругу. Выбор — в
## sample (пока вещь в работе, он не меняется); стоит — sample и missing говорят о первом по
## очереди образце, который ждёт не заказа: чего ему не хватает или куда некуда класть.
func work_why() -> int:
	missing = IDs.I.NONE
	if queue.is_empty():
		_pick(IDs.I.NONE, false)
		return Why.NO_TARGET
	if linked_chest() == null:
		_pick(queue[0], false)
		return Why.NO_CHEST
	var free: Array = []        # образцы без заказа, которые можно делать прямо сейчас
	var stuck: Array = []       # первый образец, что стоит не из-за набранного заказа: [образец, причина, нехватка]
	for s in queue:
		var res: Array = _why_for(s)
		var w: int = int(res[0])
		if w == Why.NONE:
			if int(res[1]) > 0:
				_pick(s, true)
				return Why.NONE
			free.append(s)
		elif w != Why.DONE and stuck.is_empty():
			stuck = [s, w, int(res[2])]
	if not free.is_empty():
		_pick(_next_free(free), false)
		return Why.NONE
	if stuck.is_empty():
		_pick(queue[0], false)
		return Why.DONE
	_pick(int(stuck[0]), false)
	missing = int(stuck[2])
	return int(stuck[1])


## Образец, на котором мастер встал, не заказан ни рядом, ни дальним заказом.
func _not_ordered() -> bool:
	return sample != IDs.I.NONE and orders_left(sample) < 0


## «ПУСТО» для датчика вплотную (ADR-036): образец выбран, а припасов на него в сундуках нет.
func sense_low() -> bool:
	return not queue.is_empty() and work_why() == Why.NOTHING


## Нынешний образец — s (пока вещь в работе, остаётся тот, что в работе).
func _pick(s: int, ordered: bool) -> void:
	if _making > 0:
		return
	if s != _now:
		_now = s
		queue_redraw()
	_now_ordered = ordered


## Почему мастер не может делать образец s прямо сейчас: [причина (Why.NONE — может), сколько
## его ещё ждут заказы (−1 — не заказан), чего не хватает]. Заказ набран — припасы мастер не
## трогает и чего не хватает, не спрашивает.
func _why_for(s: int) -> Array:
	var r: Dictionary = recipe_for(s, null)
	if r.is_empty():
		return [Why.NO_TARGET, -1, IDs.I.NONE]
	var left: int = orders_left(s)
	if left == 0:
		return [Why.DONE, 0, IDs.I.NONE]
	for k in r["in"].keys():
		if _count_near(int(k)) < int(r["in"][k]):
			return [Why.NOTHING, left, int(k)]
	if left < 0:
		return [Why.CHEST_FULL if chest_for(s) == null else Why.NONE, left, IDs.I.NONE]
	if _want_box(s) == null and _far_spot(s).is_empty():
		return [Why.CHEST_FULL, left, IDs.I.NONE]
	return [Why.NONE, left, IDs.I.NONE]


## Образцы без заказа — по кругу: следующий по очереди за тем, что мастер делал в прошлый раз.
func _next_free(free: Array) -> int:
	var at: int = queue.find(_turn)
	for k in range(1, queue.size() + 1):
		var s: int = queue[(at + k) % queue.size()]
		if free.has(s):
			return s
	return int(free[0])


## Сколько вещи id ещё ждут заказы, которые видит мастер: ящики заказа рядом и дальний заказ —
## ящики других станций линии канатки, у опоры которой стоит сундук верстака. −1 — вещь никто
## не заказывал: мастер делает её про запас, как раньше. Дальний заказ знает только хост.
func orders_left(id: int) -> int:
	var near: int = order_left(id)
	var far: Array = _far(id)
	if far.is_empty():
		return near
	return maxi(0, near) + int(far[2])


## Дальний заказ вещи id: [сундук у опоры канатки рядом с верстаком, где под неё есть место
## (null — места нет), ящики заказа других станций линии, сколько им ещё везти]
## (Cableway.far_orders); [] — дальнего заказа нет. Сундук — ближний к верстаку. У клиента
## всегда []: что лежит в сундуках и что обещали мастера, знает хост.
func _far(id: int) -> Array:
	var cw: Cableway = World.cableway
	if id == IDs.I.NONE or cw == null or cw.links.is_empty() or Net.is_client():
		return []
	var near: Array = order_boxes(id)
	var found: Array = []
	var station: Vector2i = NO_CELL
	for m in chests():
		if m is OrderBox:
			continue
		var s: Vector2i = cw.station_near((m as Chest).cell)
		if s.x < 0 or (not found.is_empty() and (s != station or not chest_room(m, id))):
			continue
		# Гондола возит из сундука только хозяину заказа или из ничьего — спрашиваем про каждый сундук.
		var far: Array = cw.far_orders(m, s, id, near)
		if far.is_empty():
			continue
		if found.is_empty():
			found = [null, far[0], int(far[1])]
			station = s
		if chest_room(m, id):
			found[0] = m
			break
	return found


## Куда класть вещь id по дальнему заказу: [сундук у опоры, ящик заказа, которому её обещать];
## [] — дальний заказ набран, его нет или в сундуке у опоры нет места.
func _far_spot(id: int) -> Array:
	var far: Array = _far(id)
	if far.is_empty() or far[0] == null or int(far[2]) <= 0:
		return []
	for b in far[1]:
		if (b as OrderBox).wants(id) > 0:
			return [far[0], b]
	return []


## Ближний ящик заказа рядом, где вещь id ждут и где под неё есть место (null — такого нет).
func _want_box(id: int) -> OrderBox:
	for m in order_boxes(id):
		if chest_room(m, id):
			return m
	return null


## Вещь в работе обещана ящику заказа box: пока мастер стучит, второй за ту же не берётся.
func _promise(box: OrderBox) -> void:
	_unpromise()
	if box == null or _making <= 0:
		return
	_for_cell = box.cell
	_for_n = _making
	box.promise(_make_id, _for_n)


func _unpromise() -> void:
	if _for_n <= 0:
		return
	var box = World.machines.get(_for_cell)
	if box is OrderBox and is_instance_valid(box):
		(box as OrderBox).unpromise(_make_id, _for_n)
	_for_n = 0


## Работу прервали, не закончив (ночь, нет рыбки за смену): обещанное ящику заказа снято, а
## взятые припасы возвращаются в сундук (_process). Раньше припасы вещи, начатой перед
## закатом, утром пропадали.
func _go(s: int, w: int) -> void:
	if state == St.WORK and s != St.WORK and _making > 0:
		_unpromise()
		_making = 0
		_far_cell = NO_CELL
	super(s, w)


func _start_trip() -> void:
	# Образец, который больше не сделать лапками, уходит из очереди.
	var gone: bool = false
	for s in queue:
		if recipe_for(s, null).is_empty():
			gone = true
	if gone:
		_set_queue(Array(queue))
	var w: int = work_why()
	if w != Why.NONE:
		_go(St.IDLE, w)
		return
	if not _now_ordered:
		_turn = sample
	var r: Dictionary = recipe_for(sample, null)
	# Кому вещь: ящик заказа выбираем до того, как мастер взял припасы, — они могут лежать в нём же.
	# Рядом её не ждут — дальний заказ: вещь ляжет в сундук у опоры, обещана — ящику другой станции.
	var box: OrderBox = _want_box(sample)
	_far_cell = NO_CELL
	if box == null:
		var spot: Array = _far_spot(sample)
		if not spot.is_empty():
			_far_cell = (spot[0] as Chest).cell
			box = spot[1]
	_taken = {}
	for k in r["in"].keys():
		_take_near(int(k), int(r["in"][k]))
		_taken[int(k)] = int(r["in"][k])
	_making = int(r["amount"])
	_make_id = sample
	_promise(box)
	trip_cells = Vector2i.ZERO
	_leave(Balance.WORK_SHORT_JOB if Game.on_paper else Balance.BENCH_EVERY)


static func _count_in(chest: Chest, id: int) -> int:
	var n: int = 0
	for s in chest.slots:
		if not s.is_empty() and s.id == id:
			n += s.count
	return n


static func _take_from(chest: Chest, id: int, n: int) -> void:
	var left: int = n
	for s in chest.slots:
		if left <= 0:
			break
		if not s.is_empty() and s.id == id:
			left -= s.take(left)
	chest.queue_redraw()


func _midway() -> void:
	_sound("pickup", -16.0, 0.8)


## Вещь готова: по дальнему заказу — в сундук у опоры канатки, откуда её заберёт гондола; иначе —
## в ящик заказа, где её ждут, и в сундуки рядом, ближние первыми; сундуки сняли или они полны —
## на землю у верстака.
func _finish_trip() -> void:
	if _making <= 0:
		return
	_unpromise()
	var left: int = _making
	var far = World.machines.get(_far_cell)
	_far_cell = NO_CELL
	if far != null and is_instance_valid(far) and far is Chest and not (far is OrderBox) and chests().has(far):
		left = stow(far, _make_id, left)
		if left != _making:
			InvOps.chest_changed(far)
	left = stow_near(_make_id, left)
	if left > 0:
		put_out(_make_id, left, global_position + Vector2(0.0, -6.0))
	_count(_making)
	_making = 0
	_taken = {}


## Сняли верстак посреди работы — припасы возвращаются на землю.
func _on_destroyed() -> void:
	_unpromise()
	if Net.is_authority() and _making > 0:
		for k in _taken.keys():
			put_out(int(k), int(_taken[k]), global_position + Vector2(0.0, -6.0))
	_making = 0
	_taken = {}
	super()


# ------------------------------------------------------------------ СТРОКИ

func _why_word() -> String:
	match why:
		Why.NO_TARGET:
			return Tr.word("ждёт: выбери образец — E у верстака")
		Why.NOTHING:
			return Tr.pack("ждёт: не хватает — %s", [Tr.word(DB.item_name(missing), true)]) if missing != IDs.I.NONE \
					else Tr.word("ждёт: в сундуке не хватает припасов")
		Why.CHEST_FULL:
			# Рядом только ящик заказа, а образец в нём не заказан (или ящик забит): сундука нет.
			if only_order_boxes():
				return Tr.word("ждёт: ящик не берёт — поставь сундук рядом")
	return super()


func _work_word() -> String:
	return Tr.pack("делает: %s", [Tr.word(DB.item_name(sample), true)]) if sample != IDs.I.NONE else Tr.word("работает")


func stand_at() -> Vector2:
	return Vector2(-15.0, 8.0)


func _still() -> bool:
	return true


func why_short() -> String:
	if state == St.IDLE and why == Why.NO_TARGET:
		return tr("нет образца")
	if state == St.IDLE and why == Why.NOTHING:
		return tr("нет припасов")
	if state == St.IDLE and why == Why.CHEST_FULL and only_order_boxes():
		return tr("ящик не берёт")
	return super()


func status_pack() -> String:
	if worker <= 0:
		var tail: String = Tr.word("Образец выбери заранее: E у верстака.")
		if queue.size() > 1:
			tail = Tr.pack("Очередь: %s.", [queue_words()])
		elif sample != IDs.I.NONE:
			tail = Tr.pack("Образец — %s.", [Tr.word(DB.item_name(sample))])
		var miss: String = lacks_word()
		var who: String = Tr.word("Работник придёт сам, когда в сундуках рядом будут припасы.") if Workers.pool_size(self) > 0 \
				else (Tr.word("На рассвете придёт котик — он останется мастером.") if Workers.come_alone()
				else Tr.word("Ночью расколдуй котика-ниндзя — он останется мастером."))
		if order_done() and Workers.pool_size(self) > 0:
			who = Tr.word("Заказ выполнен: работник придёт, когда вещи в ящике заказа станет меньше.")
		return Tr.pack("Верстак: место свободно. %s %s%s", [who, tail, Tr.pack(" А пока: %s.", [miss]) if miss != "" else ""])
	# Спит, ждёт рыбку или ещё идёт сюда — об этом скажет общая строка места.
	if (state == St.WORK or (state == St.IDLE and why == Why.NONE)) and sample != IDs.I.NONE:
		var left: int = orders_left(sample)
		var line: String = Tr.pack("%s делает: %s (нужно: %s).%s За смену: %d.", [worker_word(), Tr.word(DB.item_name(sample), true),
				needs_word(recipe_for(sample, null)), Tr.pack(" По заказу — ещё %d.", [left]) if left > 0 else "", moved])
		if queue.size() > 1:
			return Tr.join([line, Tr.pack("Очередь: %s.", [queue_words()])], " ")
		return line
	return super()


## Все образцы очереди заказаны в ящике заказа рядом (или дальним заказом), и заказы набраны:
## делать тут пока нечего. Образец без заказа — дело про запас, заказ не «выполнен». Читает и
## клиент: что лежит в ящике заказа рядом, ему приходит записью сети; дальний заказ знает только
## хост.
func order_done() -> bool:
	if queue.is_empty():
		return false
	for s in queue:
		if orders_left(s) != 0:
			return false
	return true


## Плашка ПК вмещает около 60 знаков вместе с « · [X] — забрать» (сценарий workbench).
func logic_hint() -> String:
	var me = Game.player
	var shown: int = _shown_by(me)
	if shown != IDs.I.NONE and not queue.has(shown) and (owner_uid < 0 or mine(me)) and not recipe_for(shown, me).is_empty():
		return tr("[E] — образец: %s") % Tr.lower(Tr.s(DB.item_name(shown)))
	if worker <= 0:
		if queue.is_empty():
			return tr("[E] — выбрать образец")
		var miss: String = lacks()
		if miss != "":
			return tr("Верстак: %s") % miss
		if order_done():
			return tr("Верстак: заказ выполнен")
		# Чего не хватит мастеру, видно заранее; а работник хозяина придёт сам, когда припасы
		# появятся: «ждёт котика-ниндзя» верстак говорит, только пока работников нет вовсе.
		if Net.is_authority():
			work_why()
		if missing != IDs.I.NONE:
			return tr("Верстаку не хватает: %s") % Tr.lower(Tr.s(DB.item_name(missing)))
		return tr("Верстак ждёт работника") if Workers.pool_size(self) > 0 or Workers.come_alone() \
				else tr("Верстак ждёт котика-ниндзя")
	if state == St.IDLE and why == Why.NO_TARGET:
		return tr("[E] — выбрать образец")
	# Имя мастера в плашку с названием вещи не влезает: его видно на табличке над котиком.
	if state == St.IDLE and why == Why.NOTHING and missing != IDs.I.NONE:
		return tr("Мастеру не хватает: %s") % Tr.lower(Tr.s(DB.item_name(missing)))
	if (state == St.WORK or (state == St.IDLE and why == Why.NONE)) and sample != IDs.I.NONE:
		return tr("[E] — делает: %s, за смену %d") % [Tr.lower(Tr.s(DB.item_name(sample))), moved]
	return super()


# ------------------------------------------------------------------ РИСУНОК

## Клавиша «E» рисуется над табличкой образца, а при мастере — и над табличкой его имени (HUD).
## Табличка поднята лесенкой (MachinePlates) — клавиша над ней.
func mark_lift() -> float:
	if sample == IDs.I.NONE:
		return 0.0
	var plate: float = 14.0 + MachinePlates.lift(self)
	return maxf(25.0, plate) if worker > 0 else plate


func _draw() -> void:
	# Верстак: столешница на двух ножках, тиски слева, молоток справа.
	draw_rect(Rect2(-7.0, 0.0, 14.0, 3.0), C_WOOD_D)
	draw_rect(Rect2(-7.0, 0.0, 14.0, 2.0), C_TOP)
	draw_rect(Rect2(-6.0, 3.0, 2.0, 5.0), C_WOOD)
	draw_rect(Rect2(4.0, 3.0, 2.0, 5.0), C_WOOD)
	draw_rect(Rect2(-6.0, 5.0, 12.0, 1.0), C_WOOD_D)
	draw_rect(Rect2(-6.0, -3.0, 4.0, 3.0), C_IRON_D)
	draw_rect(Rect2(-5.0, -3.0, 2.0, 2.0), C_IRON)
	draw_rect(Rect2(-7.0, -2.0, 1.0, 1.0), C_IRON_D)
	draw_rect(Rect2(2.0, -2.0, 4.0, 2.0), C_IRON)
	draw_rect(Rect2(3.0, -1.0, 1.0, 1.0), C_WOOD_D)
	draw_rect(Rect2(0.0, -1.0, 3.0, 1.0), C_WOOD)
	if has_meta("icon"):
		return
	# Мастер стоит слева от верстака лицом к нему; за работой покачивается — стучит молотком.
	# Пока идёт сюда с прежнего места — на дороге (worker_spot).
	var bob: float = roundf(absf(sin(_t * 9.0))) if state == St.WORK else 0.0
	if state == St.COME:
		var spot: Dictionary = worker_spot()
		_draw_worker(spot["at"], int(spot["face"]))
	else:
		_draw_worker(Vector2(-15.0, 8.0 - bob), 1, Color(0, 0, 0, 0), false, true)
	if state == St.WORK and worker > 0 and PixelCanvas.can_draw():
		# Молоток над столешницей: вверх — вниз.
		var hy: float = -8.0 + bob * 4.0
		draw_rect(Rect2(-3.0, hy, 4.0, 3.0), C_IRON_D)
		draw_rect(Rect2(-3.0, hy, 4.0, 1.0), C_IRON)
		draw_rect(Rect2(-5.0, hy + 1.0, 2.0, 1.0), C_WOOD_D)
	# Образец — табличкой над правым краем верстака (поверх всего, своим слоем): издали видно,
	# что тут делают.
	if PixelCanvas.can_draw():
		refresh_plate()


## Табличка образца над правым краем верстака (MachineBase.plate_rect).
func plate_rect() -> Rect2:
	return Rect2(0.0, -21.0, 12.0, 12.0) if sample != IDs.I.NONE and not has_meta("icon") else Rect2()


## Образец на табличке (слой таблички, MachineBase.draw_plate). Рядом другие таблички — лесенкой
## (MachinePlates): поднятая стоит без ножки.
func draw_plate(ci: CanvasItem, r: Rect2, lift: float) -> void:
	var tex: Texture2D = DB.item_texture(sample)
	if tex == null:
		return
	ci.draw_rect(Rect2(r.position - Vector2(0.0, lift), r.size), C_PLATE)
	if lift <= 0.0:
		ci.draw_rect(Rect2(5.0, -9.0, 2.0, 4.0), C_PLATE)
	ci.draw_texture_rect(tex, Rect2(r.position + Vector2(2.0, 2.0 - lift), Vector2(8.0, 8.0)), false)
	# В очереди ещё вещи — по точке на каждую под значком.
	for k in mini(queue.size() - 1, QUEUE - 1):
		ci.draw_rect(Rect2(r.position + Vector2(3.0 + 2.0 * float(k), 10.0 - lift), Vector2(1.0, 1.0)), C_TOP)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

## Сохранение: «sample» — нынешний образец (его читает и сборка до очереди), «queue» — очередь.
func save_state() -> Dictionary:
	var d: Dictionary = super()
	if sample != IDs.I.NONE:
		d["sample"] = sample
	if queue.size() > 1:
		d["queue"] = Array(queue)
	if _making > 0:
		d["taken"] = _taken.duplicate()
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	var id: int = int(d.get("sample", IDs.I.NONE))
	var q = d.get("queue")
	_set_queue(q if q is Array else [id])
	if queue.has(id):
		_now = id
	missing = IDs.I.NONE
	# Работа, прерванная выходом из игры: припасы возвращаются в сундук при первой ходке.
	_making = 0
	_taken = {}
	var taken = d.get("taken")
	if taken is Dictionary:
		for k in (taken as Dictionary).keys():
			if DB.item_defs.has(int(k)):
				_taken[int(k)] = clampi(int(taken[k]), 1, 99)
	queue_redraw()


## Хост: припасы прерванной работы — обратно в сундуки рядом (или на землю): после загрузки
## и когда работу прервала ночь. Возвращают, как брали: и в ящик заказа тоже.
func _process(delta: float) -> void:
	return_taken()
	super(delta)


## Вернуть припасы прерванной работы (хост). Счёт на бумаге (AwayFarm) зовёт это до первой
## ходки: иначе новая работа затёрла бы запись о взятом, и припасы пропали бы.
func return_taken() -> void:
	if not Net.is_authority() or _making > 0 or _taken.is_empty():
		return
	for k in _taken.keys():
		var left: int = int(_taken[k])
		for m in chests():
			if left <= 0:
				break
			var was: int = left
			left = stow(m, int(k), left, true)
			if left != was:
				InvOps.chest_changed(m)
		if left > 0:
			put_out(int(k), left, global_position + Vector2(0.0, -6.0))
	_taken = {}


## Хвост после хвоста рабочего места: образец u16 · чего не хватает u16 · очередь: число u8 и
## QUEUE вещей u16.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_BENCH + NET_QUEUE)
	b.encode_u16(o, clampi(sample, 0, 0xFFFF))
	b.encode_u16(o + 2, clampi(missing, 0, 0xFFFF))
	b[o + NET_BENCH] = queue.size()
	for k in QUEUE:
		b.encode_u16(o + NET_BENCH + 1 + 2 * k, clampi(queue[k], 0, 0xFFFF) if k < queue.size() else 0)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_BENCH + NET_QUEUE:
		return -1
	var id: int = b.decode_u16(o)
	var miss: int = b.decode_u16(o + 2)
	id = id if DB.item_defs.has(id) else IDs.I.NONE
	miss = miss if DB.item_defs.has(miss) else IDs.I.NONE
	var q: PackedInt32Array = PackedInt32Array()
	for k in mini(int(b[o + NET_BENCH]), QUEUE):
		var v: int = b.decode_u16(o + NET_BENCH + 1 + 2 * k)
		if DB.item_defs.has(v) and v != IDs.I.NONE and not q.has(v):
			q.append(v)
	if id != _now or miss != missing or q != queue:
		queue = q
		_now = id
		missing = miss
		queue_redraw()
	return o + NET_BENCH + NET_QUEUE
