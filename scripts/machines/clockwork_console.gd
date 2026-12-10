class_name ClockworkConsole
extends MachineBase
## Пульт заводного котика (ADR-008, docs/clockwork.md) — исполнитель с лентой команд.
##
## У пульта стоит заводной котик. Он выполняет ленту — по одной команде, по порядку, ровно
## как записано. Не может — останавливается, показывает команду красным и говорит почему:
## программа себя не чинит, её чинит автор.
##
## Этап 1 — команды «шаг», «кругом», «жди». Ленту (до Balance.CLOCKWORK_TAPE клеток) собирают
## в окне пульта (E, ClockworkPanel); в мире она видна над пультом, выполняемая клетка — в
## рамке. Команда занимает такт (Balance.CLOCKWORK_TICK, «медленно» — CLOCKWORK_TICK_SLOW).
##
## Котик стоит на полу и смотрит влево или вправо. «Свободно», «стена» и «обрыв» — те же
## правила, по которым ходят работники (WorkerPath.passable, stands). Дальше
## Balance.CLOCKWORK_LEASH клеток от пульта он не отходит. Пол из-под котика убрали — он
## опускается на пол ниже, как упавшая вещь.
##
## «Пуск» читает ленту с первой клетки, а котик идёт оттуда, где стоит. «На место» возвращает
## его к пульту. ПКМ по пульту — с какой стороны стоит котик и куда смотрит.
##
## Этап 4 — пульт на лучах (ADR-008, § 3.3). Луч зажёгся в пульте — это «пуск», как от кнопки:
## кнопка, плитка, датчик или задержка заводят котика без хозяина. Луч горит дальше — второго
## пуска нет. Фронт ловится по тактам логики (Beams.clock), вход — прошлое перестроение луча,
## как у защёлки. Сам котик нажимает плитки: стоит в клетке плитки — луч сквозь неё проходит
## (PressurePlate.pressed_now ищет пульты по группе GROUP).
##
## Этап 3а — ступеньки и лапы (ADR-008, § 3.5). «Вверх» — на ступеньку в один блок, «вниз» —
## с уступа на пол ниже (не глубже Balance.CLOCKWORK_DROP клеток): котик ходит не только по
## ровному. «Возьми» — из сундука перед собой (нет — из того, в чьей клетке стоит) до
## Balance.CLOCKWORK_CARRY вещей одного вида; «положи» — в постройку перед собой, которая это
## примет: сундук, огонёк, горелку, кормушку, пресс, печку (WorkCart.takes_cargo). Приёмник
## полон — груз остаётся в лапах и лента идёт дальше: в следующий круг он отдаст. Отказ — когда
## взять негде или нечего и когда класть некуда вовсе. «На место» возвращает груз в сундук,
## из которого он взят. Котик ничего не добывает и не продаёт: это дело работников хозяйства.
##
## Этап 3б — образец груза (ADR-008, § 3.5). Без образца «возьми» берёт то, что лежит в сундуке
## первым. Образец — вещь, которую хозяин показал котику в окне пульта (кнопка «берёт»): тогда
## «возьми» берёт только такие, а нет их в сундуке — «не могу: нет такой вещи». Образец
## виден у ленты над пультом. Так один котик носит огоньку уголь из сундука, где лежит всё
## подряд, — как тележка с образцом груза (WorkCart.only).
##
## Считает хост. Клиенту идёт хвост net_state: где котик, куда смотрит, что выполняет, почему
## отказался, что несёт, образец груза и сама лента. Окно у клиента своё, команды —
## InvOp.NEURON (net_cmd).

enum Cmd { NONE, STEP, TURN, WAIT, UP, DOWN, TAKE, PUT }
enum St { IDLE, RUN, DONE, FAIL }
enum Why { NONE, WALL, CLIFF, LEASH, NO_STEP, HIGH, CEIL, NO_DROP, DEEP, NO_BOX, EMPTY, BARE, NOWHERE, NO_SUCH }

## Команды окна (InvOp.NEURON: act, arg).
const ACT_INSERT: int = 1       ## arg: место << 4 | команда — вставить команду перед клеткой «место»
const ACT_ERASE: int = 2        ## arg: клетка — убрать её, лента смыкается
const ACT_CLEAR: int = 3        ## стереть ленту
const ACT_RUN: int = 4          ## пуск: лента с первой клетки
const ACT_STOP: int = 5         ## стоп: котик остаётся, где стоит
const ACT_HOME: int = 6         ## на место: котик у пульта
const ACT_SLOW: int = 7         ## arg: 1 — медленно, 0 — обычный такт
const ACT_WANT: int = 8         ## образец груза: arg — ячейка рюкзака героя с такой вещью, WANT_ANY — любой груз
## Аргумент ACT_WANT «образца нет»: котик берёт то, что лежит в сундуке первым.
const WANT_ANY: int = 0xFF

## Группа узлов-пультов: по ней плитка узнаёт, стоит ли на ней заводной котик.
const GROUP: StringName = &"clockwork"

const CMD_NAME: Array[String] = ["", "шаг", "кругом", "жди", "вверх", "вниз", "возьми", "положи"]
const WHY_TEXT: Array[String] = ["", "стена", "обрыв", "далеко от пульта", "нет ступеньки", "высоко", "потолок",
		"нет спуска", "глубоко", "нет сундука", "сундук пуст", "лапы пусты", "некуда положить", "нет такой вещи"]
## Команды, которые есть в палитре окна: сначала — как ходить, потом — ждать и что делать
## лапами (стоя это два ряда кнопок: ClockworkPanel.TALL_COLS).
const PALETTE: Array[int] = [Cmd.STEP, Cmd.TURN, Cmd.UP, Cmd.DOWN, Cmd.WAIT, Cmd.TAKE, Cmd.PUT]

