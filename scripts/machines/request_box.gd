class_name RequestBox
extends Chest
## Ящик червя (docs/worms.md): сундук, в который червь из норы рядом носит груз. Что
## носить, выбирают в окне ящика (E): под ячейками с грузом — ряд «что носить» со всеми видами
## груза (WormPets.CARGO): уголь, медная руда, камень, глина, песок, железная руда (червю
## нужен Каменный зуб), кристалл и сера (Кристальный бур). Выбрано несколько — червь носит их по
## очереди. Раньше образец был один и менялся только поворотом ящика (ПКМ, на телефоне — тап
## в режиме стройки): «надо не класть в него, а выбирать, что принести, из того, что
## доступно» (владелец, декабрь 2026). Поворот остался: он ставит один следующий образец.
## Там же, кнопками «−» и «+», — сколько держать груза (keeps): червь идёт в рейс, пока под
## этим числом есть место на целый груз, а набрал — ждёт. Без числа он носил, пока ящик не
## полон: 24 ячейки по 99, тормоза не было (разбор хозяйства, декабрь 2026). Число у каждого
## груза своё (стенд завода, находка 3, #1393): угля держать 20, камня — 60, а одно число на всё
## заставляло возить лишний камень или недовозить уголь.
## Раздатчик берёт из ящика, доска склада считает его складом. Ночью к ящику без защиты
## приходит дикий червь (WormRaids, набег): свет, стена или сытый пирогом сторож его берегут.

const C_WOOD: Color = Color("#A86E44")
const C_WOOD_D: Color = Color("#7A4A2C")
const C_WOOD_HI: Color = Color("#C89260")
const C_LABEL: Color = Color("#FFF2D8")
## Команда окна (InvOp.NEURON, как у копилки): arg — номер вида груза, выбрать или снять.
const ACT_ASK: int = 1
## Команда окна: сколько держать — arg: младший бит 1 «больше», 0 «меньше» (по лесенке
## KEEP_STEPS), выше — номер вида груза (WormPets.CARGO).
const ACT_KEEP: int = 2
## Лесенка числа «сколько держать»: 0 — без предела, пока ящик не полон. Число идёт по сети
## байтом на каждый вид груза.
const KEEP_STEPS: Array[int] = [0, 10, 20, 30, 40, 60, 80, 120, 160, 240]

## Что носить: набор видов груза, бит i — WormPets.CARGO[i]. Пустым не бывает. dir базы —
## вид из набора, за которым пойдёт следующий рейс: он же нарисован на этикетке ящика.
var asks: int = 1
## Сколько держать каждого вида груза: число на вид (WormPets.CARGO), 0 — без предела.
var keeps: PackedInt32Array = PackedInt32Array()
## Одно число на все грузы — как было до чисел по грузам (сценарии, старые файлы): запись
## ставит его всем видам, чтение — число груза следующего рейса (dir).
var keep: int:
	get:
		return keep_of(dir)
	set(value):
		_keeps_ready()
		keeps.fill(clampi(value, 0, KEEP_STEPS[KEEP_STEPS.size() - 1]))


func _init() -> void:
	super()   # слоты сундука: свой _init базовый сам не зовёт
	kind = "RequestBox"
	can_turn = true
	turn_steps = WormPets.CARGO.size()
	_keeps_ready()


func _keeps_ready() -> void:
	if keeps.size() != WormPets.CARGO.size():
		keeps.resize(WormPets.CARGO.size())
		keeps.fill(0)


## Образец: что червь понесёт в этот ящик следующим рейсом.
func wanted() -> int:
	return int(WormPets.CARGO[posmod(dir, WormPets.CARGO.size())][0])


# ------------------------------------------------------------------ ЧТО НОСИТЬ

## Выбран ли вид груза номер i.
func asked(i: int) -> bool:
	return (asks & (1 << i)) != 0


