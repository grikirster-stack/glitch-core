class_name Dispenser
extends MachineBase
## Раздатчик (docs/logic.md, пакет 3): луч зажёгся — берёт один предмет из сундука рядом
## (с любой стороны, кроме передней) и выбрасывает его вперёд, куда смотрит носик (ПКМ —
## повернуть). «Встал на плитку — получил вишенку», «кнопка — выдать фонарик гостю»,
## с мигалкой — раздаёт по одному сам. Сундук пуст — щёлкает вхолостую.
##
## Выдаёт по одному и ждёт, пока прежний такой же предмет заберут: с мигалкой он выбрасывал
## сундук яблок за шесть секунд, кормушка брала восемь, остальное через пять минут пропадало
## на полу (плейтест башни, декабрь 2026). Теперь лишнее лежит в сундуке, а перед носиком —
## одна штука каждого вида. Улетело вниз, в шахту, — значит, забрали: жёлоб работает как раньше.
##
## Предметы — у хоста: выдаёт он (клиенту предмет приходит обычным SPAWN). Луч каждый
## считает сам, фронт хост ловит у себя, звук — всем.
##
## Подарочный режим (Ф3, #984; решение владельца 19.12.2026): E с цветком в лапе — цветок
## остаётся на раздатчике, и то, что он бросает, берёт любой: и при хозяине, и без него («кнопка —
## выдать фонарик гостю» работает, когда хозяина нет в мире). Ещё раз E с цветком — цветок снят.
## Без цветка — как раньше: пока хозяина нет в мире выделенного сервера, брошенное ждёт его
## (NetLapse.hold) — гость не заберёт лакомство, которое раздатчик бросает кормушке.

const NEIGHBORS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]
## Где раздатчик смотрит, лежит ли ещё прежний предмет: столько клеток вперёд от себя (и одна
## назад — брошенное вверх падает под него) и столько вбок. Предмет ложится в клетке-двух от
## носика, а кучки сливаются в двух клетках (ItemEntity.MERGE_CELLS).
const WAIT_AHEAD: int = 4
const WAIT_SIDE: int = 2
const WAIT_CHECK: float = 0.5
## Клиенту — в свободном байте состояния машины (MachineBase.net_state, как у сундука):
## сундук пуст, ждёт. Длина пакета та же.
const NF_EMPTY: int = 1
const NF_WAIT: int = 2
## Сундук рядом заперт: он хозяйский (выделенный сервер, NetLapse.guarded), а раздатчик поставил
## другой игрок (Chest.gives_to) — хозяин сундука в мире или нет, всё равно (Ф1). Прежняя сборка бит
## не читает: для неё такой сундук «пуст».
const NF_LOCKED: int = 4
## На раздатчике цветок — он дарит (gift). Тот же свободный байт: длина пакета прежняя.
const NF_GIFT: int = 8
## Слова тому, кто повязал и снял цветок: ключи каталога — переведёт сток (Player.tell).
const GIFT_ON: String = "Раздатчик с цветком дарит: что он бросит, возьмёт любой котик — и без хозяина."   # i18n: таблица
const GIFT_OFF: String = "Цветок снят: без хозяина раздатчик бросает вещи для него, а не для гостей."   # i18n: таблица
const C_PETAL: Color = Color("#FF8FC4")
const C_PETAL_HI: Color = Color("#FFE27A")
## Метка на выброшенном предмете: клетка сундука, из которого он взят. По ней кормушка червя
## узнаёт, что её кормит раздатчик, и откуда (WormFeeder.fed_from).
const FROM_CHEST: StringName = &"from_chest"

