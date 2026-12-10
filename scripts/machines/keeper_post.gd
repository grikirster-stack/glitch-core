class_name KeeperPost
extends MachineBase
## Пост хранителя мира (docs/adr/0009-living-universe.md, этап К1 «лапы»). Табличка с лапкой
## у сундука хранителя; у неё живёт котик-хранитель — её и рисует сама постройка, как рабочее
## место рисует работника. Моба нет, клиенту — хвост net_state.
##
## Для игроков он не «хранитель», а сосед: такой же котик с ником над головой, который живёт
## в этом мире. Так его и показывает игра — в подсказках, на табличке, в чате (ADR-009 § 5).
##
## Что делает хранитель (считает хост):
##   * раз в SCAN_EVERY секунд сверяет мир с эталоном (KeeperRules): постройки файла мира и
##     области устава, которые он держит;
##   * нашёл поломку — берёт из своего сундука нужные блоки (до carry штук), идёт к ней по
##     дороге (WorkerPath, как работник) и чинит по блоку за 1 / pace секунд всё, до чего
##     достаёт с места (REACH клеток): ставит недостающее, чужое снимает и уносит;
##   * вернулся — складывает находки и лишнее в сундук и идёт дальше;
##   * блоков нет — ждёт подвоза (supply блоков в минуту появляется в сундуке само) или
##     помощи: игрок может положить блоки в сундук;
##   * здоровается с героем, которого увидел, и говорит, что делает, — фразами устава:
##     облачком над собой, а изредка и строкой чата, как игрок (CHAT_GAP и соседние числа
##     не дают ему частить);
##   * слышит готовые фразы чата и отвечает на них, как ответил бы игрок: на «Привет!» —
##     приветствием, на «Спасибо!» — «Мяу!» (REPLIES). Свой текст игроков он не читает;
##   * вышивает себе нашивку на грудке — как игрок в ателье (Atelier): ниток у него столько,
##     сколько заработал (PATCH_WORK, PATCH_DAY), шьёт по клетке, готовый рисунок носит
##     PATCH_WEAR смен и берётся за следующий из устава (keeper.patches).
##
## Чего не делает: не трогает клетки вне эталона и постройки игроков; не ставит блок в
## клетку, где стоит герой; не дерётся и урона не получает. Постройку нельзя забрать.

enum St { HOME, GO, FIX, BACK, WAIT }

## Хвост net_state после базы: состояние u8 · цель ходки dx, dy s16 · что несёт (тайл) u8 ·
## случай фразы u8 · номер фразы u8 · счётчик фраз u8 · к кому обращается (слот игрока, NO_SLOT —
## ни к кому) u8 · номер нашивки u8 · сколько её клеток вышито u8 · за сколько построек
## библиотеки он уже взялся u8. Доля пути — в progress базы.
const NET_TAIL: int = 13
const NO_SLOT: int = NetCodec.TEAM_NO_SLOT
## Случай «готовая фраза чата» (в say_case и в кадре CHAT.NPC): номер фразы — ChatRules.PHRASES.
const CASE_READY: int = 100
## Где хранитель стоит у поста: ноги, px от середины клетки.
const HOME: Vector2 = Vector2(-11.0, 8.0)
## Сверка мира с эталоном, с.
const SCAN_EVERY: float = 2.0
## С места чинит клетки не дальше стольких клеток от цели ходки.
const REACH: int = 4
## Поломок в одной сверке разбирает не больше стольких (остальные — в следующую).
const SCAN_MAX: int = 96
## Здоровается облачком с героем ближе стольких px от таблички и не чаще раза в столько секунд.
const HELLO_DIST: float = 72.0
const HELLO_EVERY: float = 45.0
## «Видит» героя ближе стольких px от себя (не от таблички): с ним здоровается в чате и при нём
## говорит в чат, чем занят.
const SEE_DIST: float = 240.0
## Чат (docs/chat.md): сказанное облачком изредка идёт и строкой чата, как у игрока. Чтобы он
## не частил: любая его строка — не чаще раза в CHAT_GAP секунд; с одним и тем же игроком
## здоровается в чате раз в CHAT_HELLO_AGAIN; о деле — раз в CHAT_CASE_GAP на случай и только
## когда кого-то видит. Случая нет в таблице («готово») — только облачко.
const CHAT_GAP: float = 45.0
const CHAT_HELLO_AGAIN: float = 600.0
const CHAT_CASE_GAP: Dictionary = {"fix": 240.0, "tidy": 360.0, "wait": 300.0, "patch": 600.0, "new": 60.0, "fuel": 600.0}
## Помнит стольких, с кем здоровался.
const CHAT_MEMORY: int = 64
## Слышит готовые фразы чата от героев не дальше стольких px и отвечает, как ответил бы игрок:
## что сказали → чем ответить (готовая фраза; "" — приветствием из устава, по имени).
const HEAR_DIST: float = 480.0
const REPLIES: Dictionary = {"Привет!": "", "Пока!": "Пока!", "Спасибо!": "Мяу!", "Где ты?": "Я тут!",
		"Давай строить!": "Да", "Молодец!": "Спасибо!", "Мяу!": "Мяу!"}
## Отвечает не сразу — через столько секунд, как тот, кто набирает ответ, — и не чаще раза в REPLY_GAP.
const REPLY_DELAY: float = 1.4
const REPLY_GAP: float = 8.0
## Нашивка: нитка — за столько починенных или убранных блоков и PATCH_DAY ниток за каждую
## прожитую миром смену; первые Atelier.GIFT — в подарок, как игроку.
const PATCH_WORK: int = 4
const PATCH_DAY: int = 2
## Вышивает по клетке раз в столько секунд, пока стоит у таблички.
const PATCH_STITCH: float = 12.0
## Готовый рисунок носит столько смен, потом распарывает и берётся за следующий.
const PATCH_WEAR: int = 2
## Что у него в лапах, когда он несёт машину (плитку, пульт): цвет этого тайла.
const MACHINE_LOOK: int = IDs.T.STEEL
## Ник над головой — на этой высоте над макушкой, облачко — над ником (как у героя в чате).
const NICK_LIFT: float = 9.0
const SAY_LIFT: float = 22.0
## О нехватке блоков напоминает не чаще, с.
const WAIT_SAY_EVERY: float = 30.0
const SAY_TIME: float = 5.0
const SAY_COLS: int = 26
## Клетку, занятую героем, обходит столько раз, потом оставляет до следующей ходки.
const SKIP_TRIES: int = 3
const C_POST: Color = Color("#8E623E")
const C_POST_D: Color = Color("#5E3F27")
const C_BOARD: Color = Color("#E9D7A8")
const C_PAW: Color = Color("#8E623E")

