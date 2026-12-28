class_name MachineBase
extends Node2D
## Базовый класс построек: приём/выдача предметов и прочность.
##
## Питание снято (#170, ADR-005 § 7): машины не спрашивают ток и не замедляются.
## Готовое отдаётся соседнему сундуку, иначе падает на землю.

## Машины, чья отрисовка зависит от времени (пламя горелки):
## им нужна перерисовка каждый кадр.
const TIME_ANIMATED: Array[String] = ["Burner", "Siren", "RainbowCore", "Ember"]
## Шанс, что разрушенная машина оставит свой предмет (§ 4.4).
const DESTROY_DROP_CHANCE: float = 0.5
## Сколько осколков разлетается при разрушении.
const DESTROY_CHIPS: int = 4
const REPAIR_AFTER_RAID: String = "Почини камнем или хламом"   # i18n: таблица

## Машина разрушена (до удаления из мира). Для угрозы/HUD/звука.
signal destroyed(machine: MachineBase)

var cell: Vector2i = Vector2i.ZERO
var kind: String = ""
## Наработка: секунды полезной работы (см. work()). Питания больше нет (#170).
var work_time: float = 0.0
var hp: float = Balance.MACHINE_HP
## Налёт остановил устройство (#316). Чинится камнем или хламом, не сносится.
var raid_stopped: bool = false
var max_hp: float = Balance.MACHINE_HP
var progress: float = 0.0
## Дрожь от удара и остановки налётом: 1 → 0 за полсекунды (рисунок вздрагивает).
var anim: float = 0.0
## Посадка: постройку только что поставили — она опускается на место и один раз
## отпружинивает. Секунд осталось. Сдвигается только рисунок, на целые пиксели:
## клетка и global_position те же.
const SEAT_TIME: float = 0.32
const SEAT_PX: float = 4.0
var seat_left: float = 0.0
var _last_progress: float = 0.0
var _destroyed: bool = false
## Готовое, ещё не отданное (id -> count). deliver() кладёт его в сундук или на землю.
var _output: Dictionary = {}
## Направление постройки: 0 — вправо, 1 — вниз, 2 — влево, 3 — вверх (как у конвейера).
## Поворачивается ПКМ или тапом, только если can_turn (ADR-005 § 4).
## Горелка и зеркало ходят по восьми: 4–7 — диагонали (DIR в Beams). Остальные
## машины по-прежнему на четвертях: turn() смотрит turn_steps.
var dir: int = 0
var can_turn: bool = false
## Сколько положений у turn(). 4 — четверть оборота. 8 — ещё и диагонали, шаг 45°.
var turn_steps: int = 4
## Неразборная постройка: её нельзя снять и вернуть в инвентарь (постройки
## кампании, тайники руин). Ставится кодом мира, не игроком.
var permanent: bool = false
## Постройку главы разобрать нельзя, а крутить нужно: зеркала радиодвора в «Первом
## рейсе». Без флага неразборная постройка не крутится (тап мимо уводил луч лагеря).
var turn_free: bool = false
## Машина постройки, которую держит сосед по миру (хранитель, KeeperPost): забрать её нельзя,
## а крутить и настраивать можно — он вернёт, как было. Ставит World.pack_machine_put.
var kept: bool = false
## Кто поставил постройку: uid героя (Player._stamp_placed). 0 — неизвестно: её поставил мир,
## глава или сборка старше этой отметки. У построек без хозяина (раздатчик, горелка, огонёк,
## пресс, пульт заводного котика, кормушка) по ней NetLapse решает, чьи они: запертый сундук
## ушедшего хозяина отдаёт вещи только его собственным постройкам (NetLapse.locked_for).
## Живёт в сохранении; клиентам не идёт.
var placed_by: int = 0
## Клиент: чья это постройка, пока на выделенном сервере её охраняют от разбора (Ф5, #984), —
## метка хозяина (Chest.owner_tag) и его ник из записи MACHINE_ADD (NetLapse.mark_for_client).
## −1 — не охраняется или хост старше этой метки. По ней клиент заранее прячет «[X] — забрать»
## и кнопку «Забрать» у чужой постройки (NetLapse.dismantle_barred), а не узнаёт об этом от хоста
## после нажатия. В сохранение не пишется.
var net_keeper: int = -1
var net_keeper_nick: String = ""


## Запись постройки для клиента (снимок входа, новая постройка): uid игроков — ключи к их
## героям на сервере, клиентам они не идут. Хозяин — меткой (Chest.owner_tag), а «кто поставил»
## убран: чья постройка у запертого сундука, решает хост. Охраняется постройка от разбора — метка
## того, чья она, и его ник (NetLapse.mark_for_client; считается по самой постройке в её клетке,
## до замены uid меткой). Меняет и возвращает тот же словарь.
static func for_client(state: Dictionary) -> Dictionary:
	NetLapse.mark_for_client(state, World.machines.get(state.get("cell", Vector2i(-1, -1))))
	if int(state.get("owner_uid", -1)) >= 0:
		state["owner_uid"] = Chest.owner_tag(int(state["owner_uid"]))
	state.erase("by")
	state.erase("lk")   # замок со значками (Chest.lock): разгадку знает хост
	state.erase("lw")   # и uid угадавших
	state.erase("statue_paid")   # сколько рыбок вложено в памятник, считает хост
	state.erase("owes")   # счёт чужого в сундуке соседа (KeeperPost) — по uid игроков
	state.erase("gel")    # выкопанные соседом клетки и посеянный гель (KeeperPost) — считает хост
	state.erase("kitl")   # что из запаса файла ещё не влезло в сундук соседа, и когда он
	state.erase("balls")  # выкладывал мячи на площадки (KeeperPost), — считает хост
	state.erase("bhelp")  # кто помогал соседу на этой стройке (KeeperPost) — табличку ставит хост
	# Экран: где чат — только готовые фразы, букв на нём нет ни у кого.
	var live: Variant = World.machines.get(state.get("cell", Vector2i(-1, -1)))
	if live is LightScreen and state.has("dots"):
		state["dots"] = Array((live as LightScreen).shown())
	state.erase("garden_crop")  # отдельная отметка одиночной ярмарки не нужна клиенту
	return state


