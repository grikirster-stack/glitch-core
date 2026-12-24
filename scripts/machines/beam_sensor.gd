class_name BeamSensor
extends Lever
## Датчик (docs/logic.md, пакет 2): луч проходит сквозь него, когда выполнено условие.
## ПКМ или E по кругу. ВРАГ — существа мира, ЧУЖОЙ — сетевые игроки вне хозяйства.
## Считает хост раз в SENSOR_CHECK с; клиент видит «сработал» битом net_state, режим — dir.

const MODES: Array[String] = ["ДЕНЬ", "НОЧЬ", "ВРАГ", "ЯЩИК", "ЧУЖОЙ", "ПУСТО", "ГОНКА"]   # i18n: таблица
## Режим «ЯЩИК»: номер в MODES (он же dir).
const MODE_BOX: int = 3
const MODE_STRANGER: int = 4
## «ПУСТО»: рядом кончается — рыба в пруду, рыбки в копилке, топливо, припасы (ADR-036).
const MODE_LOW: int = 5
## «ГОНКА»: хозяин датчика отстаёт на ярмарке — во вражде от соперника, без неё от соседа по таблице
## (NeighborFair.behind, ADR-036). Кто в ярмарке не участвует, тому режим по кругу не попадается (turn).
const MODE_RACE: int = 6
## Где датчик ищет ящик: вплотную, с четырёх сторон (как раздатчик — сундук).
const SIDES: Array[Vector2i] = [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]
const SENSOR_CHECK: float = 0.25
var _check_t: float = 0.0
## Кого датчик «ЧУЖОЙ» видел и на каком такте физики в последний раз (uid → такт), хост. По этому
## ловушка у копилки знает, кто её вызвал, даже если он успел отбежать (seen_since, ADR-034).
var seen: Dictionary = {}
## Датчик «ЯЩИК» или «ПУСТО» переключился сам: хозяин → такт физики (хост). Если вслед за этим
## рабочее место получило другой приказ, двор сработал без рук (take_trip, ADR-036).
static var _trips: Dictionary = {}
## Луч может идти к месту через задержку (до 2 с), поэтому приказ ждём столько тактов.
const TRIP_TICKS: int = 180
## Первая проверка после постройки или смены режима — дело рук игрока, а не автоматики.
var _by_hand: bool = true


func _init() -> void:
	super()
	kind = "Sensor"
	can_turn = true
	turn_steps = MODES.size()


func _process(delta: float) -> void:
	super(delta)
	if not Net.is_authority() or not is_inside_tree():
		return
	_check_t -= delta
	if _check_t > 0.0:
		return
	_check_t = SENSOR_CHECK
	var was: bool = on
	set_on(triggered_now())
	if on != was and not _by_hand and (dir == MODE_BOX or dir == MODE_LOW):
		_trips[Game.NeighborFair.keeper(placed_by)] = Engine.get_physics_frames()
	_by_hand = false


## Переключался ли только что датчик хозяина места. Одно переключение отвечает один раз, сколько бы
## мест оно ни тронуло.
static func take_trip(place_owner: int) -> bool:
	var owner: int = Game.NeighborFair.keeper(place_owner)
	if not _trips.has(owner):
		return false
	var age: int = Engine.get_physics_frames() - int(_trips[owner])
	_trips.erase(owner)
	return age >= 0 and age <= TRIP_TICKS


func triggered_now() -> bool:
	match dir:
		0:
			return not Game.is_night()
		1:
			return Game.is_night()
		MODE_BOX:
			return box_full()
		MODE_LOW:
			return low_near()
		MODE_STRANGER:
			return stranger_near()
		MODE_RACE:
			return Game.fair.behind(placed_by)
	return enemy_near()


## Условие луча не зависит от того, что подключено после датчика.
## Хозяин может выйти. Отметка строителя и список друзей остаются у хоста.
func stranger_near() -> bool:
	if placed_by <= 0 or not Net.is_host():
		return false
	var reach: float = Balance.SENSOR_RANGE * World.TILE
	var found: bool = false
	var frame: int = Engine.get_physics_frames()
	for hero in Game.players:
		if not is_instance_valid(hero) or hero.server_ghost or hero.dead:
			continue
		var uid: int = WormPets.uid_of(hero)
		if uid > 0 and not NetLapse.may_take(placed_by, uid) and global_position.distance_to(hero.global_position) <= reach:
			seen[uid] = frame
			found = true
	return found


