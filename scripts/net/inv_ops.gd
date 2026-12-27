class_name InvOps
extends Node
## Инвентари, крафт, сундуки и исследования по сети: слой команд (ADR-002 § 4.2.7,
## § 4.7 «общее и личное», D10; MP-G, #91).
##
## Панель инвентаря больше не пишет в слоты сама — она зовёт атомарные команды отсюда:
## move(откуда, слот, куда, слот, n), split, take_all/put_all (сундук), craft(рецепт, раз),
## drop(слот, n), select(i), unlock(узел).
##   * Одиночная и хост (Net.is_authority()): команда выполняется сразу — статические
##     функции этого файла, тот же код, что раньше был в панели (одиночная побайтно прежняя).
##   * Клиент: команда — кадр CMD хосту (канал 2, NetCodec.encode_inv_args). Хост проверяет
##     (дистанция до сундука, ожидаемый предмет и число в ячейке, место) и выполняет её тем
##     же кодом у прокси. Итог: свежий INV владельцу, CHEST всем, у кого сундук открыт
##     (и самому отправителю), затем CMD_RESULT {req, ok, текст обратной связи}.
##     Опоздавшая команда (ячейку уже опустошил другой) — отказ и свежее содержимое.
##   * «Предмет в руке» у клиента — состояние окна: стопка остаётся в своей ячейке, пока
##     команда move её не переложит (панель рисует ячейку за вычетом руки).
## Сундук по E у прокси (Player._open_chest) — host_open(): хост подписывает владельца
## на сундук и шлёт CHEST с флагом «открыть»; клиент открывает окно у себя. Изменения
## сундука от лент и манипуляторов приходят подписчикам опросом POLL_SEC.
## Главы и обрывки — общие (D10): хост рассылает TECH всем (канал 0) по сигналам
## Tech. Дерево снято (#169): команда UNLOCK больше ничего не открывает. Чертежи
## в пакет ещё не кладутся — битовая маска ждёт очереди PROTO (эпик #182).
##
## Узел живёт под main.gd (секция «СЕТЬ: ИНВЕНТАРИ»); без сети не нужен — одиночная зовёт
## только статические функции.

const Op = NetCodec.InvOp
const Box = NetCodec.Box

## Тон обратной связи: панель берёт цвет строки по нему.
enum Tone { OK, WARN, BAD, DIM, ERR, INFO }

## Хост: дальше этого (px) от сундука команды с ним не принимаются (E открывает с 40 px;
## запас — на движение за время пути команды).
const CHEST_REACH: float = 72.0
## Хост: опрос открытых сундуков (ленты, манипуляторы, свой герой хоста), с.
const POLL_SEC: float = 0.25
## Хост: повтор «открыть» тому же игроку для того же сундука не чаще, мс (E держат).
const REOPEN_MS: int = 500

## Узел этого процесса (хост и клиент; в одиночной — null).
static var inst: InvOps = null
## Клиент: номер следующего запроса и ждущие ответа: req → {op, us, cb}.
static var _req: int = 0
static var _pending: Dictionary = {}
## Замеры (сценарии): клиент — отправлено, ответов, отказов, круг команды, мс; хост —
## выполнено, отказано.
static var stats: Dictionary = {}

var main: Node = null
## Хост: клетка сундука → {peer_id: true}; peer_id → клетка; клетка → хэш отправленного.
var _subs: Dictionary = {}
var _sub_of: Dictionary = {}
var _sent_hash: Dictionary = {}
var _open_ms: Dictionary = {}
var _poll_t: float = 0.0


func start(p_main: Node) -> void:
	main = p_main
	inst = self
	reset_stats()
	Net.on(NetCodec.Msg.CMD, _on_cmd)
	Net.on(NetCodec.Msg.CMD_RESULT, _on_result)
	Net.on(NetCodec.Msg.CHEST, _on_chest)
	Net.on(NetCodec.Msg.TECH, _on_tech)
	Net.peer_left.connect(_on_peer_left)
	Net.session_ended.connect(_on_session_ended)
	Tech.chapter_read.connect(_on_chapter_read)
	Tech.fragment_found.connect(_on_fragment_found)


func _exit_tree() -> void:
	if inst == self:
		inst = null


static func reset_stats() -> void:
	stats = {"sent": 0, "replies": 0, "refused": 0, "rtt_ms": PackedFloat32Array(),
			"exec": 0, "host_refused": 0}


# ------------------------------------------------------------------ ЯДРО: СЛОТЫ (одиночная = хост)

## Переложить до n предметов из src[si] в dst[di]: в пустую ячейку — сколько просили,
## в ту же стопку — сколько влезет, в другой предмет — обмен стопками (только swap и
## только если берётся вся стопка). Возвращает, сколько переложено (обмен — вся стопка).
## Запертая ячейка рюкзака (Skills «Большой рюкзак»): сюда не кладут.
const LOCKED_SLOT: String = "Ячейка заперта: рюкзак шире с навыком «Большой рюкзак» (пауза → «Навыки котика»)."   # i18n: таблица
## Прокатное снаряжение (Balance.rented) живёт только в рюкзаке: срок проката ведёт герой.
const RENT_STAYS: String = "Прокатное в сундук не кладут: срок идёт, пока оно у тебя"   # i18n: таблица
## Ответы хоста на команду клиента без подстановки — ключи: переводит клиент (Tr.shown в
## _on_result), а не хост на своём языке (ADR-013, Л3).
# i18n: таблица
const FAR_CHEST: String = "Сундук далеко."
# i18n: таблица
const FAR_MACHINE: String = "Постройка далеко."
# i18n: таблица
const LATE: String = "Опоздали: в ячейке уже другое."
# i18n: таблица
const NO_SLOT: String = "Нет такой ячейки."


static func xfer(src: Array, si: int, dst: Array, di: int, n: int, swap: bool = false) -> int:
	if si < 0 or si >= src.size() or di < 0 or di >= dst.size() or n <= 0:
		return 0
	var s: ItemStack = src[si]
	if s.is_empty():
		return 0
	var d: ItemStack = dst[di]
	if d == s:
		return 0
	if d.is_empty():
		var k: int = mini(n, s.count)
		dst[di] = ItemStack.new(s.id, k, s.dna)
		s.take(k)
		return k
	if d.same(s.id, s.dna):   # семечко с памятью (ItemStack.dna) — только к такой же памяти
		var k2: int = mini(mini(DB.item_max_stack(d.id) - d.count, n), s.count)
		if k2 <= 0:
			return 0
		d.count += k2
		s.take(k2)
		return k2
	if swap and n >= s.count:
		# Обмен целых стопок переносит ссылку, а не копию. Отметка урожая из сундука не уходит.
		s.garden_crop = 0
		d.garden_crop = 0
		src[si] = d
		dst[di] = s
		return s.count
	return 0


## Итог команды: n, строка для показа на языке игрока (text), та же строка для другого — ключ
## или Tr.pack (pack: её хост шлёт клиенту, и переводит тот, кто прочтёт) и тон.
static func op_said(n: int, pack: String, tone: int) -> Dictionary:
	return {"n": n, "text": Tr.shown(pack), "pack": pack, "tone": tone}


## Строка итога для ответа клиенту: упакованная, если она есть, иначе — какая есть.
static func _pack_of(r: Dictionary) -> String:
	return String(r.get("pack", r.get("text", "")))