static func place_machine(p_kind: String, c: Vector2i) -> bool:
	if World.machines.has(c):
		return false
	if World.get_tile_v(c) != IDs.T.AIR:
		return false
	var m: MachineBase = create(p_kind)
	if m == null:
		# Старый сейв: бур, лента, ТЭЦ и прочие снятые машины (#170).
		return false
	m.cell = c
	m.kind = p_kind
	m.global_position = World.cell_to_world(c)
	m.position = m.global_position
	World.machines[c] = m
	World.add_world_node(m)
	if World.beams != null:
		World.beams.note_machines()
	Workers.forget_places()
	return true


## Узел постройки вида p_kind, ещё не в мире (null — такого вида больше нет). Им же
## MachineIcons рисует иконку постройки — её настоящий вид в мире.
static func create(p_kind: String) -> MachineBase:
	var m: MachineBase = null
	match p_kind:
		"Chest":
			m = Chest.new()
		# --- Хранитель мира (docs/adr/0009-living-universe.md): пост ставит генератор ---
		"KeeperPost":
			m = KeeperPost.new()
		# --- Свет (ADR-005, #164) ---
		"Burner":
			m = Burner.new()
		# --- Маяк (ADR-005 § 5, #167) ---
		"Pharos":
			m = Pharos.new()
		# --- Оптика (ADR-005 § 4, #165) ---
		"Mirror":
			m = Mirror.new()
		"Mixer":
			m = Mixer.new()
		"Prism":
			m = Prism.new()
		# --- Коллектор и накопитель (ADR-005 § 4, #166) ---
		"Collector":
			m = Collector.new()
		"Accumulator":
			m = Accumulator.new()
		# --- Сирена (ADR-005 § 7.2, #172). Второй маяк не заводим. ---
		"Siren":
			m = Siren.new()
		# --- Радужное ядро (ADR-005 § 6.3, #175) ---
		"RainbowCore":
			m = RainbowCore.new()
		# --- Споровая грядка (ADR-006 § 3.2, #313) ---
		"SporeBed":
			m = SporeBed.new()
		# --- Пресс (ADR-006 § 3.2, #314) ---
		"Press":
			m = Press.new()
		# --- Котолёт (docs/rocket.md): доска склада ---
		"Storage":
			m = StorageBoard.new()
		# --- Усталость и сон: лежанка ---
		"CatBed":
			m = CatBed.new()
		# --- Логика на лучах (docs/logic.md) ---
		"Ember":
			m = Ember.new()
		"ColorGlass":
			m = ColorGlass.new()
		"Shutter":
			m = Shutter.new()
		"Lever":
			m = Lever.new()
		"Button":
			m = BeamButton.new()
		# --- Канатка (docs/ski.md, пакет 2) ---
		"Pylon":
			m = Pylon.new()
		# --- Курорт (docs/ski.md, пакет 3) ---
		"Scoreboard":
			m = Scoreboard.new()
		"SkiRental":
			m = SkiRental.new()
		# --- Ворота для мячика (docs/adr/0022-toy-ball.md, этап 2) ---
		"Goal":
			m = ToyGoal.new()
		# --- Баскетбольное кольцо (docs/adr/0022-toy-ball.md, этап 7) ---
		"Hoop":
			m = ToyHoop.new()
		# --- Логика, пакет 2: входы и выходы (docs/logic.md) ---
		"Plate":
			m = PressurePlate.new()
		"Sensor":
			m = BeamSensor.new()
		"SignalLamp":
			m = SignalLamp.new()
		"Piano":
			m = MeowPiano.new()
		"Launcher":
			m = FireworkLauncher.new()
		# --- Логика, пакет 3: память и время (docs/logic.md) ---
		"Latch":
			m = BeamLatch.new()
		"Delay":
			m = BeamDelay.new()
		"Blinker":
			m = BeamBlinker.new()
		"Dispenser":
			m = Dispenser.new()
		# --- Логика, пакет 4: нейрон-перцептрон (docs/logic.md) ---
		"Neuron":
			m = Neuron.new()
		# --- Ручной червь (docs/worms.md, этап 1) ---
		"WormBurrow":
			m = WormBurrow.new()
		"WormFeeder":
			m = WormFeeder.new()
		"RequestBox":
			m = RequestBox.new()
		# --- Хозяйство, этап 1: работники (docs/workers.md) ---
		"Basket":
			m = WorkBasket.new()
		"Cart":
			m = WorkCart.new()
		"Pail":
			m = FishPail.new()
		# --- Хозяйство, этап 2: прилавок (docs/workers.md § 8) ---
		"Stall":
			m = Stall.new()
		# --- Хозяйство, этап 3: рыбалка (docs/workers.md § 4) ---
		"Rod":
			m = WorkRod.new()
		"Barrel":
			m = RainBarrel.new()
		# --- Хозяйство, этап 4: почтовая ракета (docs/workers.md § 5) ---
		"Mail":
			m = MailPad.new()
		# --- Хозяйство, этап 6: верстак (docs/workers.md § 3) ---
		"Bench":
			m = WorkBench.new()
		# --- Хозяйство, этап 7: пост сторожа (docs/workers.md § 3) ---
		"Guard":
			m = WorkGuard.new()
		# --- Пирог своими лапами: печка (docs/cats.md) ---
		"Oven":
			m = Oven.new()
		# --- Хозяйство, этап 8: ящик заказа (docs/workers.md § 3, ADR-007) ---
		"OrderBox":
			m = OrderBox.new()
		# --- Логика, набор 5: счёт (docs/logic.md) ---
		"Counter":
			m = BeamCounter.new()
		# --- Хозяйство, этап 9: пенёк лесоруба (docs/workers.md § 3) ---
		"Lumber":
			m = WorkLumber.new()
		# --- Заводной котик (ADR-008, docs/clockwork.md) ---
		"Clockwork":
			m = ClockworkConsole.new()
		# --- Цветок света (ADR-018 § 4, docs/light-flower.md) ---
		"LightBud":
			m = LightBud.new()
		"FlowerLamp":
			m = FlowerLamp.new()
		# --- Котёл и секретный рецепт мира (ADR-029) ---
		"Cauldron":
			m = Cauldron.new()
		# --- Взрывы (docs/adr/0035-blast.md) ---
		"Dynamite":
			m = Dynamite.new()
		"AtomBomb":
			m = AtomBomb.new()
		# --- Экран: знакоместо 8×8 (docs/logic.md) ---
		"Screen":
			m = LightScreen.new()
		# --- Памятник самому себе ---
		"Statue":
			m = CatStatue.new()
	if m != null:
		m.kind = p_kind
		# Сдвиг рисунка (посадка, дрожь) ставится до _draw наследника: сигнал draw приходит
		# раньше него. Здесь, а не в _init: свой _init наследника базовый не зовёт.
		m.draw.connect(m._apply_draw_offset)
	return m


