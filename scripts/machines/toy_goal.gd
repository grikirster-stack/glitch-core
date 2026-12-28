class_name ToyGoal
extends MachineBase
## Ворота (docs/adr/0022-toy-ball.md, этап 2; docs/rubber.md «Мячик»). Стоят на земле и
## занимают клетку и две над ней; открыты вправо (dir 0) или влево (dir 1) — поворачиваются,
## как остальные постройки. Мячик влетел в них спереди — «ГОЛ!»: счёт над воротами растёт,
## салют и звук, героям рядом говорят, кто забил. Сзади и сверху сетка мячик не пускает.
## Мячик лежит в сетке Balance.GOAL_HOLD секунд, потом ворота выкатывают его на поле.
## E — обнулить счёт этих ворот.
##
## Ворота и схемы (ADR-022, § 8): пока над воротами висит «ГОЛ!», луч проходит сквозь них, в
## остальное время гаснет в сетке. Огонёк → ворота → счётчик, лампа или салютница — табло и
## салют по голу.
##
## Считает хост (и одиночная игра). Клиенту идут счёт и номер последнего гола: сменился
## номер — у клиента «ГОЛ!», салют и звук, и луч сквозь ворота у него идёт столько же.

## Сколько клеток ворота занимают в высоту (вместе со своей).
const TALL: int = 3
## На сколько px сетка уходит назад от стойки (рисунок; створ — клетка ворот).
const NET_BACK: float = 10.0
## Мячик, упавший на ворота сверху, отскакивает назад не медленнее этого, px/с: за два
## отскока он уже за воротами, а не висит на перекладине.
const ROLL_OFF: float = 70.0
const C_POST: Color = Color("#F2F6FB")
const C_POST_D: Color = Color("#B9C4D2")
const C_NET: Color = Color(0.72, 0.80, 0.90, 0.55)
const C_SCORE: Color = Color("#FFD86E")
const C_GOAL: Color = Color("#FF7A6E")

## Сколько мячиков забито в эти ворота.
var score: int = 0
## Номер последнего гола (байт, по кругу): по его смене клиент празднует.
var goal_seq: int = 0
## Сколько ещё висит «ГОЛ!», с.
var _flash: float = 0.0
## Мячики в сетке: id узла → сколько им ещё лежать, с.
var _held: Dictionary = {}
## Где мячик был в прошлом кадре (id узла → точка): по ней видно, с какой стороны он вошёл.
var _last_at: Dictionary = {}
## Клиент: номер гола из прошлой записи хоста (−1 — записи ещё не было).
var _seq_seen: int = -1


func _init() -> void:
	kind = "Goal"
	z_index = 3
	can_turn = true
	turn_steps = 2
	beam_passer = true
	beam_logic = true


## Луч сквозь ворота идёт, пока над ними висит «ГОЛ!» (импульс гола), иначе гаснет в сетке.
func beam_pass(in_dir: int, color: int) -> Array:
	var c: int = color & 7
	if _flash <= 0.0 or c == 0:
		return []
	return [[in_dir & 7, c]]


## Идёт ли сейчас импульс гола: луч сквозь ворота проходит.
func pulsing() -> bool:
	return _flash > 0.0


## Есть ли место: клетка и две над ней — воздух без построек.
static func room_ok(c: Vector2i) -> bool:
	for k in TALL:
		var cc: Vector2i = c - Vector2i(0, k)
		if not World.in_bounds(cc.x, cc.y) or World.get_tile_v(cc) != IDs.T.AIR:
			return false
		if k > 0 and World.machines.has(cc):
			return false
	return true


## Куда ворота открыты: +1 — вправо, −1 — влево.
func open_side() -> int:
	return 1 if dir % 2 == 0 else -1


## Створ: клетка ворот и две над ней. Мячик, чей центр внутри, — в воротах.
func mouth() -> Rect2:
	var half: float = float(World.TILE) * 0.5
	return Rect2(global_position.x - half, global_position.y + half - float(TALL * World.TILE),
			float(World.TILE), float(TALL * World.TILE))


func _physics_process(delta: float) -> void:
	if not Net.is_authority():
		return
	var zone: Rect2 = mouth()
	var seen: Dictionary = {}
	for n in get_tree().get_nodes_in_group(ToyBall.GROUP):
		var ball: ToyBall = n as ToyBall
		if ball == null or ball.net_puppet or ball.is_queued_for_deletion():
			continue
		var id: int = ball.get_instance_id()
		seen[id] = true
		var at: Vector2 = ball.global_position
		var was: Vector2 = _last_at.get(id, at)
		_last_at[id] = at
		if _held.has(id):
			_hold(ball, id, zone, delta)
		elif zone.has_point(at) and not zone.has_point(was):
			_entered(ball, id, zone, was)
	# Мячик забрали или он пропал — о нём забываем.
	for id in _last_at.keys():
		if not seen.has(id):
			_last_at.erase(id)
			_held.erase(id)