var state: int = St.HOME
## Цель ходки: смещение от поста, клетки.
var trip_cells: Vector2i = Vector2i.ZERO
## Что несёт в лапах: тайл блока (AIR — ничего).
var carry_tile: int = IDs.T.AIR
## Сколько клеток починил, сколько чужих блоков убрал и сколько ходок сделал — за всю
## жизнь мира (из этого складывается строка хроники).
var fixed: int = 0
var tidied: int = 0
var trips: int = 0
## Сколько раз подкинул уголь в огоньки своих построек.
var fed: int = 0
## Снимки областей устава: какими хранитель их застал (по порядку keeper.areas).
var area_shots: Array = []
## Снимок площадки порта (port_rect): пусто — ещё не снят или порта нет.
var port_shot: PackedByteArray = PackedByteArray()
## Последняя фраза: случай (номер в WorldPack.KEEPER_CASES), номер фразы, счётчик фраз.
var say_case: int = 0
var say_i: int = 0
var say_n: int = 0
var say_text: String = ""
var say_t: float = 0.0
## К кому он обращается этой фразой: слот игрока (клиенту — в хвосте) и его ник — на место
## «{nick}» во фразе.
var say_to: int = NO_SLOT
var say_nick: String = ""
## Сколько строк он написал в чат (замер сценариев).
var chat_lines: int = 0
## Нашивка на грудке: какой рисунок устава он сейчас вышивает, сколько его клеток вышито и в
## какую смену он закончен (0 — ещё шьёт).
var patch_no: int = 0
var patch_done: int = 0
var patch_day: int = 0
## Библиотека «на вырост» (keeper.library): за сколько её построек он уже взялся, в какую смену
## закончил последнюю (0 — ещё не начинал считать) и строит ли сейчас.
var lib_n: int = 0
var lib_day: int = 0
var lib_busy: bool = false

var _t: float = 0.0
var _timer: float = 0.0
var _trip: float = 1.0
var _fix_t: float = 0.0
var _scan_t: float = 1.0
var _supply_acc: float = 0.0
var _hello_t: float = 3.0
var _wait_say_t: float = 0.0
## Хост: свои часы (секунды работы) и до какой их отметки молчит в чате — вообще, по случаям
## и с кем уже здоровался (ник → отметка).
var _clock: float = 0.0
var _chat_until: float = 3.0
var _case_until: Dictionary = {}
var _greeted: Dictionary = {}
## Хост: кому и чем он собирается ответить в чате (готовая фраза; "" — приветствие), через
## сколько секунд, и до какой отметки своих часов больше не отвечает.
var _reply_to: Node2D = null
var _reply_text: String = ""
var _reply_t: float = 0.0
var _reply_until: float = 0.0
## Нашивка: до следующего стежка, с; полоски для рисования и для чего они посчитаны.
var _stitch_t: float = PATCH_STITCH
var _patch_runs: Array = []
var _patch_key: int = -1
## Хост: эталон «клетка → тайл» и собран ли он.
var _bp: Dictionary = {}
var _bp_ready: bool = false
## Хост: что в сумке (предмет → штук), находки и клетки этой ходки по порядку.
var _bag: Dictionary = {}
var _finds: Dictionary = {}
var _todo: Array = []
var _skips: Dictionary = {}
## Хост: какого предмета не хватило в последней сверке (подвоз везёт его).
var _short_item: int = IDs.I.NONE
var _say_lines: PackedStringArray = PackedStringArray()
## Дорога ходки (WorkerPath) в px от середины поста и для какой цели она считана.
var _path: PackedVector2Array = PackedVector2Array()
var _path_len: float = 0.0
var _path_for: Vector2i = Vector2i(9999, 9999)
var _face: int = 1


func _init() -> void:
	kind = "KeeperPost"
	z_index = 3
	permanent = true


func has_time_animation() -> bool:
	return true


## Устав хранителя этого мира ({} — мир без устава: пост стоит, котика нет).
func rules() -> Dictionary:
	return WorldPack.keeper()


func keeper_name() -> String:
	return String(rules().get("name", "Котик"))


## Сундук хранителя: стоит вплотную к посту.
func chest() -> Chest:
	return Workplace.chest_near(cell)


func pickup_denied() -> String:
	if rules().is_empty():
		return "Эту табличку не забрать"
	return "Это табличка: тут живёт %s" % keeper_name()


func pickup_denied_for(_hero) -> String:
	return pickup_denied()


## Хранителя и его пост тени и налёты не берут.
func take_damage(_amount: float) -> void:
	pass


# ------------------------------------------------------------------ ХОСТ: ЦИКЛ

func _process(delta: float) -> void:
	super(delta)
	_t += delta
	if say_t > 0.0:
		say_t = maxf(0.0, say_t - delta)
	if not Net.is_authority() or rules().is_empty():
		return
	_clock += delta
	_hello_t -= delta
	_wait_say_t -= delta
	_tick_supply(delta)
	_tick_reply(delta)
	match state:
		St.HOME, St.WAIT:
			_greet()
			_tick_patch(delta)
			_scan_t -= delta
			if _scan_t <= 0.0:
				_scan_t = SCAN_EVERY
				_plan()
		St.GO:
			_timer -= delta
			progress = clampf(1.0 - _timer / maxf(0.1, _trip), 0.0, 1.0)
			if _timer <= 0.0:
				progress = 1.0
				state = St.FIX
				_fix_t = _step()
		St.FIX:
			_fix_t -= delta
			if _fix_t <= 0.0:
				_fix_t = _step()
				if not _fix_one():
					state = St.BACK
					_timer = _trip
					carry_tile = IDs.T.AIR
		St.BACK:
			_timer -= delta
			progress = clampf(_timer / maxf(0.1, _trip), 0.0, 1.0)
			if _timer <= 0.0:
				_come_home()