## Постройку поставили на глазах у игрока: начать посадку.
func seat() -> void:
	seat_left = SEAT_TIME
	queue_redraw()


## Сдвиг рисунка в этом кадре, px: посадка (вниз с отскоком) и дрожь от удара.
func draw_offset() -> Vector2:
	var out: Vector2 = Vector2.ZERO
	if seat_left > 0.0:
		out.y = -Motion.px(SEAT_PX * Motion.settle(1.0 - seat_left / SEAT_TIME))
	if anim > 0.0 and not GlitchFx.calm:
		out.x = Motion.px(sin(anim * 40.0) * 1.5 * anim)
	return out


func _apply_draw_offset() -> void:
	draw_set_transform(draw_offset(), 0.0, Vector2.ONE)


func _process(delta: float) -> void:
	# Питания нет (#170): каждая постройка работает на полной скорости.
	work(delta)
	# Табличка над постройкой (MachinePlates): сосед поставил или снял свою — ступенька нашей
	# таблички меняется, и её надо перерисовать, даже если в постройке ничего не случилось (ящик
	# заказа, верстак без мастера рисуются редко).
	_plate_t -= delta
	if _plate_t <= 0.0:
		_plate_t = PLATES_EVERY
		if not plate_now().has_area():
			if _plate_shown:
				refresh_plate()
		elif MachinePlates.level(self) != _plate_drawn or raid_stopped != _plate_mends:
			refresh_plate()
	if seat_left > 0.0:
		seat_left = maxf(0.0, seat_left - delta)
		queue_redraw()
	# Затухание дрожи (удар, остановка налётом).
	if anim > 0.0:
		anim = maxf(0.0, anim - delta * 2.0)
		queue_redraw()
	var moves: bool = has_time_animation()
	if progress != _last_progress:
		_last_progress = progress
		moves = true
	if moves or _paint_missed:
		_redraw_seen()


## Рисунок движется: перерисовать, если его видно (paint_seen). Ушёл за край экрана — ещё один
## раз: работник за кадром снимает с учёта табличку имени. Вернулся — рисуем, даже если он уже
## не движется.
func _redraw_seen() -> void:
	var seen: bool = paint_seen()
	if seen or _paint_was_seen:
		queue_redraw()
	_paint_was_seen = seen
	_paint_missed = not seen


var _paint_was_seen: bool = true
var _paint_missed: bool = false


## Видно ли на экране то, что рисует постройка. Постройка, которая не знает свой габарит,
## рисуется всегда; рабочие места и прилавок — знают (Workplace, Stall).
func paint_seen() -> bool:
	return true


## Один шаг по часовой: четверть оборота или 45°, если turn_steps = 8.
## Один вызов — один поворот; «один поворот на нажатие» обеспечивает игрок.
func turn() -> void:
	var n: int = turn_steps if turn_steps > 1 else 4
	dir = (dir + 1) % n
	queue_redraw()
	_on_turned()


## Хук наследника: направление изменилось (пересчитать луч, зеркало и т. п.).
func _on_turned() -> void:
	if World.beams != null:
		World.beams.mark_dirty()