## Чужие (uid), которых датчики «ЧУЖОЙ» игрока owner рядом с клеткой c видели не раньше такта
## физики since. Рядом — не дальше двух радиусов датчика: дальше луч схемы «Охрана двора» не ведут.
static func seen_since(owner: int, c: Vector2i, since: int) -> Array[int]:
	var out: Array[int] = []
	if owner <= 0:
		return out
	var span: int = int(Balance.SENSOR_RANGE) * 2
	for at in World.machines:
		if absi(at.x - c.x) > span or absi(at.y - c.y) > span:
			continue
		var sensor: BeamSensor = World.machines[at] as BeamSensor
		if sensor == null or sensor.dir != MODE_STRANGER or sensor.placed_by != owner:
			continue
		for uid in sensor.seen:
			if int(sensor.seen[uid]) >= since and not out.has(int(uid)):
				out.append(int(uid))
	return out


## Семь положений не помещаются в два бита MachineBase. В байте рычага
## сохраняем его бит 0, режим передаём в битах 1–3.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b[NET_BASE_BYTES] |= dir << 1
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var offset: int = super(b)
	if offset < 0:
		return offset
	var mode: int = b[NET_BASE_BYTES] >> 1
	if mode < MODES.size() and mode != dir:
		dir = mode
		queue_redraw()
	return offset


## Режим «ЯЩИК»: вплотную к датчику (с любой из четырёх сторон) стоит полный ящик — склад
## говорит лучу «хватит»: погасить горелку, остановить раздатчик, позвать лампой. Раньше
## хозяйство и логика друг о друге не знали (ADR-007, § 3.3, этап 4: «сигнал „ящик полон“ для
## логики на лучах»). Теперь то же говорят копилка, пруд у удочки, топка, бочка, накопитель и
## кормушка (MachineBase.sense_full). Сундук заводного шахтёра звучит раньше: котик докопал и
## стоит, а руда лежит (Chest.waiting_miner).
func box_full() -> bool:
	for m in _beside():
		if m.sense_full():
			return true
	return false


## Режим «ПУСТО»: вплотную к датчику у кого-то кончается (MachineBase.sense_low).
func low_near() -> bool:
	for m in _beside():
		if m.sense_low():
			return true
	return false


## Постройки вплотную к датчику, с четырёх сторон.
func _beside() -> Array[MachineBase]:
	var out: Array[MachineBase] = []
	for d in SIDES:
		var m = World.machines.get(cell + d)
		if m != null and is_instance_valid(m) and not m.is_queued_for_deletion() and m is MachineBase:
			out.append(m)
	return out


## Полон ли ящик для датчика: ящик заказа — заказ набран; ящик червя, у каждого груза
## которого есть число «сколько держать», — червь донёс столько каждого; сундук (и ящик червя,
## где хоть один груз без предела) — в нём не осталось пустой ячейки.
static func full_box(chest: Chest) -> bool:
	if chest is OrderBox:
		return (chest as OrderBox).done()
	if chest is RequestBox and _all_kept(chest as RequestBox):
		var box: RequestBox = chest
		for id in box.ask_ids():
			if box.count_of(int(id)) < box.keep_of(RequestBox.cargo_index(int(id))):
				return false
		return true
	for s in chest.slots:
		if s.is_empty():
			return false
	return true


## У каждого выбранного груза ящика червя есть число «сколько держать».
static func _all_kept(box: RequestBox) -> bool:
	var ids: Array = box.ask_ids()
	if ids.is_empty():
		return false
	for id in ids:
		if box.keep_of(RequestBox.cargo_index(int(id))) <= 0:
			return false
	return true


## Враг ближе Balance.SENSOR_RANGE клеток: фантом, ниндзя, червь, рассерженный Большой Мур.
func enemy_near() -> bool:
	var reach: float = Balance.SENSOR_RANGE * float(World.TILE)
	for g in ["phantom", "ninja", "worm", "giant_cat"]:
		for n in get_tree().get_nodes_in_group(g):
			if not (n is Node2D) or (n as Node2D).global_position.distance_to(global_position) > reach:
				continue
			if g == "giant_cat" and n.has_method("angry") and not bool(n.call("angry")):
				continue
			return true
	return false


## E — следующий режим (как ПКМ).
func interact(_p) -> void:
	turn()
	Sfx.play_at("power", global_position, -12.0, 1.2)