## Секунд на один блок.
func _step() -> float:
	return 1.0 / maxf(0.25, float(rules().get("pace", 1.0)))


## Эталон: постройки файла и области устава. Областям без снимка снимок делается сейчас —
## какими хранитель их застал, такими и держит.
func blueprint() -> Dictionary:
	if _bp_ready:
		return _bp
	_bp_ready = true
	var k: Dictionary = rules()
	_bp = KeeperRules.structures_blueprint(k, lib_n)
	var areas: Array = k.get("areas", [])
	if area_shots.size() != areas.size():
		area_shots.clear()
	for i in areas.size():
		var r: Array = areas[i]["rect"]
		var rect: Rect2i = Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3])).intersection(Rect2i(0, 0, World.W, World.H))
		if i >= area_shots.size():
			area_shots.append(KeeperRules.area_shot(rect))
		KeeperRules.add_area(_bp, rect, area_shots[i])
	# Порт котолётов (keeper.port): пол под котолётом, место его корпуса и небо над носом —
	# такими, какими хранитель их застал. Засыпанную площадку он расчистит, подкопанную — вернёт.
	if World.port_cell.x >= 0:
		var pr: Rect2i = port_rect()
		if port_shot.size() != pr.get_area():
			port_shot = KeeperRules.area_shot(pr)
		KeeperRules.add_area(_bp, pr, port_shot)
	# Свои клетки — пост и сундук — он не «чинит».
	_bp.erase(cell)
	var box: Chest = chest()
	if box != null:
		_bp.erase(box.cell)
	return _bp


## Клетки порта, которые держит хранитель: три колонки под котолётом — от неба над носом
## (Voyage.SKY_NEED) до пола площадки.
static func port_rect() -> Rect2i:
	var c: Vector2i = World.port_cell
	var top: int = maxi(0, c.y - Rocket.H_TILES - Voyage.SKY_NEED + 1)
	return Rect2i(c.x - 1, top, 3, c.y + 2 - top).intersection(Rect2i(0, 0, World.W, World.H))


## Сверка и план ходки: ближняя поломка, которую есть чем чинить, и соседние с ней.
func _plan() -> void:
	var faults: Array = KeeperRules.faults(blueprint(), cell, SCAN_MAX)
	_short_item = IDs.I.NONE
	if faults.is_empty():
		if state == St.WAIT:
			_say("done")
		state = St.HOME
		trip_cells = Vector2i.ZERO
		progress = 0.0
		_library_step()
		return
	var box: Chest = chest()
	var have: Dictionary = stock_of(box)
	var limit: int = clampi(int(rules().get("carry", 8)), 1, 24)
	var target: Vector2i = Vector2i(-9999, -9999)
	var picked: Array = []
	var take: Dictionary = {}
	# О чём он скажет, уходя: чинит (блок или машина), подкидывает уголь или только убирает.
	var mends: bool = false
	var fuels: bool = false
	for f in faults:
		var c: Vector2i = f["cell"]
		if picked.size() >= limit:
			break
		if target.x > -9999 and (absi(c.x - target.x) > REACH or absi(c.y - target.y) > REACH):
			continue
		var need: Dictionary = KeeperRules.needs(f)
		var item: int = int(need["item"])
		if item != IDs.I.NONE:
			if int(have.get(item, 0)) <= 0:
				if _short_item == IDs.I.NONE:
					_short_item = item
				continue
			have[item] = int(have[item]) - 1
			take[item] = int(take.get(item, 0)) + 1
		if String(f.get("fix", "")) == "fuel":
			fuels = true
		elif int(f["want"]) != IDs.T.AIR or f.has("mach"):
			mends = true
		if target.x <= -9999:
			target = c
			carry_tile = MACHINE_LOOK if f.has("mach") else int(f["want"])
		picked.append(c)
	if picked.is_empty():
		# Чинить есть что, а нечем: ждёт подвоза и говорит об этом.
		state = St.WAIT
		trip_cells = Vector2i.ZERO
		progress = 0.0
		if _wait_say_t <= 0.0:
			_wait_say_t = WAIT_SAY_EVERY
			_say("wait")
		return
	for item in take:
		_take_from(box, int(item), int(take[item]))
		_bag[int(item)] = int(_bag.get(int(item), 0)) + int(take[item])
	_todo = picked
	_skips.clear()
	trip_cells = target - cell
	_path_for = Vector2i(9999, 9999)
	_trip = maxf(0.5, float(maxi(1, path_cells())) * Balance.WORKER_STEP)
	if path_cells() == 0:
		# Дороги нет: идёт напрямик «дымовым шагом», как работник.
		_trip = maxf(0.5, Vector2(trip_cells).length() * Balance.WORKER_STEP)
	_timer = _trip
	progress = 0.0
	state = St.GO
	trips += 1
	_say("fix" if mends else ("fuel" if fuels else "tidy"))


## Починить одну клетку ходки. false — на этом месте дел больше нет.
func _fix_one() -> bool:
	while not _todo.is_empty():
		var c: Vector2i = _todo.pop_front()
		var bp: Dictionary = blueprint()
		if not bp.has(c):
			continue
		var f: Dictionary = KeeperRules.fault_at(c, bp[c])
		if f.is_empty():
			continue   # уже в порядке: кто-то починил раньше
		if f.has("mach"):
			if not _fix_machine(c, f):
				continue   # машины в сумке нет — в следующую ходку
			return not _todo.is_empty()
		var want: int = int(f["want"])
		var need: Dictionary = KeeperRules.needs(f)
		var item: int = int(need["item"])
		if item != IDs.I.NONE and int(_bag.get(item, 0)) <= 0:
			continue   # блок кончился в сумке — в следующую ходку
		if want != IDs.T.AIR and DB.tile_solid(want) and _someone_in(c):
			# В клетке кто-то стоит: блок на голову не ставит. Подождёт и обойдёт.
			var tries: int = int(_skips.get(c, 0)) + 1
			_skips[c] = tries
			if tries <= SKIP_TRIES:
				_todo.append(c)
				return true
			continue
		if want != IDs.T.AIR and not World.tile_place_ok(c, want):
			continue
		if int(f["have"]) != IDs.T.AIR:
			var find: int = int(need["find"])
			if find != IDs.I.NONE:
				_finds[find] = int(_finds.get(find, 0)) + 1
			tidied += 1
		World.set_tile(c.x, c.y, want)
		if item != IDs.I.NONE:
			_bag[item] = int(_bag[item]) - 1
		if want != IDs.T.AIR:
			fixed += 1
		carry_tile = want
		# Крошка и стук — тем, кто рядом: стройка идёт на глазах.
		var at: Vector2 = World.cell_to_world(c)
		var shown: int = want if want != IDs.T.AIR else int(f["have"])
		NetPlayers.play_fx(NetCodec.Fx.CHIP_TILE, at, shown)
		Sfx.play_at("place", at, -12.0, 1.1)
		if Net.is_host():
			NetPlayers.send_fx(NetCodec.Fx.CHIP_TILE, at, shown)
			NetPlayers.send_sound(at, "place", -12.0, 1.1)
		return not _todo.is_empty()
	return false


