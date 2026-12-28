class_name ToyHoop
extends MachineBase
## Баскетбольное кольцо (docs/adr/0022-toy-ball.md, этап 7; #1533). Стойка в четыре клетки, наверху
## щит, от щита в открытую сторону — кольцо с сеткой: вправо (dir 0) или влево (dir 1), поворачивается,
## как остальные постройки. Мяч (баскетбольный или простой мячик) прошёл сквозь кольцо сверху вниз —
## «Попал!»: счёт над щитом растёт, сетка колышется, героям рядом говорят, кто попал. Снизу в кольцо
## не забить: сетка отбивает мяч вниз. От щита и от дужки кольца мяч отскакивает.
## E — обнулить счёт этого кольца.
##
## Кольцо и схемы (как ворота, ADR-022, § 8): пока над щитом висит «Попал!», луч проходит сквозь
## стойку, в остальное время гаснет в ней. Огонёк → кольцо → счётчик или лампа — табло по попаданию.
##
## Считает хост (и одиночная игра). Клиенту идут счёт и номер последнего попадания: сменился номер —
## у клиента «Попал!» и звук, и луч сквозь стойку у него идёт столько же.

## Группа колец в дереве сцены: по ней бросок находит кольцо, в которое целят (aimed_at).
const GROUP: StringName = &"toy_hoop"
## Сколько клеток кольцо занимает в высоту (вместе со своей).
const TALL: int = 4
## Кольцо от середины стойки: где оно начинается (у щита) и где кончается (дужка), px. Шириной оно
## почти в два мяча, как настоящее: мячу есть куда упасть.
const RING_FROM: float = 3.0
const RING_TO: float = 22.0
## Кольцо над серединой своей клетки, px (выше — щит ещё на 18 px).
const RING_UP: float = 38.0
## Мяч засчитан, если его середина прошла не ближе этого к краям кольца, px.
const RING_MARGIN: float = 2.5
## После попадания мяч падает сквозь сетку не быстрее этого, px/с.
const NET_FALL: float = 130.0
const C_POLE: Color = Color("#8C96A4")
const C_POLE_D: Color = Color("#5E6876")
const C_BOARD: Color = Color("#F2F6FB")
const C_BOARD_D: Color = Color("#B9C4D2")
const C_RIM: Color = Color("#E8762C")
const C_NET: Color = Color(0.86, 0.91, 0.97, 0.8)
const C_SCORE: Color = Color("#FFD86E")
const C_HIT: Color = Color("#FF9A4E")

## Сколько мячей упало в это кольцо.
var score: int = 0
## Номер последнего попадания (байт, по кругу): по его смене клиент празднует.
var hit_seq: int = 0
## Сколько раз мяч отскочил от щита и от дужки (сценарии).
var board_hits: int = 0
var rim_hits: int = 0
## Сколько ещё висит «Попал!» и колышется сетка, с.
var _flash: float = 0.0
var _swish: float = 0.0
## Где мяч был в прошлом кадре (id узла → точка): по ней видно, откуда он пришёл.
var _last_at: Dictionary = {}
## Клиент: номер попадания из прошлой записи хоста (−1 — записи ещё не было).
var _seq_seen: int = -1
## Последний поворот не вышел: с другой стороны кольцу нет места.
var _turn_stuck: bool = false


func _init() -> void:
	kind = "Hoop"
	z_index = 3
	# Кольцо смотрит на мячи после того, как они сходили в этом кадре: отбитый мяч не успевает
	# показаться по ту сторону щита или сетки.
	process_physics_priority = 10
	can_turn = true
	turn_steps = 2
	beam_passer = true
	beam_logic = true


func _enter_tree() -> void:
	add_to_group(GROUP)


