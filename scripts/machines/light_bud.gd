class_name LightBud
extends MachineBase
## Росток света (ADR-018 § 4, docs/light-flower.md): растёт только под лучом и берёт его цвет.
##
## Постройка, а не растение (Plant): у построек уже есть приём луча, сохранение и сеть. Игрок
## этого не видит — росток сажают на траву или землю, как семечко.
##
##   * Луч — любой сильный: горелка, коллектор, накопитель, смеситель. Цвет сообщает Beams
##     (beam_receive); тонкий луч огонька не считается.
##   * Рост — доля от 0 до 1: секунда луча прибавляет 1 / Balance.LIGHT_BUD_SECONDS по числу
##     основных цветов в луче (seconds_for). Луч погас — рост стоит и продолжится с того же
##     места; росток не вянет.
##   * Цвет цветка — тот, под которым он вырос больше (share).
##   * Раскрылся — светится и ждёт: E — лепестки его цвета, и снова бутон.
##   * Зовёт (доска хозяйства, FarmBoard): «темно» — луч погас посреди роста; «помят» — налёт
##     помял росток, и он не растёт и под лучом; «раскрылся» — пока хозяин не подошёл. Дальше
##     цветок просто светит.
## Считает хост; клиенту — хвост net_state.

const STAGE_SPROUT: int = 0   ## росток: первая треть первого роста
const STAGE_BUD: int = 1      ## бутон
const STAGE_OPEN: int = 2     ## раскрылся

## Радужный цветок (этап Ц2б): росток вырос под тремя разными цветами, каждого — не меньше
## Balance.LIGHT_BUD_RAINBOW_SHARE роста. Своего луча у него нет: это восьмой «цвет» цветка,
## следом за масками Beams (1–7).
const RAINBOW: int = 8

## Хвост сети: рост u8 · флаги u8 (биты 0–2 — луч, 3–6 — цвет цветка 0–8, 7 — лепестки уже
## срывали) · ведущий цвет u8 (биты 0–2 — цвет, 3 — хозяин видел) · метка хозяина u16.
const NET_TAIL: int = 5

# i18n: таблица
const UNDER: Array[String] = ["", "под красным лучом", "под зелёным лучом", "под жёлтым лучом", "под синим лучом",
		"под пурпурным лучом", "под голубым лучом", "под белым лучом"]
# i18n: таблица
const BLOOM: Array[String] = ["", "красный", "зелёный", "жёлтый", "синий", "пурпурный", "голубой", "белый", "радужный"]
## Ключи зова на доске хозяйства (FarmBoard.call_key): от счёта процентов они не зависят.
const WHY_OPEN: String = "раскрылся"   # i18n: нет — ключ зова
const WHY_DARK: String = "темно"   # i18n: нет — ключ зова
const WHY_DENT: String = "помят"   # i18n: нет — ключ зова

const C_STEM: Color = Color("#4E9A4A")
const C_STEM_D: Color = Color("#356E3A")
const C_LEAF: Color = Color("#7ACB3A")
const C_SOIL: Color = Color("#6A4A36")
## Бутон, который ещё не видел луча.
const C_PALE: Color = Color("#FFF3B0")

## Доля роста 0..1.
var grow: float = 0.0
## Доля роста по цвету луча (индекс — маска цвета): какой цвет ведёт, таким цветок и будет.
var share: PackedFloat32Array = PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
## Цвет раскрывшегося цветка (маска Beams). 0 — ещё не раскрылся.
var bloom: int = 0
## Цвет луча на последнем перестроении (маска Beams). 0 — темно.
var lit: int = 0
## Сколько раз с этого ростка срывали лепестки.
var harvests: int = 0
## Хозяин уже подходил к раскрывшемуся цветку: больше не зовёт.
var seen: bool = false
var owner_uid: int = -1
var owner_nick: String = ""

## Клиент: ведущий цвет с хоста (сами доли по сети не идут).
var _lead_net: int = 0
var _light: Dictionary = {}
var _t: float = 0.0
var _seen_t: float = 0.0