## Клетка машины его постройки: поставить машину из сумки (чужой блок на её месте снять и
## унести), настроить ту, что стоит, как в файле мира — повернуть, вернуть ленту пульта,
## отвести заводного котика к пульту — или подкинуть уголь в огонёк. false — нечем.
func _fix_machine(c: Vector2i, f: Dictionary) -> bool:
	var spec: Dictionary = f["mach"]
	var how: String = String(f.get("fix", ""))
	if how == "fuel":
		var ember = World.machines.get(c)
		if not (ember is Ember) or int(_bag.get(IDs.I.COAL, 0)) <= 0 or (ember as Ember).add_coal(1) <= 0:
			return false
		_bag[IDs.I.COAL] = int(_bag[IDs.I.COAL]) - 1
		fed += 1
		carry_tile = IDs.T.COAL_ORE
		var ember_at: Vector2 = World.cell_to_world(c)
		Sfx.play_at("craft", ember_at, -12.0)
		if Net.is_host():
			NetPlayers.send_sound(ember_at, "craft", -12.0, 1.0)
		return true
	if how == "set":
		var m = World.machines.get(c)
		if m == null or not is_instance_valid(m):
			return false
		World.pack_machine_apply(m, spec)
	else:
		var item: int = int(spec["item"])
		if int(_bag.get(item, 0)) <= 0:
			return false
		if int(f["have"]) != IDs.T.AIR:
			var find: int = int(KeeperRules.needs(f)["find"])
			if find != IDs.I.NONE:
				_finds[find] = int(_finds.get(find, 0)) + 1
			tidied += 1
			World.set_tile(c.x, c.y, IDs.T.AIR)
		if not World.pack_machine_put(c, spec, true):
			return false
		_bag[item] = int(_bag[item]) - 1
	fixed += 1
	carry_tile = MACHINE_LOOK
	var at: Vector2 = World.cell_to_world(c)
	NetPlayers.play_fx(NetCodec.Fx.CHIP_TILE, at, MACHINE_LOOK)
	Sfx.play_at("place", at, -12.0, 1.1)
	if Net.is_host():
		NetPlayers.send_fx(NetCodec.Fx.CHIP_TILE, at, MACHINE_LOOK)
		NetPlayers.send_sound(at, "place", -12.0, 1.1)
	return true


# ------------------------------------------------------------------ БИБЛИОТЕКА «НА ВЫРОСТ»

## Что он сейчас строит или построил последним из библиотеки устава ("" — ещё ничего).
func thing_name() -> String:
	var lib: Array = rules().get("library", [])
	return String(lib[lib_n - 1]) if lib_n >= 1 and lib_n <= lib.size() else ""


## Всё в порядке, а со дня, когда он закончил прошлую постройку, прошло library_days смен —
## берётся за следующую из библиотеки устава: её рисунок встаёт в эталон, дальше он строит её
## так же, как чинит, — по блоку из сундука. true — взялся за новую.
func _library_step() -> bool:
	var lib: Array = rules().get("library", [])
	if lib_busy:
		# Стройка закончена: поломок нет. Отсюда считаем смены до следующей.
		lib_busy = false
		lib_day = Game.day_number
		return false
	if lib_n >= lib.size():
		return false
	if lib_day <= 0:
		lib_day = Game.day_number   # первый день хранителя в этом мире
		return false
	if Game.day_number < lib_day + int(rules().get("library_days", 3)):
		return false
	lib_n += 1
	lib_busy = true
	_bp_ready = false
	_scan_t = 0.5
	_say("new")
	return true


## Вернулся: находки и лишнее — в сундук (не влезло — на землю у поста), сразу новая сверка.
func _come_home() -> void:
	var box: Chest = chest()
	for src in [_finds, _bag]:
		for item in (src as Dictionary):
			var n: int = int(src[item])
			if n <= 0:
				continue
			var left: int = Inventory.stack_into(box.slots, int(item), n) if box != null else n
			if box != null and left != n:
				box.queue_redraw()
			if left > 0:
				ItemEntity.drop(int(item), left, global_position + Vector2(0.0, -4.0))
	_finds.clear()
	_bag.clear()
	_todo.clear()
	trip_cells = Vector2i.ZERO
	carry_tile = IDs.T.AIR
	progress = 0.0
	state = St.HOME
	_scan_t = 0.4
	if KeeperRules.faults(blueprint(), cell, 1).is_empty():
		_say("done")


## Подвоз: когда чинить нечем, в сундуке сами появляются недостающие блоки — supply в минуту.
func _tick_supply(delta: float) -> void:
	var per_min: float = float(rules().get("supply", 6.0))
	if per_min <= 0.0 or _short_item == IDs.I.NONE:
		_supply_acc = 0.0
		return
	_supply_acc += per_min / 60.0 * delta
	if _supply_acc < 1.0:
		return
	var box: Chest = chest()
	if box == null:
		return
	var n: int = int(_supply_acc)
	_supply_acc -= float(n)
	if Inventory.stack_into(box.slots, _short_item, n) != n:
		box.queue_redraw()