## Кольцо, в которое целят: ближайшее, чья середина не дальше reach px от точки at (null — такого
## нет). Бросок в такую точку доводится в середину кольца (Player._throw_ball, #1577): пальцем на
## телефоне в окно ±7 px не попасть.
static func aimed_at(tree: SceneTree, at: Vector2, reach: float) -> ToyHoop:
	var best: ToyHoop = null
	var best_d: float = reach
	for n in tree.get_nodes_in_group(GROUP):
		var hoop: ToyHoop = n as ToyHoop
		if hoop == null or hoop.is_queued_for_deletion():
			continue
		var d: float = hoop.ring_center().distance_to(at)
		if d <= best_d:
			best_d = d
			best = hoop
	return best


## Луч сквозь стойку идёт, пока над щитом висит «Попал!» (импульс попадания), иначе гаснет.
func beam_pass(in_dir: int, color: int) -> Array:
	var c: int = color & 7
	if _flash <= 0.0 or c == 0:
		return []
	return [[in_dir & 7, c]]


## Идёт ли сейчас импульс попадания: луч сквозь стойку проходит.
func pulsing() -> bool:
	return _flash > 0.0


## Есть ли место: клетка и три над ней — воздух без построек, и справа наверху (там встанет кольцо
## новой постройки) две клетки воздуха.
static func room_ok(c: Vector2i) -> bool:
	for k in TALL:
		var cc: Vector2i = c - Vector2i(0, k)
		if not World.in_bounds(cc.x, cc.y) or World.get_tile_v(cc) != IDs.T.AIR:
			return false
		if k > 0 and World.machines.has(cc):
			return false
	return side_free(c, 1)


## Свободно ли кольцу у стойки в клетке c со стороны side (+1 — справа, −1 — слева): две клетки
## наверху, где висят кольцо и сетка, — воздух без построек.
static func side_free(c: Vector2i, side: int) -> bool:
	for k in [2, 3]:
		var at: Vector2i = c + Vector2i(side, -k)
		if not World.in_bounds(at.x, at.y) or World.get_tile_v(at) != IDs.T.AIR or World.machines.has(at):
			return false
	return true


## Повернуть: кольцо перекидывается на другую сторону щита — если там наверху свободно. Занято —
## кольцо остаётся, как было, и говорит почему (turned_note).
func turn() -> void:
	_turn_stuck = not side_free(cell, -open_side())
	if _turn_stuck:
		return
	super()


## После поворота (Player._do_place): не вышел — повернувшему сказано почему. Говорит сама: строка
## идёт герою через tell, как остальные слова кольца, — у клиента она на его языке.
func turned_note(p) -> Array:
	if _turn_stuck and p != null and p.has_method("tell"):
		p.tell("Кольцу некуда повернуться: с той стороны наверху занято", Color(1.0, 0.6, 0.5))
	return []


## Куда смотрит кольцо: +1 — вправо, −1 — влево.
func open_side() -> int:
	return 1 if dir % 2 == 0 else -1


## Высота кольца в мире, px.
func ring_y() -> float:
	return global_position.y - RING_UP


## Кольцо в мире: x у щита и x дужки (у кольца, что смотрит влево, второй меньше первого).
func ring_span() -> Vector2:
	var side: float = float(open_side())
	return Vector2(global_position.x + side * RING_FROM, global_position.x + side * RING_TO)


## Точка над серединой кольца: туда целят (подсказки, сценарии).
func ring_center() -> Vector2:
	var span: Vector2 = ring_span()
	return Vector2((span.x + span.y) * 0.5, ring_y())


func _physics_process(_delta: float) -> void:
	if not Net.is_authority():
		return
	var seen: Dictionary = {}
	for n in get_tree().get_nodes_in_group(ToyBall.GROUP):
		var ball: ToyBall = n as ToyBall
		if ball == null or ball.net_puppet or ball.is_queued_for_deletion():
			continue
		var id: int = ball.get_instance_id()
		seen[id] = true
		var at: Vector2 = ball.global_position
		var was: Vector2 = _last_at.get(id, at)
		if absf(at.x - global_position.x) < 48.0 and absf(at.y - ring_y()) < 64.0:
			_touch(ball, was)
		_last_at[id] = ball.global_position
	# Мяч забрали или он пропал — о нём забываем.
	for id in _last_at.keys():
		if not seen.has(id):
			_last_at.erase(id)