## Значки команд 5×5: строка — пять бит слева направо. Лапка, две встречные стрелки, пауза,
## стрелка наискосок вверх и вниз, стрелка из лотка и в лоток.
const GLYPHS: Array = [
	[0, 0, 0, 0, 0],
	[21, 0, 14, 31, 14],
	[8, 31, 0, 31, 2],
	[0, 27, 27, 27, 0],
	[15, 3, 5, 9, 16],
	[16, 9, 5, 3, 15],
	[4, 14, 0, 17, 31],
	[14, 4, 0, 17, 31],
]
## Заводной котик 12×12, смотрит вправо: рама, эмаль, блик, тень, глаз, нос, ключик, колёса.
const CAT: Array[String] = [
	"....o.....o.",
	"...obo...obo",
	"...obboooobo",
	"...obhhhhbbo",
	"k..obebbbebo",
	"kk.obbbnbbbo",
	"koooobbbbbo.",
	".obhhbooooo.",
	".obbbbbbbdo.",
	".obbbbbbbdo.",
	"..owwoowwo..",
	"...ww..ww...",
]
## Ключик повернулся: вторая поза (строки 4–6), пока котик заведён.
const CAT_KEY_TURN: Array[String] = ["...obebbbebo", "kkkobbbnbbbo", ".oooobbbbbo."]
const C_INK: Color = Color("#FFE7A0")
const C_NOSE: Color = Color("#F2B8A0")
const C_FAIL: Color = Color("#B0392C")
## Клетка ленты над пультом, px: значок 5×5 и поле в пиксель.
const TAPE_CELL: float = 7.0
## Сколько клеток ленты в ряду над пультом и в окне.
const TAPE_ROW: int = 8
## Котик едет из клетки в клетку столько секунд (рисунок); такт команды длиннее.
const SLIDE_TIME: float = 0.3
## Пауза между «пуск» и первой командой, с.
const START_DELAY: float = 0.2
## Глубже стольких клеток котик за один такт не опускается.
const FALL_MAX: int = 24
## Вещь в лапах рисуется над спиной котика квадратом со стороной в столько px.
const HOLD_PX: float = 8.0
## Табличка с образцом груза у ленты: сторона, px (значок — на пиксель меньше с каждого края).
const WANT_PX: float = 10.0
const C_PLATE: Color = Color(0.13, 0.10, 0.13, 0.88)
const C_PAPER: Color = Color("#F0E4C8")

## Лента: Balance.CLOCKWORK_TAPE байт, команды подряд с начала, 0 — пусто. Младшие четыре
## бита — команда, старшие — её число (этап 2: «повтори N»).
var tape: PackedByteArray = PackedByteArray()
var state: int = St.IDLE
## Почему котик отказался (state = FAIL).
var why: int = Why.NONE
## Следующая команда ленты.
var pc: int = 0
## Клетка ленты, которую котик выполняет или на которой отказался (−1 — нет).
var cur: int = -1
## Котик стоит у пульта, как поставили: клетку и сторону даёт home().
var at_home: bool = true
## Клетка котика (смещение от пульта) и куда он смотрит — когда он не у пульта.
var cat: Vector2i = Vector2i.ZERO
var face: int = 1
var slow: bool = false
## Сколько команд выполнено с пуска и сколько раз жали «пуск» (проверки, съёмка, звук клиента).
var steps: int = 0
var runs: int = 0
## Сколько из этих пусков дал луч (проверки, съёмка).
var beam_runs: int = 0
## Что котик несёт в лапах: вещь и сколько (IDs.I.NONE, 0 — лапы пусты) и клетка сундука, из
## которого он это взял: туда груз вернётся по «на место».
var hold_id: int = IDs.I.NONE
var hold_n: int = 0
var hold_from: Vector2i = Vector2i(-1, -1)
## Образец груза: «возьми» берёт только такие вещи (IDs.I.NONE — то, что лежит первым).
var want_id: int = IDs.I.NONE
## Луч в пульте: вход прошлого перестроения, вход идущего прохода и вход прошлого такта.
var _beam: bool = false
var _beam_now: bool = false
var _beam_prev: bool = false
## Вход прочитан хотя бы одним перестроением после постановки или загрузки: до этого фронт
## не ловим — пульт, поставленный в горящий луч или загруженный, сам не стартует.
var _primed: bool = false
var _rebuilt: bool = false
## До следующей команды, с.
var _left: float = 0.0
## Последний отказ, который прозвучал: [причина, клетка ленты, клетка котика]. Тот же отказ
## подряд — молча; выполненная команда, «стоп», правка и пуск от игрока стирают запись.
var _fail_sig: Array = []
## Рисунок: откуда едет котик (px от пульта) и сколько проехал, 0…1.
var _from: Vector2 = Vector2.ZERO
var _slide: float = 1.0
var _t: float = 0.0


func _init() -> void:
	kind = "Clockwork"
	z_index = 3
	can_turn = true
	turn_steps = 2
	beam_passer = true
	beam_logic = true
	tape.resize(Balance.CLOCKWORK_TAPE)


func _enter_tree() -> void:
	add_to_group(GROUP)


# ------------------------------------------------------------------ ЛЕНТА
## Сколько команд на ленте.
func tape_len() -> int:
	for i in tape.size():
		if tape[i] == 0:
			return i
	return tape.size()


## Команда в клетке i (Cmd.NONE — пусто).
func cmd_at(i: int) -> int:
	return int(tape[i]) & 0x0F if i >= 0 and i < tape.size() else Cmd.NONE


## Лента словами: «шаг, шаг, кругом».
func tape_text() -> String:
	var out: PackedStringArray = PackedStringArray()
	for i in tape_len():
		out.append(CMD_NAME[cmd_at(i)])
	return ", ".join(out)