## Shift+ЛКМ по ячейке сундука: вся стопка — в инвентарь (что влезет).
## Итог: {n, text, pack, tone}.
static func quick_from_chest(inv: Inventory, chest: Chest, index: int) -> Dictionary:
	if chest == null or index < 0 or index >= chest.slots.size():
		return {"n": 0, "text": "", "tone": Tone.DIM}
	var s: ItemStack = chest.slots[index]
	if s.is_empty():
		return {"n": 0, "text": "", "tone": Tone.DIM}
	var id: int = s.id
	var moved: int = s.count - inv.add(id, s.count, s.dna)
	s.take(moved)
	chest.queue_redraw()
	if moved > 0:
		return op_said(moved, Tr.pack("Забрано в рюкзак: %s ×%d", [Tr.word(DB.item_name(id)), moved]), Tone.OK)
	return op_said(0, Tr.pack("Рюкзак полон — некуда забрать %s.", [Tr.word(DB.item_name(id))]), Tone.BAD)


## Shift+ЛКМ по ячейке инвентаря: с открытым сундуком — стопку в сундук, без
## сундука — из хотбара в рюкзак и обратно. Итог: {n, text, pack, tone}.
static func quick_from_inv(inv: Inventory, chest: Chest, index: int) -> Dictionary:
	if index < 0 or index >= inv.size:
		return {"n": 0, "text": "", "tone": Tone.DIM}
	var s: ItemStack = inv.slots[index]
	if s.is_empty():
		return {"n": 0, "text": "", "tone": Tone.DIM}
	var id: int = s.id
	var left: int = 0
	var where: String = ""
	if chest and Balance.rented(id):
		return op_said(0, RENT_STAYS, Tone.WARN)
	if chest:
		left = Inventory.stack_into(chest.slots, id, s.count, 0, -1, s.dna)
		where = Tr.word("в сундук")
		chest.queue_redraw()
	elif index < inv.hotbar_size:
		left = Inventory.stack_into(inv.slots, id, s.count, inv.hotbar_size, mini(inv.open, inv.size), s.dna)
		where = Tr.word("в рюкзак")
	else:
		left = Inventory.stack_into(inv.slots, id, s.count, 0, inv.hotbar_size, s.dna)
		where = Tr.word("в хотбар")
	var moved: int = s.count - left
	s.take(moved)
	inv.changed.emit()
	if moved > 0:
		return op_said(moved, Tr.pack("Переложено %s: %s ×%d", [where, Tr.word(DB.item_name(id)), moved]), Tone.OK)
	return op_said(0, Tr.pack("Места нет — %s не переложить %s.", [Tr.word(DB.item_name(id)), where]), Tone.BAD)


## «Забрать всё»: всё из сундука — в инвентарь, что влезет. Итог: {n, text, pack, tone}.
static func take_all(inv: Inventory, chest: Chest) -> Dictionary:
	if chest == null:
		return {"n": 0, "text": "", "tone": Tone.DIM}
	var moved: int = 0
	var left_total: int = 0
	for s in chest.slots:
		if s.is_empty():
			continue
		var m: int = s.count - inv.add(s.id, s.count, s.dna)
		s.take(m)
		moved += m
		left_total += s.count
	chest.queue_redraw()
	if left_total > 0:
		return op_said(moved, Tr.pack("Рюкзак полон: забрано %d, в сундуке осталось %d.", [moved, left_total]), Tone.WARN)
	if moved > 0:
		return op_said(moved, Tr.pack("Забрано из сундука: %d шт.", [moved]), Tone.OK)
	return op_said(0, "Сундук пуст.", Tone.DIM)   # i18n: таблица — ключ, переводит op_said (и клиент)


## «Сложить всё»: рюкзак (всё, кроме хотбара) — в сундук. Итог: {n, text, pack, tone}.
static func put_all(inv: Inventory, chest: Chest) -> Dictionary:
	if chest == null:
		return {"n": 0, "text": "", "tone": Tone.DIM}
	var moved: int = 0
	var left_total: int = 0
	for i in range(inv.hotbar_size, inv.size):
		var s: ItemStack = inv.slots[i]
		if s.is_empty() or Balance.rented(s.id):   # прокатное остаётся в рюкзаке
			continue
		var m: int = s.count - Inventory.stack_into(chest.slots, s.id, s.count, 0, -1, s.dna)
		s.take(m)
		moved += m
		left_total += s.count
	inv.changed.emit()
	chest.queue_redraw()
	if left_total > 0:
		return op_said(moved, Tr.pack("Сундук полон: сложено %d, осталось %d.", [moved, left_total]), Tone.WARN)
	if moved > 0:
		return op_said(moved, Tr.pack("Сложено в сундук: %d шт. Хотбар не тронут.", [moved]), Tone.OK)
	return op_said(0, "Рюкзак пуст (хотбар «Сложить всё» не трогает).", Tone.DIM)   # i18n: таблица


## «Разложить»: на сколько клеток вокруг героя кнопка рюкзака видит свои сундуки.
const SORT_CELLS: float = 12.0
## Ответы «Разложить» — ключи, переводит тот, кто показывает.
# i18n: таблица
const SORT_EMPTY: String = "Рюкзак пуст (хотбар «Разложить» не трогает)."
# i18n: таблица
const SORT_NO_HOME: String = "Рядом нет своего сундука."
# i18n: таблица
const SORT_NO_PLACE: String = "Такого в сундуках рядом ещё нет. Положи первую стопку сам — дальше разложится само."


## Свои сундуки и ящики заказа рядом с героем p (Chest.home_for), ближний — первым.
static func sort_homes(p: Player) -> Array:
	var out: Array = []
	if p == null or not is_instance_valid(p):
		return out
	var reach: float = SORT_CELLS * float(World.TILE)
	for m in World.machines.values():
		if m is Chest and is_instance_valid(m) and m.global_position.distance_to(p.global_position) <= reach \
				and (m as Chest).home_for(p):
			out.append(m)
	var at: Vector2 = p.global_position
	out.sort_custom(func(a, b) -> bool:
		return a.global_position.distance_squared_to(at) < b.global_position.distance_squared_to(at))
	return out


## «Разложить»: вещи рюкзака (не хотбара) расходятся по своим сундукам рядом. Сначала — в ящики
## заказа, сколько не хватает до числа, потом — в сундуки, где такая вещь уже лежит. Чему места нет,
## остаётся в рюкзаке: по чужим полкам и в пустой сундук кнопка не кладёт. Игра ребёнка 23.12.2026:
## семь минут партии ушло на окна сундуков. Итог: {n, text, pack, tone, chests} — chests: куда легло.
static func sort_bag(p: Player) -> Dictionary:
	var homes: Array = sort_homes(p)
	if homes.is_empty():
		return op_said(0, SORT_NO_HOME, Tone.WARN)
	var moved: int = 0
	var left_total: int = 0
	var touched: Array = []
	for i in range(p.inv.hotbar_size, p.inv.size):
		var s: ItemStack = p.inv.slots[i]
		if s.is_empty() or Balance.rented(s.id):   # прокатное остаётся в рюкзаке
			continue
		var id: int = s.id
		var dna: int = s.dna
		var left: int = s.count
		for box in homes:
			if box is OrderBox and dna == 0:
				var rest: int = (box as OrderBox).put(id, left)
				if rest < left and not touched.has(box):
					touched.append(box)
				left = rest
		for box in homes:
			if left > 0 and not (box is OrderBox) and (box as Chest).holds(id):
				var rest2: int = Inventory.stack_into(box.slots, id, left, 0, -1, dna)
				if rest2 < left and not touched.has(box):
					touched.append(box)
				left = rest2
		moved += s.count - left
		s.take(s.count - left)
		left_total += left
	p.inv.changed.emit()
	for box in touched:
		box.queue_redraw()
		chest_changed(box)
	var r: Dictionary
	if moved <= 0:
		r = op_said(0, SORT_NO_PLACE if left_total > 0 else SORT_EMPTY, Tone.WARN if left_total > 0 else Tone.DIM)
	elif left_total > 0:
		r = op_said(moved, Tr.pack("Разложено по сундукам: %d шт. Осталось %d — им места рядом нет.", [moved, left_total]), Tone.OK)
	else:
		r = op_said(moved, Tr.pack("Разложено по сундукам: %d шт. Хотбар не тронут.", [moved]), Tone.OK)
	r["chests"] = touched
	return r


