class_name KnockFx
extends Node2D
## Стук снизу — как он звучит и выглядит (Knock, docs/home-yard.md, «Кто стучит?»).
##
## Партитура — список ударов. Позывной снизу — «соль, соль, до!»: два коротких и длинный (в азбуке имён
## ADR-038 это МУР-МУР-ЛУ). Когда звонит котик (tap), его удары ложатся в ту же партитуру, а замолчал —
## снизу повторяют их с теми же промежутками: там кто-то слушает и учится.
##
## На удар колокольчика гирлянды Большого дерева вспыхивают разом, на удар снизу под настилом лагеря
## толкается тёплый свет и расходится кругами. Колокольчик далеко — его слышно глухо, без места.
##
## Снизу стучат всему миру: живёт котик далеко от двора — зов, на который ещё не ответили, виден и слышен
## у него самого. Свет толкается под его лапами, а в такт мигают фонари рядом (_come_to). А лампе,
## которая позвала сама, отвечают прямо под ней и в любом краю: колокольчик для этого не нужен (below).
##
## Только рисунок и звук: клеток мира, света мира и сохранения не трогает, у каждого процесса свой.
## Вспышки — не чаще одной за FLASH_GAP секунд, как бы быстро ни звонили; при «Меньше глитча» они вдвое
## слабее, а кругов нет.

enum { BELL = 1, BELOW = 2 }

## Удар: [секунда, кто (маска), длинный ли].
const CALL: Array = [[0.0, BELL | BELOW, false], [0.46, BELL | BELOW, false], [0.92, BELL | BELOW, true]]
## Котик звонит: молчит LISTEN секунд (или ударил TAPS_MAX раз) — снизу повторяют через ECHO_WAIT, а
## свой позывной, если он нужен, стучат ещё через SIGN_WAIT.
const LISTEN: float = 1.0
const TAPS_MAX: int = 8
const ECHO_WAIT: float = 0.35
const SIGN_WAIT: float = 1.3
## Сколько секунд тускнеет короткий и длинный удар и сколько после последнего ждать слов.
const FADE_SHORT: float = 0.32
const FADE_LONG: float = 1.1
const TAIL: float = 1.2
const FLASH_GAP: float = 0.42
## Свет под настилом: на столько клеток ниже лагеря; радиус пятна и самого широкого круга, px.
const UNDER: int = 5
const POOL_R: float = 104.0
const RING_R: float = 118.0
const RING_TIME: float = 0.9
const RING_DOTS: int = 28
const LAMP_R: float = 26.0
## Чему мигать в такт и на сколько клеток вокруг котика, который живёт далеко от двора: весь экран.
const LAMPS: Array[int] = [IDs.T.GARLAND, IDs.T.LIGHT_CRYSTAL]
const AROUND: Vector2i = Vector2i(34, 20)
const WARM: Color = Color(1.0, 0.82, 0.5)
const DEEP_WARM: Color = Color(1.0, 0.62, 0.5)

## Партитура, которая звучит сейчас (одна на игру).
static var live: KnockFx = null

var score: Array = []
var soft: bool = false
## Сколько ударов уже прозвучало (проверки).
var struck: int = 0
## Когда ударил котик, с от начала партитуры; пусто — звонит не он.
var taps: Array[float] = []
## Что стучат снизу после повтора (позывной при первом ответе).
var _sign: Array = []
## Сколько ещё ждём следующего удара котика; 0 — не ждём.
var _listen: float = 0.0
var _on_end: Callable = Callable()
var _t: float = 0.0
var _bell: YardBell = null
var _for_lamp: bool = false
var _lamps: Array[Vector2] = []
var _pool_at: Vector2 = Vector2.ZERO
## Вспышка гирлянд и света снизу: [сколько осталось секунд, сколько всего, когда началась].
var _lamp: Array = [0.0, 1.0, -1.0]
var _pool: Array = [0.0, 1.0, -1.0]
## Круги под землёй: возраст каждого, с.
var _rings: Array[float] = []


## Сыграть партитуру у колокольчика двора. p_soft — тихо; p_done — когда отзвучало.
static func play(p_score: Array, p_soft: bool = false, p_done: Callable = Callable()) -> KnockFx:
	if playing():
		live._finish()
	var fx: KnockFx = KnockFx.new()
	fx.score = p_score.duplicate()
	fx.soft = p_soft
	fx._on_end = p_done
	live = fx
	World.add_world_node(fx)
	return fx