## Вставить команду перед клеткой at (at = длине ленты — в конец). false — лента полна
## или такой команды нет. Правка останавливает программу.
func insert_cmd(at: int, c: int) -> bool:
	var n: int = tape_len()
	if n >= tape.size() or not (c in PALETTE):
		return false
	var i: int = clampi(at, 0, n)
	for k in range(n, i, -1):
		tape[k] = tape[k - 1]
	tape[i] = c
	_edited()
	return true


## Убрать клетку at: лента смыкается. false — такой клетки нет.
func erase_cmd(at: int) -> bool:
	var n: int = tape_len()
	if at < 0 or at >= n:
		return false
	for k in range(at, n - 1):
		tape[k] = tape[k + 1]
	tape[n - 1] = 0
	_edited()
	return true


func clear_tape() -> void:
	tape.fill(0)
	_edited()


## Записать ленту целиком (сценарии, съёмка): команды Cmd по порядку.
func set_tape(cmds: Array) -> void:
	tape.fill(0)
	var n: int = 0
	for c in cmds:
		if n < tape.size() and int(c) in PALETTE:
			tape[n] = int(c)
			n += 1
	_edited()


## Ленту правили: программа останавливается, котик остаётся, где стоит.
func _edited() -> void:
	if state != St.IDLE:
		state = St.IDLE
	pc = 0
	cur = -1
	why = Why.NONE
	_left = 0.0
	_fail_sig = []
	queue_redraw()


# ------------------------------------------------------------------ КОТИК
## Куда котик смотрит у пульта: 1 — вправо, −1 — влево (ПКМ по пульту).
func home_face() -> int:
	return 1 if dir == 0 else -1


## Где котик стоит у пульта (смещение от него): сбоку, а если там не встать — у самого пульта.
func home() -> Vector2i:
	var side: Vector2i = Vector2i(home_face(), 0)
	return side if WorkerPath.stands(cell + side) else Vector2i.ZERO


## Где котик сейчас (смещение от пульта) и куда смотрит.
func where() -> Vector2i:
	return home() if at_home else cat


func facing() -> int:
	return home_face() if at_home else face


## Клетка мира, где стоит котик.
func cat_cell() -> Vector2i:
	return cell + where()


## Почему котику не шагнуть в клетку мира to (Why.NONE — можно).
func step_block(to: Vector2i) -> int:
	if not WorkerPath.passable(to):
		return Why.WALL
	if not WorkerPath.stands(to):
		return Why.CLIFF
	if maxi(absi(to.x - cell.x), absi(to.y - cell.y)) > Balance.CLOCKWORK_LEASH:
		return Why.LEASH
	return Why.NONE


## «Вверх»: на ступеньку в один блок — в клетку наискосок вперёд и вверх. Ответ — [почему
## нельзя (Why.NONE — можно), куда (смещение от пульта)].
func up_plan() -> Array:
	var at: Vector2i = cell + cat
	var front: Vector2i = at + Vector2i(face, 0)
	if WorkerPath.passable(front):
		return [Why.NO_STEP, cat]
	if not WorkerPath.passable(at + Vector2i(0, -1)):
		return [Why.CEIL, cat]
	var to: Vector2i = front + Vector2i(0, -1)
	if not WorkerPath.passable(to):
		return [Why.HIGH, cat]
	return [step_block(to), to - cell]


## «Вниз»: вперёд с уступа и на пол ниже — не глубже Balance.CLOCKWORK_DROP клеток. Ответ —
## как у up_plan.
func down_plan() -> Array:
	var front: Vector2i = cell + cat + Vector2i(face, 0)
	if not WorkerPath.passable(front):
		return [Why.WALL, cat]
	if WorkerPath.stands(front):
		return [Why.NO_DROP, cat]
	var c: Vector2i = front
	for k in Balance.CLOCKWORK_DROP:
		# Ниже не пол и не воздух (лава): приземлиться негде.
		if not WorkerPath.passable(c + Vector2i(0, 1)):
			return [Why.CLIFF, cat]
		c.y += 1
		if WorkerPath.stands(c):
			return [step_block(c), c - cell]
	return [Why.DEEP, cat]


func tick_time() -> float:
	return Balance.CLOCKWORK_TICK_SLOW if slow else Balance.CLOCKWORK_TICK


## Пуск: лента с первой клетки, котик — оттуда, где стоит. false — лента пуста. by_beam —
## пустил луч, а не игрок: тот же отказ на том же месте второй раз не звучит (_refuse).
func run(by_beam: bool = false) -> bool:
	if tape_len() == 0:
		return false
	_leave_home()
	pc = 0
	cur = -1
	why = Why.NONE
	steps = 0
	runs = (runs + 1) & 0xFF
	state = St.RUN
	_left = START_DELAY
	if not by_beam:
		_fail_sig = []
	queue_redraw()
	return true


## Стоп: программа останавливается, котик остаётся, где стоит.
func stop() -> void:
	state = St.IDLE
	pc = 0
	cur = -1
	why = Why.NONE
	_left = 0.0
	_fail_sig = []
	queue_redraw()


## На место: котик возвращается к пульту, лента — на первую клетку. Груз из лап — обратно
## в сундук, из которого взят.
func go_home() -> void:
	var was: Vector2 = _cat_px()
	stop()
	_unload()
	at_home = true
	cat = Vector2i.ZERO
	face = 1
	_slide_from(was)


## Котик больше не «как поставили»: его клетка и сторона теперь свои.
func _leave_home() -> void:
	if not at_home:
		return
	cat = home()
	face = home_face()
	at_home = false


func _process(delta: float) -> void:
	super(delta)
	_t += delta
	if _slide < 1.0:
		_slide = minf(1.0, _slide + delta / SLIDE_TIME)
		queue_redraw()
	if state != St.RUN or not Net.is_authority():
		return
	_left -= delta
	if _left <= 0.0:
		_advance()