## Предмет «в руке» (hand[0]) не пропадает: обратно в инвентарь, не влез — в открытый
## сундук, и уж совсем никак — на землю под ноги (подберётся, когда будет место).
static func return_hand(p: Player, chest, hand: Array) -> void:
	var held: ItemStack = hand[0]
	if held.is_empty():
		hand[0] = ItemStack.new()
		return
	var left: int = held.count
	if p:
		left = p.inv.add(held.id, left, held.dna)
		if left > 0 and chest and is_instance_valid(chest) and not Balance.rented(held.id):
			left = Inventory.stack_into(chest.slots, held.id, left, 0, -1, held.dna)
		if left > 0:
			ItemEntity.drop(held.id, left, p.global_position, held.dna)
	hand[0] = ItemStack.new()


## Что сказать бросившему: вещь, число и как взять её обратно. Строка — в одну линию внизу
## рюкзака: на телефоне стоя там 488 px (замер: самое длинное имя и «×64» — 486 px). В гостях
## (at_door) — в домике и в каюте котолёта — вещь летит за дверь, на улицу.
static func drop_text(id: int, n: int, at_door: bool = false) -> String:
	return Tr.shown(drop_pack(id, n, at_door))


## То же для Tr.pack: строку бросившему клиенту переведёт он сам.
static func drop_pack(id: int, n: int, at_door: bool = false) -> String:
	var args: Dictionary = {"item": Tr.word(DB.item_name(id)), "n": n}
	if at_door:
		return Tr.pack("За дверь: {item} ×{n}. Отойди и вернись — возьмёшь.", args)
	return Tr.pack("Брошено: {item} ×{n}. Отойди и вернись — возьмёшь.", args)


## Бросить n предметов из ячейки: вещь летит вперёд от героя, дальше радиуса притяжения —
## другу в лапы, а не обратно в рюкзак (Balance.DROP_THROW). Раньше она падала под ноги и
## через полсекунды возвращалась бросившему. Бросившему она не идёт в лапы, пока он не отошёл
## от неё (ItemEntity.dropped_by, #948): у стены, в яме и на бегу бросок не улетал дальше
## притяжения, и выброшенное через полторы секунды снова было в рюкзаке. Итог: {n, text, tone}.
static func drop(p: Player, arr: Array, index: int, n: int) -> Dictionary:
	if index < 0 or index >= arr.size() or n <= 0:
		return {"n": 0, "text": "", "tone": Tone.DIM}
	var s: ItemStack = arr[index]
	if s.is_empty():
		return {"n": 0, "text": "", "tone": Tone.DIM}
	var id: int = s.id
	if Balance.rented(id):
		# Прокатное не выбрасывают: прокат забирает его сразу, срок закрыт.
		var gear: int = Balance.ski_base(id)
		s.take(s.count)
		p._rent_return(gear, "")
		p.inv.changed.emit()
		return op_said(1, Tr.pack("Прокат забрал %s: прокатное не выбрасывают", [Tr.word(DB.item_name(gear), true)]), Tone.INFO)
	var memory: int = s.dna   # опустевшая стопка память забудет — семечко её уносит
	var k: int = s.take(n)
	# В гостях (домик, каюта котолёта) герой ходит по своей карте поверх мира: место, где он
	# стоит, в мире — воздух над улицей или стена соседнего дома. Вещь ложится за дверь.
	var host: Node2D = p.guest_house()
	var at: Vector2 = host.door_pos() + Vector2(0.0, 4.0) if host != null else p.global_position
	var e: ItemEntity = ItemEntity.drop(id, k, at + Vector2(0.0, -4.0), memory)
	e.vel = Vector2.ZERO if host != null else Vector2(float(p.facing) * Balance.DROP_THROW.x, Balance.DROP_THROW.y)
	e.pickup_delay = Balance.DROP_PICKUP_DELAY
	e.mark_dropped(p)
	p.inv.changed.emit()
	return op_said(k, drop_pack(id, k, host != null), Tone.INFO)


## Хотбар: выбрать ячейку i.
static func select(p: Player, i: int) -> void:
	if Net.is_client():
		p.inv.selected = clampi(i, 0, p.inv.hotbar_size - 1)
		send(Op.SELECT, {"slot": i})
		return
	if i >= 0 and i < p.inv.hotbar_size:
		p.inv.selected = i


# ------------------------------------------------------------------ КРАФТ


## Хост: можно ли сделать рецепт этому герою. {code: ok|locked|far|missing, near, reason, pack} —
## reason на языке игрока, pack — та же причина для клиента (ключ или Tr.pack).
## Панель считает то же со своими кэшами и подписями; здесь — проверка команды клиента.
static func craft_check(p: Player, rec: Dictionary) -> Dictionary:
	var station: String = String(rec["station"])
	# who = прокси клиента: подбор (#171) смотрит его рюкзак, не героя хоста.
	if not DB.recipe_unlocked(rec, p):
		var why: String = Tr.pack("Нет чертежа: «%s» — в терминале.", [Tr.word(DB.item_name(int(rec.get("out", 0))))])
		if Game.blueprint_name(int(rec.get("out", 0))) == "":
			var how: String = ItemNotes.reveal_pack(rec)
			if how != "":
				why = how
			elif String(rec.get("reveal", "")) == "seen":
				why = "Рецепт ещё закрыт: сначала подбери ингредиент."   # i18n: таблица
		return _check("locked", null, why)
	var near: MachineBase = null
	if station != "hand":
		return _check("far", null, "Станков больше нет: крафт только руками.")   # i18n: таблица
	for id in rec["in"].keys():
		if p.inv.count_of(id) < int(rec["in"][id]):
			return _check("missing", near, "Не хватает материалов.")   # i18n: таблица
	return _check("ok", near, "")


static func _check(code: String, near: MachineBase, pack: String) -> Dictionary:
	return {"code": code, "near": near, "reason": Tr.shown(pack), "pack": pack}


## Строка «Скрафчено»: куда легла вещь. Хотбар бывает занят (на телефоне в нём шесть ячеек,
## и набор новичка занимает все) — тогда готовая постройка ложится в рюкзак, а ищут её внизу
## экрана. Тому, что ставят или едят из лапы, строка говорит, что делать.
static func craft_text(p: Player, out_id: int, amount: int) -> String:
	return Tr.shown(craft_pack(p, out_id, amount))


## То же для Tr.pack: строку клиенту переведёт он сам.
static func craft_pack(p: Player, out_id: int, amount: int) -> String:
	var head: String = Tr.pack("Скрафчено: %s ×%d", [Tr.word(DB.item_name(out_id)), amount])
	var tail: String = Tr.word(" — в рюкзаке.")
	if p.inv.in_hotbar(out_id):
		tail = Tr.word(" — в хотбаре.")
	elif DB.item_place(out_id) != "" or DB.item_food(out_id) > 0.0:
		tail = Tr.word(" — в рюкзаке. Переложи в хотбар — возьмёшь в лапу.")
	return Tr.join([head, tail], "")