## Постройка пропускает или преобразует луч (зеркало, смеситель, призма).
## База и горелка гасят: у них флаг выключен, Beams пишет в клетку код 1.
var beam_passer: bool = false
## Пропускает и тонкий сигнальный луч огонька (оптика и логика, docs/logic.md).
## Накопитель — нет: тонкий луч гаснет в нём, не копится.
var beam_logic: bool = false
## Луч здесь кончается, а вход читается только на такте логики: ради такой постройки карту лучей не
## проходят второй раз (Beams._passers). Горелок в мире много, и второй проход вдвое дороже.
var beam_end: bool = false


## Что луч делает, попав в эту постройку. in_dir — откуда пришёл (0 вправо …),
## color — маска Beams. Возвращает выходы [[out_dir, color], ...].
## База луч гасит. Зеркало, смеситель и призма переопределяют и поднимают beam_passer.
func beam_pass(_in_dir: int, _color: int) -> Array:
	return []


## Для датчика вплотную (BeamSensor, ADR-036): «ЯЩИК» — тут полно, «ПУСТО» — тут кончается.
## Что это значит, каждая ёмкость говорит сама: сундук, копилка, пруд у удочки, топка, бочка.
func sense_full() -> bool:
	return false


func sense_low() -> bool:
	return false


## Полезная работа за кадр. Питания нет (#170): работа идёт на полной скорости.
func work(delta: float) -> float:
	work_time += delta
	return delta


## Зависит ли отрисовка от времени (тогда нужна перерисовка каждый кадр).
func has_time_animation() -> bool:
	return kind in TIME_ANIMATED


# ------------------------------------------------------------- ТАБЛИЧКА НАД ПОСТРОЙКОЙ

## Как часто постройка с табличкой сверяет её ступеньку с соседями, с.
const PLATES_EVERY: float = 0.5
## Табличку рисует свой слой над постройками (z постройки + PLATE_Z, как имена работников,
## Workplace.TAG_Z): поднятая лесенкой, она не прячется под постройку этажом выше.
const PLATE_Z: int = 3
## Ступенька, на которой табличка нарисована сейчас (MachinePlates.level).
var _plate_drawn: int = 0
var _plate_t: float = 0.0
## Табличка нарисована и стоит в учёте имён работников (Workers.label_fixed).
var _plate_shown: bool = false
## Нарисовано облачко «почини», а не своя табличка.
var _plate_mends: bool = false
var _plate_layer: Node2D = null


## Табличка над постройкой на своём месте, px от её середины: счёт ящика заказа, образец
## верстака, имя червя. Пустая рамка — таблички нет. По ней таблички соседей встают
## лесенкой (MachinePlates): она не должна зависеть от покачивания и мигания — только от того,
## что на табличке написано.
func plate_rect() -> Rect2:
	return Rect2()


## Облачко над помятой налётом постройкой: камень и молоток — «почини камнем», видно издали и без
## слов. На экране она выглядела целой, и в игре ребёнка лагерный сундук простоял помятым двадцать
## три дня (декабрь 2026).
const MEND_PLATE: Rect2 = Rect2(-11.0, -30.0, 22.0, 18.0)
const C_MEND_OUT: Color = Color("#2A1E24")
const C_MEND: Color = Color("#F4EAD8")
## Из чего оно сложено, по порядку: [x, y, ширина, высота, цвет] от левого верхнего угла рамки.
const MEND_ART: Array = [
	[2, 0, 18, 18, C_MEND_OUT], [0, 2, 22, 14, C_MEND_OUT], [1, 1, 20, 16, C_MEND_OUT],
	[2, 1, 18, 16, C_MEND], [1, 2, 20, 14, C_MEND],
	[9, 18, 4, 1, C_MEND_OUT], [9, 17, 4, 1, C_MEND], [10, 18, 2, 1, C_MEND],
	[2, 5, 11, 11, C_MEND_OUT], [12, 3, 8, 5, C_MEND_OUT], [14, 7, 4, 8, C_MEND_OUT],
	[13, 4, 6, 3, Color("#787C8C")], [13, 4, 6, 1, Color("#B0B6C6")], [15, 7, 2, 7, Color("#966038")],
]


## Что висит над постройкой сейчас: у помятой — облачко вместо своей таблички.
func plate_now() -> Rect2:
	return MEND_PLATE if raid_stopped and not has_meta("icon") else plate_rect()


## На сколько px облачко выше клетки (0 — его нет): клавиша «E» рисуется над ним (HUD).
func mend_lift() -> float:
	return MachinePlates.lift(self) - MEND_PLATE.position.y + BODY.position.y if raid_stopped else 0.0


## Ножка тянется до самой постройки: поднятое лесенкой, облачко не станет чужим.
static func draw_mend(ci: CanvasItem, lift: float) -> void:
	var at: Vector2 = MEND_PLATE.position - Vector2(0.0, lift)
	for a: Array in MEND_ART:
		ci.draw_rect(Rect2(at.x + a[0], at.y + a[1], a[2], a[3]), a[4])
	ci.draw_rect(Rect2(-1.0, at.y + 19.0, 2.0, BODY.position.y - at.y - 19.0), C_MEND_OUT)
	ci.draw_texture_rect_region(DB.item_texture(IDs.I.STONE), Rect2(at.x + 3.0, at.y + 6.0, 9.0, 9.0),
			Rect2(3.0, 3.0, 9.0, 9.0))