func _init() -> void:
	kind = "LightBud"
	z_index = 3


func _exit_tree() -> void:
	_drop_light()


func _process(delta: float) -> void:
	super(delta)
	_t += delta
	if not Net.is_authority() or raid_stopped:
		return
	if bloom != 0:
		_look_for_owner(delta)
	else:
		shine(delta)


## Цветок светится и луч играет на бутоне: рисунок живой, пока есть свет.
func has_time_animation() -> bool:
	return bloom != 0 or lit != 0


# ------------------------------------------------------------------ РОСТ

## Сколько основных цветов в луче mask: красный — 1, жёлтый — 2, белый — 3.
static func parts(mask: int) -> int:
	return (mask & 1) + ((mask >> 1) & 1) + ((mask >> 2) & 1)


## Сколько секунд луча цвета mask нужно ростку, чтобы раскрыться (0 — луча нет).
static func seconds_for(mask: int) -> float:
	var n: int = parts(mask)
	return float(Balance.LIGHT_BUD_SECONDS[n - 1]) if n > 0 else 0.0


## Во сколько раз быстрее растёт росток сейчас: первый цветок мира — подарок (docs/light-flower.md).
static func speed() -> float:
	return Balance.LIGHT_BUD_FIRST_K if Game.light_blooms <= 0 else 1.0


## Лепесток цветка цвета mask (RAINBOW — радужный).
static func petal_of(mask: int) -> int:
	if mask == RAINBOW:
		return IDs.I.PETAL_RAINBOW
	return IDs.I.PETAL_R + clampi(mask & 7, 1, 7) - 1


## Цвет цветка mask для подписей и рамок: у радужного — светлый, «всех цветов сразу».
static func tone_of(mask: int) -> Color:
	if mask >= 1 and mask <= 7:
		return Beams.COLOR[mask]
	return Color("#FFE9A8") if mask == RAINBOW else Color(0.85, 0.9, 1.0)


## Цвет радуги в миг t для лепестка номер k: радужный цветок и фонарик с его лепестком
## переливаются по кругу (Beams.RAINBOW).
static func rainbow_color(t: float, k: int = 0) -> Color:
	return Beams.COLOR[Beams.RAINBOW[posmod(int(floor(t * 1.5)) + k, Beams.RAINBOW.size())]]


## Росток прожил seconds секунд под нынешним лучом (хост; без хозяина — Away). true — раскрылся.
func shine(seconds: float) -> bool:
	if bloom != 0 or lit == 0 or seconds <= 0.0:
		return false
	var add: float = minf(seconds * speed() / seconds_for(lit), 1.0 - grow)
	grow += add
	share[lit] += add
	progress = grow
	if grow < 1.0 - 0.00001:
		return false
	_open()
	return true


## Сколько секунд нынешнего луча осталось до цветка (INF — темно или уже раскрылся).
func seconds_left() -> float:
	return INF if bloom != 0 or lit == 0 else seconds_under(lit)


## Сколько секунд до цветка ему светить лучом цвета mask — хоть сейчас и темно.
func seconds_under(mask: int) -> float:
	return (1.0 - grow) * seconds_for(mask) / speed()


## Цвет, под которым росток вырос больше (0 — луча ещё не видел). При равенстве — тот, что
## светит сейчас.
func lead() -> int:
	if not Net.is_authority():
		return _lead_net
	var best: int = 0
	var top: float = 0.0
	for mask in range(1, 8):
		var v: float = share[mask]
		if v > top + 0.00001 or (v > 0.0 and absf(v - top) <= 0.00001 and mask == lit):
			best = mask
			top = v
	return best


## Под сколькими цветами росток вырос всерьёз: каждого — не меньше LIGHT_BUD_RAINBOW_SHARE роста.
func colors_grown() -> int:
	var n: int = 0
	for mask in range(1, 8):
		if share[mask] >= Balance.LIGHT_BUD_RAINBOW_SHARE - 0.0005:
			n += 1
	return n