## Такт: следующая команда ленты. После последней котик стоит ещё такт — и «готово».
func _advance() -> void:
	_fall()
	if pc >= tape_len():
		state = St.DONE
		cur = -1
		_left = 0.0
		queue_redraw()
		return
	cur = pc
	match cmd_at(pc):
		Cmd.STEP:
			var to: Vector2i = cat + Vector2i(face, 0)
			var block: int = step_block(cell + to)
			if block != Why.NONE:
				_refuse(block)
				return
			_move(to)
		Cmd.TURN:
			face = -face
		Cmd.UP, Cmd.DOWN:
			var plan: Array = up_plan() if cmd_at(pc) == Cmd.UP else down_plan()
			if int(plan[0]) != Why.NONE:
				_refuse(int(plan[0]))
				return
			_move(plan[1])
		Cmd.TAKE:
			var no_take: int = _take()
			if no_take != Why.NONE:
				_refuse(no_take)
				return
		Cmd.PUT:
			var no_put: int = _put()
			if no_put != Why.NONE:
				_refuse(no_put)
				return
	_tick_sound(cmd_at(pc))
	_fail_sig = []
	pc += 1
	steps = (steps + 1) & 0xFF
	_left += tick_time()
	queue_redraw()


## Отказ: команда не выполнена, программа стоит, клетка ленты — красная. Тот же отказ на том
## же месте подряд (луч пускает котика снова, а сундук всё ещё пуст) звучит один раз.
func _refuse(reason: int) -> void:
	state = St.FAIL
	why = reason
	_left = 0.0
	var sig: Array = [reason, cur, cat]
	if sig != _fail_sig:
		_fail_sig = sig
		anim = 1.0
		_fail_sound()
	queue_redraw()


## Пол из-под котика убрали: он опускается на пол ниже.
func _fall() -> void:
	var c: Vector2i = cell + cat
	var n: int = 0
	while n < FALL_MAX and WorkerPath.passable(c) and not WorkerPath.stands(c) \
			and WorkerPath.passable(c + Vector2i(0, 1)):
		c.y += 1
		n += 1
	if n > 0:
		_move(c - cell)


func _move(to: Vector2i) -> void:
	var was: Vector2 = _cat_px()
	cat = to
	_slide_from(was)


func _slide_from(was: Vector2) -> void:
	_from = was
	_slide = 0.0
	queue_redraw()


# ------------------------------------------------------------------ ЛАПЫ
## Постройка рядом с котиком, годная для дела: сначала та, что перед ним, потом та, в чьей
## клетке он стоит (сквозь постройки он проходит). Сам пульт не в счёт. fits(m) — годится ли.
func _near(fits: Callable) -> MachineBase:
	for off in [Vector2i(face, 0), Vector2i.ZERO]:
		var m = World.machines.get(cell + cat + off)
		if m != null and is_instance_valid(m) and m != self and not m.is_queued_for_deletion() and bool(fits.call(m)):
			return m
	return null


## «Возьми»: из сундука рядом — до Balance.CLOCKWORK_CARRY вещей одного вида. В лапах уже
## что-то есть — добирает того же. Лапы пусты: показан образец — берёт такие вещи, не показан —
## то, что лежит в сундуке первым. Why.NONE — в лапах есть груз; иначе почему нет.
func _take() -> int:
	var box: Chest = _near(func(m) -> bool: return m is Chest) as Chest
	if box == null:
		return Why.NO_BOX
	# Первая вещь сундука: её берут без образца; по ней же видно, пуст ли сундук.
	var first: int = IDs.I.NONE
	for s in box.slots:
		if not s.is_empty():
			first = int(s.id)
			break
	var id: int = hold_id if hold_n > 0 else want_id
	if id == IDs.I.NONE:
		id = first
	var got: int = 0
	while id != IDs.I.NONE and hold_n < Balance.CLOCKWORK_CARRY and box.take_any(id) == id:
		hold_n += 1
		got += 1
	if hold_n <= 0:
		# В сундуке что-то лежит, но не образец — отказ другой: котик ждёт свой груз.
		return Why.EMPTY if first == IDs.I.NONE else Why.NO_SUCH
	hold_id = id
	if got > 0:
		hold_from = box.cell
		InvOps.chest_changed(box)
	return Why.NONE


## «Положи»: в постройку рядом, которая принимает груз (WorkCart.takes_cargo). Что она не
## взяла — полна или ей это не нужно — остаётся в лапах, и это не отказ: лента идёт дальше, в
## следующий круг котик попробует снова. Отказ — когда нести нечего или класть некуда вовсе.
func _put() -> int:
	if hold_n <= 0:
		return Why.BARE
	var m: MachineBase = _near(func(x) -> bool: return WorkCart.takes_cargo(x))
	if m == null:
		return Why.NOWHERE
	var left: int = hold_n
	if m is Chest:
		left = Workplace.stow(m as Chest, hold_id, hold_n)
		InvOps.chest_changed(m as Chest)
	elif m.input_accepts(hold_id):
		left = int(m.receive_item(hold_id, hold_n))
	hold_n = clampi(left, 0, hold_n)
	if hold_n <= 0:
		hold_id = IDs.I.NONE
	return Why.NONE


## Лапы пустеют («на место», пульт сняли): груз — обратно в сундук, из которого взят, а что
## не влезло или сундука уже нет — на землю у пульта. Ничего не пропадает.
func _unload() -> void:
	if hold_n <= 0 or not Net.is_authority():
		return
	var left: int = hold_n
	var box = World.machines.get(hold_from)
	if box != null and is_instance_valid(box) and not box.is_queued_for_deletion() and box is Chest:
		left = Workplace.stow(box as Chest, hold_id, left, true)
		InvOps.chest_changed(box as Chest)
	if left > 0 and is_inside_tree():
		# Груз ждёт хозяина у пульта и не рассыпается по сроку уборки.
		ItemEntity.drop(hold_id, left, global_position + Vector2(0.0, -6.0)).keep()
	hold_id = IDs.I.NONE
	hold_n = 0
	queue_redraw()