## Нарисовать табличку на ci (слой таблички): r — её рамка на своём месте (plate_rect), lift —
## на сколько px она поднята лесенкой. У наследника с табличкой.
func draw_plate(_ci: CanvasItem, _r: Rect2, _lift: float) -> void:
	pass


## Табличка изменилась или сменила ступеньку: перерисовать её слой. Зовёт _draw наследника с
## табличкой; слой заводится, когда табличка появилась впервые.
func refresh_plate() -> void:
	if _plate_layer == null:
		if not plate_now().has_area():
			return
		_plate_layer = Node2D.new()
		_plate_layer.name = "Plate"
		_plate_layer.z_index = PLATE_Z
		_plate_layer.draw.connect(_draw_plate_layer)
		add_child.call_deferred(_plate_layer)
	_plate_layer.queue_redraw()


## На сколько px поднять табличку в этом рисунке (MachinePlates.lift).
func plate_lift() -> float:
	_plate_drawn = MachinePlates.level(self)
	return MachinePlates.step(plate_now()) * float(_plate_drawn)


func _draw_plate_layer() -> void:
	var r: Rect2 = plate_now()
	_plate_mends = raid_stopped
	if not r.has_area() or has_meta("icon"):
		if _plate_shown:
			_plate_shown = false
			Workers.label_fixed(get_instance_id(), Rect2())
		return
	var lift: float = plate_lift()
	# Имена работников обходят табличку сверху: она стоит, а они ходят.
	_plate_shown = true
	Workers.label_fixed(get_instance_id(), Rect2(r.position + global_position - Vector2(0.0, lift), r.size))
	# Облачко — подсказка, а не часть мира: ночью не темнеет, как рамка «E» (Emission).
	var emission: Node = get_tree().get_first_node_in_group("emission") if raid_stopped else null
	_plate_layer.material = emission.get("glow_material") if emission != null else null
	if raid_stopped:
		draw_mend(_plate_layer, lift)
		return
	_plate_layer.draw_set_transform(draw_offset(), 0.0, Vector2.ONE)
	draw_plate(_plate_layer, r, lift)


## Ответ постройки тому, кто нажал E. Нажатие по сети считает хост: Game.notify показал бы строку
## ему, а не игроку, поэтому говорим через Player.tell — своему герою здесь, чужому на его экран.
## text — ключ каталога или Tr.pack: переводит тот, кто видит. p == null (сценарий) — своя лента.
static func answer(p, text: String, color: Color = Color(0.85, 0.9, 1.0), icon: int = 0) -> void:
	if p != null and is_instance_valid(p) and p.has_method("tell"):
		p.tell(text, color, icon)
	else:
		Game.notify(text, color, icon)


## Звук постройки от нажатия E: слышат все, кто рядом, и тот, кто нажал по сети.
func sound_here(id: String, volume_db: float, pitch: float = 1.0) -> void:
	Sfx.play_at(id, global_position, volume_db, pitch)
	if Net.is_host():
		NetPlayers.send_sound(global_position, id, volume_db, pitch)


## Видит ли постройку игрок этого экрана: в общем мире строка о чужом станке за тридевять земель
## ему ни к чему. В одиночной игре всё своё — видит всегда.
const SAY_REACH: float = 40.0 * 16.0


static func said_near(at: Vector2) -> bool:
	if not Net.is_online():
		return true
	var hero = Game.local_player
	return hero != null and is_instance_valid(hero) and hero.global_position.distance_to(at) <= SAY_REACH


## Принимает предмет. Возвращает количество, которое НЕ принято (0 — принято всё).
func receive_item(_item_id: int, count: int) -> int:
	return count


func input_accepts(_item_id: int) -> bool:
	return false


# ------------------------------------------------------------- ПРОЧНОСТЬ (§ 4.4)

## Получить урон. При hp <= 0 машина разрушается.
func raid_stop() -> void:
	raid_stopped = true
	hp = minf(hp, 20.0)
	anim = 1.0
	queue_redraw()


func raid_restart() -> void:
	raid_stopped = false
	anim = 1.0
	queue_redraw()


func take_damage(amount: float) -> void:
	if not Net.is_authority():   # СЕТЬ (ADR-002): прочность считает хост
		return
	if _destroyed or amount <= 0.0 or (permanent and Game.fair.sites.site_at(cell) != 0):
		return
	# Голубой купол (#168): удар по постройке в радиусе маяка идёт в dome_hp.
	var dome = World.dome_at(cell)
	if dome != null and dome.has_method("absorb_dome"):
		dome.absorb_dome(amount)
		anim = 1.0
		queue_redraw()
		return
	hp = maxf(0.0, hp - amount)
	anim = 1.0
	queue_redraw()
	if hp <= 0.0:
		destroy()


## Разрушить машину: убрать из мира, с шансом DESTROY_DROP_CHANCE оставить
## её предмет, разбросать осколки.
func destroy() -> void:
	if not Net.is_authority():   # СЕТЬ (ADR-002): снос — событие от хоста (net_remove)
		return
	if _destroyed:
		return
	_destroyed = true
	destroyed.emit(self)
	_spill()
	if World.machines.get(cell) == self:
		World.machines.erase(cell)
	if World.beams != null:
		World.beams.note_machines()
	var item: int = machine_item_id(kind)
	if item != IDs.I.NONE and randf() < DESTROY_DROP_CHANCE:
		ItemEntity.drop(item, 1, global_position + Vector2(0.0, -4.0)).keep()
	var col: Color = DB.item_color(item) if item != IDs.I.NONE else Color(0.5, 0.5, 0.55)
	for i in DESTROY_CHIPS:
		UI.spawn_chip(cell, col)
	Sfx.play("break", -6.0, 0.8)
	queue_free()