## Раскроется ли росток радужным: три разных цвета, каждого — не меньше четверти роста.
func rainbow_ready() -> bool:
	return colors_grown() >= Balance.LIGHT_BUD_RAINBOW_COLORS


func _open() -> void:
	grow = 1.0
	progress = 1.0
	var led: int = lead()
	bloom = RAINBOW if rainbow_ready() else (led if led != 0 else lit)
	seen = false
	_seen_t = 0.0
	anim = 1.0
	Game.light_blooms += 1
	if is_instance_valid(Game.star_echo):
		Game.star_echo.bloomed(self)
	_relight()
	if not Game.on_paper:   # без хозяина цветок раскрывается молча
		Sfx.play_at("pickup", global_position, -8.0, 1.5)
	queue_redraw()


## Раскрывшийся цветок зовёт, пока хозяин не подошёл: дальше он просто светит, как ночник.
func _look_for_owner(delta: float) -> void:
	if seen:
		return
	_seen_t -= delta
	if _seen_t > 0.0:
		return
	_seen_t = 0.5
	var heroes: Array = Game.players if not Game.players.is_empty() else [Game.local_player]
	for h in heroes:
		if h == null or not is_instance_valid(h) or not mine(h):
			continue
		var d: Vector2i = World.world_to_cell(h.global_position) - cell
		if maxi(absi(d.x), absi(d.y)) <= Balance.LIGHT_BUD_SEEN_CELLS:
			seen = true
			return


## Стадия для рисунка и подписей. После первых лепестков росток уже не росток: сразу бутон.
func stage() -> int:
	if bloom != 0:
		return STAGE_OPEN
	if harvests <= 0 and grow < 1.0 / 3.0:
		return STAGE_SPROUT
	return STAGE_BUD


## Луч погас посреди роста: росток ждёт и зовёт «темно».
func dark() -> bool:
	return bloom == 0 and lit == 0 and grow > 0.0


func percent() -> int:
	return clampi(int(floor(grow * 100.0 + 0.0001)), 0, 100)


# ------------------------------------------------------------------ ЛУЧ

## Цвет, который упёрся в росток (ИЛИ входов). 0 — луча нет. Клиент цвет не решает: его
## трассировка отстаёт от хоста, цвет придёт в net_state.
func beam_receive(mask: int) -> void:
	if not Net.is_authority():
		return
	var next: int = mask & 7
	if next == lit:
		return
	lit = next
	queue_redraw()


## Росток — конец линии: луч в нём гаснет.
func beam_pass(_in_dir: int, _color: int) -> Array:
	return []


## Росток, которому служит горелка b: на него смотрит носик или луч пришёл к нему через зеркала (null — ничья).
## Дуги ядра такую не просят (ArcGoal), и другому ростку она не помощник (Knock).
static func of(b: Burner) -> LightBud:
	var ahead: LightBud = b.aimed_at() as LightBud
	if ahead != null or World.beams == null:
		return ahead
	for at: int in World.beams.hit_sources:
		if not World.beams.hit_sources[at].has(b):
			continue
		var m = World.machines.get(Vector2i(at % World.W, at / World.W))
		if m != null and is_instance_valid(m) and m is LightBud:
			return m
	return null


# ------------------------------------------------------------------ ХОЗЯИН

func owned_by(uid: int) -> bool:
	if owner_uid < 0:
		return true
	return owner_uid == uid or (Net.is_client() and owner_uid == Chest.owner_tag(uid))


func mine(hero) -> bool:
	if owner_uid < 0:
		return true
	var uid: int = WormPets.uid_of(hero)
	# Посажен в одиночной игре (хозяин — ноль), а мир открыли по сети: он — героя этого компьютера.
	if Net.is_authority() and owner_uid == 0 and uid != 0 and WormPets.is_local(hero):
		owner_uid = uid
	return owned_by(uid)