## Сделать рецепт (проверка уже пройдена): руками — в инвентарь (полон — под ноги),
## станком near — сырьё в станок. Итог: {text, pack, tone} для обратной связи.
static func do_craft(p: Player, rec: Dictionary, _near: MachineBase) -> Dictionary:
	var station: String = String(rec["station"])
	var out: Dictionary = {}
	var before: Dictionary = {}
	for id in rec["in"].keys():
		before[id] = p.inv.count_of(int(id))
	for id in rec["in"].keys():
		p.inv.remove_id(id, int(rec["in"][id]))
	var out_id: int = int(rec["out"])
	var amount: int = int(rec["amount"])
	var item: String = Tr.word(DB.item_name(out_id))
	if station == "hand":
		var left: int = p.inv.add(out_id, amount)
		if left > 0 and bool(rec.get("free", false)):
			# Каталог мастерской: что не влезло, под ноги не сыплем — вещей там сколько угодно.
			out = op_said(0, "Рюкзак полон: освободи ячейку — и бери." if left >= amount   # i18n: таблица
					else Tr.pack("В рюкзаке: %s ×%d — больше не влезло.", [item, amount - left]), Tone.WARN)
		elif left > 0:
			# Инвентарь полон — результат не пропадает, падает под ноги.
			ItemEntity.drop(out_id, left, p.global_position)
			out = op_said(0, Tr.pack("Скрафчено: %s ×%d — рюкзак полон, лежит под ногами.", [item, amount]), Tone.WARN)
		elif bool(rec.get("free", false)):
			# Каталог мастерской (Creative): вещь не сделана, а взята.
			out = op_said(0, Tr.pack("В рюкзаке: %s ×%d.", [item, amount]), Tone.OK)
		else:
			out = op_said(0, craft_pack(p, out_id, amount), Tone.OK)
	else:
		# Станков нет (#170): сырьё возвращаем, крафт не уходит «в никуда».
		for id in rec["in"].keys():
			p.inv.add(int(id), int(rec["in"][id]))
		out = op_said(0, "Станков больше нет: крафт только руками.", Tone.WARN)   # i18n: таблица
	if not bool(rec.get("free", false)):
		Game.stats_crafted += 1
		PlayDiary.act(p, "craft", out_id, amount)   # дневник прогона (#1479)
		p.note_team_play()
		# Крафт съел то, что уже хватало на доску склада (или сундук у неё): сказать, а не молча
		# откатить цель карточки «Сейчас».
		var spent: String = Game.voyage.store_spent(p, rec, before) if station == "hand" and Game.voyage != null else ""
		if spent != "":
			p.tell(spent, Color(1.0, 0.85, 0.5))
	return out


# ------------------------------------------------------------------ ЧЕРТЕЖИ (#169)
## Дерево снято. Команда UNLOCK в протоколе осталась (длина кадра не меняется без бампа
## PROTO) и теперь несёт выбор подарка рассвета (Perks, ADR-021): номер карточки в том же
## байте, где был номер узла. Хост прежней версии ответит на неё отказом — подарка у героя
## на таком хосте и не бывает.


# ------------------------------------------------------------------ КЛИЕНТ: КОМАНДЫ

## Отправить команду хосту. cb(ok: bool, text: String) — по ответу. Номер запроса.
static func send(op: int, args: Dictionary, cb: Callable = Callable()) -> int:
	_req = (_req % 0xFFFF) + 1
	if op != Op.CLOSE:
		_pending[_req] = {"op": op, "us": Time.get_ticks_usec(), "cb": cb}
	stats["sent"] = int(stats.get("sent", 0)) + 1
	Net.send(NetCodec.Msg.CMD, NetCodec.encode_cmd(op, _req, NetCodec.encode_inv_args(op, args)))
	return _req


## Сколько команд ещё ждут ответа хоста.
static func pending_count() -> int:
	return _pending.size()


## Клетка сундука для команд (CELL_NONE — без сундука).
static func cell_of(c: Chest) -> int:
	if c == null or not is_instance_valid(c):
		return NetCodec.CELL_NONE
	return NetCodec.cell_idx(c.cell)


func _on_result(sender: int, payload: PackedByteArray) -> void:
	if sender != 1:
		return
	var d: Dictionary = NetCodec.decode_cmd_result(payload)
	if d.is_empty() or not _pending.has(int(d["req"])):
		return
	var e: Dictionary = _pending[int(d["req"])]
	_pending.erase(int(d["req"]))
	stats["replies"] = int(stats.get("replies", 0)) + 1
	if not bool(d["ok"]):
		stats["refused"] = int(stats.get("refused", 0)) + 1
	var rtt: PackedFloat32Array = stats.get("rtt_ms", PackedFloat32Array())
	rtt.append(float(Time.get_ticks_usec() - int(e["us"])) / 1000.0)
	stats["rtt_ms"] = rtt     # PackedFloat32Array — значение: кладём обратно
	var cb: Callable = e["cb"]
	if cb.is_valid():
		# Ответ хоста — ключ или Tr.pack: на язык игрока его переводит клиент (ADR-013, Л3).
		cb.call(bool(d["ok"]), Tr.shown(String(d["reason"])))


## Клиент: содержимое сундука с хоста (открыть окно, обновить, закрыть).
func _on_chest(sender: int, payload: PackedByteArray) -> void:
	if sender != 1 or not Net.is_client():
		return
	var d: Dictionary = NetCodec.decode_chest(payload)
	if d.is_empty():
		return
	var c: Chest = World.machines.get(NetCodec.idx_cell(int(d["cell"]))) as Chest
	var flags: int = int(d["flags"])
	if c == null:
		# Сундука у клиента нет (снесён): окно, открытое на нём, закрыть.
		var open_c = UI.panel.chest if UI.panel != null else null
		if open_c != null and (not is_instance_valid(open_c) or cell_of(open_c) == int(d["cell"])):
			UI.panel.close()
		if flags == 0:
			_early[int(d["cell"])] = [payload, Time.get_ticks_msec() + EARLY_MS]
		return
	_early.erase(int(d["cell"]))
	var slots: Array = d["slots"]
	for i in mini(slots.size(), c.slots.size()):
		var e: Array = slots[i]
		c.slots[i] = ItemStack.new(int(e[0]), int(e[1]), Plant.seed_memory(int(e[0]), int(e[2]) if e.size() > 2 else 0)) \
				if int(e[1]) > 0 else ItemStack.new()
	# Сундук соседа: что в нём числится за этим героем — окно отмечает это лапкой.
	c.client_mine = d["mine"] if d.get("mine") is Dictionary else {}
	# Кадр без «открыть», а окно этого сундука закрыто: хост говорит, что внутри, пока герой рядом.
	if flags == 0 and (UI.panel == null or UI.panel.chest != c):
		c.net_peek = true
	c.queue_redraw()
	if flags & NetCodec.CHEST_CLOSED:
		if UI.panel != null and UI.panel.chest == c:
			UI.panel.close()
		return
	if flags & NetCodec.CHEST_OPEN:
		UI.open_chest(c)
	elif UI.panel != null:
		UI.panel.queue_redraw()


## Клиент: исследования, главы и обрывки команды (общие, D10).
func _on_tech(sender: int, payload: PackedByteArray) -> void:
	if sender != 1 or not Net.is_client():
		return
	var d: Dictionary = NetCodec.decode_tech(payload)
	if d.is_empty():
		return
	# d["research"] — заглушка старого пакета TECH: счётчик данных снят (#169).
	Tech.net_apply(int(d["kind"]), int(d["arg"]), String(d["text"]))


func _on_session_ended(_reason: String = "") -> void:
	_pending.clear()
	_subs.clear()
	_sub_of.clear()
	_sent_hash.clear()
	_open_ms.clear()
	_peeks.clear()
	_early.clear()


# ------------------------------------------------------------------ ХОСТ: ВЫПОЛНЕНИЕ