## Здоровается с героем, которого видит. С тем, с кем ещё не здоровался (или давно), — по имени:
## облачком и строкой в чат. Тому, кто подошёл к табличке вплотную, — только облачком и не чаще
## HELLO_EVERY: одно и то же в чат он по сто раз не пишет.
func _greet() -> void:
	if say_t > 0.0:
		return
	if _clock >= _chat_until:
		var here: Vector2 = keeper_world_pos()
		for h in Game.players:
			if not _alive(h) or (h as Node2D).global_position.distance_to(here) > SEE_DIST:
				continue
			var key: String = _nick_of(h)
			if _clock < float(_greeted.get(key, -1.0)):
				continue
			_remember(key)
			_hello_t = HELLO_EVERY
			_say("hello", h)
			return
	if _hello_t > 0.0:
		return
	for h in Game.players:
		if _alive(h) and (h as Node2D).global_position.distance_to(global_position) <= HELLO_DIST:
			_hello_t = HELLO_EVERY
			_say("hello", h, false)
			return


## Живой герой, а не невидимый герой выделенного сервера.
static func _alive(h) -> bool:
	return h != null and is_instance_valid(h) and not bool(h.get("dead")) and not bool(h.get("server_ghost"))


## Кого он сейчас видит: ближний живой герой не дальше SEE_DIST от него самого (null — никого).
func _seen() -> Node2D:
	var here: Vector2 = keeper_world_pos()
	var best: Node2D = null
	var best_d: float = SEE_DIST
	for h in Game.players:
		if not _alive(h):
			continue
		var d: float = (h as Node2D).global_position.distance_to(here)
		if d <= best_d:
			best_d = d
			best = h
	return best


## Ник героя: в одиночной игре у героя ника нет — берётся из профиля.
static func _nick_of(h) -> String:
	if h == null or not is_instance_valid(h):
		return ""
	var nick: String = String(h.get("nick"))
	if nick == "" and h == Game.local_player:
		nick = String(Net.local_profile.get("nick", ""))
	return nick


## Слот героя в сетевой игре (NO_SLOT — одиночная или героя нет): по нему клиент узнаёт ник.
static func _slot_of(h) -> int:
	if h == null or not is_instance_valid(h) or not Net.is_online():
		return NO_SLOT
	return int(Net.peers.get(int(h.get("peer_id")), {}).get("slot", NO_SLOT))


## Запомнить, что с этим игроком поздоровался: снова — через CHAT_HELLO_AGAIN секунд.
func _remember(key: String) -> void:
	if _greeted.size() >= CHAT_MEMORY:
		var oldest: String = ""
		for k in _greeted.keys():
			if _clock >= float(_greeted[k]):
				_greeted.erase(k)
			elif oldest == "" or float(_greeted[k]) < float(_greeted[oldest]):
				oldest = k
		if _greeted.size() >= CHAT_MEMORY:
			_greeted.erase(oldest)
	_greeted[key] = _clock + CHAT_HELLO_AGAIN


## Стоит ли кто-то из героев в клетке c.
func _someone_in(c: Vector2i) -> bool:
	var box: Rect2 = Rect2(Vector2(c) * float(World.TILE), Vector2(World.TILE, World.TILE))
	for h in Game.players:
		if not is_instance_valid(h):
			continue
		var p: Vector2 = (h as Node2D).global_position
		if box.intersects(Rect2(p - Player.SIZE * 0.5, Player.SIZE)):
			return true
	return false


## Что лежит в сундуке: предмет → штук.
static func stock_of(box: Chest) -> Dictionary:
	var out: Dictionary = {}
	if box == null:
		return out
	for s in box.slots:
		if not s.is_empty():
			out[s.id] = int(out.get(s.id, 0)) + s.count
	return out


static func _take_from(box: Chest, item: int, n: int) -> void:
	if box == null:
		return
	for s in box.slots:
		if n <= 0:
			break
		if not s.is_empty() and s.id == item:
			var k: int = mini(n, s.count)
			s.take(k)
			n -= k
	box.queue_redraw()


# ------------------------------------------------------------------ ФРАЗЫ

## Сказать фразу на случай case: по кругу из фраз устава — облачком над собой. to — к кому он
## обращается (null — к тому, кого видит): его ник встанет на место «{nick}». chat — можно ли
## ещё и строкой в чат (если пришло время, _chat_ok; force — это ответ на слова игрока, перерывы
## не в счёт). Клиенты получат номер фразы и слот адресата в net_state, строку чата — кадром CHAT.
func _say(case: String, to: Node2D = null, chat: bool = true, force: bool = false) -> void:
	var lines: Array = KeeperRules.phrases(rules(), case)
	if lines.is_empty():
		return
	var whom: Node2D = to if to != null else _seen()
	say_case = maxi(0, WorldPack.KEEPER_CASES.find(case))
	say_i = (say_n + cell.x) % lines.size()
	if to != null and chat:
		# Обращается лично и в чат: если в уставе есть фразы с именем — берёт одну из них.
		var named: Array = []
		for i in lines.size():
			if String(lines[i]).contains(WorldPack.KEEPER_NICK):
				named.append(i)
		if not named.is_empty():
			say_i = int(named[say_n % named.size()])
	say_n = (say_n + 1) % 250
	say_to = _slot_of(whom)
	say_nick = _nick_of(whom)
	_show_phrase()
	if chat and whom != null and (force or _chat_ok(case)):
		_chat_line(case)


## Сказать готовую фразу чата номер i (ChatRules.PHRASES) герою to — облачком и строкой в чат:
## так он отвечает на готовые фразы игроков, теми же словами, что есть у всех.
func _say_ready(i: int, to: Node2D) -> void:
	if i < 0 or i >= ChatRules.PHRASES.size():
		return
	say_case = CASE_READY
	say_i = i
	say_n = (say_n + 1) % 250
	say_to = _slot_of(to)
	say_nick = _nick_of(to)
	_show_phrase()
	if NetChat.resident_say(keeper_name(), say_text, keeper_world_pos(), say_case, say_i, say_to):
		chat_lines += 1