## «ГОНКА» — только участнику ярмарки: мирному строителю лишний режим ни к чему. Поставленный схемой
## из тетради режим остаётся: участником можно стать и потом.
func turn() -> void:
	super()
	if dir == MODE_RACE and not Game.fair.takes_part(placed_by):
		super()


func _on_turned() -> void:
	_check_t = 0.0
	_by_hand = true
	super()


func logic_hint() -> String:
	var what: String = [tr("луч идёт днём"), tr("луч идёт ночью"), tr("луч идёт при враге"),
			tr("полон — луч идёт"), tr("чужак — луч"), tr("пусто — луч"), tr("отстаёшь — луч")][dir % MODES.size()]
	return tr("Датчик «%s»: %s · [E] — режим") % [tr(MODES[dir % MODES.size()]), what]


func _draw() -> void:
	# Столбик с круглым «глазком»: солнце, луна или глаз; лампа — сработал.
	draw_rect(Rect2(-6.0, 4.0, 12.0, 4.0), C_FRAME)
	draw_rect(Rect2(-1.0, -2.0, 2.0, 6.0), C_METAL_D)
	draw_rect(Rect2(-6.0, -12.0, 12.0, 11.0), C_FRAME)
	draw_rect(Rect2(-5.0, -11.0, 10.0, 9.0), Color("#1B2330"))
	match dir % MODES.size():
		0:
			var sun: Color = Color("#FFD23F")
			draw_rect(Rect2(-2.0, -9.0, 4.0, 5.0), sun)
			draw_rect(Rect2(-3.0, -8.0, 6.0, 3.0), sun)
			for v in [Vector2(-4.0, -7.0), Vector2(3.0, -7.0), Vector2(0.0, -11.0), Vector2(0.0, -4.0)]:
				draw_rect(Rect2(v, Vector2(1.0, 1.0)), sun.lightened(0.3))
		1:
			var moon: Color = Color("#BFD3FF")
			draw_rect(Rect2(-2.0, -10.0, 4.0, 7.0), moon)
			draw_rect(Rect2(0.0, -9.0, 2.0, 5.0), Color("#1B2330"))
		MODE_STRANGER:
			var amber := Color("#FFB95B")
			draw_rect(Rect2(-2, -10, 4, 3), amber)
			draw_rect(Rect2(-4, -6, 8, 3), amber)
		MODE_BOX:
			# Сундучок: крышка, короб и жёлтая защёлка.
			draw_rect(Rect2(-4.0, -9.0, 8.0, 2.0), Color("#8A5A2B"))
			draw_rect(Rect2(-4.0, -7.0, 8.0, 4.0), Color("#C08A4E"))
			draw_rect(Rect2(-1.0, -8.0, 2.0, 2.0), Color("#FFD23F"))
		MODE_LOW:
			# Пустая миска: стенки, дно с остатком — и красная стрелка вниз над ней.
			draw_rect(Rect2(-4.0, -6.0, 1.0, 3.0), Color("#C08A4E"))
			draw_rect(Rect2(3.0, -6.0, 1.0, 3.0), Color("#C08A4E"))
			draw_rect(Rect2(-4.0, -3.0, 8.0, 1.0), Color("#8A5A2B"))
			draw_rect(Rect2(-0.5, -10.0, 1.0, 3.0), Color("#FF6A5A"))
			draw_rect(Rect2(-1.5, -7.0, 3.0, 1.0), Color("#FF6A5A"))
		MODE_RACE:
			# Флажок гонки: древко и полотнище в клетку.
			draw_rect(Rect2(-4.0, -10.0, 1.0, 7.0), Color("#C08A4E"))
			draw_rect(Rect2(-3.0, -10.0, 6.0, 4.0), Color("#F2F6FB"))
			for v in [Vector2(-3.0, -10.0), Vector2(1.0, -10.0), Vector2(-1.0, -8.0)]:
				draw_rect(Rect2(v, Vector2(2.0, 2.0)), Color("#E0503C"))
		_:
			draw_rect(Rect2(-4.0, -8.0, 8.0, 3.0), Color("#F2F6FB"))
			draw_rect(Rect2(-1.0, -9.0, 2.0, 5.0), Color("#E0503C"))
	_draw_lamp(Vector2(4.0, 1.0), C_BIO if on else C_SCREEN)
