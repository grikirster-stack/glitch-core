class_name TrexRoar
extends Node2D
## «РРРЫ!» — рык смеси, в которой есть тирекс (ADR-029 § 26). Здесь то, что видно и слышно: волны из
## пасти, слово, голос, пасть нараспашку, лёгкий толчок камеры и ответ жителей. Кого рык прогнал,
## решает Player._empulse там, где считается мир.
##
## По сети рык едет тем же событием, что кольцо импульса (NetCodec.Fx.RING_EMP), с аргументом FX_ARG:
## жители у каждого игрока свои, поэтому отвечают они у каждого там, где эффект сыграл.

const FX_ARG: int = 1
## Сколько секунд пасть открыта и живёт рисунок.
const TIME: float = 0.9
## Толчок камеры героя, который рядом, — вдвое слабее удара; не дальше стольких px от рыка.
const SHAKE: float = 0.14
const SHAKE_DIST: float = 160.0
## Дальше стольких px от точки рыка рычал уже не этот герой.
const NEAR: float = 48.0
const WORD: String = "РРРЫ!"   # i18n: таблица
const C_WAVE: Color = Color("#FFD27A")
const C_WORD: Color = Color("#FFF3C4")
const C_EDGE: Color = Color("#4A2410")

## Сколько раз рычали на этом компьютере (сценарии).
static var count: int = 0

var left: float = TIME
var side: float = 1.0
var _word: String = ""


## Рык героя в точке at: у хоста и у клиента, где бы ни сыграл эффект.
static func roar(at: Vector2) -> void:
	count += 1
	var facing: int = 1
	var hero: Player = voiced(at, PotionMix.TREX)
	if hero != null:
		hero.roar_t = TIME
		facing = hero.facing
	var me: Player = Game.local_player as Player
	if me != null and is_instance_valid(me) and me.global_position.distance_to(at) <= SHAKE_DIST:
		me._shake = maxf(me._shake, SHAKE)
	voice(at, facing, -3.0, 1.0)
	NpcSpell.hear_roar(at)


## Только голос, волны и слово — так отвечает и житель-тирекс.
static func voice(at: Vector2, facing: int, volume: float, pitch: float) -> void:
	Sfx.play_at("trex_roar", at, volume, pitch)
	if not PixelCanvas.can_draw():
		return
	var fx: TrexRoar = TrexRoar.new()
	fx.position = at
	fx.side = float(facing)
	World.add_world_node(fx)


## Чей это голос voice (Player.mix_voice): ближайший к точке герой с таким.
static func voiced(at: Vector2, voice: int) -> Player:
	var best: Player = null
	var near: float = NEAR
	for h in Game.players + [Game.local_player]:
		if h == null or not is_instance_valid(h) or not (h is Player) or (h as Player).mix_voice() != voice:
			continue
		var d: float = (h as Player).global_position.distance_to(at)
		if d < near:
			near = d
			best = h
	return best


func _ready() -> void:
	z_index = 7
	_word = Tr.s(WORD)


func _process(delta: float) -> void:
	left -= delta
	if left <= 0.0:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var k: float = 1.0 - left / TIME
	var mouth: Vector2 = Vector2(9.0 * side, -8.0)
	var middle: float = 0.0 if side > 0.0 else PI
	for i in 3:
		var part: float = k * 1.5 - 0.22 * float(i)
		if part <= 0.0 or part >= 1.0:
			continue
		draw_arc(mouth, 8.0 + 50.0 * part, middle - 0.62, middle + 0.62, 14, Color(C_WAVE, 0.9 * (1.0 - part)), 2.0)
	# Слово вырастает и держится, пока звучит рык, потом гаснет.
	var font: Font = ThemeDB.fallback_font
	var size: int = roundi(lerpf(6.0, 11.0, minf(1.0, k * 5.0)))
	var alpha: float = clampf(left / 0.25, 0.0, 1.0)
	var wide: float = font.get_string_size(_word, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var at: Vector2 = Vector2(-wide * 0.5, -26.0 - 5.0 * k).round()
	draw_string_outline(font, at, _word, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, Color(C_EDGE, alpha))
	draw_string(font, at, _word, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(C_WORD, alpha))