func _show_phrase() -> void:
	if say_case == CASE_READY:
		if say_i < 0 or say_i >= ChatRules.PHRASES.size():
			return
		say_text = ChatRules.PHRASES[say_i]
	else:
		var case: String = String(WorldPack.KEEPER_CASES[clampi(say_case, 0, WorldPack.KEEPER_CASES.size() - 1)])
		var lines: Array = KeeperRules.phrases(rules(), case)
		if lines.is_empty():
			return
		say_text = KeeperRules.fill(String(lines[posmod(say_i, lines.size())]), say_nick, thing_name())
	say_t = SAY_TIME
	_say_lines = SpeechBubble.wrap(say_text, SAY_COLS)
	queue_redraw()


# ------------------------------------------------------------------ ОТВЕТЫ В ЧАТЕ

## Герой сказал в чате готовую фразу номер phrase (зовёт NetChat на хосте). Если это фраза, на
## которую отвечают (REPLIES), а герой недалеко — он ответит через REPLY_DELAY секунд. Свой
## текст игроков сюда не попадает: его он не читает.
func hear(hero: Node2D, phrase: int) -> void:
	if not Net.is_authority() or rules().is_empty() or not _alive(hero) or phrase < 0 \
			or phrase >= ChatRules.PHRASES.size():
		return
	if _reply_to != null or _clock < _reply_until:
		return
	var said: String = ChatRules.PHRASES[phrase]
	if not REPLIES.has(said) or hero.global_position.distance_to(keeper_world_pos()) > HEAR_DIST:
		return
	_reply_to = hero
	_reply_text = String(REPLIES[said])
	_reply_t = REPLY_DELAY


func _tick_reply(delta: float) -> void:
	if _reply_to == null:
		return
	_reply_t -= delta
	if _reply_t > 0.0:
		return
	var hero: Node2D = _reply_to
	var ready: String = _reply_text
	_reply_to = null
	_reply_until = _clock + REPLY_GAP
	if not _alive(hero):
		return
	if ready == "":
		# «Привет!»: с кем ещё не здоровался — фразой устава, по имени; остальным — «Привет!».
		var key: String = _nick_of(hero)
		if _clock >= float(_greeted.get(key, -1.0)):
			_remember(key)
			_hello_t = HELLO_EVERY
			_say("hello", hero, true, true)
			_chat_until = maxf(_chat_until, _clock + REPLY_GAP)
			return
		ready = ChatRules.PHRASES[0]
	_say_ready(ChatRules.PHRASES.find(ready), hero)
	_chat_until = maxf(_chat_until, _clock + REPLY_GAP)


# ------------------------------------------------------------------ НАШИВКА

## Сколько у него ниток: подарок, как игроку, по нитке за PATCH_WORK сделанных блоков и по
## PATCH_DAY за каждую смену, прожитую миром. Больше холста не нужно.
func threads() -> int:
	return mini(Atelier.CELLS, Atelier.GIFT + (fixed + tidied) / PATCH_WORK + maxi(0, Game.day_number - 1) * PATCH_DAY)


## Рисунок, который он сейчас вышивает (пустой массив — нашивок в уставе нет).
func patch_drawing() -> PackedByteArray:
	var list: Array = KeeperRules.patches(rules())
	if list.is_empty():
		return PackedByteArray()
	return list[posmod(patch_no, list.size())]


## Стежок: раз в PATCH_STITCH секунд у таблички — ещё одна клетка, пока хватает ниток. Готовый
## рисунок он носит PATCH_WEAR смен, потом распарывает и начинает следующий из устава.
func _tick_patch(delta: float) -> void:
	_stitch_t -= delta
	if _stitch_t > 0.0:
		return
	_stitch_t = PATCH_STITCH
	var list: Array = KeeperRules.patches(rules())
	if list.is_empty():
		return
	var total: int = Atelier.used(list[posmod(patch_no, list.size())])
	if patch_done < total:
		if patch_done < threads():
			patch_done += 1
			queue_redraw()
			if patch_done >= total:
				patch_day = Game.day_number
				_say("patch")
		return
	if patch_day <= 0:
		patch_day = Game.day_number   # запись без отметки: считаем, что закончил сегодня
	if list.size() > 1 and Game.day_number >= patch_day + PATCH_WEAR:
		patch_no = (patch_no + 1) % list.size()
		patch_done = 0
		patch_day = 0
		queue_redraw()


## Полоски нашивки для Avatar (state["stitch"]): вышитая часть рисунка. Считаются заново, только
## когда рисунок или число стежков изменились.
func patch_runs() -> Array:
	var key: int = patch_no * 256 + patch_done
	if key != _patch_key:
		_patch_key = key
		var drawing: PackedByteArray = patch_drawing()
		_patch_runs = Atelier.runs(KeeperRules.patch_cells(drawing, patch_done)) if not drawing.is_empty() else []
	return _patch_runs


## Пора ли этой фразе в чат: общий перерыв между его строками прошёл, а о деле — ещё и перерыв
## этого случая. Здороваться с кем и как часто, решает _greet.
func _chat_ok(case: String) -> bool:
	if _clock < _chat_until:
		return false
	if case == "hello":
		return true
	return CHAT_CASE_GAP.has(case) and _clock >= float(_case_until.get(case, 0.0))


## Только что сказанное — строкой в чат (NetChat): себе и тем, кто рядом. Чат в этой игре
## выключен — строки нет, и перерывы не тратятся.
func _chat_line(case: String) -> void:
	if not NetChat.resident_say(keeper_name(), say_text, keeper_world_pos(), say_case, say_i, say_to, lib_n):
		return
	_chat_until = _clock + CHAT_GAP
	if CHAT_CASE_GAP.has(case):
		_case_until[case] = _clock + float(CHAT_CASE_GAP[case])
	chat_lines += 1


# ------------------------------------------------------------------ ИГРОК

## E у поста: хранитель говорит, чем занят (считает хост: счёт починок — у него).
func interact(p) -> void:
	if not Net.is_authority() or p == null or not is_instance_valid(p) or not p.has_method("tell"):
		return
	p.tell(status_line(), Color(1.0, 0.95, 0.8))


## Подсказка у таблички (HUD): чья она и что даёт E. Слова «хранитель» тут нет: для игрока
## он — сосед с ником. Род имени неизвестен — фразы без «он» и «его».
func logic_hint() -> String:
	if rules().is_empty():
		return "Табличка: тут пока никто не живёт"
	return "%s. [E] — спросить, как дела. Блоки для починки — в сундук рядом" % keeper_name()