## Котик ударил в колокольчик: первый удар начинает фразу, следующие ложатся в неё. Остальное — про
## всю фразу: p_sign — что стучат снизу после повтора, p_done — когда всё отзвучало.
static func tap(p_sign: Array = [], p_done: Callable = Callable()) -> void:
	if not listening():
		play([], false, p_done)._sign = p_sign
	live._tap()


static func playing() -> bool:
	return live != null and is_instance_valid(live) and not live.is_queued_for_deletion()


## Котик звонит, снизу слушают: следующий удар ляжет в ту же фразу.
static func listening() -> bool:
	return playing() and live._listen > 0.0


## Удары ещё идут — звонит сам или отвечают снизу: новый удар их перебил бы.
static func busy() -> bool:
	return playing() and not listening() and live.struck < live.score.size()


## Снизу отвечают тому, кто позвал из точки at, — лампе (Knock.lamp_called) или котику на маяке в
## конце кампании (main._knock_below): тот же позывной, но прямо под ним. Свет — на depth клеток
## ниже земли.
static func below(at: Vector2, p_done: Callable = Callable(), depth: int = UNDER) -> void:
	var answer: Array = CALL.map(func(hit: Array) -> Array: return [ECHO_WAIT + float(hit[0]), BELOW, hit[2]])
	var fx: KnockFx = play(answer, false, p_done)
	fx._for_lamp = true
	fx._pool_at = _floor_under(World.world_to_cell(at), depth)


func _ready() -> void:
	z_index = 2
	var glow: CanvasItemMaterial = CanvasItemMaterial.new()
	glow.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	glow.light_mode = CanvasItemMaterial.LIGHT_MODE_UNSHADED
	material = glow
	_bell = World.yard_bell
	_pool_at = World.cell_to_world(World.beacon_cell + Vector2i(0, UNDER))
	_lamps = lanterns(World.yard_area())
	if not soft and not score.is_empty() and _bell != null and not Sfx.in_earshot(_bell.bell_center()):
		_come_to(Game.local_player)


func _exit_tree() -> void:
	if live == self:
		live = null


## Двор далеко: стучат прямо под котиком, где бы он ни строил, — и под крышей, и на острове в небе.
func _come_to(hero) -> void:
	if Net.no_view or hero == null or not is_instance_valid(hero):
		return
	var at: Vector2i = World.world_to_cell(hero.global_position)
	_lamps = lanterns(Rect2i(at - AROUND, AROUND * 2))
	_pool_at = _floor_under(at)


## Где под землёй толкнётся свет для того, кто в клетке at: под ближней твердью, хоть он на башне.
static func _floor_under(at: Vector2i, depth: int = UNDER) -> Vector2:
	var deepest: int = at.y + AROUND.y
	while at.y < deepest and not World.is_solid_cell(at + Vector2i(0, 1)):
		at.y += 1
	return World.cell_to_world(at + Vector2i(0, depth))


## Середины фонариков в клетках area, px мира: снятый фонарик не мигает.
static func lanterns(area: Rect2i) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for y in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			if LAMPS.has(World.get_tile(x, y)):
				out.append(World.cell_to_world(Vector2i(x, y)))
	return out


## Сколько секунд длится партитура вместе с хвостом.
func length() -> float:
	return (float(score[-1][0]) if not score.is_empty() else 0.0) + TAIL


func _tap() -> void:
	if taps.size() >= TAPS_MAX:
		return
	taps.append(_t)
	score.append([_t, BELL, false])
	_listen = LISTEN


## Котик замолчал: снизу повторяют его удары, а в первый раз потом стучат ещё и по-своему.
func _answer_back() -> void:
	_listen = 0.0
	var from: float = _t + ECHO_WAIT - taps[0]
	for i in taps.size():
		score.append([from + taps[i], BELOW, i == taps.size() - 1])
	from = float(score[-1][0]) + SIGN_WAIT
	for hit in _sign:
		score.append([from + float(hit[0]), BELOW, bool(hit[2])])