## Крюк для наследников: что сделать перед разрушением (например, высыпать
## содержимое). В базовом классе — ничего.
func _on_destroyed() -> void:
	pass


## Почему постройку сейчас нельзя забрать ("" — можно): нора, в которой живёт червь.
## Текст слышит игрок, который пробует её снять, — на языке игрока ("" — снять можно).
func pickup_denied() -> String:
	return Tr.shown(pickup_denied_for(Game.player))


## То же для героя hero: его зовёт Player, когда постройку снимает он (у хоста это и
## прокси клиента, а не герой этого компьютера). Ключ или Tr.pack: строку хост говорит и
## герою клиента — переведёт тот, кто прочтёт (ADR-013, Л3). Наследник отвечает своей
## причиной («в норе живёт червь», «это прилавок котика …»), а когда её нет — зовёт super:
## здесь причина для всех построек — чужая постройка на выделенном сервере
## (NetLapse.dismantle_pack, Ф5). Клиент о ней не знает: кто поставил постройку, ему не говорят, —
## отказ приходит от хоста.
func pickup_denied_for(hero) -> String:
	return NetLapse.dismantle_pack(self, hero)


## Разобрать постройку: снять с мира и вернуть предмет в инвентарь героя.
## Неразборные постройки (permanent) и уже снятые — не трогаем: возвращают NONE.
## Содержимое высыпается на землю — ничего не пропадает.
## Возвращает id предмета, который надо вернуть герою.
func dismantle() -> int:
	if permanent or _destroyed:
		return IDs.I.NONE
	if not Net.is_authority():   # СЕТЬ (ADR-002): снос — событие от хоста
		return IDs.I.NONE
	var item: int = machine_item_id(kind)
	_spill()             # содержимое постройки — на землю
	if World.machines.get(cell) == self:
		World.machines.erase(cell)
	if World.beams != null:
		World.beams.note_machines()
	_destroyed = true
	# Осколки — как при сносе (звук и подсказку даёт герой, который разбирает).
	var col: Color = DB.item_color(item) if item != IDs.I.NONE else Color(0.5, 0.5, 0.55)
	for i in DESTROY_CHIPS:
		UI.spawn_chip(cell, col)
	queue_free()
	return item


## Содержимое постройки — на землю (снос и разбор): то, что высыпает наследник
## (_on_destroyed), и готовое, которое ещё не отдали. Высыпанное ждёт хозяина и не
## рассыпается по сроку уборки (ItemEntity.keep): сундук или горелку могут снести, пока
## герой в шахте, — «ничего не пропадает» должно быть правдой и через пять минут.
func _spill() -> void:
	ItemEntity.keep_drops += 1
	_on_destroyed()
	_drop_output()
	ItemEntity.keep_drops -= 1


## Положить на землю у постройки то, что она не смогла убрать в сундук: добычу, груз, остаток.
## Пока хозяина постройки нет в мире выделенного сервера, такая вещь ждёт его и никому в лапы не
## идёт (NetLapse.hold): хозяйство ушедшего работает на него. from — сундук, из которого вещь
## взята (она его хозяина). В одиночной и в своей игре по сети — обычный ItemEntity.drop.
func put_out(id: int, n: int, at: Vector2, from = null) -> ItemEntity:
	return NetLapse.hold(ItemEntity.drop(id, n, at), self, from)


## Высыпать на землю готовое, которое ещё не отдали.
func _drop_output() -> void:
	for id in _output.keys():
		ItemEntity.drop(int(id), int(_output[id]), global_position + Vector2(0.0, -4.0))
	_output.clear()


## Предмет, из которого ставится машина данного вида (NONE, если такого нет).
static func machine_item_id(p_kind: String) -> int:
	var place: String = "machine:" + p_kind
	for id in DB.item_defs.keys():
		if String(DB.item_defs[id].get("place", "")) == place:
			return int(id)
	return IDs.I.NONE


# ------------------------------------------------------------- ВИД (ADR-003, V6)
## «Споровый луг»: кремовые короба в голубовато-серых рамах, жёлтая разметка,
## лишайник на верхних кромках. Всё — прямоугольники по пиксельной сетке.
## Цвета — из палитры DB.PAL (V1), не дублируются: константы разворачиваются
## при компиляции, и _draw не ищет в словаре каждый кадр.

const _PAL: Dictionary = preload("res://scripts/autoload/db.gd").PAL
const C_METAL: Color = _PAL["metal"]          ## кремовая эмаль корпуса
const C_METAL_D: Color = _PAL["metal_d"]      ## кромка и тень эмали
const C_METAL_HI: Color = _PAL["metal_hi"]    ## блик верхней кромки
const C_FRAME: Color = _PAL["frame"]          ## рамы, окна, механика
const C_HAZARD: Color = _PAL["hazard"]        ## жёлтая разметка
const C_SCREEN: Color = _PAL["screen"]        ## тёмное стекло окон и экранов
const C_LICHEN: Color = _PAL["s_top"]         ## лишайник, проросший на кромке
const C_LICHEN_HI: Color = _PAL["s_top2"]     ## кончики лишайника
const C_LAVA_HI: Color = _PAL["lava_hi"]
const C_BIO: Color = _PAL["bio"]              ## био-бирюза: прогресс, кристаллы в работе
const C_SOOT: Color = _PAL["bed"]             ## холодная топка, фон шкал
## Лампа «выключено» — единственный красный у машин (в палитре концепта его
## нет: `danger` оставлен угрозе — фантомам и ночи).
const C_LAMP_OFF: Color = Color("#E0503C")
## Корпус выключенной постройки: та же эмаль, приглушённая к тени.
const C_METAL_OFF: Color = Color("#C9C3B5")
## Корпус машины по умолчанию — вся клетка.
const BODY: Rect2 = Rect2(-8.0, -8.0, 16.0, 16.0)