func stamp(hero) -> void:
	owner_uid = WormPets.uid_of(hero)
	owner_nick = String(hero.get("nick")) if hero != null and hero.get("nick") != null else ""


## Росток сажают в пустую клетку над травой или землёй, и над ним нужна ещё одна пустая:
## цветок вырастает выше клетки. Почему нельзя ("" — можно).
static func soil_denial(c: Vector2i) -> String:
	var soil: int = World.get_tile(c.x, c.y + 1)
	if soil != IDs.T.GRASS and soil != IDs.T.DIRT and soil != IDs.T.MOSS:
		return "Росток света сажают на траву или землю"   # i18n: таблица
	var above: Vector2i = c + Vector2i(0, -1)
	if above.y >= 0 and (World.get_tile_v(above) != IDs.T.AIR or World.machines.has(above)):
		return "Над ростком света нужна пустая клетка: цветок вырастет выше"   # i18n: таблица
	return ""


# ------------------------------------------------------------------ E И ПОДСКАЗКИ

## E (хост и одиночная; клиенту ответит его герой у хоста): раскрывшийся — сорвать лепестки,
## иначе — что с ростком.
func interact(p) -> void:
	if not Net.is_authority() or p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	if bloom == 0:
		p.tell(status_pack(), _tone())
		return
	var id: int = petal_of(bloom)
	var n: int = Balance.LIGHT_BUD_PETALS
	var had: bool = Herbarium.has(p.inv, bloom)
	var full_before: bool = Herbarium.full(p.inv)
	var left: int = p.inv.add(id, n)
	if left > 0:
		ItemEntity.drop(id, left, p.global_position)
	p.tell(Tr.pack("Сорвано: {petal} × {n}. Цветок снова бутон: посвети — раскроется ещё раз.",
			{"petal": Tr.word(DB.item_name(id), true), "n": n}), DB.item_color(id))
	# Гербарий света (Herbarium): новый цветок — сказать счёт; седьмой — салют в честь сада.
	var news: String = Herbarium.news(p.inv, bloom, had)
	if news != "":
		p.tell(news, DB.item_color(id))
	# Нитка света (LightThreads): сколько лепестков уже есть из нужных — или что их хватает.
	var thread: String = LightThreads.harvest_note(bloom, int(p.get("threads")) if p.get("threads") != null else 0,
			p.inv.count_of(id))
	if thread != "":
		p.tell(thread, DB.item_color(id))
	if not full_before and Herbarium.full(p.inv):
		var spare: int = p.inv.add(IDs.I.FIREWORK, Herbarium.GIFT_FIREWORKS)
		if spare > 0:
			ItemEntity.drop(IDs.I.FIREWORK, spare, p.global_position)
		p.tell("Гербарий света собран: все восемь цветков выросли у тебя! Держи салют в честь сада.",
				Color(1.0, 0.9, 0.55))
	sound_here("pickup", -8.0, 1.2)
	_close()


## Лепестки сорваны: рост с начала, стебель остаётся.
func _close() -> void:
	bloom = 0
	grow = 0.0
	progress = 0.0
	share.fill(0.0)
	seen = false
	harvests += 1
	anim = 1.0
	_relight()
	queue_redraw()


func _tone() -> Color:
	return tone_of(bloom if bloom != 0 else (lit if lit != 0 else lead()))


## Что с ростком — полной строкой (E по нему) на языке игрока.
func status_line() -> String:
	return Tr.shown(status_pack())