func status_line() -> String:
	if rules().is_empty():
		return "Табличка: тут пока никто не живёт"
	var nm: String = keeper_name()
	match state:
		St.GO, St.FIX:
			return "%s чинит постройки. Починено блоков: %d, убрано чужих: %d" % [nm, fixed, tidied]
		St.BACK:
			return "%s несёт находки в сундук. Починено блоков: %d, убрано чужих: %d" % [nm, fixed, tidied]
		St.WAIT:
			return "%s ждёт подвоза: в сундуке нет нужных блоков. Положи — починит быстрее" % nm
	return "%s следит за порядком. Починено блоков: %d, убрано чужих: %d" % [nm, fixed, tidied]


# ------------------------------------------------------------------ РИСУНОК

## Дорога ходки в px от середины поста (WorkerPath). Считают и хост, и клиент.
func _trip_path() -> PackedVector2Array:
	if _path_for == trip_cells:
		return _path
	_path_for = trip_cells
	_path = PackedVector2Array()
	_path_len = 0.0
	if trip_cells == Vector2i.ZERO or not is_inside_tree():
		return _path
	var cells: Array[Vector2i] = WorkerPath.find(cell, cell + trip_cells)
	if cells.size() < 2:
		return _path
	_path.append(HOME)
	for i in range(1, cells.size()):
		var d: Vector2i = cells[i] - cell
		var p: Vector2 = Vector2(float(d.x * World.TILE), float(d.y * World.TILE) + HOME.y)
		_path_len += p.distance_to(_path[_path.size() - 1])
		_path.append(p)
	return _path


func path_cells() -> int:
	return maxi(0, _trip_path().size() - 1)


## Где сейчас хранитель: {"at": ноги, px от середины поста; "face"; "walk"; "smoke" — дороги
## нет, идёт напрямик}.
func keeper_spot() -> Dictionary:
	if state == St.HOME or state == St.WAIT or trip_cells == Vector2i.ZERO:
		return {"at": HOME, "face": 1, "walk": false, "smoke": false}
	var back: bool = state == St.BACK
	var f: float = clampf(progress, 0.0, 1.0)
	var path: PackedVector2Array = _trip_path()
	if path.size() < 2 or _path_len <= 0.0:
		var side: int = signi(trip_cells.x) if trip_cells.x != 0 else 1
		return {"at": (HOME + Vector2(trip_cells) * float(World.TILE) * f).round(),
				"face": side * (-1 if back else 1), "walk": state != St.FIX, "smoke": true}
	var want: float = _path_len * f
	var at: Vector2 = path[path.size() - 1]
	var run: float = 0.0
	for i in range(1, path.size()):
		var seg: float = path[i].distance_to(path[i - 1])
		if run + seg >= want or i == path.size() - 1:
			at = path[i - 1].lerp(path[i], clampf((want - run) / maxf(0.001, seg), 0.0, 1.0))
			var dx: float = path[i].x - path[i - 1].x
			if absf(dx) > 0.5:
				_face = (1 if dx > 0.0 else -1) * (-1 if back else 1)
			break
		run += seg
	return {"at": at.round(), "face": _face, "walk": state != St.FIX, "smoke": false}


## Где хранитель в мире, px (ноги) — для сценариев и камеры.
func keeper_world_pos() -> Vector2:
	return global_position + (keeper_spot()["at"] as Vector2)


func _draw() -> void:
	_apply_draw_offset()
	# Столбик с дощечкой и отпечатком лапы.
	draw_rect(Rect2(-1.0, -2.0, 3.0, 10.0), C_POST_D)
	draw_rect(Rect2(-1.0, -2.0, 2.0, 10.0), C_POST)
	draw_rect(Rect2(-7.0, -8.0, 14.0, 9.0), C_POST_D)
	draw_rect(Rect2(-6.0, -7.0, 12.0, 7.0), C_BOARD)
	draw_rect(Rect2(-2.0, -3.0, 4.0, 2.0), C_PAW)
	draw_rect(Rect2(-4.0, -5.0, 2.0, 2.0), C_PAW)
	draw_rect(Rect2(-1.0, -6.0, 2.0, 2.0), C_PAW)
	draw_rect(Rect2(2.0, -5.0, 2.0, 2.0), C_PAW)
	if rules().is_empty() or not PixelCanvas.can_draw():
		return
	var spot: Dictionary = keeper_spot()
	var at: Vector2 = spot["at"]
	var face: int = int(spot["face"])
	if bool(spot["smoke"]) and not WorkerPath.passable(World.world_to_cell(to_global(at + Vector2(0.0, -6.0)))):
		# Сквозь стену — дымком, как работник без дороги.
		for i in 3:
			var o: Vector2 = Vector2(float(i - 1) * 4.0, -5.0 - float(i) * 4.0 - fmod(_t * 2.5, 1.0) * 3.0)
			draw_rect(Rect2((at + o - Vector2(3.0, 3.0)).round(), Vector2(6.0, 6.0)), Color(0.82, 0.84, 0.92, 0.5))
		return
	var walking: bool = bool(spot["walk"])
	var working: bool = state == St.FIX
	var carrying: bool = carry_tile != IDs.T.AIR and (state == St.GO or working)
	var look: int = KeeperRules.look(rules())
	var lay: Dictionary = Avatar.layout(look, face, _t * 12.0 if walking else 0.0, _t, 1.0 if walking else 0.0,
			false, carrying or working)
	var mid: Vector2 = (at - Vector2(0.0, Avatar.SIZE.y * 0.5)).round()
	draw_set_transform(draw_offset() + mid, 0.0, Vector2.ONE)
	Avatar.draw(self, lay, look, {"breath": _t, "outfit": BiomeStyle.outfit(World.biome), "stitch": patch_runs()})
	if carrying:
		# Блок в вытянутых лапках — цвета того тайла, который он ставит.
		var g: Rect2 = lay["glove"]
		var f: float = -1.0 if face < 0 else 1.0
		var c: Vector2 = Vector2(g.get_center().x + 2.0 * f - 2.0, g.position.y - 1.0).round()
		var col: Color = DB.tile_color(carry_tile)
		draw_rect(Rect2(c - Vector2(1.0, 1.0), Vector2(6.0, 6.0)), Color("#2A1E24"))
		draw_rect(Rect2(c, Vector2(4.0, 4.0)), col)
		draw_rect(Rect2(c, Vector2(4.0, 1.0)), col.lightened(0.3))
	draw_set_transform(draw_offset(), 0.0, Vector2.ONE)
	# Ник — как у товарища по сети (NetPlayers.NickTag): буквы с тенью в тон его скафандра, без
	# плашки работника. Облачко — над ником, на той же высоте, что у героя в чате.
	var head: float = at.y - Avatar.SIZE.y
	NetPlayers.draw_nick(self, Vector2(at.x, head - NICK_LIFT), keeper_name(), look)
	# Того, кого игрок «не слушает» в чате, он не слышит и облачком — как любого игрока.
	if say_t > 0.0 and not _say_lines.is_empty() and not NetChat.muted.has(keeper_name()):
		draw_set_transform(draw_offset() + Vector2(at.x, 0.0), 0.0, Vector2.ONE)
		SpeechBubble.draw(self, _say_lines, head - SAY_LIFT, clampf(say_t / SpeechBubble.FADE, 0.0, 1.0),
				(SAY_TIME - say_t) / SpeechBubble.GROW)
		draw_set_transform(draw_offset(), 0.0, Vector2.ONE)