## Сколько видов груза выбрано.
func ask_count() -> int:
	var n: int = 0
	for i in WormPets.CARGO.size():
		if asked(i):
			n += 1
	return n


## Выбранные виды груза (id предметов) по очереди рейсов: с текущего (dir) по кругу.
func ask_ids() -> Array:
	var out: Array = []
	var n: int = WormPets.CARGO.size()
	for k in n:
		var i: int = posmod(dir + k, n)
		if asked(i):
			out.append(int(WormPets.CARGO[i][0]))
	return out


## Имена выбранного груза через запятую: «уголь, медная руда».
func asks_text() -> String:
	return Tr.shown(asks_word())


## То же словами для Tr.pack: названия груза переведёт тот, кому строку покажут.
func asks_word() -> String:
	var names: Array = []
	for id in ask_ids():
		names.append(Tr.word(DB.item_name(int(id)), true))
	return Tr.join(names)


## Червь пошёл за грузом id: он и есть текущий (этикетка ящика).
func set_current(id: int) -> void:
	for i in WormPets.CARGO.size():
		if int(WormPets.CARGO[i][0]) == id and i != dir:
			dir = i
			queue_redraw()
			return


## Рейс сделан: следующий по очереди из выбранных.
func advance() -> void:
	var n: int = WormPets.CARGO.size()
	for k in range(1, n + 1):
		var i: int = posmod(dir + k, n)
		if asked(i):
			if i != dir:
				dir = i
				queue_redraw()
			return


## Какого снаряжения не хватает червю из норы рядом на вид груза номер i (слой; 0 — хватает).
## Червя ещё нет — снаряжения нет тоже.
func gear_missing_for(i: int) -> int:
	var layer: int = int(WormPets.CARGO[posmod(i, WormPets.CARGO.size())][1])
	if layer <= 0:
		return 0
	var home: WormBurrow = WormPets.burrow_of(self)
	return layer if home == null or home.gear < layer else 0


## Выбрать или снять вид груза номер i (хост и одиночная). Возвращает строку для окна: что
## теперь носит червь — или почему так нельзя. Груз, на который червю не хватает снаряжения,
## не выбирается: окно говорит, что для него нужно, и червь не встаёт ждать.
func toggle_ask(i: int) -> String:
	if i < 0 or i >= WormPets.CARGO.size():
		return ""
	# Ответ — ключ или Tr.pack: груз выбирает и герой клиента (InvOp.NEURON) — переведёт он сам,
	# окно рюкзака показывает Tr.shown (ADR-013, Л3з).
	var name: String = Tr.word(DB.item_name(int(WormPets.CARGO[i][0])), true)
	if asked(i):
		if ask_count() <= 1:
			return "Что-то червь носить должен: сначала выбери другой груз, потом сними этот."   # i18n: таблица
		asks &= ~(1 << i)
		if dir == i:
			advance()
	else:
		var need: int = gear_missing_for(i)
		if need > 0:
			var home: WormBurrow = WormPets.burrow_of(self)
			var tool_name: String = WormPets.gear_word(need, true)
			if home == null:
				return Tr.pack("Груз «%s» — для червя, у которого есть %s.", [name, tool_name])
			var lines: PackedStringArray = home.gear_help_packs(need)
			return Tr.pack("Груз «%s» — для червя, у которого есть %s. %s", [name, tool_name, lines[lines.size() - 1]])
		asks |= 1 << i
	queue_redraw()
	return Tr.pack("Червь носит: %s.%s", [asks_word(), Tr.word(" По очереди, рейс за рейсом.") if ask_count() > 1 else ""])


## Сколько груза id лежит в ящике (хост; у клиента ячейки закрытого ящика устаревают).
func count_of(id: int) -> int:
	var n: int = 0
	for s in slots:
		if not s.is_empty() and s.id == id:
			n += s.count
	return n


## Сколько держать груза номер i (WormPets.CARGO): 0 — без предела.
func keep_of(i: int) -> int:
	_keeps_ready()
	return keeps[posmod(i, keeps.size())]