var lit: bool = false
## Подарочный режим: на раздатчике цветок, брошенное берёт любой (tie_gift, gifts_from).
var gift: bool = false
var _lit_now: bool = false
var _was_lit: bool = false
var _cd: float = 0.0
var _flash: float = 0.0
var _empty: bool = false
## Выдать нечего, потому что сундук рядом заперт для этого раздатчика — он чужой (подсказка говорит
## об этом).
var _locked: bool = false
## Сколько выдано, сколько раз сундук был пуст и сколько раз ждал, пока заберут (проверки).
var given: int = 0
var misses: int = 0
var waits: int = 0
## Последний выданный предмет, пока он летит, и вид предмета, которого раздатчик ждёт.
var _last: ItemEntity = null
var _wait_id: int = IDs.I.NONE
## Раз в WAIT_CHECK секунд ждущий раздатчик смотрит, не забрали ли предмет: лампа гаснет сразу,
## а не со следующим импульсом (с кнопкой его может не быть долго).
var _wait_t: float = 0.0
## Клиент: «ждёт» по слову хоста (вид предмета по сети не идёт).
var _net_wait: bool = false


func _init() -> void:
	kind = "Dispenser"
	z_index = 3
	beam_passer = true
	beam_logic = true
	can_turn = true


func beam_reset_inputs() -> void:
	lit = _lit_now
	_lit_now = false


func beam_pass(_in_dir: int, color: int) -> Array:
	if (color & 7) != 0:
		_lit_now = true
	return []


func _process(delta: float) -> void:
	super(delta)
	_cd = maxf(0.0, _cd - delta)
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 3.0)
		queue_redraw()
	if Net.is_authority() and lit and not _was_lit and _cd <= 0.0:
		dispense()
	_was_lit = lit
	if _wait_id != IDs.I.NONE and Net.is_authority():
		_wait_t -= delta
		if _wait_t <= 0.0:
			_wait_t = WAIT_CHECK
			if not lies_ahead(_wait_id):
				_wait_id = IDs.I.NONE
				queue_redraw()


## Выдать один предмет из соседнего сундука вперёд. Возвращает id (NONE — пусто или ждёт,
## пока заберут прежний). Вид, что ещё лежит перед носиком, пропускает: в сундуке яблоки и
## вишни — перед раздатчиком лежит по одной штуке каждого.
func dispense() -> int:
	_cd = Balance.DISPENSER_COOLDOWN
	_flash = 1.0
	var front: Vector2i = NEIGHBORS[dir & 3]
	var held: Array = [IDs.I.NONE]
	var taken: Callable = func(id: int) -> bool:
		if lies_ahead(id):
			held[0] = id
			return false
		return true
	var refused: bool = false
	for d in NEIGHBORS:
		if d == front:
			continue
		var n = World.machines.get(cell + d)
		if not (n is Chest):
			continue
		# Сундук ушедшего хозяина чужому раздатчику не отдаёт: иначе замок обходился бы тем,
		# что к запертому сундуку ставят раздатчик (NetLapse.locked_for).
		if not (n as Chest).gives_to(self):
			refused = true
			continue
		var id: int = n.take_any(IDs.I.NONE, taken)
		if id == IDs.I.NONE:
			continue
		_pop(id, (n as Chest).cell)
		given += 1
		_empty = false
		_locked = false
		_wait_id = IDs.I.NONE
		_sound("craft", -8.0, 1.3)
		queue_redraw()
		return id
	if int(held[0]) != IDs.I.NONE:
		# В сундуке есть что выдать, но прежнее ещё не забрали.
		waits += 1
		_wait_id = int(held[0])
		_wait_t = WAIT_CHECK
		_empty = false
		_locked = false
		_sound("power", -18.0, 0.9)
	else:
		misses += 1
		_empty = true
		_locked = refused
		_wait_id = IDs.I.NONE
		_sound("power", -14.0, 0.6)
	queue_redraw()
	return IDs.I.NONE


## Лежит ли ещё перед раздатчиком предмет id: в полёте после броска или на земле в клетках
## впереди. Тот, что уже летит к герою (магнит), — забран.
func lies_ahead(id: int) -> bool:
	if is_instance_valid(_last) and not _last.is_queued_for_deletion() and _last.item_id == id \
			and not _last.grounded and not _last.magnet:
		return true
	var dv: Vector2i = NEIGHBORS[dir & 3]
	var side: Vector2i = Vector2i(absi(dv.y), absi(dv.x))
	for k in range(-1, WAIT_AHEAD + 1):
		for s in range(-WAIT_SIDE, WAIT_SIDE + 1):
			var c: Vector2i = cell + dv * k + side * s
			for e in ItemEntity.lying(c, id):
				if not bool(e.magnet):
					return true
	return false