## То же для строки герою: ключ или Tr.pack — E жмёт и герой клиента, переведёт он сам.
func status_pack() -> String:
	if raid_stopped:
		return "Росток помят после налёта. Почини камнем или хламом."   # i18n: таблица
	if lit != 0:
		var args: Dictionary = {"beam": Tr.word(UNDER[lit]), "pct": percent()}
		# Радужный цветок: сколько цветов уже в бутоне — тут, подсказке над хотбаром на это места нет.
		if rainbow_ready():
			return Tr.pack("Росток света растёт {beam}: {pct} %. В бутоне три цвета — раскроется радужным!", args)
		if colors_grown() == Balance.LIGHT_BUD_RAINBOW_COLORS - 1:
			return Tr.pack("Росток света растёт {beam}: {pct} %. В бутоне уже два цвета — третий сделает цветок радужным.", args)
		return Tr.pack("Росток света растёт {beam}: {pct} %. Луч погаснет — росток подождёт. Раскроется — позовёт.", args)
	if grow > 0.0:
		return Tr.pack("Темно: росток света ждёт луч и не вянет. Выросло %d %%.", [percent()])
	return "Росток света растёт только под лучом. Направь на него горелку или коллектор: какого цвета луч — такого будет цветок."   # i18n: таблица


## Подсказка над хотбаром (вместе с хвостом про «забрать» — не длиннее плашки).
func logic_hint() -> String:
	if bloom != 0:
		return Tr.s("[E] — сорвать лепестки: %s") % Tr.s(BLOOM[bloom])
	if raid_stopped:
		return Tr.s("Росток помят: почини камнем или хламом")
	if lit != 0:
		return Tr.f("Росток растёт {beam}: {pct} %", {"beam": Tr.s(UNDER[lit]), "pct": percent()})
	if grow > 0.0:
		return Tr.s("Росток света ждёт луч: %d %%") % percent()
	return Tr.s("Росток света ждёт луч")


## Строка доски хозяйства: {"text", "ask" — нужна лапа хозяина, "why" — ключ зова, "ok" — растёт}.
func board_row() -> Dictionary:
	if bloom != 0:
		if seen:
			return {"text": Tr.s("цветёт и светит: %s") % Tr.s(BLOOM[bloom]), "ask": false, "why": "", "ok": true}
		return {"text": Tr.s("раскрылся (%s): сорви лепестки") % Tr.s(BLOOM[bloom]), "ask": true, "why": WHY_OPEN,
				"ok": false}
	if raid_stopped:
		return {"text": Tr.s("помят налётом: почини камнем"), "ask": true, "why": WHY_DENT, "ok": false}
	if lit != 0:
		return {"text": Tr.f("растёт {beam}: {pct} %", {"beam": Tr.s(UNDER[lit]), "pct": percent()}), "ask": false,
				"why": "", "ok": true}
	if grow > 0.0:
		return {"text": Tr.s("темно: луч погас, выросло %d %%") % percent(), "ask": true, "why": WHY_DARK, "ok": false}
	return {"text": Tr.s("ждёт первого луча"), "ask": false, "why": "", "ok": false}


## Сняли росток: с раскрывшегося лепестки падают на землю. Недорощенное — не штука.
func _on_destroyed() -> void:
	if bloom != 0:
		ItemEntity.drop(petal_of(bloom), Balance.LIGHT_BUD_PETALS, global_position + Vector2(0.0, -4.0))
		bloom = 0
	_drop_light()


# ------------------------------------------------------------------ СВЕТ

func _drop_light() -> void:
	if not _light.is_empty():
		World.remove_light_source(_light)
		_light = {}


func _relight() -> void:
	_drop_light()
	if bloom != 0 and is_inside_tree() and not has_meta("icon"):
		_light = World.add_light_source(global_position, Balance.LIGHT_BUD_RADIUS * float(World.TILE),
				Balance.LIGHT_BUD_LIGHT)


# ------------------------------------------------------------------ РИСУНОК