## Мяч рядом с кольцом: щит, дужка, само кольцо. was — где он был кадр назад.
func _touch(ball: ToyBall, was: Vector2) -> void:
	var r: float = ToyBall.RADIUS
	var side: float = float(open_side())
	var at: Vector2 = ball.global_position
	var y_ring: float = ring_y()
	var span: Vector2 = ring_span()
	var x_lo: float = minf(span.x, span.y)
	var x_hi: float = maxf(span.x, span.y)
	# Щит: от верха стойки до чуть ниже кольца; мяч не пролетает его ни спереди, ни сзади.
	var board_top: float = global_position.y + float(World.TILE) * 0.5 - float(TALL * World.TILE)
	if at.y > board_top - r and at.y < y_ring + 4.0 + r:
		var face: float = span.x
		var back: float = global_position.x - side * 1.0
		var ahead_was: float = (was.x - face) * side
		var ahead_at: float = (at.x - face) * side
		var behind_was: float = (back - was.x) * side
		var behind_at: float = (back - at.x) * side
		if ahead_was >= r - 0.01 and ahead_at < r:
			ball.global_position.x = face + side * r
			ball.vel.x = side * absf(ball.vel.x) * Balance.BALL_WALL
			board_hits += 1
			_knock(ball.vel.length())
			return
		if behind_was >= r - 0.01 and behind_at < r:
			ball.global_position.x = back - side * r
			ball.vel.x = -side * absf(ball.vel.x) * Balance.BALL_WALL
			board_hits += 1
			_knock(ball.vel.length())
			return
		# Сверху на торец щита (или снизу вдоль стойки): сквозь щит мяч не идёт — соскальзывает на
		# ближнюю сторону. Со стороны кольца он после этого падает в кольцо.
		if ahead_at < r and behind_at < r:
			if (at.x - (face + back) * 0.5) * side >= 0.0:
				ball.global_position.x = face + side * r
				ball.vel.x = side * maxf(ball.vel.x * side, 0.0)
			else:
				ball.global_position.x = back - side * r
				ball.vel.x = -side * maxf(-ball.vel.x * side, 0.0)
			board_hits += 1
			_knock(ball.vel.length())
			at = ball.global_position
	# Сверху вниз сквозь кольцо — попал; мимо середины — дужка: отскок вверх.
	if was.y < y_ring and at.y >= y_ring:
		var k: float = (y_ring - was.y) / maxf(at.y - was.y, 0.001)
		var x_cross: float = lerpf(was.x, at.x, k)
		if x_cross >= x_lo + RING_MARGIN and x_cross <= x_hi - RING_MARGIN:
			_hit(ball)
			return
		if x_cross > x_lo - r and x_cross < x_hi + r:
			ball.global_position.y = y_ring - 0.5
			ball.vel.y = -absf(ball.vel.y) * Balance.BALL_WALL
			# С дужки мяч скатывается наружу, от стойки. У щита он на обод не попадает: щит держит его
			# на радиус от себя, а это уже середина кольца.
			ball.vel.x += side * 40.0
			rim_hits += 1
			_knock(ball.vel.length())
			return
	# Снизу вверх под самым кольцом: сетка не пускает — мяч отбит вниз. Мяч, что поднимается рядом
	# и лишь задевает дужку краем, летит дальше: бросок с двух клеток от стойки проходит.
	if was.y > y_ring and at.y <= y_ring and at.x >= x_lo and at.x <= x_hi:
		ball.global_position.y = y_ring + 0.5
		ball.vel.y = absf(ball.vel.y) * Balance.BALL_WALL
		rim_hits += 1
		_knock(ball.vel.length())