func _pop(id: int, from: Vector2i) -> void:
	var dv: Vector2 = Vector2(NEIGHBORS[dir & 3])
	var c: Vector2i = cell + NEIGHBORS[dir & 3]
	var at: Vector2 = World.cell_to_world(c) if not World.is_solid_cell(c) else global_position + Vector2(0.0, -6.0)
	var e: ItemEntity = ItemEntity.drop(id, 1, at)
	e.set_meta(FROM_CHEST, from)
	# Из сундука хозяина, которого нет в мире: вещь ждёт его — кормушка хозяина её возьмёт, а
	# гостю, что встал рядом, она в лапы не пойдёт (раньше лакомства для червя собирал любой).
	# Подарочный раздатчик дарит: его вещь обычная, берёт любой (Ф3).
	if not gifts_from(World.machines.get(from)):
		NetLapse.hold(e, self, World.machines.get(from))
	# Бросок носиком вперёд — после _ready предмета: тот ставит случайный подброс.
	e.vel = dv * Balance.DISPENSER_TOSS + Vector2(0.0, -60.0)
	e.pickup_delay = 0.3
	_last = e


func _sound(id: String, db: float, pitch: float) -> void:
	Sfx.play_at(id, global_position, db, pitch)
	if Net.is_host():
		NetPlayers.send_sound(global_position, id, db, pitch)


func interact(_p) -> void:
	turn()
	_sound("power", -12.0, 1.1)


## Дарит ли раздатчик вещь из сундука chest: на нём цветок, и взята она по праву — раздатчик
## поставил тот, кому хозяйство сундука открыто (иначе сундук ему ничего не дал бы:
## Chest.gives_to), или сундук ничей. Раздатчик, о котором неизвестно, чей он, из хозяйского
## сундука не дарит: цветок на старом раздатчике у чужого сундука не отдаёт его вещи любому.
func gifts_from(chest) -> bool:
	return gift and (NetLapse.keeper_of(self) > 0 or not NetLapse.guarded(chest))


## E с цветком в лапе (Player, ET_GIFT): повязать цветок — раздатчик дарит; на подарочном —
## снять, цветок возвращается в рюкзак. На выделенном сервере решает тот, кому открыто хозяйство
## поставившего раздатчик (NetLapse.gift_denied_pack): хозяин и его друзья. Считает хост; строки
## герою — ключи и Tr.pack: E жмёт и герой клиента.
func tie_gift(p) -> void:
	if not Net.is_authority() or p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	var st: ItemStack = p.inv.selected_stack()
	if st.is_empty() or st.id != IDs.I.FLOWER:
		return
	var denied: String = NetLapse.gift_denied_pack(self, p)
	if denied != "":
		p.tell(denied, NetLapse.NOTE_COLOR)
		return
	if gift:
		gift = false
		var left: int = p.inv.add(IDs.I.FLOWER, 1)
		if left > 0:
			ItemEntity.drop(IDs.I.FLOWER, left, p.global_position)
		p.tell(GIFT_OFF, Color(0.85, 0.92, 1.0))
	else:
		p.inv.remove_at(p.inv.selected, 1)
		gift = true
		p.tell(GIFT_ON, Color(0.75, 1.0, 0.7))
	_flash = 1.0
	_sound("place", -10.0, 1.3)
	queue_redraw()


## Сняли раздатчик — цветок с него падает рядом: ничего не пропадает.
func _on_destroyed() -> void:
	if gift:
		gift = false
		ItemEntity.drop(IDs.I.FLOWER, 1, global_position + Vector2(0.0, -4.0))


func _on_turned() -> void:
	super()
	queue_redraw()


## Ждёт ли раздатчик прямо сейчас, пока заберут выданное (для подсказки и лампы).
func waiting() -> bool:
	if not Net.is_authority():
		return _net_wait
	return _wait_id != IDs.I.NONE and lies_ahead(_wait_id)


func logic_hint() -> String:
	return hint_for(_empty, waiting(), _wait_id, _locked, gift)


