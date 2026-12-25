class_name Dynamite
extends MachineBase
## Динамит (docs/adr/0035-blast.md, #1527): заряд с фитилём. Ставится, как любая постройка; E —
## поджечь фитиль (ещё раз E — потушить), луч зажёгся на заряде — тоже поджёг (docs/logic.md).
## Фитиль догорел — взрыв: Blast.detonate выбивает породу в круге, а заряда больше нет. Взрыв
## никого не ранит и не ломает постройки; где взрывать нельзя, фитиль не загорается
## (Blast.refusal_pack). Заряд, попавший во взрыв соседа, загорается коротким фитилём (chain).
## Атомная бомба (AtomBomb) — тот же заряд с другими числами и следом.
##
## Считает хост: клиент видит фитиль по байту net_state (остаток, десятые секунды).

const C_STICK: Color = Color("#D8453A")
const C_STICK_HI: Color = Color("#F07A62")
const C_STICK_D: Color = Color("#9C2A2A")
const C_BAND: Color = Color("#3A2A2E")
const C_FUSE: Color = Color("#8E623E")
const C_SPARK: Color = Color("#FFD23F")
const C_SPARK_HI: Color = Color("#FFF6C8")
const C_COUNT: Color = Color("#FFF1A8")
const NOTE_LIT: Color = Color(1.0, 0.85, 0.45)
const NOTE_OUT: Color = Color(0.8, 0.92, 1.0)
## Шипение фитиля: не чаще раза в столько секунд.
const HISS_EVERY: float = 0.45
## Самый длинный фитиль в записи сети: байт — десятые доли секунды.
const NET_FUSE_MAX: float = 25.5
## Догоревший фитиль, чья очередь ещё не подошла (Blast.take_turn): тлеет до следующего кадра.
const WAIT_TURN: float = 0.001
## Загрузка мира: столько секунд заряд ждёт, пока лучи перестроятся. Луч, который светил в него
## и до сохранения, — не новый: фитиль он уже поджигал (или его потушили, или здесь нельзя).
const BEAM_SETTLE: float = 1.0

## Сколько секунд фитилю гореть (0 — не горит). Хост; клиенту — байтом net_state.
var fuse_left: float = 0.0
## Кто поджёг (uid героя; 0 — неизвестно): по нему правило чужих построек на сервере.
var lit_by: int = 0
## Сколько раз загорался (сценарии).
var lights: int = 0
## Фитиль зажёг луч, а не лапа: в сети это чья-то схема — например, «Охрана двора» у копилки
## (ADR-034, «Ловушка»). Такой фитиль чужой не потушит (interact).
var by_beam: bool = false
## Фитиль зажёг взрыв соседа: бомба рванёт на дне его воронки (Blast.chain_floor).
var by_chain: bool = false
## Такт физики, на котором фитиль зажёг луч: с него (и чуть раньше, SEEN_SLACK) датчик хозяина
## видел тех, кого ловушка должна спугнуть (explode → NeighborFair.trap_fired).
var _beam_frame: int = 0
## Датчик замечает чужого раз в BeamSensor.SENSOR_CHECK с, луч доходит до заряда ещё через пару
## тактов: столько тактов до зажигания тоже считаем «пока горел фитиль».
const SEEN_SLACK: int = 60
## Луч упёрся в заряд на последнем перестроении и перед ним: фитиль поджигает фронт.
var beam_on: bool = false
var _beam_now: bool = false
var _beam_was: bool = false
var _beam_settle: float = 0.0
var _interact_frame: int = -10
var _hiss_t: float = 0.0


func _init() -> void:
	kind = "Dynamite"
	z_index = 3
	beam_passer = true
	beam_logic = true


## Радиус круга взрыва, клеток.
func radius() -> int:
	return Balance.DYNAMITE_RADIUS


## Сколько секунд горит фитиль от E или луча.
func fuse_time() -> float:
	return Balance.DYNAMITE_FUSE


