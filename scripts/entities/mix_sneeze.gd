class_name MixSneeze
extends Node2D
## «АПЧХИ!» — чих смеси, в которой есть саламандра или пингвин (ADR-029 § 27). Q у неё — обычный
## импульс и ещё чих вперёд, куда смотрит мордочка:
##  * огненный поджигает фитили зарядов и плавит лёд в воду;
##  * ледяной тушит фитили, морозит верх воды в лёд, а верх лавы — в камень.
##
## Мир меняет blow — там, где он считается (Player._empulse). Остальное — рисунок, звук, «Будь
## здоров!» жителей — едет по сети тем же событием, что кольцо импульса (NetCodec.Fx.RING_EMP), с
## аргументом FIRE_ARG или ICE_ARG (у рыка — TrexRoar.FX_ARG).

const FIRE_ARG: int = 2
const ICE_ARG: int = 3
const TIME: float = 0.8
const SHAKE: float = 0.08
const PUFFS: int = 44
const WORD: String = "АПЧХИ!"   # i18n: таблица
const C_FIRE: Array = [Color("#FFF1A8"), Color("#FFC23F"), Color("#FF8A2B"), Color("#E8452C")]
const C_ICE: Array = [Color("#FFFFFF"), Color("#DDF6FF"), Color("#9FE0FF"), Color("#6FB8F0")]
const C_EDGE: Dictionary = {PotionMix.FIRE: Color("#5A1D0E"), PotionMix.ICE: Color("#1E3A66")}

## Сколько раз чихнули на этом компьютере (сценарии).
static var count: int = 0

var left: float = TIME
var side: float = 1.0
var kind: int = PotionMix.FIRE
var _word: String = ""
## Каждая искра или снежинка: [наклон, дальность px, размер, цвет].
var _puffs: Array = []


static func arg_of(voice: int) -> int:
	return FIRE_ARG if voice == PotionMix.FIRE else ICE_ARG


## Чей чих приехал в аргументе события (0 — это не чих).
static func kind_of(arg: int) -> int:
	return {FIRE_ARG: PotionMix.FIRE, ICE_ARG: PotionMix.ICE}.get(arg, 0)


# ------------------------------------------------------------------ МИР

## Чих героя hero меняет мир перед ним. Считает хост.
static func blow(hero: Player, voice: int) -> void:
	if not Net.is_authority():
		return
	_fuses(hero, voice)
	_columns(hero, voice)


## Заряды перед мордочкой, до которых чих долетает, а не упирается в стену.
static func _fuses(hero: Player, voice: int) -> void:
	var from: Vector2 = World.cell_to_world(World.world_to_cell(hero.global_position))
	var here: Vector2i = World.world_to_cell(from)
	var reach: int = ceili(Balance.SNEEZE_R / World.TILE)
	var note: String = ""
	var color: Color = Dynamite.NOTE_LIT
	var changed: bool = false
	for dy in range(-reach, reach + 1):
		for dx in range(0, reach + 1):
			var d: Dynamite = World.machines.get(here + Vector2i(dx * hero.facing, dy)) as Dynamite
			if d == null or not is_instance_valid(d):
				continue
			var way: Vector2 = d.global_position - from
			var ahead: float = way.x * float(hero.facing)
			if way.length() > Balance.SNEEZE_R or absf(way.y) > ahead * 0.6 + float(World.TILE) \
					or World.first_solid_on_ray(from, d.global_position, false).x >= 0:
				continue
			if voice == PotionMix.FIRE and not d.lit():
				var why: String = d.ignite(WormPets.uid_of(hero))
				if why == "":
					note = d.lit_note()
					color = Dynamite.NOTE_LIT
					changed = true
				elif not changed:
					note = why
					color = Blast.NOTE_COLOR
			elif voice == PotionMix.ICE and d.lit() and d._may_snuff(hero):
				d.snuff()
				note = Tr.word("Фитиль потушен.")
				color = Dynamite.NOTE_OUT
	if note != "":
		hero.tell(note, color)


## Столбцы перед героем, от ближнего. Стена в рост героя останавливает чих, ступенька — нет.
static func _columns(hero: Player, voice: int) -> void:
	var feet: Vector2 = hero.global_position + Vector2(0.0, hero.body.y * 0.5 - 2.0)
	var at: Vector2i = World.world_to_cell(feet)
	for k in range(1, Balance.SNEEZE_CELLS + 1):
		var x: int = at.x + k * hero.facing
		if voice == PotionMix.FIRE:
			_melt(x, at.y)
		else:
			_freeze(x, at.y)
		if World.is_solid_cell(Vector2i(x, at.y)) and World.is_solid_cell(Vector2i(x, at.y - 1)):
			return


## Лёд столбца x тает: стенка — на две клетки в рост героя, пол — верхняя клетка. Воды — половина
## клетки: столько самое меньшее и замерзает (_freeze), так что её от чихов не прибавляется.
static func _melt(x: int, row: int) -> void:
	for y in range(row - 1, row + 3):
		var c: Vector2i = Vector2i(x, y)
		if not World.is_solid_cell(c):
			continue
		if World.get_tile_v(c) == IDs.T.ICE and _free(c):
			World.set_tile(x, y, IDs.T.AIR)
			World.pour_fluid(c, World.FLUID_MAX / 2)
		if y >= row:
			return