func _draw() -> void:
	var icon: bool = has_meta("icon")
	var st: int = STAGE_BUD if icon else stage()
	var tint: int = bloom if bloom != 0 else lead()
	var col: Color = C_PALE
	if tint == RAINBOW:
		col = rainbow_color(_t)
	elif tint != 0:
		col = Beams.COLOR[tint]
	# Холмик земли: росток стоит на траве, а не висит в клетке.
	draw_rect(Rect2(-5.0, 6.0, 10.0, 2.0), C_SOIL)
	draw_rect(Rect2(-4.0, 5.0, 8.0, 1.0), C_SOIL.lightened(0.12))
	# Стебель: росток — короткий, бутон — выше, цветок — выше клетки (в значке — в клетку).
	var top: float = 1.0
	if st == STAGE_BUD:
		top = -1.0 if icon else -2.0 - roundf(4.0 * clampf(grow, 0.0, 1.0))
	elif st == STAGE_OPEN:
		top = -7.0
	draw_rect(Rect2(-1.0, top, 2.0, 5.0 - top), C_STEM)
	draw_rect(Rect2(0.0, top, 1.0, 5.0 - top), C_STEM_D)
	# Листья: у ростка — пара у земли, дальше — вторая пара повыше.
	draw_rect(Rect2(-4.0, 3.0, 3.0, 2.0), C_LEAF)
	draw_rect(Rect2(-5.0, 2.0, 2.0, 1.0), C_LEAF)
	draw_rect(Rect2(1.0, 3.0, 3.0, 2.0), C_LEAF.darkened(0.12))
	draw_rect(Rect2(3.0, 2.0, 2.0, 1.0), C_LEAF.darkened(0.12))
	if st != STAGE_SPROUT and not icon:
		draw_rect(Rect2(1.0, -1.0, 3.0, 1.0), C_LEAF)
		draw_rect(Rect2(-4.0, 0.0, 3.0, 1.0), C_LEAF.darkened(0.12))
	var head: Vector2 = Vector2(0.0, top - 4.0) if st == STAGE_OPEN else Vector2(0.0, top - 1.0)
	# Луч лёг на росток — он светится цветом луча: отклик сразу, а не через минуты. Помятый не отзывается.
	if lit != 0 and bloom == 0 and not icon and not raid_stopped:
		var pulse: float = 0.18 + 0.07 * sin(_t * 4.0)
		draw_circle(head, 8.0, Color(Beams.COLOR[lit], pulse))
	match st:
		STAGE_SPROUT:
			# Пара листьев и почка будущего бутона.
			draw_rect(Rect2(-1.0, top - 2.0, 2.0, 2.0), col)
			draw_rect(Rect2(-1.0, top - 2.0, 1.0, 1.0), col.lightened(0.4))
		STAGE_BUD:
			var big: bool = grow >= 2.0 / 3.0 or icon
			var hw: float = 3.0 if big else 2.0
			var h: float = 7.0 if big else 5.0
			draw_rect(Rect2(-hw, top - h + 1.0, hw * 2.0, h - 1.0), col.darkened(0.12))
			draw_rect(Rect2(-hw + 1.0, top - h, hw * 2.0 - 2.0, 1.0), col.darkened(0.12))
			draw_rect(Rect2(-hw + 1.0, top - h + 1.0, hw - 1.0, h - 2.0), col)
			draw_rect(Rect2(-hw + 1.0, top - h + 1.0, 1.0, h - 3.0), col.lightened(0.4))
			draw_rect(Rect2(-hw - 1.0, top - 1.0, hw * 2.0 + 2.0, 1.0), C_STEM_D)
			draw_rect(Rect2(-hw, top - 2.0, 1.0, 1.0), C_STEM_D)
			draw_rect(Rect2(hw - 1.0, top - 2.0, 1.0, 1.0), C_STEM_D)
		STAGE_OPEN:
			# Пять лепестков вокруг светлой серединки и ореол: цветок светит сам.
			var glow: float = 0.20 + 0.07 * sin(_t * 2.4)
			draw_circle(head, 13.0, Color(col, glow * 0.55))
			draw_circle(head, 9.0, Color(col, glow))
			var petals: Array = [Vector2(0.0, -5.0), Vector2(5.0, -1.0), Vector2(3.0, 4.0), Vector2(-3.0, 4.0), Vector2(-5.0, -1.0)]
			for k in petals.size():
				var o: Vector2 = petals[k]
				# У радужного каждый лепесток своего цвета, и цвета бегут по кругу.
				var pc: Color = rainbow_color(_t, k) if tint == RAINBOW else col
				draw_rect(Rect2(head.x + o.x - 2.0, head.y + o.y - 2.0, 4.0, 4.0), pc.darkened(0.1))
				draw_rect(Rect2(head.x + o.x - 2.0, head.y + o.y - 2.0, 3.0, 3.0), pc)
				draw_rect(Rect2(head.x + o.x - 2.0, head.y + o.y - 2.0, 1.0, 1.0), pc.lightened(0.45))
			draw_rect(Rect2(head.x - 2.0, head.y - 2.0, 4.0, 4.0), Color.WHITE)
			draw_rect(Rect2(head.x - 1.0, head.y - 1.0, 2.0, 2.0), C_PALE)
			if not icon and Game.star_song.color == bloom and is_instance_valid(Game.star_echo) and Game.star_echo.enabled():
				draw_rect(Rect2(head.x - 1.0, head.y - 1.0, 1, 2), C_SOIL)
				draw_rect(Rect2(head.x + 1.0, head.y - 1.0, 1, 2), C_SOIL)
				if Game.star_echo.echo_pulse > 0.0:
					draw_circle(head, 11.0, Color(col, 0.45 * Game.star_echo.echo_pulse))
	if grow > 0.0 and bloom == 0 and not icon:
		_draw_progress(9.0)