## «ПУСТО» для датчика вплотную: какого-то выбранного груза меньше числа «сколько держать»; чисел
## нет — ящик пуст.
func sense_low() -> bool:
	var asked_any: bool = false
	for id in ask_ids():
		var limit: int = keep_of(cargo_index(int(id)))
		if limit <= 0:
			continue
		asked_any = true
		if count_of(int(id)) < limit:
			return true
	return super() if not asked_any else false


## Номер вида груза id в WormPets.CARGO (−1 — червь такое не носит).
static func cargo_index(id: int) -> int:
	for i in WormPets.CARGO.size():
		if int(WormPets.CARGO[i][0]) == id:
			return i
	return -1


## Сколько груза id червь принесёт следующим рейсом, если целый груз — load: под числом этого
## груза есть место на весь груз — весь; груза в ящике нет вовсе, а число меньше груза — сколько
## просили; иначе 0 — груза хватает. Рейс стоит лакомства, поэтому за горсткой червь не ходит.
## coming — сколько этого груза уже несут сюда другие черви: он в счёт, как лежащий.
func load_under_keep(id: int, load: int, coming: int = 0) -> int:
	var i: int = cargo_index(id)
	var limit: int = keep_of(i) if i >= 0 else 0
	if limit <= 0:
		return load
	var lying: int = count_of(id) + coming
	if limit - lying >= load:
		return load
	return mini(load, limit) if lying == 0 else 0


## «до 20» или «без предела» — сколько держать груза номер i (−1 — груза следующего рейса); для
## подписи ряда и подсказок.
func keep_text(i: int = -1) -> String:
	var n: int = keep_of(dir if i < 0 else i)
	return tr("до %d") % n if n > 0 else tr("без предела")


## Изменить число «сколько держать» груза номер i (−1 — груза следующего рейса) по лесенке
## KEEP_STEPS (хост и одиночная): up — больше, иначе меньше. Возвращает строку для окна — ключ
## или Tr.pack (окно показывает Tr.shown).
func step_keep(up: bool, i: int = -1) -> String:
	var k: int = posmod(dir if i < 0 else i, WormPets.CARGO.size())
	var now: int = keep_of(k)
	var at: int = 0
	for s in KEEP_STEPS.size():
		if KEEP_STEPS[s] <= now:
			at = s
	if up and at >= KEEP_STEPS.size() - 1:
		return Tr.pack("Больше %d — только без предела: нажми «−» до конца.", [now])
	at = clampi(at + (1 if up else -1), 0, KEEP_STEPS.size() - 1)
	keeps[k] = KEEP_STEPS[at]
	queue_redraw()
	var cargo_word: String = Tr.word(DB.item_name(int(WormPets.CARGO[k][0])), true)
	if keeps[k] <= 0:
		return Tr.pack("Червь носит: %s — без предела, пока ящик не полон.", [cargo_word])
	return Tr.pack("Червь носит: %s — пока в ящике меньше %d. Набрал — отдыхает.", [cargo_word, keeps[k]])


## Команда окна от героя клиента (InvOps, как у копилки): выбрать или снять вид груза,
## больше или меньше держать груза (ACT_KEEP: arg — номер груза × 2 + «больше»).
func net_cmd(p, act: int, arg: int) -> String:
	# Ящик хозяина, которого нет в мире, заперт: что носить червю и сколько держать, гость не
	# меняет — иначе хозяин вернулся бы к двум неделям песка вместо угля (settings_denied).
	var denied: String = settings_pack(p)
	if denied != "":
		return denied
	if act == ACT_KEEP:
		var k: int = arg >> 1
		if k < 0 or k >= WormPets.CARGO.size():
			return ""
		return step_keep((arg & 1) != 0, k)
	return toggle_ask(arg) if act == ACT_ASK else ""


## Аргумент команды ACT_KEEP: груз номер i, больше (up) или меньше.
static func keep_arg(i: int, up: bool) -> int:
	return (i << 1) | (1 if up else 0)