## Верх воды столбца x замерзает, верх лавы каменеет. Под твёрдым верхом чиху делать нечего.
static func _freeze(x: int, row: int) -> void:
	for y in range(row - 2, row + 4):
		var c: Vector2i = Vector2i(x, y)
		var tid: int = World.get_tile_v(c)
		if DB.tile_solid(tid):
			if y >= row - 1:
				return
			continue
		if not DB.is_liquid(tid):
			continue
		var above: int = World.get_tile(x, y - 1)
		if DB.tile_solid(above) or DB.is_liquid(above) or not _free(c) or _hero_in(c):
			return
		if tid == IDs.T.LAVA:
			World.set_tile(x, y, IDs.T.STONE)
		elif World.fluid_level(c) >= World.FLUID_MAX / 2 and not _fish_pond(c):
			World.set_fluid(c, 0)   # вода стала льдом, а не ушла вверх, как из-под блока
			World.set_tile(x, y, IDs.T.ICE)
		return


## Клетку можно трогать: не фундамент и не ярмарка, постройки в ней нет.
static func _free(c: Vector2i) -> bool:
	return World.in_bounds(c.x, c.y) and not World.is_protected(c) and not World.machines.has(c)


## Пруд, где хозяин развёл рыбу, чих не морозит — ни чужой, ни свой: рыбе нужна вода.
static func _fish_pond(c: Vector2i) -> bool:
	return Fishery.owner_of(Fishery.body_at(c)) > 0


static func _hero_in(c: Vector2i) -> bool:
	var cell: Rect2 = World.cell_rect(c)
	for h in Game.players + [Game.local_player]:
		if h != null and is_instance_valid(h) and Player.box_of(h).intersects(cell):
			return true
	return false


# ------------------------------------------------------------------ РИСУНОК

## Чих в точке at: у хоста и у клиента, где бы ни сыграл эффект.
static func sneeze(at: Vector2, voice: int) -> void:
	count += 1
	var facing: int = 1
	var hero: Player = TrexRoar.voiced(at, voice)
	if hero != null:
		hero.roar_t = TIME
		facing = hero.facing
	var me: Player = Game.local_player as Player
	if me != null and is_instance_valid(me) and me.global_position.distance_to(at) <= TrexRoar.SHAKE_DIST:
		me._shake = maxf(me._shake, SHAKE)
	Sfx.play_at("mix_sneeze", at, -3.0, 0.95 if voice == PotionMix.FIRE else 1.2)
	NpcSpell.hear_sneeze(at)
	if not PixelCanvas.can_draw():
		return
	var fx: MixSneeze = MixSneeze.new()
	fx.position = at
	fx.side = float(facing)
	fx.kind = voice
	World.add_world_node(fx)


func _ready() -> void:
	z_index = 7
	_word = Tr.s(WORD)
	var colors: Array = C_FIRE if kind == PotionMix.FIRE else C_ICE
	for i in PUFFS:
		_puffs.append([randf_range(-0.42, 0.42), randf_range(24.0, Balance.SNEEZE_R), float(randi_range(2, 5)),
				colors[randi() % colors.size()]])


func _process(delta: float) -> void:
	left -= delta
	if left <= 0.0:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var k: float = 1.0 - left / TIME
	var mouth: Vector2 = Vector2(9.0 * side, -5.0)
	var fly: float = 1.0 - pow(1.0 - k, 3.0)   # вылетает разом, потом повисает
	for p in _puffs:
		var way: Vector2 = Vector2(cos(p[0]) * side, sin(p[0])) * float(p[1]) * fly
		# Искры поднимаются, снежинки падают.
		way.y += (-14.0 if kind == PotionMix.FIRE else 16.0) * k * k
		var size: float = maxf(1.0, roundf(float(p[2]) * (1.0 - 0.6 * k)))
		var spot: Vector2 = (mouth + way).round()
		var tint: Color = Color(p[3], 1.0 - k * k)
		draw_rect(Rect2(spot, Vector2(size, size)), tint)
		if kind == PotionMix.ICE and size >= 2.0:   # хлопья — крестиком
			draw_rect(Rect2(spot + Vector2(-1.0, 0.0), Vector2(size + 2.0, 1.0)), tint)
			draw_rect(Rect2(spot + Vector2(0.0, -1.0), Vector2(1.0, size + 2.0)), tint)
	var font: Font = ThemeDB.fallback_font
	var size_px: int = roundi(lerpf(6.0, 11.0, minf(1.0, k * 6.0)))
	var alpha: float = clampf(left / 0.25, 0.0, 1.0)
	var wide: float = font.get_string_size(_word, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px).x
	var at: Vector2 = Vector2(-wide * 0.5, -26.0 - 5.0 * k).round()
	draw_string_outline(font, at, _word, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, 4, Color(C_EDGE[kind], alpha))
	draw_string(font, at, _word, HORIZONTAL_ALIGNMENT_LEFT, -1, size_px, Color((C_FIRE if kind == PotionMix.FIRE else C_ICE)[0], alpha))