# ------------------------------------------------------------------ ОБРАЗЕЦ ГРУЗА
## Годится ли вещь в образец: настоящая, не снятая и не прокатная — как образец ящика заказа.
static func can_want(id: int) -> bool:
	return OrderBox.can_order(id)


## Показать котику образец: «возьми» берёт только такие вещи. IDs.I.NONE — образца нет:
## берёт то, что лежит первым. Это правка программы: она останавливается, котик остаётся,
## где стоит. false — такой образец не годится или он уже показан.
func set_want(id: int) -> bool:
	if id == want_id or (id != IDs.I.NONE and not can_want(id)):
		return false
	want_id = id
	_edited()
	return true


## Что берёт «возьми» — словами («уголь»; "" — образец не показан).
func want_text() -> String:
	return DB.item_name(want_id).to_lower() if want_id != IDs.I.NONE else ""


## Что котик несёт — словами («уголь × 4»; "" — лапы пусты).
func hold_text() -> String:
	if hold_n <= 0 or hold_id == IDs.I.NONE:
		return ""
	return "%s × %d" % [DB.item_name(hold_id).to_lower(), hold_n]


func _on_destroyed() -> void:
	_unload()
	super()


func _tick_sound(c: int) -> void:
	if not is_inside_tree():
		return
	var at: Vector2 = global_position + Vector2(where()) * float(World.TILE)
	match c:
		Cmd.STEP:
			Sfx.play_at("place", at, -20.0, 1.7)
		Cmd.TURN:
			Sfx.play_at("place", at, -20.0, 1.3)
		Cmd.UP:
			Sfx.play_at("place", at, -18.0, 2.1)
		Cmd.DOWN:
			Sfx.play_at("place", at, -18.0, 1.0)
		Cmd.TAKE:
			Sfx.play_at("pickup", at, -16.0, 1.2)
		Cmd.PUT:
			Sfx.play_at("pickup", at, -16.0, 0.85)


func _fail_sound() -> void:
	if not is_inside_tree():
		return
	Sfx.play_at("power", global_position + Vector2(where()) * float(World.TILE), -12.0, 0.6)


# ------------------------------------------------------------------ ЛУЧ
func beam_reset_inputs() -> void:
	_beam = _beam_now
	_beam_now = false
	_rebuilt = true


## Луч гаснет в корпусе: пульт его только замечает.
func beam_pass(_in_dir: int, color: int) -> Array:
	if (color & 7) != 0:
		_beam_now = true
	return []


## Такт логики: луч зажёгся — «пуск». Пускает хост; клиент увидит это по хвосту net_state.
## Пока котик идёт по ленте, новый луч он не слышит: мигалка, которая чаще его круга, ленту не
## сбивает. Стоит в отказе — луч пускает его снова и первую команду он пробует сразу: «сундук
## пуст» не мигает, а как только в сундуке что-то появится, котик пойдёт.
func logic_step(_tick: int) -> void:
	if not _primed:
		if _rebuilt:
			_primed = true
			_beam_prev = _beam
		return
	if _beam and not _beam_prev and Net.is_authority() and state != St.RUN:
		var retry: bool = state == St.FAIL
		if run(true):
			beam_runs = (beam_runs + 1) & 0xFF
			if retry:
				_left = 0.0
				_advance()
	_beam_prev = _beam


## Горит ли в пульте луч (по прошлому перестроению).
func beam_lit() -> bool:
	return _beam


## ПКМ: котик встаёт с другой стороны пульта — и сразу на место.
func _on_turned() -> void:
	super()
	go_home()


func interact(_p) -> void:
	pass


# ------------------------------------------------------------------ ОКНО И СЕТЬ
## Команда окна у хоста (своё окно и InvOp.NEURON героя клиента). Ответ — строка для окна.
func net_cmd(p, act: int, arg: int) -> String:
	match act:
		ACT_INSERT:
			if not insert_cmd((arg >> 4) & 15, arg & 15):
				return "Лента полна: на ней %d команд." % tape.size() if tape_len() >= tape.size() else ""
		ACT_ERASE:
			erase_cmd(arg & 15)
		ACT_CLEAR:
			clear_tape()
		ACT_RUN:
			if not run():
				return "Лента пуста: сначала собери команды."
		ACT_STOP:
			stop()
		ACT_HOME:
			go_home()
		ACT_SLOW:
			slow = arg != 0
			queue_redraw()
		ACT_WANT:
			return _cmd_want(p, arg)
	return ""


## Команда окна «образец груза»: вещь из ячейки arg рюкзака героя (WANT_ANY — образца нет).
## Вещь остаётся у героя: котик её только запоминает. Ответ — строка для окна.
func _cmd_want(p, arg: int) -> String:
	if arg == WANT_ANY:
		set_want(IDs.I.NONE)
		return "Котик берёт то, что лежит в сундуке первым."
	var id: int = IDs.I.NONE
	if p != null and is_instance_valid(p) and p.get("inv") != null and arg >= 0 and arg < p.inv.slots.size():
		var st: ItemStack = p.inv.slots[arg]
		if st != null and not st.is_empty():
			id = int(st.id)
	if id == IDs.I.NONE:
		return "В этой ячейке рюкзака пусто."
	if not can_want(id):
		return "Такую вещь котику не показать."
	set_want(id)
	return "Котик берёт только: %s." % want_text()


## Команда из окна: хост и одиночная — сразу, клиент — хосту (InvOp.NEURON). cb(текст).
func command(p, act: int, arg: int, cb: Callable = Callable()) -> void:
	if Net.is_authority():
		var said: String = net_cmd(p, act, arg)
		if cb.is_valid():
			cb.call(said)
		return
	InvOps.send(NetCodec.InvOp.NEURON, {"cell": NetCodec.cell_idx(cell), "act": act, "arg": arg},
			func(_ok: bool, reason: String) -> void:
				if cb.is_valid():
					cb.call(reason))