## Мячик вошёл в створ. Спереди — гол; сзади и сверху — сетка: отскок наружу.
func _entered(ball: ToyBall, id: int, zone: Rect2, was: Vector2) -> void:
	var side: int = open_side()
	var front: bool = was.x >= zone.end.x if side > 0 else was.x <= zone.position.x
	if front:
		_goal(ball, id)
		return
	if was.y < zone.position.y:
		# Сверху: перекладина и сетка — мячик отскакивает вверх и назад, за ворота: на
		# перекладине он не остаётся.
		ball.global_position.y = zone.position.y - ToyBall.RADIUS
		ball.vel.y = -absf(ball.vel.y) * Balance.BALL_WALL
		ball.vel.x = -float(side) * maxf(absf(ball.vel.x) * Balance.BALL_WALL, ROLL_OFF)
	else:
		# Сзади: сетка не пускает — мячик отскакивает назад.
		var back_x: float = zone.position.x if side > 0 else zone.end.x
		ball.global_position.x = back_x - float(side) * ToyBall.RADIUS
		ball.vel.x = -ball.vel.x * Balance.BALL_WALL
	_last_at[id] = ball.global_position


## Гол: счёт, праздник, мячик остаётся в сетке.
func _goal(ball: ToyBall, id: int) -> void:
	score = mini(score + 1, Balance.GOAL_MAX)
	goal_seq = (goal_seq + 1) & 0xFF
	_held[id] = Balance.GOAL_HOLD
	ball.vel = Vector2(0.0, minf(ball.vel.y, 0.0) * 0.3)
	_celebrate()
	_tell_goal(ball.last_toucher)
	# Пнул заводной котик — гол его программы: задачка «Гол программой» (ADR-008, этап 7).
	if ball.last_toucher != null and is_instance_valid(ball.last_toucher) and ball.last_toucher is ClockworkConsole:
		(ball.last_toucher as ClockworkConsole).scored()


## Мячик лежит в сетке: из ворот не выкатывается; срок вышел — ворота выкатывают его на поле.
func _hold(ball: ToyBall, id: int, zone: Rect2, delta: float) -> void:
	var left: float = float(_held[id]) - delta
	if left > 0.0:
		_held[id] = left
		ball.vel.x = 0.0
		ball.global_position.x = clampf(ball.global_position.x, zone.position.x + ToyBall.RADIUS, zone.end.x - ToyBall.RADIUS)
		_last_at[id] = ball.global_position
		return
	_held.erase(id)
	var side: int = open_side()
	ball.global_position.x = (zone.end.x + ToyBall.RADIUS + 1.0) if side > 0 else (zone.position.x - ToyBall.RADIUS - 1.0)
	ball.kick_out(Vector2(float(side) * Balance.GOAL_RETURN, -Balance.GOAL_RETURN_UP))
	_last_at[id] = ball.global_position
	Sfx.play_at("boing", global_position, -10.0, 1.3)
	if Net.is_host():
		NetPlayers.send_sound(global_position, "boing", -10.0, 1.3)


## «ГОЛ!» над воротами, салют над ними и звук — у себя. Хост зовёт на гол, клиент — когда
## номер гола в записи хоста сменился.
func _celebrate() -> void:
	_flash = Balance.GOAL_FLASH
	if World.beams != null:
		World.beams.mark_dirty()   # импульс гола: луч пошёл сквозь ворота
	var top: Vector2 = global_position + Vector2(0.0, -float((TALL + 3) * World.TILE))
	if UI.fireworks != null and is_instance_valid(UI.fireworks):
		UI.fireworks.burst(top, goal_seq)
	Sfx.play_at("firework_whoosh", global_position, -6.0, 1.1)
	queue_redraw()


## Героям ближе Balance.GOAL_TELL — кто забил и какой теперь счёт у этих ворот.
func _tell_goal(by: Node2D) -> void:
	var who: String = ""
	if by != null and is_instance_valid(by):
		if by is GiantCat:
			who = Tr.word("Большой Мур")   # отбил мячик лапой — и в ворота (ADR-022, § 9)
		elif by is ClockworkConsole:
			who = Tr.word("заводной котик")   # «пни» на ленте пульта (ADR-008, этап 7)
		else:
			who = String(by.get("nick")) if by.get("nick") != null else ""
	var line: String = Tr.pack("Гол! Удар — {who}. В этих воротах уже {n}.", {"who": who, "n": score}) if who != "" \
			else Tr.pack("Гол! В этих воротах уже {n}.", {"n": score})
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h == null or not is_instance_valid(h) or not h.has_method("tell"):
			continue
		if (h as Node2D).global_position.distance_to(global_position) <= Balance.GOAL_TELL:
			h.tell(line, C_SCORE)
			h.reactions.cheer()