## Влезет ли n штук предмета id.
func has_room(id: int, n: int) -> bool:
	var room: int = 0
	var top: int = DB.item_max_stack(id)
	for s in slots:
		if s.is_empty():
			room += top
		elif s.id == id:
			room += maxi(0, top - s.count)
		if room >= n:
			return true
	return false


## Пуст ли ящик (дикому червю в набеге нечего есть).
func is_bare() -> bool:
	for s in slots:
		if not s.is_empty():
			return false
	return true


## Положить n штук предмета id; возвращает, сколько не влезло.
func put(id: int, n: int) -> int:
	var left: int = n
	for k in CAP:
		if left <= 0:
			break
		var after: int = receive_item(id, left)
		if after == left:
			break
		left = after
	return left


## Поворот (ПКМ, на телефоне — тап в режиме стройки): один следующий образец вместо набора.
func _on_turned() -> void:
	super()
	asks = 1 << posmod(dir, WormPets.CARGO.size())
	queue_redraw()


## Нора с червём, что носит в этот ящик, и не хватает ли ему снаряжения: слой снаряжения,
## которого нет (0 — хоть один выбранный груз червю по зубам).
func missing_gear() -> int:
	var worst: int = 0
	for i in WormPets.CARGO.size():
		if not asked(i):
			continue
		var need: int = gear_missing_for(i)
		if need == 0:
			return 0
		worst = need if worst == 0 else mini(worst, need)
	return worst


## Подсказка HUD у ящика (вместо «открыть сундук»). Короткая: вместе с « · [X] — забрать»
## прежняя («открыть ящик червя · ПКМ — что носить: …») в плашку не влезала и обрывалась.
## Образец не по зубам — так и сказано, и как его сменить.
func chest_hint() -> String:
	var need: int = missing_gear()
	if need > 0:
		return tr("Нужен %s · [E] — другой груз") % Tr.lower(WormPets.gear_name(need))
	var more: int = ask_count() - 1
	# «открыть, выбрать груз · железная руда и ещё 1» в плашку уже не входило: короче.
	return tr("[E] — выбрать груз · %s%s") % [Tr.lower(Tr.s(DB.item_name(wanted()))), (tr(" и ещё %d") % more) if more > 0 else ""]


## То же для телефона: одна фраза без « · » (плашка телефона режет подсказку по нему): груз
## выбирают в окне ящика, тапом по ряду «что носить».
func touch_hint() -> String:
	var more: int = ask_count() - 1
	return tr("[E] — ящик червя: выбери груз в окне. Сейчас: %s%s") % [Tr.lower(Tr.s(DB.item_name(wanted()))),
			(tr(" и ещё %d") % more) if more > 0 else ""]


## Что сказать тому, кто сменил образец (Player после поворота): что теперь понесёт червь —
## или почему не понесёт и что с этим делать. Раньше поворот молчал: выбрал железную руду —
## и червь вставал с «?» без объяснений («почему червь требует каменный зуб после одного
## рейса и что мне с этим делать?» — плейтест, декабрь 2026). Строки — Tr.pack: сменил образец и
## герой клиента, а говорит хост.
func turned_note(_hero) -> PackedStringArray:
	var want: int = wanted()
	var name: String = Tr.word(DB.item_name(want), true)
	var home: WormBurrow = WormPets.burrow_of(self)
	var need: int = missing_gear()
	if need > 0:
		if home == null:
			return PackedStringArray([Tr.pack("Груз «%s» — для червя, у которого есть %s. Пока выбери другой груз.",
					[name, WormPets.gear_word(need, true)])])
		# Нора то же самое скажет сама, когда червь встанет ждать, — второй раз не нужно.
		home.gear_told(need)
		return home.gear_help_packs(need)
	if home == null:
		return PackedStringArray([Tr.pack("Ящик червя: %s. Червь из норы рядом будет носить этот груз сюда.", [name])])
	return PackedStringArray([Tr.pack("Ящик червя: %s. %s принесёт за рейс %d.", [name, home.worm_word(),
			home.load_of(want, false)])])