## Аргумент ACT_INSERT.
static func insert_arg(at: int, c: int) -> int:
	return ((at & 15) << 4) | (c & 15)


## Что с программой — одной строкой (окно и плашка).
func status_text() -> String:
	var n: int = tape_len()
	match state:
		St.RUN:
			return "идёт: команда %d из %d" % [mini(cur + 1, n) if cur >= 0 else 1, n]
		St.DONE:
			return "готово: команд выполнено — %d" % n
		St.FAIL:
			return "не могу: %s (команда %d — «%s»)" % [WHY_TEXT[why], cur + 1, CMD_NAME[cmd_at(cur)]]
	if n == 0:
		return "лента пуста"
	return "команд на ленте — %d" % n


func logic_hint() -> String:
	match state:
		St.RUN:
			return "Пульт: %s · [E] — лента" % status_text()
		St.FAIL:
			return "Пульт: не могу — %s · [E] — лента" % WHY_TEXT[why]
		St.DONE:
			return "Пульт: готово · [E] — лента"
	if tape_len() == 0:
		return "Пульт: лента пуста · [E] — собрать"
	return "Пульт: %s · [E] — лента и пуск" % status_text()


# ------------------------------------------------------------------ ВИД
func has_time_animation() -> bool:
	return state == St.RUN


## Где ноги котика сейчас (px от середины пульта): середина нижней кромки его клетки.
func _cat_stand() -> Vector2:
	var w: Vector2i = where()
	return Vector2(float(w.x * World.TILE), float(w.y * World.TILE) + 8.0)


## То же с ездой между клетками. На ступеньку котик сначала поднимается, потом едет вперёд;
## с уступа — сначала вперёд, потом вниз: наискосок он шёл бы сквозь угол блока.
func _cat_px() -> Vector2:
	var to: Vector2 = _cat_stand()
	if _slide >= 1.0:
		return to
	var d: Vector2 = to - _from
	if absf(d.x) > 0.5 and absf(d.x) <= float(World.TILE) + 0.5 and absf(d.y) > 0.5:
		var lead: float = 1.0 - (1.0 - _slide) * (1.0 - _slide)
		var lag: float = _slide * _slide
		var up: bool = d.y < 0.0
		return Vector2(_from.x + d.x * (lag if up else lead), _from.y + d.y * (lead if up else lag)).round()
	return _from.lerp(to, Motion.settle(_slide) if _slide_soft() else _slide).round()


## Шаг на клетку — ровно, возврат к пульту и падение — с мягкой посадкой.
func _slide_soft() -> bool:
	return _from.distance_to(_cat_stand()) > float(World.TILE) * 1.5


func _draw() -> void:
	if has_meta("icon"):
		_draw_icon()
		return
	_draw_post()
	_draw_tape()
	_draw_want()
	_draw_cat(_cat_px(), facing(), state == St.RUN)
	_draw_hold(_cat_px())
	if state == St.FAIL and PixelCanvas.can_draw():
		Workers.draw_note(self, refusal_at(), refusal_text())


## Что котик говорит, когда отказался.
func refusal_text() -> String:
	return "Не могу: %s" % WHY_TEXT[why]


## Где встаёт его облачко (px от середины пульта; середина нижней кромки букв): над головой
## котика, а у самого пульта, где оно легло бы на ленту, — над лентой.
func refusal_at() -> Vector2:
	var at: Vector2 = _cat_px() + Vector2(0.0, -16.0 - (HOLD_PX + 1.0 if hold_n > 0 else 0.0))
	var strip: Rect2 = tape_rect()
	if strip.size.x <= 0.0:
		return at
	var box: Rect2 = Workers.label_box(at, refusal_text(), "")
	if box.intersects(strip.grow(1.0)):
		at.y -= box.end.y - strip.position.y + 1.0
	return at


## Место ленты над пультом (px от его середины); пустая лента — пустая рамка.
func tape_rect() -> Rect2:
	var n: int = tape_len()
	if n == 0:
		return Rect2()
	var s: float = TAPE_CELL * _tape_scale()
	var rows: int = (n + TAPE_ROW - 1) / TAPE_ROW
	var w: float = float(mini(n, TAPE_ROW)) * s
	return Rect2(-w * 0.5, -12.0 - float(rows) * s, w, float(rows) * s)


## На телефоне значки ленты вдвое крупнее.
func _tape_scale() -> float:
	return 2.0 if UI.touch_on else 1.0


## Табличка с образцом груза (px от середины пульта): слева от ленты, вровень с её верхним
## рядом; ленты нет — над пультом. Образец не показан — пустая рамка.
func want_rect() -> Rect2:
	if want_id == IDs.I.NONE:
		return Rect2()
	var side: float = WANT_PX * _tape_scale()
	var strip: Rect2 = tape_rect()
	if strip.size.x <= 0.0:
		return Rect2(-side * 0.5, -12.0 - side, side, side)
	return Rect2(strip.position.x - side - 1.0, strip.position.y, side, side)


## Образец груза — табличкой у ленты, как у тележки над столбиком: издали видно, что берёт
## этот котик.
func _draw_want() -> void:
	var r: Rect2 = want_rect()
	if r.size.x <= 0.0:
		return
	var k: float = _tape_scale()
	# Светлая бумажка в тёмной рамке: на ней видны и уголь, и стекло.
	draw_rect(r, C_PLATE)
	draw_rect(r.grow(-k * 0.5), C_PAPER)
	var tex: Texture2D = DB.item_texture(want_id) if PixelCanvas.can_draw() else null
	if tex != null:
		draw_texture_rect(tex, r.grow(-k), false)
	else:
		draw_rect(r.grow(-2.0 * k), DB.item_color(want_id))


