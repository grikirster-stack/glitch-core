class_name NpcSpell
extends Node2D
## Чары на жителе (ADR-029 § 25): склянка зелья превращает и кота, который живёт в этом мире, — жителя
## Мурграда (VillageCat), горожанина (CityCat), Пушка-соседа (YardNeighbour). Вторая склянка смешивает, как у героя (PotionMix):
## «Ого, я тирекспингвин!». Через Balance.NPC_SPELL_TIME секунд он снова котик.
##
## Только картинка и слова: задания, лавка и разговор по E работают как раньше, награды за это нет, в
## сохранение чары не идут. Жители у каждого игрока свои, поэтому и чары каждый считает сам там, где
## разбилась склянка: хост — по своей, клиент — по её марионетке. Половину для смеси выбирает номер
## склянки — у всех одну и ту же.
##
## Рисует его тот же герой (Player): кукла без ввода и физики, ребёнок жителя. Подписи и облачко
## житель рисует поверх неё.

## Коробка жителя вокруг его середины: в неё попадает склянка.
const BOX: Vector2 = Vector2(12.0, 22.0)
## Насколько высоко подпрыгивает житель-мячик, px, и как часто.
const HOP: float = 7.0
const HOP_RATE: float = 6.0
## Шаг жителя в глазах куклы, px/с: лапки шагают.
const STEP_VEL: float = 26.0

## Что говорит заколдованный: превратился, смешался, стал хоть наполовину тирексом, снова котик.
# i18n: таблица
const TURNED: Array = ["Ой! Я теперь {form}!", "Мяу?! Я {form}! Вот это да!", "Щекотно! Смотри, я {form}!"]
# i18n: таблица
const MIXED: Array = ["Ого! Я теперь {form}!", "Всё смешалось: я {form}!"]
# i18n: таблица
const ROARED: Array = ["РРРЫ! Ой, простите… Я {form}!", "РРРЫ! Не бойся, я {form}!"]
# i18n: таблица
const BACK: Array = ["Фух, я снова котик!", "Уже всё? А мне понравилось!"]
## Что говорит сосед, который это видел.
# i18n: таблица
const LAUGHED: Array = ["Ха-ха! Сосед — {form}!", "Ой, не могу! Глядите: {form}!"]

## Что говорит житель, когда рядом зарычал герой-тирекс (§ 26): сам тирекс — в ответ, остальные — вслух.
# i18n: таблица
const ROAR_BACK: Array = ["РРРЫ! Я тоже тирекс!", "РРРЫ! Давай рычать вместе!"]
# i18n: таблица
const ROAR_HEARD: Array = ["Ой! Тут тирекс!", "Вот это рык!", "Мама! А, это ты…"]

## Что говорят жители, когда рядом чихнул герой (§ 27).
# i18n: таблица
const BLESS: Array = ["Будь здоров!", "Ой, какой чих!", "Не простудись!"]

## Сколько раз склянка заколдовала жителя, смешала зелья и сколько раз сосед засмеялся (сценарии).
static var turns: int = 0
static var mixes: int = 0
static var laughs: int = 0
## Сколько раз житель зарычал в ответ и сколько раз сказал про рык (сценарии).
static var answers: int = 0
static var heard: int = 0
## Сколько раз жители пожелали здоровья (сценарии).
static var blessed: int = 0
## Какой исход смеси взять вместо выбранного номером склянки: −1 — как в игре (сценарии).
static var pick: int = -1

## Тело и голова (PotionMix), сколько секунд осталось.
var body_kind: int = 0
var head_kind: int = 0
var left: float = 0.0
var doll: Player = null
## Через сколько секунд засмеётся сосед; меньше нуля — уже.
var _laugh_t: float = -1.0
var _lines: int = 0
## Через сколько секунд зарычит в ответ; меньше нуля — не собирается.
var _answer_t: float = -1.0