## Где на верхней кромке пророс лишайник: биты 0..15 — столбцы пикселей
## (считается один раз от клетки, -1 — ещё не считали).
var _moss_mask: int = -1


## Кремовый короб: кромка 1 px, блик сверху, жёлтая разметка штрихами над
## нижней кромкой и лишайник на верхней (ADR-003 § 4.1, «обрастание»).
## on — работает (выключенная эмаль тусклее). hazard — рисовать ли разметку.
func _draw_body(r: Rect2 = BODY, on: bool = true, hazard: bool = true) -> void:
	draw_rect(r, C_METAL_D)
	draw_rect(r.grow(-1.0), C_METAL if on else C_METAL_OFF)
	draw_rect(Rect2(r.position.x + 1.0, r.position.y + 1.0, r.size.x - 2.0, 1.0), C_METAL_HI)
	if hazard:
		var y: float = r.end.y - 3.0
		var x: float = r.position.x + 1.0
		while x < r.end.x - 1.0:
			draw_rect(Rect2(x, y, minf(2.0, r.end.x - 1.0 - x), 1.0), C_HAZARD)
			x += 4.0
	_draw_moss(r)


## Пучки лишайника на верхней кромке: где именно — по хэшу клетки (у соседних
## машин узор разный, у одной и той же — всегда один и тот же).
func _draw_moss(r: Rect2) -> void:
	if _moss_mask < 0:
		var h: int = hash(cell) & 0x7fffffff
		_moss_mask = 0
		for k in 16:
			if ((h >> (k % 30)) & 3) == 0 or (k * 7 + h) % 11 == 0:
				_moss_mask |= 1 << k
	var n: int = mini(int(r.size.x), 16)
	for k in n:
		if _moss_mask & (1 << k) == 0:
			continue
		var x: float = r.position.x + float(k)
		draw_rect(Rect2(x, r.position.y - 1.0, 1.0, 2.0), C_LICHEN)
		if k % 3 == 0:
			draw_rect(Rect2(x, r.position.y - 2.0, 1.0, 1.0), C_LICHEN_HI)


## Лампа состояния 2×2 в рамке 4×4 (центр — at).
func _draw_lamp(at: Vector2, col: Color) -> void:
	draw_rect(Rect2(at.x - 2.0, at.y - 2.0, 4.0, 4.0), C_FRAME)
	draw_rect(Rect2(at.x - 1.0, at.y - 1.0, 2.0, 2.0), col)


## Полоса прогресса станка над корпусом (y — верх полосы).
func _draw_progress(y: float) -> void:
	draw_rect(Rect2(-6.0, y, 12.0, 2.0), Color(C_SOOT, 0.8))
	draw_rect(Rect2(-6.0, y, 12.0 * progress, 2.0), C_BIO)


# ------------------------------------------------------------- СОХРАНЕНИЕ (#37)
## Общий механизм сериализации машин (Save, scripts/core/save.gd). Базовые поля
## пишет MachineBase, наследник дописывает своё через super:
##     func save_state() -> Dictionary:
##         var d: Dictionary = super()
##         d["fuel"] = fuel
##         return d
## В словаре только простые типы (числа, строки, векторы, массивы, словари):
## файл кодируется var_to_bytes без объектов. Машина, которая своё ещё не
## дописала (новый тип), сохраняется и загружается с базовыми полями.

## Состояние машины для файла сохранения. kind и cell нужны Save, чтобы
## поставить машину заново (place_machine), остальное — её внутреннее состояние.
func save_state() -> Dictionary:
	var d: Dictionary = {
		"kind": kind,
		"cell": cell,
		"dir": dir,
		"hp": hp,
		"max_hp": max_hp,
		"progress": progress,
		"work_time": work_time,
		"output": _output.duplicate(),
		"permanent": permanent,
		"raid_stopped": raid_stopped,
	}
	# Ключ есть только у поворотных построек главы: чужой сейв и пакет сети не растут.
	if turn_free:
		d["turn_free"] = true
	if kept:
		d["kept"] = true
	if placed_by > 0:
		d["by"] = placed_by
	return d


## Восстановить состояние после place_machine. Неизвестные ключи игнорируются,
## отсутствующие оставляют значение, как у только что построенной машины.
func load_state(d: Dictionary) -> void:
	# Старый сейв хранит 0..3. Восемь положений — только у turn_steps = 8,
	# и они тоже влезают в тот же int: отдельного поля нет.
	var n: int = turn_steps if turn_steps > 1 else 4
	dir = posmod(int(d.get("dir", dir)), n)
	hp = float(d.get("hp", hp))
	max_hp = float(d.get("max_hp", max_hp))
	progress = float(d.get("progress", progress))
	work_time = float(d.get("work_time", work_time))
	permanent = bool(d.get("permanent", permanent))
	turn_free = bool(d.get("turn_free", turn_free))
	kept = bool(d.get("kept", kept))
	placed_by = int(d.get("by", placed_by))
	# Метка охраны приходит только в записи для клиента: нет её — постройка не охраняется (так
	# и при повторной записи, когда срок хозяина вышел: NetLapse.release, _unmark).
	net_keeper = int(d.get("kt", -1))
	net_keeper_nick = String(d.get("kn", ""))
	raid_stopped = bool(d.get("raid_stopped", false))
	_output = load_counts(d.get("output", {}))
	_last_progress = -1.0
	queue_redraw()