## Хост: команда клиента. Порядок ответа: INV, CHEST (подписчикам и отправителю), CMD_RESULT —
## к ответу у клиента всё уже свежее.
func _on_cmd(sender: int, payload: PackedByteArray) -> void:
	if not Net.is_host():
		return
	var c: Dictionary = NetCodec.decode_cmd(payload)
	if c.is_empty():
		return
	var op: int = int(c["op"])
	var a: Dictionary = NetCodec.decode_inv_args(op, c["args"])
	var p: Player = _proxy(sender)
	var res: Dictionary = {"ok": false, "text": "Команда не распознана.", "chest": null}   # i18n: таблица — переводит клиент
	if p == null:
		res["text"] = "Героя нет."   # i18n: таблица
	elif not a.is_empty():
		# Сундук соседа по миру: что герой положил в него этой командой, числится за ним
		# (KeeperPost.note_put) — он сможет забрать это назад кнопкой «Забрать своё».
		var box: Chest = _chest_at(int(a.get("cell", NetCodec.CELL_NONE)))
		var post: KeeperPost = box.neighbour() if box != null and is_instance_valid(box) else null
		var before: Dictionary = KeeperPost.stock_of(box) if post != null else {}
		res = _exec(p, sender, op, a)
		if post != null and is_instance_valid(post):
			post.note_put(p, before)
	stats["exec"] = int(stats.get("exec", 0)) + 1
	if not bool(res["ok"]):
		stats["host_refused"] = int(stats.get("host_refused", 0)) + 1
	if op == Op.CLOSE:
		return
	if p != null:
		_push_inv(sender, p)
	var ch: Chest = res.get("chest") as Chest
	if ch != null:
		_push_chest(ch, sender)
	# Ответ — ключ или Tr.pack (переводит клиент). Строка длиннее, чем везёт ответ команды
	# (NetCodec.REASON_BYTES), ушла бы обрезанной посреди записи — её хост говорит герою
	# уведомлением, а ответ — пустой. Таких строк в игре нет: это страховка.
	var said: String = String(res["text"])
	if said.to_utf8_buffer().size() > NetCodec.REASON_BYTES and p != null:
		p.tell(said, Color(0.85, 0.9, 1.0))
		said = ""
	Net.send(NetCodec.Msg.CMD_RESULT, NetCodec.encode_cmd_result(int(c["req"]), bool(res["ok"]), said), sender)