## Атомная бомба: из воронки ничего не падает, край оплавляется.
func atomic() -> bool:
	return false


## Фитиль горит.
func lit() -> bool:
	return fuse_left > 0.0


## Искры фитиля — каждый кадр, пока он горит.
func has_time_animation() -> bool:
	return lit()


func beam_reset_inputs() -> void:
	beam_on = _beam_now
	_beam_now = false


## Луч гаснет в заряде (не труба), но замечен: зажёгся — фитиль загорится.
func beam_pass(_in_dir: int, color: int) -> Array:
	if (color & 7) != 0:
		_beam_now = true
	return []


func _process(delta: float) -> void:
	super(delta)
	if lit():
		_hiss_t -= delta
		if _hiss_t <= 0.0:
			_hiss_t = HISS_EVERY
			Sfx.play_at("fuse", global_position, -12.0, randf_range(0.92, 1.1))
	if not Net.is_authority():
		return
	if _beam_settle > 0.0:
		_beam_settle -= delta
		if beam_on:
			_beam_was = true
			_beam_settle = 0.0
	# Луч зажёгся — фитиль загорелся. Отвечает тот, кто поставил заряд: он и подвёл луч.
	if beam_on and not _beam_was and not lit():
		ignite(placed_by)
		by_beam = lit()
		_beam_frame = Engine.get_physics_frames()
	_beam_was = beam_on
	if lit():
		fuse_left -= delta
		if fuse_left <= 0.0:
			if Blast.take_turn(atomic()):
				explode(true)
			else:
				fuse_left = WAIT_TURN


## Поджечь фитиль на time секунд (меньше нуля — на обычный срок). uid — кто поджёг. Итог —
## почему нельзя ("" — загорелся или уже горел): Tr.pack, отказ услышит и герой клиента.
func ignite(uid: int, time: float = -1.0) -> String:
	if not Net.is_authority() or _destroyed or lit():
		return ""
	var why: String = Blast.refusal_pack(cell, radius(), uid)
	if why != "":
		return why
	lit_by = uid
	by_beam = false
	by_chain = false
	fuse_left = minf(time if time > 0.0 else fuse_time(), NET_FUSE_MAX)
	lights += 1
	if atomic():
		Blast.warm(radius())
	_hiss_t = 0.0
	queue_redraw()
	return ""


## Потушить фитиль.
func snuff() -> void:
	if not Net.is_authority() or not lit():
		return
	fuse_left = 0.0
	lit_by = 0
	by_beam = false
	queue_redraw()


## Взрыв соседа задел заряд: загорается коротким фитилём, горящий — догорает быстрее. Отвечает
## тот же, кто поджёг первый (uid). false — не загорелся (здесь взрывать нельзя).
func chain(uid: int) -> bool:
	if lit():
		fuse_left = minf(fuse_left, Balance.BLAST_CHAIN_FUSE)
	else:
		ignite(uid, Balance.BLAST_CHAIN_FUSE)
	by_chain = lit()
	return by_chain


## Фитиль догорел. Пока он горел, рядом могли поставить дом — тогда фитиль гаснет, взрыва нет.
## Заряд уходит из мира до взрыва: клетка под ним — такая же порода, как остальные.
## paced — атомный взрыв считается по кадрам (Blast.detonate_paced), иначе весь сразу.
func explode(paced: bool = false) -> void:
	if not Net.is_authority() or _destroyed:
		return
	var uid: int = lit_by
	if Blast.refusal_pack(cell, radius(), uid) != "":
		snuff()
		return
	var center: Vector2i = Blast.chain_floor(cell, radius(), uid) if by_chain and atomic() else cell
	# Редактор карты: взрыв — шаг отмены, мир до него запоминаем целиком.
	if Game.editing and is_instance_valid(MapEditor.instance):
		MapEditor.instance.note_blast(self, center)
	_leave_world()
	if World.beams != null:
		World.beams.note_machines()
	# Ловушка у копилки (ADR-034): кого датчик «ЧУЖОЙ» хозяина видел, пока горел фитиль от луча,
	# тому двор закрыт до рассвета — достанет его волна или нет. Иначе налётчик слышал шипение и
	# отбегал: датчик видит на 8 клеток, а волна динамита достаёт на 5,6.
	if by_beam and Net.is_host():
		Game.fair.trap_fired(placed_by, cell, BeamSensor.seen_since(placed_by, cell, _beam_frame - SEEN_SLACK))
	if paced and atomic():
		Blast.detonate_paced(center, radius(), uid, center.y - cell.y)
	else:
		Blast.detonate(center, radius(), atomic(), uid, center.y - cell.y)