## Стук мяча о щит или дужку.
func _knock(speed: float) -> void:
	if speed < 60.0:
		return
	Sfx.play_at("boing", global_position, -14.0, 1.5)
	if Net.is_host():
		NetPlayers.send_sound(global_position, "boing", -14.0, 1.5)


## Попал: счёт, праздник, мяч падает сквозь сетку.
func _hit(ball: ToyBall) -> void:
	score = mini(score + 1, Balance.HOOP_MAX)
	hit_seq = (hit_seq + 1) & 0xFF
	ball.vel = Vector2(ball.vel.x * 0.25, minf(ball.vel.y, NET_FALL))
	_celebrate()
	_tell_hit(ball.last_toucher)


## «Попал!» над щитом, сетка колышется, над кольцом салют и звук — у себя. Хост зовёт на попадание,
## клиент — когда номер попадания в записи хоста сменился.
func _celebrate() -> void:
	_flash = Balance.HOOP_FLASH
	_swish = 0.8
	if World.beams != null:
		World.beams.mark_dirty()   # импульс попадания: луч пошёл сквозь стойку
	var top: Vector2 = global_position + Vector2(0.0, -float((TALL + 3) * World.TILE))
	if UI.fireworks != null and is_instance_valid(UI.fireworks):
		UI.fireworks.burst(top, hit_seq)
	Sfx.play_at("firework_whoosh", global_position, -8.0, 1.3)
	queue_redraw()


## Героям ближе Balance.GOAL_TELL — кто попал и какой теперь счёт у этого кольца.
func _tell_hit(by: Node2D) -> void:
	var who: String = ""
	if by != null and is_instance_valid(by):
		if by is GiantCat:
			who = Tr.word("Большой Мур")
		elif by is ClockworkConsole:
			who = Tr.word("заводной котик")
		else:
			who = String(by.get("nick")) if by.get("nick") != null else ""
	var line: String = Tr.pack("Попал! Бросок — {who}. В этом кольце уже {n}.", {"who": who, "n": score}) if who != "" \
			else Tr.pack("Попал! В этом кольце уже {n}.", {"n": score})
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h == null or not is_instance_valid(h) or not h.has_method("tell"):
			continue
		if (h as Node2D).global_position.distance_to(global_position) <= Balance.GOAL_TELL:
			h.tell(line, C_SCORE)
			h.reactions.cheer()


func _process(delta: float) -> void:
	super(delta)
	if _swish > 0.0:
		_swish = maxf(0.0, _swish - delta)
		queue_redraw()
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta)
		queue_redraw()
		if _flash <= 0.0 and World.beams != null:
			World.beams.mark_dirty()   # импульс кончился: луч снова гаснет в стойке


## E: обнулить счёт этого кольца (у прокси E считает хост).
func interact(p) -> void:
	if score == 0:
		if p != null and p.has_method("tell"):
			p.tell("Счёт этого кольца и так ноль. Брось в него мяч!", Color(0.85, 0.92, 1.0))
		return
	score = 0
	queue_redraw()
	if p != null and p.has_method("tell"):
		p.tell("Счёт этого кольца обнулён.", Color(0.85, 0.92, 1.0))


func logic_hint() -> String:
	return Tr.f("Кольцо · попаданий {n} · [E] — обнулить счёт", {"n": score})


func _on_turned() -> void:
	super()
	_last_at.clear()


func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["score"] = score
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	score = clampi(int(d.get("score", score)), 0, Balance.HOOP_MAX)
	queue_redraw()