# ------------------------------------------------------------------ СОХРАНЕНИЕ

func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["grow"] = grow
	d["share"] = Array(share)
	d["bloom"] = bloom
	d["harvests"] = harvests
	d["seen"] = seen
	if owner_uid >= 0:
		d["owner_uid"] = owner_uid
	d["owner_nick"] = owner_nick
	return d


## lit не читаем: после загрузки его ставит только beam_receive.
func load_state(d: Dictionary) -> void:
	super(d)
	grow = clampf(float(d.get("grow", 0.0)), 0.0, 1.0)
	share.fill(0.0)
	var saved = d.get("share", [])
	if saved is Array:
		for mask in range(1, mini(8, (saved as Array).size())):
			share[mask] = clampf(float(saved[mask]), 0.0, 1.0)
	bloom = clampi(int(d.get("bloom", 0)), 0, RAINBOW)
	harvests = maxi(0, int(d.get("harvests", 0)))
	seen = bool(d.get("seen", false))
	owner_uid = int(d.get("owner_uid", -1))
	owner_nick = String(d.get("owner_nick", "")).substr(0, 24)
	lit = 0
	progress = grow
	_relight()
	queue_redraw()


# ------------------------------------------------------------------ СЕТЬ (ADR-002)

func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_TAIL)
	b[o] = net_u8(grow)
	b[o + 1] = (lit & 7) | ((bloom & 15) << 3) | (0x80 if harvests > 0 else 0)
	b[o + 2] = (lead() & 7) | (0x08 if seen else 0)
	b.encode_u16(o + 3, 0xFFFF if owner_uid < 0 else Chest.owner_tag(owner_uid))
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	var was_bloom: int = bloom
	grow = float(b[o]) / 255.0
	var flags: int = int(b[o + 1])
	lit = flags & 7
	bloom = mini((flags >> 3) & 15, RAINBOW)
	seen = (int(b[o + 2]) & 0x08) != 0
	harvests = maxi(harvests, 1) if (flags & 0x80) != 0 else 0
	_lead_net = int(b[o + 2]) & 7
	var u: int = b.decode_u16(o + 3)
	owner_uid = -1 if u == 0xFFFF else u
	if bloom != was_bloom:
		_relight()
		if was_bloom == 0 and grow >= 1.0:
			Game.light_blooms = maxi(1, Game.light_blooms)   # первый цветок мира уже был: срок роста — обычный
			if is_instance_valid(Game.star_echo):
				Game.star_echo.bloomed(self)   # знакомый цвет раскрылся — поёт и у гостя
	queue_redraw()
	return o + NET_TAIL