## Сгореть в чужом взрыве без своего: лишняя бомба большого склада (Blast.surplus). Лучи
## пересчитывает тот, кто зовёт, — один раз на весь склад.
func burn_up() -> void:
	if Net.is_authority() and not _destroyed:
		_leave_world()


## Заряда больше нет: клетка свободна.
func _leave_world() -> void:
	_destroyed = true
	fuse_left = 0.0
	destroyed.emit(self)
	if World.machines.get(cell) == self:
		World.machines.erase(cell)
	queue_free()


## E: одно нажатие — одно действие (держать E не тушит только что зажжённый фитиль).
func interact(p) -> void:
	if not Net.is_authority():
		return
	var f: int = Engine.get_physics_frames()
	var fresh: bool = f - _interact_frame > 1
	_interact_frame = f
	if not fresh:
		return
	if lit():
		if not _may_snuff(p):
			_tell(p, Tr.word("Этот фитиль зажёг луч хозяина: потушить его может только хозяин."), Blast.NOTE_COLOR)
			return
		snuff()
		sound_here("place", -10.0, 0.7)
		_tell(p, Tr.word("Фитиль потушен."), NOTE_OUT)
		return
	var why: String = ignite(WormPets.uid_of(p) if p != null else 0)
	if why != "":
		_tell(p, why, Blast.NOTE_COLOR)
		return
	_tell(p, lit_note(), NOTE_LIT)


## Может ли герой p потушить горящий фитиль. Зажжённый лапой тушит кто угодно, как раньше. Фитиль
## от луча в сети — только тот, кто поставил заряд, и его друзья хозяйства: иначе налётчик тушил
## заряд ловушки одним E, а постоянный луч датчика «ЧУЖОЙ» его больше не поджигал (поправка к
## ловушке, #1516). В одиночной игре и когда неизвестно, чей заряд, — как раньше.
func _may_snuff(p) -> bool:
	if not by_beam or not Net.is_online() or placed_by <= 0 or p == null:
		return true
	var uid: int = WormPets.uid_of(p)
	return uid == placed_by or NetLapse.may_take(placed_by, uid)


## Что слышит тот, кто поджёг фитиль.
func lit_note() -> String:
	if Game.editing:
		return Tr.pack("Фитиль горит! Взрыв через %d с.", [int(fuse_time())])
	return Tr.pack("Фитиль горит! Отбеги: взрыв через %d с.", [int(fuse_time())])


func _tell(p, text: String, color: Color) -> void:
	if p != null and is_instance_valid(p) and p.has_method("tell"):
		p.tell(text, color)


## Клавиша «E» над зарядом (HUD) встаёт выше отсчёта, а не поверх него.
func mark_lift() -> float:
	return 17.0 if lit() else 0.0


## Горящий заряд не забрать: сначала потушить. Иначе — общее правило чужих построек. Пока
## фитиль горит, плашка HUD — отсчёт, а не «забрать» (и на телефоне она не кнопка).
func pickup_denied_for(hero) -> String:
	if lit():
		return Tr.word("Фитиль горит: сначала потуши его — E.")
	return super(hero)


func logic_hint() -> String:
	return hint_for(lit(), fuse_left, fuse_time())