## Хвост: счёт и номер последнего попадания.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append(score & 0xFF)
	b.append(hit_seq & 0xFF)
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + 2:
		return -1
	var s: int = int(b[o])
	var seq: int = int(b[o + 1])
	if s != score:
		score = s
		queue_redraw()
	# Первая запись — просто счёт: вошёл в мир не в миг попадания.
	if _seq_seen >= 0 and seq != _seq_seen:
		hit_seq = seq
		_celebrate()
	_seq_seen = seq
	return o + 2


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	if has_meta("icon"):
		_draw_icon()
		return
	var tile: float = float(World.TILE)
	var side: float = float(open_side())
	var floor_y: float = tile * 0.5
	var top_y: float = floor_y - float(TALL) * tile
	# Стойка и башмак.
	draw_rect(Rect2(-1.0, top_y + 4.0, 2.0, float(TALL) * tile - 4.0), C_POLE)
	draw_rect(Rect2(0.0 if side > 0.0 else -1.0, top_y + 4.0, 1.0, float(TALL) * tile - 4.0), C_POLE_D)
	draw_rect(Rect2(-4.0, floor_y - 2.0, 8.0, 2.0), C_POLE_D)
	# Щит: белый, с оранжевым квадратом над кольцом.
	var board_x: float = side * 1.0 if side > 0.0 else side * 1.0 - 2.0
	draw_rect(Rect2(board_x, top_y, 2.0, 24.0), C_BOARD)
	draw_rect(Rect2(board_x + (1.0 if side > 0.0 else 0.0), top_y, 1.0, 24.0), C_BOARD_D)
	draw_rect(Rect2(board_x + (1.0 if side > 0.0 else 0.0), top_y + 9.0, 1.0, 8.0), C_RIM)
	# Кольцо и сетка под ним: после попадания сетка колышется.
	var ring_at: float = -RING_UP
	var x0: float = side * RING_FROM
	var x1: float = side * RING_TO
	var sway: float = sin(_swish * 26.0) * 2.0 * _swish
	for k in 5:
		var f: float = float(k) / 4.0
		var top: Vector2 = Vector2(lerpf(x0, x1, f), ring_at + 1.0)
		var low: Vector2 = Vector2(lerpf(x0 + side * 3.0, x1 - side * 3.0, f) + sway, ring_at + 10.0)
		draw_line(top, low, C_NET, 1.0)
	draw_line(Vector2(x0 + side * 1.5 + sway * 0.5, ring_at + 5.0), Vector2(x1 - side * 1.5 + sway * 0.5, ring_at + 5.0), C_NET, 1.0)
	draw_line(Vector2(x0, ring_at), Vector2(x1, ring_at), C_RIM, 2.0)
	# Счёт над щитом; после попадания — «ПОПАЛ!».
	var font: Font = ThemeDB.fallback_font
	var label: String = str(score)
	var size: int = 10
	var col: Color = C_SCORE
	if _flash > 0.0:
		label = tr("ПОПАЛ!")
		col = C_HIT if int(_flash * 8.0) % 2 == 0 else C_SCORE
	var w: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_rect(Rect2(-w * 0.5 - 3.0, top_y - 14.0, w + 6.0, 12.0), Color(0.11, 0.14, 0.19, 0.85))
	draw_string(font, Vector2(-w * 0.5, top_y - 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


## Значок в окнах: стойка, щит и кольцо с сеткой — в одну клетку. Кольцо справа, как у только что
## поставленной постройки.
func _draw_icon() -> void:
	draw_rect(Rect2(-5.0, -7.0, 1.0, 15.0), C_POLE)
	draw_rect(Rect2(-4.0, -7.0, 2.0, 8.0), C_BOARD)
	draw_rect(Rect2(-3.0, -4.0, 1.0, 3.0), C_RIM)
	draw_line(Vector2(-2.0, 1.0), Vector2(5.0, 1.0), C_RIM, 1.5)
	for k in 4:
		var f: float = float(k) / 3.0
		draw_line(Vector2(lerpf(-2.0, 5.0, f), 2.0), Vector2(lerpf(-0.5, 3.5, f), 6.0), C_NET, 1.0)