# ------------------------------------------------------------------ СОХРАНЕНИЕ И СЕТЬ

## В файл идут счёт и снимки областей. Ходка — нет: после загрузки хранитель начинает от
## поста, а что было в сумке, возвращается в сундук при записи (сумка в файл не пишется
## пустой — её содержимое кладётся в сохранение отдельным списком).
func save_state() -> Dictionary:
	var d: Dictionary = super()
	d["fixed"] = fixed
	d["tidied"] = tidied
	d["trips"] = trips
	if fed != 0:
		d["fed"] = fed
	if patch_no != 0 or patch_done != 0:
		d["patch"] = [patch_no, patch_done, patch_day]
	if lib_n != 0 or lib_day != 0:
		d["lib"] = [lib_n, lib_day, 1 if lib_busy else 0]
	if not area_shots.is_empty():
		var shots: Array = []
		for s in area_shots:
			shots.append(Marshalls.raw_to_base64(s as PackedByteArray))
		d["areas"] = shots
	if not port_shot.is_empty():
		d["port"] = Marshalls.raw_to_base64(port_shot)
	var bag: Dictionary = {}
	for src in [_bag, _finds]:
		for item in (src as Dictionary):
			if int(src[item]) > 0:
				bag[int(item)] = int(bag.get(int(item), 0)) + int(src[item])
	if not bag.is_empty():
		d["bag"] = bag
	return d


func load_state(d: Dictionary) -> void:
	super(d)
	fixed = maxi(0, int(d.get("fixed", 0)))
	tidied = maxi(0, int(d.get("tidied", 0)))
	trips = maxi(0, int(d.get("trips", 0)))
	fed = maxi(0, int(d.get("fed", 0)))
	var patch = d.get("patch", [])
	var has_patch: bool = patch is Array and patch.size() == 3
	patch_no = maxi(0, int(patch[0])) if has_patch else 0
	patch_done = clampi(int(patch[1]), 0, Atelier.CELLS) if has_patch else 0
	patch_day = maxi(0, int(patch[2])) if has_patch else 0
	_patch_key = -1
	var lib = d.get("lib", [])
	var has_lib: bool = lib is Array and lib.size() == 3
	lib_n = maxi(0, int(lib[0])) if has_lib else 0
	lib_day = maxi(0, int(lib[1])) if has_lib else 0
	lib_busy = int(lib[2]) != 0 if has_lib else false
	area_shots.clear()
	var shots = d.get("areas", [])
	if shots is Array:
		for s in shots:
			area_shots.append(Marshalls.base64_to_raw(String(s)))
	port_shot = Marshalls.base64_to_raw(String(d["port"])) if d.has("port") else PackedByteArray()
	# Что было в сумке на момент записи — вернётся в сундук с первой ходкой домой.
	_bag.clear()
	_finds = MachineBase.load_counts(d.get("bag", {}))
	state = St.HOME
	trip_cells = Vector2i.ZERO
	progress = 0.0
	_bp_ready = false
	if not _finds.is_empty():
		state = St.BACK
		_trip = 0.2
		_timer = 0.2
	queue_redraw()


func net_state() -> PackedByteArray:
	var b: PackedByteArray = super()
	var o: int = b.size()
	b.resize(o + NET_TAIL)
	b[o] = state & 7
	b.encode_s16(o + 1, clampi(trip_cells.x, -32000, 32000))
	b.encode_s16(o + 3, clampi(trip_cells.y, -32000, 32000))
	b[o + 5] = carry_tile & 0xFF
	b[o + 6] = say_case & 0xFF
	b[o + 7] = say_i & 0xFF
	b[o + 8] = say_n & 0xFF
	b[o + 9] = say_to & 0xFF
	b[o + 10] = patch_no & 0xFF
	b[o + 11] = patch_done & 0xFF
	b[o + 12] = lib_n & 0xFF
	return b


func apply_net_state(b: PackedByteArray) -> int:
	var o: int = super(b)
	if o < 0 or b.size() < o + NET_TAIL:
		return -1
	state = clampi(int(b[o]) & 7, St.HOME, St.WAIT)
	var to: Vector2i = Vector2i(b.decode_s16(o + 1), b.decode_s16(o + 3))
	if to != trip_cells:
		trip_cells = to
		_path_for = Vector2i(9999, 9999)
	carry_tile = int(b[o + 5])
	var n: int = int(b[o + 8])
	say_case = int(b[o + 6])
	say_i = int(b[o + 7])
	say_to = int(b[o + 9])
	patch_no = int(b[o + 10])
	patch_done = int(b[o + 11])
	lib_n = int(b[o + 12])
	if n != say_n:
		say_n = n
		# К кому он обращается — ник по слоту из списка игроков этой игры.
		say_nick = "" if say_to == NO_SLOT else NetTeam.nick_of_slot(say_to)
		_show_phrase()
	queue_redraw()
	return o + NET_TAIL