## Плашка заряда: горит ли фитиль, сколько осталось и сколько он горит всего.
static func hint_for(burning: bool, left: float, full: float) -> String:
	if burning:
		return Tr.s("Фитиль горит: %d с · [E] — потушить") % ceili(left)
	return Tr.s("[E] или луч — поджечь · взрыв через %d с") % int(full)


func _draw() -> void:
	# Три красные шашки, перевязанные тёмной лентой; из средней торчит фитиль.
	for k in 3:
		var x: float = -6.0 + float(k) * 4.0
		draw_rect(Rect2(x, -3.0, 4.0, 11.0), C_STICK_D)
		draw_rect(Rect2(x, -3.0, 3.0, 11.0), C_STICK)
		draw_rect(Rect2(x, -3.0, 1.0, 11.0), C_STICK_HI)
		draw_rect(Rect2(x, -3.0, 4.0, 1.0), C_STICK_HI)
	draw_rect(Rect2(-6.0, 1.0, 12.0, 2.0), C_BAND)
	_draw_fuse(Vector2(0.0, -3.0))


## Фитиль от точки from вверх и вправо: чем меньше осталось гореть, тем он короче; на конце
## искра. Над горящим зарядом — отсчёт секунд.
func _draw_fuse(from: Vector2) -> void:
	var steps: Array = [Vector2(0.0, -1.0), Vector2(0.0, -2.0), Vector2(1.0, -3.0), Vector2(2.0, -4.0), Vector2(3.0, -4.0)]
	var n: int = steps.size()
	if lit():
		n = clampi(ceili(float(steps.size()) * fuse_left / maxf(fuse_time(), 0.01)), 1, steps.size())
	var tip: Vector2 = from
	for i in n:
		tip = from + (steps[i] as Vector2)
		draw_rect(Rect2(tip.x - 1.0, tip.y, 1.0, 1.0), C_FUSE)
	if not lit() or has_meta("icon"):
		return
	var blink: bool = GlitchFx.calm or fmod(float(Time.get_ticks_msec()) * 0.001, 0.2) < 0.1
	draw_rect(Rect2(tip.x - 2.0, tip.y - 2.0, 3.0, 3.0), C_SPARK if blink else C_SPARK_HI)
	draw_rect(Rect2(tip.x - 1.0, tip.y - 1.0, 1.0, 1.0), C_SPARK_HI)
	# Отсчёт крупно: цифра 6 × 10 px на тёмной табличке над зарядом.
	var secs: int = clampi(ceili(fuse_left), 0, 9)
	draw_rect(Rect2(-5.0, -25.0, 10.0, 14.0), Color(C_SOOT, 0.85))
	ClockworkConsole.draw_digit(self, secs, Vector2(-3.0, -23.0), 2.0, C_COUNT)


# ------------------------------------------------------------- СОХРАНЕНИЕ
func save_state() -> Dictionary:
	var d: Dictionary = super()
	if lit():
		d["fuse"] = fuse_left
		d["lit_by"] = lit_by
		if by_beam:
			d["by_beam"] = true
	if beam_on:
		d["beam"] = true
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	fuse_left = clampf(float(d.get("fuse", 0.0)), 0.0, NET_FUSE_MAX)
	lit_by = int(d.get("lit_by", 0)) if lit() else 0
	by_beam = lit() and bool(d.get("by_beam", false))
	_beam_settle = BEAM_SETTLE if bool(d.get("beam", false)) else 0.0
	queue_redraw()


# ------------------------------------------------------------- СЕТЬ (ADR-002)
## Хвост — байт фитиля: сколько осталось гореть, десятые секунды вверх (0 — не горит).
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append(clampi(ceili(fuse_left * 10.0), 0, 255))
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + 1:
		return -1
	var left: float = float(b[o]) / 10.0
	if (left > 0.0) != lit():
		_hiss_t = 0.0
	fuse_left = left
	queue_redraw()
	return o + 1