## Столбик пульта: экран с огоньком состояния, щель ленты и ключик на боку.
func _draw_post() -> void:
	_draw_body(Rect2(-5.0, -8.0, 10.0, 16.0), true, false)
	draw_rect(Rect2(-3.0, -6.0, 6.0, 5.0), C_SCREEN)
	var lamp: Color = C_FRAME
	match state:
		St.RUN:
			lamp = C_BIO
		St.DONE:
			lamp = C_HAZARD
		St.FAIL:
			lamp = C_LAMP_OFF
	draw_rect(Rect2(-1.0, -5.0, 2.0, 3.0), lamp)
	draw_rect(Rect2(-3.0, 1.0, 6.0, 2.0), C_FRAME)
	draw_rect(Rect2(-2.0, 2.0, 4.0, 1.0), C_INK)
	draw_rect(Rect2(-3.0, 5.0, 6.0, 1.0), C_METAL_D)
	# Ключик — с той стороны, где котика нет.
	var kx: float = -7.0 if home_face() > 0 else 5.0
	if state == St.RUN and fmod(_t, 0.4) < 0.2:
		draw_rect(Rect2(kx, -1.0, 2.0, 2.0), C_HAZARD)
	else:
		draw_rect(Rect2(kx, -2.0, 2.0, 4.0), C_HAZARD)


## Лента над пультом: значки в ряд (длинная — в два ряда), выполняемая клетка — в рамке,
## клетка отказа — красная. На телефоне значки вдвое крупнее.
func _draw_tape() -> void:
	var n: int = tape_len()
	if n == 0:
		return
	var k: float = _tape_scale()
	var s: float = TAPE_CELL * k
	var rows: int = (n + TAPE_ROW - 1) / TAPE_ROW
	for i in n:
		var row: int = i / TAPE_ROW
		var in_row: int = mini(TAPE_ROW, n - row * TAPE_ROW)
		var x: float = -float(in_row) * s * 0.5 + float(i % TAPE_ROW) * s
		var y: float = -8.0 - 4.0 - float(rows - row) * s
		var r: Rect2 = Rect2(x, y, s, s)
		var failed: bool = state == St.FAIL and i == cur
		draw_rect(r, C_FAIL if failed else C_SCREEN)
		draw_glyph(self, cmd_at(i), r.position + Vector2(k, k), k, Color.WHITE if failed else C_INK)
		if state == St.RUN and i == cur:
			draw_rect(r, C_HAZARD, false, k)


## Значок команды c: левый верхний угол at, пиксель значка — квадрат со стороной px.
static func draw_glyph(canvas: CanvasItem, c: int, at: Vector2, px: float, col: Color) -> void:
	if c <= 0 or c >= GLYPHS.size():
		return
	var rows: Array = GLYPHS[c]
	for y in 5:
		for x in 5:
			if (int(rows[y]) >> (4 - x)) & 1:
				canvas.draw_rect(Rect2(at.x + float(x) * px, at.y + float(y) * px, px, px), col)


## Заводной котик: feet — середина нижней кромки, to — куда смотрит, wound — заведён (ключик
## крутится, котик покачивается).
func _draw_cat(feet: Vector2, to: int, wound: bool) -> void:
	var bob: float = 1.0 if wound and fmod(_t, 0.25) < 0.125 else 0.0
	var turn: bool = wound and fmod(_t, 0.4) < 0.2
	var w: int = CAT[0].length()
	var top: Vector2 = Vector2(feet.x - float(w) * 0.5, feet.y - float(CAT.size()) - bob)
	for y in CAT.size():
		var line: String = CAT_KEY_TURN[y - 4] if turn and y >= 4 and y <= 6 else CAT[y]
		for x in w:
			var col: Color = _cat_color(line[x])
			if col.a <= 0.0:
				continue
			var px: float = float(x) if to > 0 else float(w - 1 - x)
			draw_rect(Rect2(top.x + px, top.y + float(y), 1.0, 1.0), col)


## Груз в лапах: вещь над спиной котика (feet — середина нижней кромки его клетки).
func _draw_hold(feet: Vector2) -> void:
	if hold_n <= 0 or hold_id == IDs.I.NONE:
		return
	var at: Vector2 = Vector2(feet.x - HOLD_PX * 0.5, feet.y - float(CAT.size()) - HOLD_PX - 1.0)
	var tex: Texture2D = DB.item_texture(hold_id) if PixelCanvas.can_draw() else null
	if tex != null:
		draw_texture_rect(tex, Rect2(at, Vector2(HOLD_PX, HOLD_PX)), false)
	else:
		draw_rect(Rect2(at + Vector2(1.0, 2.0), Vector2(HOLD_PX - 2.0, HOLD_PX - 3.0)), DB.item_color(hold_id))


static func _cat_color(ch: String) -> Color:
	match ch:
		"o":
			return C_FRAME
		"b":
			return C_METAL
		"h":
			return C_METAL_HI
		"d":
			return C_METAL_D
		"e", "w":
			return C_SCREEN
		"n":
			return C_NOSE
		"k":
			return C_HAZARD
	return Color(0, 0, 0, 0)


## Значок предмета: столбик пульта и котик рядом, оба в одной клетке.
func _draw_icon() -> void:
	_draw_body(Rect2(-8.0, -8.0, 6.0, 16.0), true, false)
	draw_rect(Rect2(-7.0, -6.0, 4.0, 4.0), C_SCREEN)
	draw_rect(Rect2(-6.0, -5.0, 2.0, 2.0), C_BIO)
	draw_rect(Rect2(-7.0, 1.0, 4.0, 1.0), C_INK)
	_draw_cat(Vector2(3.0, 8.0), 1, false)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ
func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["tape"] = Array(tape.slice(0, tape_len()))
	d["run"] = state
	d["why"] = why
	d["pc"] = pc
	d["cur"] = cur
	d["at_home"] = at_home
	d["cat"] = cat
	d["face"] = face
	d["slow"] = slow
	d["steps"] = steps
	d["left"] = _left
	# Образец пишется всегда (0 — не показан): по нему сосед мира видит, что его штуку
	# перенастроили (World.pack_machine_same).
	d["want"] = want_id
	if hold_n > 0:
		d["hold"] = [hold_id, hold_n]
		d["hold_from"] = hold_from
	return d


## Файл без этих ключей — пульт с пустой лентой, котик на месте.
func load_state(d: Dictionary) -> void:
	super(d)
	tape.fill(0)
	var saved = d.get("tape", [])
	if saved is Array:
		var n: int = 0
		for c in saved:
			if n < tape.size() and (int(c) & 0x0F) in PALETTE:
				tape[n] = int(c) & 0xFF
				n += 1
	var n_cmds: int = tape_len()
	state = clampi(int(d.get("run", St.IDLE)), St.IDLE, St.FAIL)
	why = clampi(int(d.get("why", Why.NONE)), Why.NONE, WHY_TEXT.size() - 1)
	pc = clampi(int(d.get("pc", 0)), 0, n_cmds)
	cur = clampi(int(d.get("cur", -1)), -1, n_cmds - 1)
	at_home = bool(d.get("at_home", true))
	var c = d.get("cat", Vector2i.ZERO)
	cat = c if c is Vector2i else Vector2i.ZERO
	face = -1 if int(d.get("face", 1)) < 0 else 1
	slow = bool(d.get("slow", false))
	steps = int(d.get("steps", 0)) & 0xFF
	_left = clampf(float(d.get("left", 0.0)), 0.0, Balance.CLOCKWORK_TICK_SLOW)
	# Груз в лапах: [вещь, сколько]. Чужая вещь или кривая запись — лапы пусты.
	hold_id = IDs.I.NONE
	hold_n = 0
	hold_from = Vector2i(-1, -1)
	var held = d.get("hold", [])
	if held is Array and held.size() == 2 and DB.item_defs.has(int(held[0])) and int(held[1]) > 0:
		hold_id = int(held[0])
		hold_n = mini(int(held[1]), Balance.CLOCKWORK_CARRY)
		var from = d.get("hold_from", Vector2i(-1, -1))
		hold_from = from if from is Vector2i else Vector2i(-1, -1)
	# Образец груза: чужая или снятая вещь — образца нет.
	var wanted: int = int(d.get("want", IDs.I.NONE))
	want_id = wanted if can_want(wanted) else IDs.I.NONE
	_slide = 1.0
	# Загруженный пульт в горящем луче сам не стартует: фронт — только после перестроения.
	_primed = false
	_rebuilt = false
	if World.beams != null:
		World.beams.mark_dirty()
	queue_redraw()


const NET_TAIL: int = 12

## Хвост: смещение котика dx, dy (+128) · флаги (бит 0 — смотрит влево, биты 1–2 — состояние,
## 6 — медленно, 7 — у пульта) · клетка ленты + 1 · счётчик команд · счётчик пусков · причина
## отказа · вещь в лапах u16 и сколько её · образец груза u16 · лента (Balance.CLOCKWORK_TAPE байт).
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var w: Vector2i = where()
	b.append(clampi(w.x, -127, 127) + 128)
	b.append(clampi(w.y, -127, 127) + 128)
	b.append((1 if facing() < 0 else 0) | ((state & 3) << 1) | ((1 if slow else 0) << 6) | ((1 if at_home else 0) << 7))
	b.append((cur + 1) & 0xFF)
	b.append(steps & 0xFF)
	b.append(runs & 0xFF)
	b.append(why & 0xFF)
	var held: int = clampi(hold_id, 0, 0xFFFF) if hold_n > 0 else 0
	b.append(held & 0xFF)
	b.append((held >> 8) & 0xFF)
	b.append(clampi(hold_n, 0, 0xFF))
	var wanted: int = clampi(want_id, 0, 0xFFFF)
	b.append(wanted & 0xFF)
	b.append((wanted >> 8) & 0xFF)
	b.append_array(tape)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	var n: int = tape.size()
	if o < 0 or b.size() < o + NET_TAIL + n:
		return -1
	var was: Vector2 = _cat_px()
	var stood: Vector2 = _cat_stand()
	var flags: int = int(b[o + 2])
	at_home = (flags & 0x80) != 0
	cat = Vector2i(int(b[o]) - 128, int(b[o + 1]) - 128)
	face = -1 if (flags & 1) != 0 else 1
	var st: int = (flags >> 1) & 3
	slow = (flags & 0x40) != 0
	cur = int(b[o + 3]) - 1
	var st_steps: int = int(b[o + 4])
	var failed: bool = st == St.FAIL and state != St.FAIL
	var stepped: bool = st_steps != steps and st == St.RUN
	state = st
	steps = st_steps
	runs = int(b[o + 5])
	why = clampi(int(b[o + 6]), Why.NONE, WHY_TEXT.size() - 1)
	var held: int = int(b[o + 7]) | (int(b[o + 8]) << 8)
	hold_n = int(b[o + 9]) if DB.item_defs.has(held) else 0
	hold_id = held if hold_n > 0 else IDs.I.NONE
	var wanted: int = int(b[o + 10]) | (int(b[o + 11]) << 8)
	want_id = wanted if DB.item_defs.has(wanted) else IDs.I.NONE
	for i in n:
		tape[i] = b[o + NET_TAIL + i]
	if _cat_stand() != stood:
		_slide_from(was)
	if failed:
		var sig: Array = [why, cur, cat]
		if sig != _fail_sig:
			_fail_sig = sig
			anim = 1.0
			_fail_sound()
	elif stepped and cur >= 0:
		_fail_sig = []
		_tick_sound(cmd_at(cur))
	queue_redraw()
	return o + NET_TAIL + n