## Подсказка раздатчика по его состоянию. Плашка ПК вмещает около 45 знаков вместе с
## « · [X] — забрать»: прежняя строка (88 знаков) обрывалась на «летит вп…», и ни «повернуть»,
## ни «сундук пуст», ни «ждёт» до игрока не доходили. Состояние — первым.
static func hint_for(empty: bool, waits: bool, wait_id: int, locked: bool = false, gifts: bool = false) -> String:
	if locked:
		return Tr.s("Сундук рядом заперт: он чужой")
	if empty:
		return Tr.s("Сундук рядом пуст · [E] — повернуть носик")
	if waits:
		# Не «забери»: следом в плашке идёт «[X] — забрать» — это уже про сам раздатчик.
		return Tr.s("Раздатчик ждёт: %s у носика") % (Tr.s("выданное") if wait_id == IDs.I.NONE else Tr.lower(Tr.s(DB.item_name(wait_id))))
	if gifts:
		return Tr.s("Дарит вещь любому · [E] — повернуть носик")
	return Tr.s("Бросает вещь по лучу · [E] — повернуть носик")


func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b[2] = (NF_EMPTY if _empty else 0) | (NF_WAIT if _wait_id != IDs.I.NONE else 0) | (NF_LOCKED if _locked else 0) \
			| (NF_GIFT if gift else 0)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0:
		return -1
	var empty: bool = (int(b[2]) & NF_EMPTY) != 0
	var wait: bool = (int(b[2]) & NF_WAIT) != 0
	_locked = (int(b[2]) & NF_LOCKED) != 0
	var gifts: bool = (int(b[2]) & NF_GIFT) != 0
	if empty != _empty or wait != _net_wait or gifts != gift:
		_empty = empty
		_net_wait = wait
		gift = gifts
		queue_redraw()
	return o


func save_state() -> Dictionary:
	var d: Dictionary = super()
	if gift:
		d["gift"] = true
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	gift = bool(d.get("gift", false))


## Луч горел и до сохранения: после загрузки это не вспышка (MachineBase.light_memory).
func light_memory() -> Dictionary:
	return {"lit": true} if lit else {}


func recall_light(d: Dictionary) -> void:
	lit = bool(d.get("lit", false))
	_lit_now = lit
	_was_lit = lit


func _draw() -> void:
	# Ящик с воронкой сверху и носиком в сторону выдачи; выдал — носик вспыхивает.
	_draw_body(BODY, true, true)
	draw_rect(Rect2(-4.0, -8.0, 8.0, 3.0), C_FRAME)
	draw_rect(Rect2(-3.0, -7.0, 6.0, 1.0), C_METAL_D)
	var dv: Vector2 = Vector2(NEIGHBORS[dir & 3])
	var nose: Vector2 = dv * 5.0
	var col: Color = C_HAZARD.lerp(Color.WHITE, _flash * 0.6)
	draw_rect(Rect2(nose.x - 2.0, nose.y - 2.0, 4.0, 4.0), C_FRAME)
	draw_rect(Rect2(nose.x - 1.0, nose.y - 1.0, 2.0, 2.0), col)
	# Лампа: красная — сундук пуст, жёлтая — ждёт, пока заберут выданное, зелёная — луч горит.
	var lamp: Color = C_BIO if lit else C_SCREEN
	if _empty:
		lamp = C_LAMP_OFF
	elif _wait_id != IDs.I.NONE or _net_wait:
		lamp = C_HAZARD
	_draw_lamp(Vector2(-4.0, 3.0), lamp)
	# Цветок в углу корпуса: раздатчик дарит.
	if gift:
		draw_rect(Rect2(-8.0, -8.0, 6.0, 6.0), C_FRAME)
		for petal in [Vector2(-6.0, -8.0), Vector2(-4.0, -6.0), Vector2(-6.0, -4.0), Vector2(-8.0, -6.0)]:
			draw_rect(Rect2(petal, Vector2(2.0, 2.0)), C_PETAL)
		draw_rect(Rect2(-6.0, -6.0, 2.0, 2.0), C_PETAL_HI)