## Хост: выполнить команду героя p. Итог: {ok, text, chest} — chest, если команда его трогала
## (подписчики получат свежее содержимое).
func _exec(p: Player, peer: int, op: int, a: Dictionary) -> Dictionary:
	var res: Dictionary = {"ok": false, "text": "", "chest": null}
	match op:
		Op.MOVE, Op.SPLIT:
			return _exec_move(p, op, a)
		Op.TAKE_ALL, Op.PUT_ALL:
			# «Сложить» без сундука — «Разложить» из рюкзака: по своим сундукам рядом.
			if op == Op.PUT_ALL and int(a["cell"]) == NetCodec.CELL_NONE:
				var sorted: Dictionary = sort_bag(p)
				return {"ok": int(sorted["n"]) > 0, "text": _pack_of(sorted), "chest": null}
			var ch: Chest = _chest_near(p, int(a["cell"]))
			if ch == null:
				res["text"] = FAR_CHEST
				res["chest"] = _chest_at(int(a["cell"]))
				return res
			# Сундук соседа по миру: «Забрать всё» в его окне — «Забрать своё» (KeeperPost.take_mine).
			if op == Op.TAKE_ALL and ch.neighbour() != null:
				var mine: Dictionary = ch.neighbour().take_mine(p)
				return {"ok": int(mine["n"]) > 0, "text": _pack_of(mine), "chest": ch}
			if op == Op.TAKE_ALL and ch.locked_to(p):
				return {"ok": false, "text": ch.locked_pack(), "chest": ch}
			var r: Dictionary = take_all(p.inv, ch) if op == Op.TAKE_ALL else put_all(p.inv, ch)
			return {"ok": int(r["n"]) > 0, "text": _pack_of(r), "chest": ch}
		Op.MARK:
			return _exec_mark(p, int(a["cell"]))
		Op.CRAFT:
			var idx: int = int(a["recipe"])
			if idx < 0 or idx >= DB.recipes.size():
				res["text"] = "Нет такого рецепта."   # i18n: таблица — ответ клиенту, переводит он сам
				return res
			var rec: Dictionary = DB.recipes[idx]
			for k in maxi(1, int(a["times"])):
				var chk: Dictionary = craft_check(p, rec)
				if String(chk["code"]) != "ok":
					if k == 0:
						res["text"] = String(chk["pack"])
						return res
					break
				var r2: Dictionary = do_craft(p, rec, chk["near"])
				res = {"ok": true, "text": _pack_of(r2), "chest": null}
			return res
		Op.DROP:
			var chd: Chest = null
			if int(a["from"]) == Box.CHEST:
				chd = _chest_near(p, int(a["cell"]))
				if chd == null:
					res["text"] = FAR_CHEST
					return res
				if chd.locked_to(p):
					return {"ok": false, "text": chd.locked_pack(), "chest": chd}
			var arr = _arr(p, chd, int(a["from"]))
			if arr == null or not _expect(arr, int(a["fslot"]), int(a["id"]), int(a["n"])):
				res["text"] = LATE
				res["chest"] = chd
				return res
			var r3: Dictionary = drop(p, arr, int(a["fslot"]), int(a["n"]))
			if chd != null:
				chd.queue_redraw()
			return {"ok": int(r3["n"]) > 0, "text": _pack_of(r3), "chest": chd}
		Op.SELECT:
			var s: int = int(a["slot"])
			if s < 0 or s >= p.inv.hotbar_size:
				res["text"] = NO_SLOT
				return res
			p.inv.selected = s
			return {"ok": true, "text": "", "chest": null}
		Op.UNLOCK:
			# Подарок рассвета (Perks): клиент выбрал карточку — хост сверяет её с тремя
			# предложенными и отдаёт подарок герою. Раньше этой командой открывали узел дерева
			# чертежей (#169, снято): место в списке команд и размер аргумента те же.
			var no_gift: String = p.gift_take(int(a["node"]))
			return {"ok": no_gift == "", "text": no_gift, "chest": null}
		Op.CLOSE:
			_unsubscribe(peer)
			return {"ok": true, "text": "", "chest": null}
		Op.TALK:
			var line: String = p.net_talk(int(a["npc"]))
			return {"ok": line != "", "text": line, "chest": null}
		Op.NAP:
			var said: String = p.net_nap(int(a["npc"]))
			return {"ok": said != "", "text": said, "chest": null}
		Op.BAKE:
			# Печь пекарни Города котиков: припасы — из инвентаря героя клиента (хост), выпечку
			# выбирает его лапа (выбранную ячейку прокси хост знает из ввода). Ответ — ключ или
			# Tr.pack: переведёт клиент; испекла — ключ из HouseInterior.BAKE_READY.
			var baked: String = HouseInterior.bake(p)
			return {"ok": HouseInterior.BAKE_READY.has(baked), "text": baked, "chest": null}
		Op.RENT:
			# Вещь за рыбки: рыбки клиент отдал из своего кошелька — хост кладёт предмет.
			# Лавка Города котиков (CityShop): герой стоит в лавке, где такое продают.
			if not CityShop.deal_of(int(a["item"])).is_empty():
				var bought: Dictionary = CityShop.hand_out(p, int(a["item"]))
				return {"ok": bool(bought["ok"]), "text": String(bought["text"]), "chest": null}
			# Прокат курорта: герой у проката и такой предмет там выдают.
			var rented: String = SkiRental.hand_out(p, int(a["item"]))
			return {"ok": rented == "", "text": rented, "chest": null}
		Op.SKILLS:
			# Клиент выучил навык (рыбки — в его профиле): хост считает копку, урон и
			# усталость его героя — берёт новые уровни.
			p.apply_skills(Skills.unpack(int(a["v"])))
			return {"ok": true, "text": "", "chest": null}
		Op.SETUP:
			# Призрак схемы (GhostPlan): клиент поставил блок в призрак — хост поворачивает и
			# настраивает его, как на схеме. Только рядом с героем.
			var sc: Vector2i = NetCodec.idx_cell(int(a["cell"]))
			var sm = World.machines.get(sc)
			if sm == null or not is_instance_valid(sm) or World.cell_to_world(sc).distance_to(p.global_position) > 24.0 * World.TILE:
				res["text"] = FAR_MACHINE
				return res
			GhostPlan.configure(sm, int(a["dir"]), int(a["mode"]))
			return {"ok": true, "text": "", "chest": null}
		Op.NEURON:
			# Окно нейрона у клиента: урок, вес, порог, сброс — считает хост. Только рядом с героем.
			# Та же команда «клетка, действие, аргумент» — у экрана (знак, точка, цвет), у копилки хозяйства (положил рыбки),
			# у памятника (отлить ступень, потереть нос),
			# у проката курорта (занять ничей прокат), у ящика червя (выбрать груз червю и число),
			# у ящика заказа (образец и число заказа), у сундука (замочек хозяина и замок со значками:
			# Chest.ACT_STASH, ACT_LOCK, ACT_TRY),
			# у пульта заводного котика (лента, пуск, стоп) и у верстака и тележки (окно образца,
			# Workplace.ACT_SAMPLE). Учёба работника (ACT_TEACH) — команда хозяйства из журнала: место
			# ищется по имени работника, и стоять рядом не надо.
			if int(a["act"]) == Workplace.ACT_TEACH:
				var taught: Dictionary = Workers.teach(p, int(a["arg"]))
				return {"ok": bool(taught["ok"]), "text": String(taught["text"]), "chest": null}
			if int(a["act"]) == YardFeast.ACT_FEAST:
				var feast: Dictionary = YardFeast.hold(p)
				return {"ok": bool(feast["ok"]), "text": String(feast["text"]), "chest": null}
			# Детали схемы за рыбки (SchemeKit): клетки тоже нет, хост считает по призраку игрока.
			if int(a["act"]) == SchemeKit.ACT_KIT:
				var sent: Dictionary = SchemeKit.hand_out(p, int(a["arg"]))
				return {"ok": bool(sent["ok"]), "text": String(sent["text"]), "chest": null}
			# Груз котолёта за рыбки (CargoBuy): на месте клетки — предмет строки.
			if int(a["act"]) == CargoBuy.ACT_BUY:
				var parcel: Dictionary = CargoBuy.deliver(p, int(a["cell"]), int(a["arg"]))
				return {"ok": bool(parcel["ok"]), "text": String(parcel["text"]), "chest": null}
			var nc: Vector2i = NetCodec.idx_cell(int(a["cell"]))
			var nm = World.machines.get(nc)
			var sampled: bool = nm is Workplace and (nm as Workplace).takes_sample()
			if not (nm is Neuron or nm is LightScreen or nm is FishPail or nm is CatStatue or nm is SkiRental or nm is Chest or nm is ClockworkConsole or sampled) \
					or World.cell_to_world(nc).distance_to(p.global_position) > 24.0 * World.TILE:
				res["text"] = FAR_MACHINE
				return res
			# Пульт и ящик соседа по ярмарке (FairYards) — его: ленту и заказ игрок не правит.
			if nm.permanent and not nm is FishPail and Game.fair.sites.site_at(nc) != 0:
				res["text"] = FAR_MACHINE
				return res
			if nm is FishPail and int(a["act"]) == FishPail.ACT_PUT:
				res["ok"] = (nm as FishPail).deposit(p, int(a["arg"]))
				return res
			if nm is CatStatue and int(a["act"]) == CatStatue.ACT_CAST:
				res["ok"] = (nm as CatStatue).net_cast(p, int(a["arg"]))
				return res
			var said: String = String(nm.net_cmd(p, int(a["act"]), int(a["arg"])))
			return {"ok": true, "text": said, "chest": null}
		Op.FISH:
			# Рыбка или рачок лапками: живность у клиента своя, а запас озера общий — хост
			# берёт рыбу из озера у героя и шлёт рыбку в его кошелёк.
			var caught: Dictionary = Fishery.catch_by_hand(p)
			return {"ok": bool(caught["ok"]), "text": String(caught["text"]), "chest": null}
		Op.ERRAND:
			# Поручение города (CityBoard, ADR-028): герой клиента у стола с печатью в ратуше —
			# хост забирает из его рюкзака, что просили, и кладёт награду.
			var errand: Dictionary = CityBoard.hand_in(p, int(a["n"]))
			return {"ok": bool(errand["ok"]), "text": String(errand["text"]), "chest": null}
		Op.DAILY:
			# Задание дня (ADR-023, § 8): у героя клиента случилось то, что бывает только у него
			# (труба своего дома, телескоп, тайник), — хост сверяет место и засчитывает общий счёт.
			var daily: Dictionary = DailyTask.net_note(p, int(a["task"]))
			return {"ok": bool(daily["ok"]), "text": String(daily["text"]), "chest": null}
		Op.FAIR:
			return Game.fair.command(p, int(a["act"]), int(a["target"]))
		Op.FRIEND:
			# Друзья хозяйства (Ф2, #984): герой клиента делит хозяйство с котиком по метке или больше
			# не делит — решает хост, списки сразу уходят обоим (Msg.FRIENDS).
			var shared: Dictionary = NetLapse.set_friend(p, int(a["tag"]), bool(a["on"]))
			return {"ok": bool(shared["ok"]), "text": String(shared["text"]), "chest": null}
		Op.NAME:
			# Имя для вещи за озером (StarEcho): лепесток в рюкзаке и место у лапы хост сверяет сам. Вместо формы SEED —
			# семечко в новом мире (глава 5, RollCall.plant): сажают его из телескопа, без лепестка и без озера.
			if int(a["shape"]) == StarEchoSong.SEED:
				return {"ok": RollCall.plant(p, int(a["color"])), "text": "", "chest": null}
			var no_name: String = Game.star_echo.give_name(p, int(a["shape"]), int(a["color"]), int(a["second"]),
					int(a["size"])) if is_instance_valid(Game.star_echo) else NO_SLOT
			return {"ok": no_name == "", "text": no_name, "chest": null}
		Op.VOYAGE:
			# Котолёт (docs/rocket.md): сесть/выйти, кнопка, построить, куда летим.
			var vs: String = Game.voyage.net_cmd(p, int(a["act"]), int(a["arg"])) if Game.voyage != null else ""
			return {"ok": true, "text": vs, "chest": null}
	return res