func _process(delta: float) -> void:
	super(delta)
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta)
		queue_redraw()
		if _flash <= 0.0 and World.beams != null:
			World.beams.mark_dirty()   # импульс кончился: луч снова гаснет в сетке


## E: обнулить счёт этих ворот (у прокси E считает хост).
func interact(p) -> void:
	if score == 0:
		if p != null and p.has_method("tell"):
			p.tell("Счёт этих ворот и так ноль. Забей в них мячик!", Color(0.85, 0.92, 1.0))
		return
	score = 0
	queue_redraw()
	if p != null and p.has_method("tell"):
		p.tell("Счёт этих ворот обнулён.", Color(0.85, 0.92, 1.0))


func logic_hint() -> String:
	return Tr.f("Ворота · забито {n} · [E] — обнулить счёт", {"n": score})


func _on_turned() -> void:
	super()
	# Повернули — мячики в сетке отпускаем: створ теперь с другой стороны.
	_held.clear()
	_last_at.clear()


func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["score"] = score
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	score = clampi(int(d.get("score", score)), 0, Balance.GOAL_MAX)
	queue_redraw()


## Хвост: счёт и номер последнего гола.
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append(score & 0xFF)
	b.append(goal_seq & 0xFF)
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
	# Первая запись — просто счёт: вошёл в мир не в миг гола.
	if _seq_seen >= 0 and seq != _seq_seen:
		goal_seq = seq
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
	# Стойка стоит у открытого края клетки, сетка уходит от неё назад и вниз.
	var post_x: float = side * (tile * 0.5 - 2.0)
	var back_x: float = -side * (tile * 0.5 + NET_BACK - 2.0)
	# Сетка: клеточкой, наискосок от перекладины к земле.
	var rows: int = 9
	for r in rows + 1:
		var k: float = float(r) / float(rows)
		var y: float = lerpf(top_y + 2.0, floor_y - 1.0, k)
		var x_end: float = lerpf(post_x - side * 6.0, back_x, k)
		draw_line(Vector2(post_x, y), Vector2(x_end, y), C_NET, 1.0)
	var cols: int = 5
	for c in cols + 1:
		var k2: float = float(c) / float(cols)
		draw_line(Vector2(lerpf(post_x, post_x - side * 6.0, k2), top_y + 2.0), Vector2(lerpf(post_x, back_x, k2), floor_y - 1.0), C_NET, 1.0)
	# Перекладина и стойка.
	var bar_from: float = minf(post_x, post_x - side * 6.0) - 1.0
	draw_rect(Rect2(bar_from, top_y, 8.0, 2.0), C_POST)
	draw_rect(Rect2(bar_from, top_y + 2.0, 8.0, 1.0), C_POST_D)
	draw_rect(Rect2(post_x - 1.0, top_y, 2.0, float(TALL) * tile), C_POST)
	draw_rect(Rect2(post_x + (0.0 if side > 0.0 else -1.0), top_y + 2.0, 1.0, float(TALL) * tile - 2.0), C_POST_D)
	# Счёт над воротами; после гола — «ГОЛ!».
	var font: Font = ThemeDB.fallback_font
	var label: String = str(score)
	var size: int = 10
	var col: Color = C_SCORE
	if _flash > 0.0:
		label = tr("ГОЛ!")
		col = C_GOAL if int(_flash * 8.0) % 2 == 0 else C_SCORE
	var w: float = font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	draw_rect(Rect2(-w * 0.5 - 3.0, top_y - 14.0, w + 6.0, 12.0), Color(0.11, 0.14, 0.19, 0.85))
	draw_string(font, Vector2(-w * 0.5, top_y - 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)


## Значок в окнах: ворота сбоку в одну клетку — стойка, перекладина и сетка, что уходит
## от стойки назад и вниз.
func _draw_icon() -> void:
	var net: Color = Color("#9FB4C8")
	for r in 5:
		var y: float = -4.0 + float(r) * 3.0
		draw_line(Vector2(5.0, y), Vector2(-1.0 - float(r) * 1.4, y), net, 1.0)
	for c in 4:
		draw_line(Vector2(4.0 - float(c) * 2.0, -5.0), Vector2(4.0 - float(c) * 3.6, 8.0), net, 1.0)
	draw_rect(Rect2(-2.0, -7.0, 9.0, 2.0), C_POST)
	draw_rect(Rect2(5.0, -7.0, 2.0, 15.0), C_POST)
	draw_rect(Rect2(6.0, -5.0, 1.0, 13.0), C_POST_D)