## Коты, которых может заколдовать склянка: на улице и на виду. Хозяин, который принимает героя у
## себя дома, — нет.
static func _cats() -> Array:
	var out: Array = []
	for n in World.village_npcs + World.village_decor + [World.yard_neighbour]:
		if not is_instance_valid(n) or (n as Node).is_queued_for_deletion() or not (n as Node2D).is_visible_in_tree():
			continue
		if (n is VillageCat and not (n as VillageCat).indoors()) or n is CityCat or n is YardNeighbour:
			out.append(n)
	return out


static func _box(cat: Node2D) -> Rect2:
	return Rect2(cat.global_position - BOX * 0.5, BOX)


## Кот, в которого попала точка at (null — ни в кого).
static func cat_at(at: Vector2) -> Node2D:
	for n in _cats():
		if _box(n).has_point(at):
			return n
	return null


## Склянка номер flask_id с зельем potion разбилась в точке at: заколдован каждый кот не дальше
## Balance.PRANK_SPLASH px. Возвращает, скольких задело.
static func splash(at: Vector2, potion: int, flask_id: int) -> int:
	var kind: int = PotionMix.kind_of(potion)
	if kind == 0:
		return 0
	var hit: int = 0
	for n in _cats():
		if _box(n).grow(Balance.PRANK_SPLASH).has_point(at):
			_on(n).turn(kind, flask_id)
			hit += 1
	return hit


## Герой-тирекс зарычал в точке at. Житель-тирекс рычит в ответ, ближние котики говорят про это.
static func hear_roar(at: Vector2) -> void:
	heard += _speak(at, ROAR_HEARD, heard, true)


## Герой чихнул в точке at: ближние котики желают ему здоровья.
static func hear_sneeze(at: Vector2) -> void:
	blessed += _speak(at, BLESS, blessed, false)


## Котики рядом с точкой at говорят по фразе из lines, начиная с номера first: не больше
## Balance.ROAR_VOICES и только те, кто молчит. Возвращает, сколько сказали. Наград нет.
## answer — жители-тирексы вместо слов зарычат в ответ.
static func _speak(at: Vector2, lines: Array, first: int, answer: bool) -> int:
	var near: Array = []
	for n in _cats():
		var d: float = (n as Node2D).global_position.distance_to(at)
		if d <= Balance.ROAR_HEAR:
			near.append([d, n])
	near.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var voices: int = 0
	for pair in near:
		var cat: Node2D = pair[1]
		var s: NpcSpell = cat.get("spell")
		if answer and s != null and is_instance_valid(s) and s.doll.roars():
			s._answer_t = Balance.ROAR_ANSWER
		elif voices < Balance.ROAR_VOICES and float(cat.get("say_t")) <= 0.0:
			cat.call("say", Tr.s(String(lines[(first + voices) % lines.size()])))
			voices += 1
	return voices


## Житель-тирекс рычит в ответ герою.
func _roar_back() -> void:
	var cat: Node2D = get_parent()
	doll.roar_t = TrexRoar.TIME
	TrexRoar.voice(cat.global_position, int(cat.get("facing")), -5.0, 1.25)
	if float(cat.get("say_t")) <= 0.0:
		_say(ROAR_BACK)
	answers += 1


## Чары этого кота; не было — новые.
static func _on(cat: Node2D) -> NpcSpell:
	var was: NpcSpell = cat.get("spell")
	if was != null and is_instance_valid(was):
		return was
	var s: NpcSpell = NpcSpell.new()
	s.show_behind_parent = true   # имя, метка и облачко — поверх зверька
	cat.set("spell", s)
	cat.add_child(s)
	return s


func _ready() -> void:
	doll = Player.new()
	doll.net_role = Player.NetRole.PUPPET   # без камеры, ввода и места в списках героев
	doll.process_mode = Node.PROCESS_MODE_DISABLED
	doll.look = int(get_parent().get("look"))
	add_child(doll)
	doll.z_index = 0
	doll.on_ground = true