## MOVE и SPLIT: проверка «опоздавшей» команды — в ячейке «откуда» должен лежать тот же
## предмет и не меньше n (иначе отказ и свежее содержимое).
func _exec_move(p: Player, op: int, a: Dictionary) -> Dictionary:
	var res: Dictionary = {"ok": false, "text": "", "chest": null}
	var from: int = int(a["from"])
	var to: int = int(a["to"])
	var fslot: int = int(a["fslot"])
	var tslot: int = int(a["tslot"])
	var ch: Chest = null
	if from == Box.CHEST or to == Box.CHEST or (tslot == NetCodec.SLOT_AUTO and int(a["cell"]) != NetCodec.CELL_NONE):
		ch = _chest_near(p, int(a["cell"]))
		if ch == null:
			res["text"] = FAR_CHEST
			res["chest"] = _chest_at(int(a["cell"]))
			return res
	res["chest"] = ch
	if ch != null and _takes_from_locked(p, ch, from, to, tslot, a):
		res["text"] = ch.locked_pack()
		return res
	var src = _arr(p, ch, from)
	if src == null:
		res["text"] = NO_SLOT
		return res
	var need: int = 1 if tslot == NetCodec.SLOT_AUTO or op == Op.SPLIT else int(a["n"])
	if not _expect(src, fslot, int(a["id"]), need):
		res["text"] = LATE
		return res
	# Прокатное в сундук не идёт — ни прямо, ни обменом стопок из сундука.
	if to == Box.CHEST and from != Box.CHEST and Balance.rented((src[fslot] as ItemStack).id):
		res["text"] = RENT_STAYS
		return res
	if from == Box.CHEST and to == Box.INV and tslot >= 0 and tslot < p.inv.slots.size() \
			and (int(a["flags"]) & NetCodec.MOVE_SWAP) != 0 and Balance.rented(p.inv.slots[tslot].id):
		res["text"] = RENT_STAYS
		return res
	if tslot == NetCodec.SLOT_AUTO and op == Op.MOVE:
		var r: Dictionary = quick_from_chest(p.inv, ch, fslot) if from == Box.CHEST else quick_from_inv(p.inv, ch, fslot)
		return {"ok": int(r["n"]) > 0, "text": _pack_of(r), "chest": ch}
	var dst = _arr(p, ch, to)
	if dst == null:
		res["text"] = NO_SLOT
		return res
	var n: int = int(a["n"])
	if op == Op.SPLIT:
		n = int(ceil(float((src[fslot] as ItemStack).count) * 0.5))
		if tslot == NetCodec.SLOT_AUTO:
			tslot = -1
			for i in dst.size():
				if (dst[i] as ItemStack).is_empty():
					tslot = i
					break
	if tslot < 0 or tslot >= dst.size():
		res["text"] = "Места нет."   # i18n: таблица
		return res
	if to == Box.INV and not p.inv.is_open(tslot):
		res["text"] = LOCKED_SLOT
		return res
	var k: int = xfer(src, fslot, dst, tslot, n, (int(a["flags"]) & NetCodec.MOVE_SWAP) != 0)
	if ch != null:
		ch.queue_redraw()
	if k <= 0:
		res["text"] = "Не переложить: ячейка занята."   # i18n: таблица
		return res
	return {"ok": true, "text": "", "chest": ch}


## Берёт ли команда MOVE или SPLIT вещи из сундука, запертого для героя p (Chest.locked_to:
## сундук другого игрока на выделенном сервере — хозяин в мире или нет — или сундук соседа по
## миру). Положить в такой
## сундук можно; взять, переложить внутри и обменять стопку на лежащую в нём — нет.
static func _takes_from_locked(p: Player, ch: Chest, from: int, to: int, tslot: int, a: Dictionary) -> bool:
	if not ch.locked_to(p):
		return false
	if from == Box.CHEST:
		return true
	if to != Box.CHEST or (int(a["flags"]) & NetCodec.MOVE_SWAP) == 0 or tslot < 0 or tslot >= ch.slots.size():
		return false
	# Семечки с разной памятью — разные вещи (xfer): обмен вынес бы чужие.
	var there: ItemStack = ch.slots[tslot]
	var src = _arr(p, ch, from)
	var at: int = int(a.get("fslot", -1))
	var mine: int = (src[at] as ItemStack).dna if src != null and at >= 0 and at < src.size() else Dna.NONE
	return not there.is_empty() and not there.same(int(a["id"]), mine)


## Ячейка arr[i] держит предмет id не меньше n штук.
static func _expect(arr: Array, i: int, id: int, n: int) -> bool:
	if i < 0 or i >= arr.size():
		return false
	var s: ItemStack = arr[i]
	return not s.is_empty() and s.id == id and s.count >= maxi(n, 1)


## Слоты контейнера героя p (рука по сети не ходит — null).
static func _arr(p: Player, ch: Chest, box: int):
	match box:
		Box.INV:
			return p.inv.slots
		Box.CHEST:
			return ch.slots if ch != null else null
	return null


## Хост: кнопка «Сделать меткой базы». Сундук рядом, свой — перенос и GLOBAL.
## Чужой и капсульный — отказ текстом тому, кто нажал. Содержимое сундука не меняется.
func _exec_mark(p: Player, cell: int) -> Dictionary:
	var ch: Chest = _chest_near(p, cell)
	if ch == null:
		return {"ok": false, "text": FAR_CHEST, "chest": _chest_at(cell)}
	if Game.base_mark_move(ch.cell, p):
		p._notify("Метка базы перенесена на этот сундук.", Color(0.45, 0.95, 0.7))
		return {"ok": true, "text": "Метка базы перенесена на этот сундук.", "chest": null}   # i18n: таблица
	if ch.cell == World.camp_chest_cell:
		return {"ok": false, "text": "Сундук лагеря меткой базы не становится.", "chest": null}   # i18n: таблица
	var owner: int = int(ch.owner_uid)
	if owner >= 0 and owner != int(p.net_uid):
		p._notify("Чужой сундук. Метку базы ставит только хозяин.", Color(1.0, 0.55, 0.4))
		return {"ok": false, "text": "Чужой сундук. Метку базы ставит только хозяин.", "chest": null}   # i18n: таблица
	return {"ok": false, "text": "Этот сундук меткой базы не становится.", "chest": null}   # i18n: таблица


func _proxy(peer: int) -> Player:
	for p in Game.players:
		if is_instance_valid(p) and p.peer_id == peer and p.net_role == Player.NetRole.PROXY:
			return p
	return null


static func _chest_at(cell: int) -> Chest:
	return World.machines.get(NetCodec.idx_cell(cell)) as Chest


## Сундук в клетке, если герой рядом (CHEST_REACH).
static func _chest_near(p: Player, cell: int) -> Chest:
	var c: Chest = _chest_at(cell)
	if c == null or c.global_position.distance_to(p.global_position) > CHEST_REACH:
		return null
	return c


# ------------------------------------------------------------------ ХОСТ: РАССЫЛКА

## Инвентарь владельцу сразу (не ждать такта NetPlayers): тот же кадр INV; сумму, по
## которой NetPlayers решает «изменился ли», сбрасываем, чтобы он не дублировал.
func _push_inv(peer: int, p: Player) -> void:
	var np = main.get("net_players") if main != null else null
	if np != null and np._st.has(peer):
		np._st[peer]["inv_sum"] = -1
		np._send_inv(peer)
		return
	var slots: Array = []
	for s in p.inv.slots:
		slots.append([s.id, s.count, s.dna])
	Net.send(NetCodec.Msg.INV, NetCodec.encode_inv(slots, p.inv.selected, p.inv.seen_items.keys()), peer)


static func _chest_slots(c: Chest) -> Array:
	var slots: Array = []
	for s in c.slots:
		slots.append([s.id, s.count, s.dna])
	return slots


## Свежий сундук всем подписчикам (и also_peer, даже если он не подписан — отказ).
func _push_chest(c: Chest, also_peer: int = 0) -> void:
	var slots: Array = _chest_slots(c)
	_sent_hash[c.cell] = _chest_hash(c, slots)
	var subs: Dictionary = _subs.get(c.cell, {})
	for peer in subs:
		Net.send(NetCodec.Msg.CHEST, _chest_payload(c, 0, slots, int(peer)), int(peer))
	if also_peer > 1 and not subs.has(also_peer):
		Net.send(NetCodec.Msg.CHEST, _chest_payload(c, 0, slots, also_peer), also_peer)