func _process(delta: float) -> void:
	if _bell != World.yard_bell or not (_for_lamp or is_instance_valid(_bell)):
		queue_free()   # мир сменился: дозванивать некому
		return
	while struck < score.size() and _t >= float(score[struck][0]):
		_strike(int(score[struck][1]), bool(score[struck][2]))
		struck += 1
	_t += delta
	if _listen > 0.0:
		_listen -= delta
		if _listen <= 0.0 or taps.size() >= TAPS_MAX:
			_answer_back()
	_lamp[0] = maxf(0.0, float(_lamp[0]) - delta)
	_pool[0] = maxf(0.0, float(_pool[0]) - delta)
	for i in range(_rings.size() - 1, -1, -1):
		_rings[i] += delta
		if _rings[i] >= RING_TIME:
			_rings.remove_at(i)
	queue_redraw()
	if _listen <= 0.0 and _t >= length():
		_finish()


## Отзвучало (или перебили новым звоном): слова после звона не теряются.
func _finish() -> void:
	var done: Callable = _on_end
	_on_end = Callable()
	if live == self:
		live = null
	queue_free()
	if done.is_valid():
		done.call()


func _strike(who: int, long: bool) -> void:
	var fade: float = FADE_LONG if long else FADE_SHORT
	if (who & BELL) != 0:
		_bell.sway()
		_flash(_lamp, fade)
		_sound("knock_dong" if long else "knock_ding", _bell.bell_center(), -5.0)
	if (who & BELOW) != 0:
		_flash(_pool, fade)
		if not GlitchFx.calm:
			_rings.append(0.0)
		_sound("knock_purr" if long else "knock_deep", _pool_at, -1.0)


## Вспышка light = [осталось, всего, начало]. Чаще FLASH_GAP не мигаем: прошлая просто догорает.
func _flash(light: Array, fade: float) -> void:
	if float(light[2]) >= 0.0 and _t - float(light[2]) < FLASH_GAP:
		return
	light[0] = fade
	light[1] = fade
	light[2] = _t


## Звук с места; котик далеко — глухо и ниоткуда: дома звонит колокольчик.
func _sound(id: String, at: Vector2, db: float) -> void:
	if soft:
		db -= 7.0
	if Sfx.in_earshot(at):
		Sfx.play_at(id, at, db)
	elif not soft and (id == "knock_ding" or id == "knock_dong"):
		Sfx.play(id, db - 12.0)


func _draw() -> void:
	if not PixelCanvas.can_draw() or DB.glow_texture == null:
		return
	var k: float = 0.45 if soft or GlitchFx.calm else 1.0
	var lamp: float = _level(_lamp) * k
	if lamp > 0.01:
		for at in _lamps:
			_halo(at, LAMP_R * (0.7 + 0.3 * lamp), Color(WARM, 0.95 * lamp))
			_halo(at, LAMP_R * 0.4, Color(1.0, 1.0, 0.9, lamp))
	var pool: float = _level(_pool) * k
	if pool > 0.01:
		_halo(_pool_at, POOL_R, Color(DEEP_WARM, 0.62 * pool))
		_halo(_pool_at, POOL_R * 0.5, Color(WARM, 0.5 * pool))
	for age in _rings:
		_ring(age / RING_TIME, k)


static func _level(light: Array) -> float:
	return Motion.ease_out(float(light[0]) / maxf(float(light[1]), 0.01))


func _halo(at: Vector2, r: float, color: Color) -> void:
	draw_texture_rect(DB.glow_texture, Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), false, color)


func _ring(age: float, k: float) -> void:
	dots(self, _pool_at, lerpf(14.0, RING_R, Motion.ease_out(age)), Color(WARM, 0.55 * (1.0 - age) * k))


## Круг из квадратиков по сетке в два пикселя: линия с дробным радиусом размыла бы пиксель-арт. Рисует и
## перекличка (RollCallFx), когда снизу повторяют позывной ядра.
static func dots(canvas: CanvasItem, center: Vector2, r: float, color: Color) -> void:
	for i in RING_DOTS:
		var at: Vector2 = center + Vector2.from_angle(TAU * float(i) / float(RING_DOTS)) * r
		canvas.draw_rect(Rect2((at * 0.5).floor() * 2.0, Vector2(2.0, 2.0)), color)