func _draw() -> void:
	# Деревянный ящик с этикеткой: на ней — образец груза.
	draw_rect(Rect2(-8.0, -6.0, 16.0, 14.0), C_WOOD_D)
	draw_rect(Rect2(-7.0, -5.0, 14.0, 12.0), C_WOOD)
	draw_rect(Rect2(-7.0, -5.0, 14.0, 1.0), C_WOOD_HI)
	draw_rect(Rect2(-7.0, 0.0, 14.0, 1.0), C_WOOD_D)
	draw_rect(Rect2(-7.0, 5.0, 14.0, 1.0), C_WOOD_D)
	draw_rect(Rect2(-5.0, -4.0, 10.0, 10.0), C_WOOD_D)
	draw_rect(Rect2(-4.0, -3.0, 8.0, 8.0), C_LABEL)
	var tex: Texture2D = DB.item_texture(wanted())
	if tex != null:
		draw_texture_rect(tex, Rect2(-4.0, -3.0, 8.0, 8.0), false)
	if ask_count() > 1:
		# Грузов несколько: «+» в углу этикетки.
		draw_rect(Rect2(3.0, 3.0, 5.0, 5.0), C_WOOD_D)
		draw_rect(Rect2(4.0, 5.0, 3.0, 1.0), C_LABEL)
		draw_rect(Rect2(5.0, 4.0, 1.0, 3.0), C_LABEL)
	if locked_to(Game.player):
		# Ящик другого игрока на выделенном сервере (хозяин в мире или нет): взять из него нельзя —
		# замок в углу.
		_draw_padlock(Vector2(-5.0, -3.0))


func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["asks"] = asks
	# Без предела ключа нет: файл прежний.
	_keeps_ready()
	for v in keeps:
		if v > 0:
			d["keeps"] = Array(keeps)
			break
	return d


## В файле до набора грузов поля нет: набор — один образец, что стоял (dir). В файле до чисел
## по грузам одно число «keep» — оно у всех видов.
func load_state(d: Dictionary) -> void:
	super(d)
	var n: int = WormPets.CARGO.size()
	asks = int(d.get("asks", 1 << posmod(dir, n))) & ((1 << n) - 1)
	if asks == 0 or not asked(posmod(dir, n)):
		asks |= 1 << posmod(dir, n)
	keep = int(d.get("keep", 0))
	var src = d.get("keeps")
	if src is Array:
		for i in mini(n, (src as Array).size()):
			keeps[i] = _on_ladder(int(src[i]))
	queue_redraw()


## Число из файла — на лесенку KEEP_STEPS: ближайшая ступенька не больше его.
static func _on_ladder(v: int) -> int:
	var out: int = 0
	for s in KEEP_STEPS:
		if s <= v:
			out = s
	return out


## Образец — в dir базы (0…4 в два бита сети не влезает): свой байт после хвоста сундука, за ним
## — байт набора грузов и по байту «сколько держать» на каждый вид груза (WormPets.CARGO).
func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	b.append(dir & 0xFF)
	b.append(asks & 0xFF)
	_keeps_ready()
	for v in keeps:
		b.append(clampi(v, 0, 255))
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	var n: int = WormPets.CARGO.size()
	if o < 0 or b.size() < o + 2 + n:
		return o
	var d: int = posmod(int(b[o]), n)
	var a: int = int(b[o + 1]) & ((1 << n) - 1)
	if a == 0:
		a = 1 << d
	_keeps_ready()
	var changed: bool = d != dir or a != asks
	for i in n:
		var v: int = int(b[o + 2 + i])
		if v != keeps[i]:
			keeps[i] = v
			changed = true
	if changed:
		dir = d
		asks = a
		queue_redraw()
	return o + 2 + n