## Кадр сундука для клиента peer. Сундук соседа (ADR-009 § 21) — с хвостом: что в нём числится за
## героем этого клиента; у каждого подписчика своё. Остальные сундуки — как были.
func _chest_payload(c: Chest, flags: int, slots: Array, peer: int) -> PackedByteArray:
	var post: KeeperPost = c.neighbour()
	if post == null:
		return NetCodec.encode_chest(cell_of(c), flags, slots)
	var hero: Player = _proxy(peer)
	return NetCodec.encode_chest(cell_of(c), flags, slots, post.mine_of(hero) if hero != null else {}, true)


## Отпечаток того, что подписчики уже видели: содержимое, а у сундука соседа — ещё и чьё оно.
func _chest_hash(c: Chest, slots: Array) -> int:
	var post: KeeperPost = c.neighbour()
	if post == null:
		return hash(slots)
	var mines: Array = []
	for peer in (_subs.get(c.cell, {}) as Dictionary).keys():
		var hero: Player = _proxy(int(peer))
		mines.append(post.mine_of(hero) if hero != null else {})
	return hash([slots, mines])


## Хост: прокси нажал E у сундука — окно открывается у владельца, он подписан на сундук.
static func host_open(p: Player, c: Chest) -> void:
	if inst == null or not Net.is_host() or c == null:
		return
	inst._open_for(p.peer_id, c)


func _open_for(peer: int, c: Chest) -> void:
	var now: int = Time.get_ticks_msec()
	if _sub_of.get(peer) == c.cell and now - int(_open_ms.get(peer, 0)) < REOPEN_MS:
		return
	_unsubscribe(peer)
	_open_ms[peer] = now
	_sub_of[peer] = c.cell
	if not _subs.has(c.cell):
		_subs[c.cell] = {}
	_subs[c.cell][peer] = true
	var slots: Array = _chest_slots(c)
	_sent_hash[c.cell] = _chest_hash(c, slots)
	Net.send(NetCodec.Msg.CHEST, _chest_payload(c, NetCodec.CHEST_OPEN, slots, peer), peer)
	NetLapse.publish_friends()   # следом — замок со значками, если этот игрок вправе его знать


## Клетка сундука, чьё окно открыто у клиента peer ((−1, −1) — никакого).
static func open_cell(peer: int) -> Vector2i:
	return inst._sub_of.get(peer, Vector2i(-1, -1)) if inst != null else Vector2i(-1, -1)


func _unsubscribe(peer: int) -> void:
	if not _sub_of.has(peer):
		return
	var cell: Vector2i = _sub_of[peer]
	_sub_of.erase(peer)
	if _subs.has(cell):
		(_subs[cell] as Dictionary).erase(peer)
		if (_subs[cell] as Dictionary).is_empty():
			_subs.erase(cell)
			_sent_hash.erase(cell)


## Хост: сундук изменили не командой клиента (свой герой хоста в панели) — подписчикам сразу.
static func chest_changed(c) -> void:
	if inst == null or not Net.is_host() or c == null or not is_instance_valid(c) or not inst._subs.has(c.cell):
		return
	inst._push_chest(c)


## Подписчики сундука (сценарии).
func subscribers(c: Chest) -> Array:
	return (_subs.get(c.cell, {}) as Dictionary).keys()


func _on_peer_left(id: int, _info: Dictionary) -> void:
	_unsubscribe(id)
	_open_ms.erase(id)
	_peeks.erase(id)


# ---- Что внутри, не открывая

## Хост: как часто клиенту говорят, что лежит в сундуках у его лап, с.
const PEEK_SEC: float = 0.5
var _peek_t: float = 0.0
## Хост: peer_id → {клетка: хэш отправленного}. Отошёл — сундук забыт, вернётся — придёт заново.
var _peeks: Dictionary = {}
## Клиент: что внутри, пришло раньше самого сундука (постройки идут другим каналом): индекс клетки →
## [кадр, до какого времени ждать]. Хост второй раз не скажет, пока содержимое не сменится.
const EARLY_MS: int = 5000
var _early: Dictionary = {}


func _apply_early() -> void:
	for idx in _early.keys():
		var kept: Array = _early[idx]
		if Time.get_ticks_msec() > int(kept[1]):
			_early.erase(idx)
		elif World.machines.get(NetCodec.idx_cell(idx)) is Chest:
			_on_chest(1, kept[0])


## Содержимое закрытых своих сундуков рядом (Chest.peek_for) — каждому клиенту, и только когда оно
## сменилось. Кадр — тот же CHEST без флагов: сборка без плашки лишь освежит ячейки.
func _push_peeks() -> void:
	var cells: int = ceili(CHEST_REACH / float(World.TILE))
	for p in Game.players:
		if not is_instance_valid(p) or p.net_role != Player.NetRole.PROXY or p.peer_id <= 1:
			continue
		var was: Dictionary = _peeks.get(p.peer_id, {})
		var now: Dictionary = {}
		var at: Vector2i = World.world_to_cell(p.global_position)
		for y in range(-cells, cells + 1):
			for x in range(-cells, cells + 1):
				var c: Chest = World.machines.get(at + Vector2i(x, y)) as Chest
				if c == null or c.global_position.distance_to(p.global_position) > CHEST_REACH or _sub_of.get(p.peer_id) == c.cell:
					continue
				if c.peek_for(p).is_empty():
					continue
				var slots: Array = _chest_slots(c)
				var h: int = hash(slots)
				now[c.cell] = h
				if was.get(c.cell) != h:
					Net.send(NetCodec.Msg.CHEST, _chest_payload(c, 0, slots, p.peer_id), p.peer_id)
		_peeks[p.peer_id] = now


## Хост: сундуки, открытые у клиентов, меняют ленты и манипуляторы — раз в POLL_SEC
## сверяем хэш содержимого; сундука больше нет — окно закрыть.
func _process(delta: float) -> void:
	if not Net.is_host():
		if not _early.is_empty():
			_apply_early()
		return
	_peek_t += delta
	if _peek_t >= PEEK_SEC:
		_peek_t = 0.0
		_push_peeks()
	if _subs.is_empty():
		return
	_poll_t += delta
	if _poll_t < POLL_SEC:
		return
	_poll_t = 0.0
	for cell in _subs.keys():
		var c: Chest = World.machines.get(cell) as Chest
		if c == null:
			var payload: PackedByteArray = NetCodec.encode_chest(NetCodec.cell_idx(cell), NetCodec.CHEST_CLOSED, [])
			for peer in (_subs[cell] as Dictionary).keys():
				Net.send(NetCodec.Msg.CHEST, payload, int(peer))
				_sub_of.erase(peer)
			_subs.erase(cell)
			_sent_hash.erase(cell)
			continue
		if _chest_hash(c, _chest_slots(c)) != int(_sent_hash.get(cell, 0)):
			_push_chest(c)


## Хост: главы и обрывки — всем клиентам (канал 0). Поле «данные» пакета — 0:
## счётчик снят, длина TECH не меняется без бампа PROTO (#169, очередь эпика #182).
func _on_chapter_read(i: int) -> void:
	if Net.is_host():
		Net.send_on(0, NetCodec.Msg.TECH, NetCodec.encode_tech(NetCodec.TechEv.CHAPTER, 0, i))


func _on_fragment_found(text: String) -> void:
	if Net.is_host():
		Net.send_on(0, NetCodec.Msg.TECH, NetCodec.encode_tech(NetCodec.TechEv.FRAGMENT, 0, 0, text))