## Зелье kind на коте: котик превратился, превращённый смешался. То же зелье только продлевает чары.
func turn(kind: int, flask_id: int) -> void:
	var ways: Array = PotionMix.ways(body_kind, head_kind, kind)
	if body_kind == 0:
		body_kind = kind
	elif not ways.is_empty():
		var way: Array = ways[pick if pick >= 0 and pick < ways.size() else posmod(hash(flask_id), ways.size())]
		body_kind = int(way[0])
		head_kind = int(way[1])
		mixes += 1
	left = Balance.NPC_SPELL_TIME
	turns += 1
	_answer_t = -1.0
	doll._reset_forms()
	doll._set_head(head_kind)
	doll._become(body_kind, left)
	_pose()
	var trex: bool = head_kind == PotionMix.TREX or (body_kind == PotionMix.TREX and head_kind != 0)
	Sfx.play_at("cat_meow", global_position, -3.0 if trex else -8.0, 0.5 if trex else 1.7)
	_say(ROARED if trex else (MIXED if head_kind != 0 else TURNED))
	_laugh_t = Balance.NPC_SPELL_LAUGH


## Кем он стал — слово для реплики (на языке игрока).
func form_word() -> String:
	if head_kind != 0:
		return PotionMix.name_here(body_kind, head_kind)
	return Tr.shown(Tr.word(String(Player.PRANK_FORMS[PotionMix.potion_of(body_kind)])))


func _say(table: Array) -> void:
	get_parent().call("say", Tr.s(String(table[_lines % table.size()])).format({"form": form_word()}))
	_lines += 1


func _process(delta: float) -> void:
	left -= delta
	if left <= 0.0:
		_end()
		return
	if _laugh_t >= 0.0:
		_laugh_t -= delta
		if _laugh_t < 0.0:
			_neighbour_laughs()
	doll.roar_t = maxf(0.0, doll.roar_t - delta)
	if _answer_t >= 0.0:
		_answer_t -= delta
		if _answer_t < 0.0:
			_roar_back()
	_pose()


## Кукла повторяет кота: куда смотрит, идёт ли; мячик скачет на месте. Перед концом мигает сама —
## по своему сроку, как герой.
func _pose() -> void:
	var cat: Node2D = get_parent()
	doll.set_form_left(left)
	doll.facing = int(cat.get("facing"))
	doll.walk_anim = 0.0 if cat is YardNeighbour else float(cat.get("walk_anim"))   # Пушок не ходит
	doll._breath = float(cat.get("breath"))
	doll.vel = Vector2(float(doll.facing) * STEP_VEL if doll.walk_anim > 0.0 else 0.0, 0.0)
	var hop: float = roundf(absf(sin(left * HOP_RATE)) * HOP) if body_kind == PotionMix.BALL else 0.0
	doll.on_ground = hop < 1.0
	doll.position = Vector2(0.0, (BOX.y - doll.body.y) * 0.5 - hop)
	if OnScreen.sees(cat, VillageCat.REACH):
		doll.queue_redraw()


## Ближайший котик рядом, который сам не заколдован и молчит, смеётся.
func _neighbour_laughs() -> void:
	var me: Node2D = get_parent()
	var best: Node2D = null
	var near: float = Balance.NPC_LAUGH_DIST
	for n in _cats():
		if n == me or n.get("spell") != null or float(n.get("say_t")) > 0.0:
			continue
		var d: float = (n as Node2D).global_position.distance_to(me.global_position)
		if d < near:
			near = d
			best = n
	if best == null:
		return
	best.call("say", Tr.s(String(LAUGHED[laughs % LAUGHED.size()])).format({"form": form_word()}))
	Sfx.play_at("cat_meow", best.global_position, -10.0, 1.35)
	laughs += 1


## Чары прошли: дымка — и снова котик.
func _end() -> void:
	var cat: Node2D = get_parent()
	cat.set("spell", null)
	cat.queue_redraw()
	if cat.is_visible_in_tree():
		CatMob.puff(cat.global_position)
		cat.call("say", Tr.s(String(BACK[turns % BACK.size()])))
	queue_free()