## Чем постройка светит и что в неё светило в миг сохранения (Save.gather) — чтобы схема на лучах
## после загрузки, перелёта в другой край и входа по сети продолжилась, а не зажглась заново:
## иначе свет за задержкой приходит «ещё раз», и защёлка закрывает дверь сама. Отдельно от
## save_state: чертежам и карте другу это не нужно. Пусто — темно, в файл не идёт.
func light_memory() -> Dictionary:
	return {}


## Вернуть записанное light_memory — после load_state, до первого перестроения лучей.
func recall_light(_d: Dictionary) -> void:
	pass


## Словарь «id -> число» из файла: ключи и значения приводятся к int.
static func load_counts(v) -> Dictionary:
	var out: Dictionary = {}
	if v is Dictionary:
		for k in v.keys():
			if int(v[k]) > 0:
				out[int(k)] = int(v[k])
	return out


# ------------------------------------------------------------- СЕТЬ (ADR-002, MP-E #90)
## Машины по сети (scripts/net/net_machines.gd, § 4.2.4). Постройка и снос — события
## с save_state(); раз в 0.25 с хост шлёт компактный net_state() изменённых машин в
## зоне интереса клиента, клиент кладёт его apply_net_state(). У клиента логика машин
## не идёт (Net.is_authority() в _process наследников): ни прогресса, ни выдачи, ни
## питания — только анимация и отрисовка по полученному состоянию.
##
## База — NET_BASE_BYTES: hp u8 (доля max_hp) · флаги u8 (NF_*) · резерв u8 ·
## progress u8. Длина та же (#170): байт питания больше не пишется смыслом,
## но пакет не короче — иначе PROTO. Наследник дописывает своё через super().

const NET_BASE_BYTES: int = 4
const NF_DIR_SHIFT: int = 4   ## dir 0..3 — биты 4–5 байта флагов
## Помята налётом и ждёт починки (raid_stopped) — старший бит байта флагов: бит 6 занял сундук
## (Chest.NF_GUARD). Раньше отметка ехала к клиенту только вместе с постройкой: помятая при нём
## не говорила, почему стоит, а починенная просила починить до конца игры. Старая сборка бит не
## читает: длина записи и PROTO прежние.
const NF_RAIDED: int = 128
## Восемь положений в эти два бита не влезают (биты 2–3 — рубильник генератора).
## Горелка кладёт dir в свободные биты своего байта пламени, зеркало — в свой
## байт. База по-прежнему пишет только 0..3, длина пакетов других машин та же.


func net_state() -> PackedByteArray:
	var b: PackedByteArray = PackedByteArray()
	b.resize(NET_BASE_BYTES)
	b[0] = net_u8(hp / maxf(max_hp, 0.001))
	b[1] = (dir & 3) << NF_DIR_SHIFT   ## 0..3; диагональ 4..7 дописывает наследник
	if raid_stopped:
		b[1] |= NF_RAIDED
	b[2] = 0                           ## байт efficiency снят (#170), длина та же
	b[3] = net_u8(progress)
	return b


## Клиент: состояние от хоста. Итог — смещение после прочитанного (−1 — коротко).
func apply_net_state(b: PackedByteArray) -> int:
	if b.size() < NET_BASE_BYTES:
		return -1
	hp = float(b[0]) / 255.0 * max_hp
	var dented: bool = (int(b[1]) & NF_RAIDED) != 0
	if dented != raid_stopped:
		raid_stopped = dented
		anim = 1.0   # вздрагивает и у гостя, как у хоста в raid_stop и raid_restart
		queue_redraw()
	# Восемь положений базу не касаются: два бита здесь — только 0..3.
	# Горелка и зеркало дочитывают dir сами, иначе диагональ затиралась бы.
	if turn_steps <= 4:
		var d: int = (b[1] >> NF_DIR_SHIFT) & 3
		if d != dir:
			dir = d
			queue_redraw()
			# Смеситель и призма: без этого клиентский луч остаётся в старую сторону (#180).
			if World.beams != null:
				World.beams.mark_dirty()
	progress = float(b[3]) / 255.0
	return NET_BASE_BYTES


## Клиент: машину снёс хост — убрать без выдачи и выпадения (предметы — от хоста).
func net_remove() -> void:
	if _destroyed:
		return
	_destroyed = true
	destroyed.emit(self)
	if World.machines.get(cell) == self:
		World.machines.erase(cell)
	if World.beams != null:
		World.beams.note_machines()
	var item: int = machine_item_id(kind)
	var col: Color = DB.item_color(item) if item != IDs.I.NONE else Color(0.5, 0.5, 0.55)
	for i in DESTROY_CHIPS:
		UI.spawn_chip(cell, col)
	Sfx.play_at("break", global_position, -6.0, 0.8)
	queue_free()


static func net_u8(f: float) -> int:
	return clampi(roundi(clampf(f, 0.0, 1.0) * 255.0), 0, 255)
