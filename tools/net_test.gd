extends SceneTree
## Автотест сети, уровень 1 (ADR-002, § 4.10; MP-A, #86): всё в одном процессе.
##
##   godot --headless --path . --script res://tools/net_test.gd
##
## 1) Кодек: каждое сообщение § 9.3 туда-обратно, граничные значения, битые байты;
##    размеры против var_to_bytes(Dictionary) (таблица замера).
## 2) Рукопожатие: таблица решений хоста (Net.check_hello), ники, флаги --mp-*.
## 3) Петля: хост + 3 клиента — свои SceneMultiplayer на поддеревьях /root/H, /root/C0..
##    (SceneTree.set_multiplayer), ENet только на 127.0.0.1. Повтор ника → «Аня 2»,
##    пятый игрок — «мест нет», чужой протокол — «версии разные»; каналы 0–3; уход
##    клиента и хоста. Замер: подключение + рукопожатие, мс; синтетика 20 Гц, Б/с.
## 4) Схема: хэш образцов всех сообщений + Msg + KEY_BITS + IDs + числа тайлов, предметов,
##    рецептов DB. Изменилась без подъёма Net.PROTO — провал.
## 5) Чат (docs/chat.md): кадр CHAT, таблицы фильтра слов ChatFilter («обязано замениться»
##    и «обязано остаться»), ники, режимы и решение хоста ChatRules.judge на своих часах.
##
## Режим --script: имена автозагрузок при компиляции недоступны — Net грузим через
## load(), DB и World берём через get_node().

## Схема протокола PROTO = SCHEMA_PROTO. Поменяли кодек, порядок IDs или таблицы DB —
## поднимите Net.PROTO и впишите сюда новый PROTO и хэш, который напечатает тест.
const SCHEMA_PROTO: int = 200
const SCHEMA_HASH: String = "04ed3aa948abe8531f8f5cc725bab259"

## Рисунки из ателье для проверок: сердечко и полоски (запись Atelier.encode, 56 цифр).
const HEART: String = "04400440414444444444444404444440004444000004400000000000"
const STRIPES: String = "bbbbbbbb000000007777777700000000bbbbbbbb0000000077777777"
## Шапка из ателье (ADR-010, А4): корона — запись Atelier.encode_hat, 32 знака.
const CROWN: String = "60066006660660666666666666466466"

const PORT_BASE: int = 24900
const LOOP: String = "127.0.0.1"
const SYNTH_SEC: float = 3.0
const WATCHDOG_MS: int = 60000

var NetS: GDScript = null
var checks: int = 0
var fails: int = 0
var _t_start: int = 0


func _initialize() -> void:
	_t_start = Time.get_ticks_msec()
	NetS = load("res://scripts/autoload/net.gd")
	_run()


func _process(_delta: float) -> bool:
	if Time.get_ticks_msec() - _t_start > WATCHDOG_MS:
		print("  FAIL тест уложился в %d с" % (WATCHDOG_MS / 1000))
		print("ИТОГ: проверок %d, провалов %d" % [checks + 1, fails + 1])
		quit(1)
		return true
	return false


func ok(label: String, cond: bool, extra: String = "") -> void:
	checks += 1
	if cond:
		print("  OK   %s %s" % [label, extra])
	else:
		fails += 1
		print("  FAIL %s %s" % [label, extra])


## Секция теста дошла до своего конца: её функция вернула true. Ошибка скрипта обрывает
## функцию на полуслове, и проверки ниже ошибки просто не считаются — итог оставался
## зелёным. Так с версии 0.47.0 молча пропадали семьдесят проверок кодека.
func _reached(section: String, done: Variant) -> void:
	ok("секция «%s» дошла до конца" % section, done is bool and bool(done))


## Снимок мира частями (SnapFeed): потери, повторы, части не по порядку; и порядок с каналом 0.
func _snapshot_feed() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var world: PackedByteArray = PackedByteArray()
	for i in 30011:
		world.append(rng.randi() & 0xFF)
	for loss in [0.0, 0.3, 0.7]:
		var feed: SnapFeed = SnapFeed.new()
		feed.begin()
		var out: SnapFeed.Out = SnapFeed.Out.new(feed.want, 41, world, 0)
		var now: int = 0
		while not feed.complete() and now < 60000:
			now += 50
			if now % SnapFeed.ASK_MS == 0 and rng.randf() >= loss:
				out.asked(NetCodec.decode_snap_ask(feed.ask()), now)
			var frames: Array = out.take(12, now)
			frames.reverse()
			for f in frames:
				if rng.randf() >= loss:
					feed.take(NetCodec.decode_snap_part(f))
					feed.take(NetCodec.decode_snap_part(f))
		ok("снимок частями: потери %d %% — собран байт в байт" % int(loss * 100.0),
				feed.complete() and feed.bytes() == world and feed.after == 41, "%d мс, частей %d из %d" % [now, out.sent, out.count])
		out.asked(NetCodec.decode_snap_ask(feed.ask(true)), now)
		ok("снимок частями: «всё получено» — память хоста свободна", out.confirmed and out.bytes.is_empty()
				and out.take(12, now).is_empty())
	var two: SnapFeed = SnapFeed.new()
	two.begin()
	var first: SnapFeed.Out = SnapFeed.Out.new(two.want, 5, world, 0)
	var again: SnapFeed.Out = SnapFeed.Out.new(two.want, 9, world.slice(0, 2500), 0)
	var old: Array = first.take(3, 0)
	two.take(NetCodec.decode_snap_part(old[0]))
	for f in again.take(3, 0):
		two.take(NetCodec.decode_snap_part(f))
	ok("снимок собран хостом заново — части двух сборок не смешались",
			not two.take(NetCodec.decode_snap_part(old[1])) and two.complete() and two.bytes() == world.slice(0, 2500))
	two.begin()
	ok("часть прежней просьбы не принимается", not two.take(NetCodec.decode_snap_part(old[2])) and two.got == 0)
	ok("битая просьба и битая часть — пусто", NetCodec.decode_snap_ask(PackedByteArray([1, 2, 3])).is_empty()
			and NetCodec.decode_snap_part(PackedByteArray([1, 2, 3])).is_empty())

	var net: Node = NetS.new()
	var seen: Array = []
	for msg in [NetCodec.Msg.TILES, NetCodec.Msg.EVENT, NetCodec.Msg.TRAVEL]:
		net.on(msg, func(_from: int, payload: PackedByteArray): seen.append([msg, int(payload[0])]))
	var put: Callable = func(n: int, msg: int): net._main_frame(n, NetCodec.frame(msg, PackedByteArray([n])))
	net.hold_main()
	for n in [3, 4, 5, 6]:
		put.call(n, NetCodec.Msg.TILES)
	ok("канал 0: снимок в пути — изменения мира ждут", seen.is_empty())
	net.hold_after(4)
	ok("канал 0: что было до снимка — сразу", seen == [[NetCodec.Msg.TILES, 3], [NetCodec.Msg.TILES, 4]], str(seen))
	seen.clear()
	net.release_main()
	put.call(2, NetCodec.Msg.TILES)
	put.call(2, NetCodec.Msg.EVENT)
	put.call(7, NetCodec.Msg.TILES)
	ok("канал 0: после снимка — по порядку, опоздавшее старое изменение мира отброшено", seen == [[NetCodec.Msg.TILES, 5],
			[NetCodec.Msg.TILES, 6], [NetCodec.Msg.EVENT, 2], [NetCodec.Msg.TILES, 7]], str(seen))
	seen.clear()
	net.hold_main()
	put.call(8, NetCodec.Msg.TILES)
	put.call(9, NetCodec.Msg.TRAVEL)
	ok("канал 0: перелёт хоста снимка не ждёт", seen == [[NetCodec.Msg.TILES, 8], [NetCodec.Msg.TRAVEL, 9]], str(seen))
	# Личное (канал 2) и изменения мира (канал 0) считаются одним счётом: после снимка — в порядке
	# отправки, даже если каналы обогнали друг друга.
	seen.clear()
	net.hold_main()
	net.hold_after(20)
	put.call(23, NetCodec.Msg.EVENT)
	put.call(21, NetCodec.Msg.TILES)
	put.call(22, NetCodec.Msg.TILES)
	ok("личное новее снимка ждёт его", seen.is_empty(), str(seen))
	net.on(NetCodec.Msg.LOBBY, func(_from: int, payload: PackedByteArray): seen.append([NetCodec.Msg.LOBBY, int(payload[0])]))
	put.call(24, NetCodec.Msg.LOBBY)
	ok("лобби снимка не ждёт: в нём мира ещё нет", seen == [[NetCodec.Msg.LOBBY, 24]], str(seen))
	seen.clear()
	net.release_main()
	ok("после снимка каналы 0 и 2 — в порядке отправки", seen == [[NetCodec.Msg.TILES, 21],
			[NetCodec.Msg.TILES, 22], [NetCodec.Msg.EVENT, 23]], str(seen))
	net.free()


## Проба, которой ответ DNS даёт тест, а не сеть.
class SlowName extends ServerProbe:
	var answer: int = IP.RESOLVER_STATUS_WAITING

	func _dns_status() -> int:
		return answer


## Проба, до которой первый ответ не дошёл: пока процесс стоял, сервер сказал о себе и закрыл дверь.
class LostReply extends ServerProbe:
	var lose: int = 1

	func _on_auth(id: int, data: PackedByteArray) -> void:
		if lose > 0:
			lose -= 1
		else:
			super(id, data)


## Соединение было — значит, мир жив: переспрашиваем, а не говорим «спит». Не отвечает и после этого — спит.
func _lost_reply(port: int) -> void:
	var p: LostReply = LostReply.new()
	root.add_child(p)
	var said: Array = [{}]
	p.finished.connect(func(r: Dictionary) -> void: said[0] = r)
	p.start(LOOP, port)
	await _until(func() -> bool: return not (said[0] as Dictionary).is_empty(), 12.0)
	ok("проба: ответ пропал вместе с соединением — мир переспросили, и он в сети", bool(said[0].get("online", false))
			and p._tries == 1, "переспросили %d раз | %s" % [p._tries, str(said[0])])
	said[0] = {}
	p.lose = 100
	p.start(LOOP, port)
	await _until(func() -> bool: return not (said[0] as Dictionary).is_empty(), 20.0)
	ok("проба: молчит и на третий раз — «спит», без конца не спрашиваем", WorldList.status_line(said[0]) == "спит"
			and p._tries == ServerProbe.RETRIES and not p.busy(), "%d | %s" % [p._tries, str(said[0])])
	p.queue_free()


## «Наши миры» на медленной связи: имена движок ищет по одному, и живой мир не «спит», пока до его имени идёт очередь.
func _slow_names(port: int) -> void:
	var said: Array = [{}, {}]
	var probes: Array[SlowName] = []
	for i in 2:
		var p: SlowName = SlowName.new()
		root.add_child(p)
		p.finished.connect(func(r: Dictionary) -> void: said[i] = r)
		p.start("mir-%d.invalid" % i, port)
		p.set_process(false)   # время даёт тест
		probes.append(p)
	for p in probes:
		p._step(ServerProbe.DNS_TIMEOUT_MS - 500)
	probes[0].answer = IP.RESOLVER_STATUS_ERROR
	probes[0]._step(100)
	for spent in [100, ServerProbe.DNS_TIMEOUT_MS - 500]:
		probes[1]._step(spent)
	ok("проба: первое имя разобрали — у второго срок свой, а не общий на всю очередь", said[0].get("why") == ServerProbe.WHY_DNS_NONE
			and probes[1].busy() and (said[1] as Dictionary).is_empty(), str(said))
	probes[1]._step(600)
	ok("проба: DNS молчит весь срок — «не дозвались», а не «спит»; сервер молчит — «спит»", said[1].get("why") == ServerProbe.WHY_DNS_SLOW
			and WorldList.status_line(said[0]) == "не дозвались — проверь интернет" and WorldList.status_line(said[1]) == WorldList.status_line(said[0])
			and not WorldList.can_join(said[1]) and WorldList.status_line(ServerProbe.offline(ServerProbe.WHY_SILENT)) == "спит", str(said))
	probes[1].answer = IP.RESOLVER_STATUS_WAITING
	probes[1].start("mir-2.invalid", port)
	probes[1]._last -= 60000
	probes[1]._process(0.0)
	ok("проба: минуту стоял сам телефон — это не срок ответа, ждём дальше", probes[1].busy() and probes[1]._waited <= ServerProbe.STALL_MS,
			"%d мс" % probes[1]._waited)
	for p in probes:
		p.cancel()
		p.queue_free()


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _write_text(path: String, text: String) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


## Ждать условия до timeout секунд (кадрами: ENet опрашивается в кадре).
func _until(cond: Callable, timeout: float) -> bool:
	var t0: int = Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < int(timeout * 1000.0):
		if cond.call():
			return true
		await process_frame
	return bool(cond.call())


func _run() -> void:
	await process_frame          # автозагрузки (DB, World) готовы
	_reached("кодек", _codec())
	_reached("кодек инвентаря", _codec_inv())   # MP-G (#91): команды InvOps, CHEST, TECH
	_reached("кодек кооператива", _codec_coop())  # MP-I (#94): смерть, вклад в релей, итоги
	_reached("кодек команды", _codec_team())   # MP-J (#95): TEAM — перекличка, маска и «глюк» двойника
	_reached("кодек чата", _codec_chat())   # чат (docs/chat.md): CHAT
	_reached("фильтр слов", _chat_filter())  # фильтр слов чата, ников и названий
	_reached("режимы чата", _chat_rules())   # режимы чата и решение хоста по сообщению
	_reached("размеры сообщений", _sizes())
	_reached("рукопожатие", _handshake_table())
	_reached("правила сервера", _server_rules())
	_reached("частота кадров", _rate_rules())   # аудит 2026-12, § 11: запас кадров от игрока
	_reached("наши миры", _worlds())   # список миров игры и разбор ответа на пробу
	_reached("петля", await _loop())
	_reached("схема", _schema())
	print("")
	print("ИТОГ: проверок %d, провалов %d" % [checks, fails])
	quit(1 if fails > 0 else 0)


# ------------------------------------------------------------------ 1. КОДЕК

func _codec() -> bool:
	print("== Кодек ==")
	# Кадр
	var fr: PackedByteArray = NetCodec.frame(NetCodec.Msg.STATE, PackedByteArray([1, 2]))
	ok("кадр: тип + нагрузка", NetCodec.frame_type(fr) == NetCodec.Msg.STATE and NetCodec.frame_payload(fr) == PackedByteArray([1, 2]))
	ok("пустой кадр — NONE", NetCodec.frame_type(PackedByteArray()) == NetCodec.Msg.NONE)

	# Мир и числа
	var world: Node = root.get_node("/root/World")
	var w_px: Vector2 = Vector2(int(world.W) * int(world.TILE), int(world.H) * int(world.TILE))
	ok("WORLD_PX = размер мира", NetCodec.WORLD_PX == w_px, str(w_px))
	ok("WORLD_W_CELLS = World.W", NetCodec.WORLD_W_CELLS == int(world.W))
	ok("мир помещается в u16 · POS_SCALE", maxf(w_px.x, w_px.y) * NetCodec.POS_SCALE <= 65535.0)
	ok("индекс клетки помещается в 24 бита", int(world.W) * int(world.H) < NetCodec.NO_CELL)
	var db: Node = root.get_node("/root/DB")
	ok("id тайлов и предметов — 8 бит", db.tile_defs.size() <= 256 and db.item_defs.size() <= 256,
			"тайлов %d, предметов %d" % [db.tile_defs.size(), db.item_defs.size()])

	# Перелёт котолёта: биом, порт сервера биома (вселенная), адреса соседнего мира (созвездие, PROTO 85)
	var hop: Dictionary = NetCodec.decode_travel(NetCodec.encode_travel(31337, "snow"))
	var uni: Dictionary = NetCodec.decode_travel(NetCodec.encode_travel(7, "snow", 24652))
	var hosts: Array = ["kosmo.example.org:31337", ":24652"]
	var link_b: PackedByteArray = NetCodec.encode_travel(0, "snow", 24652, hosts, "Космосклон")
	var link: Dictionary = NetCodec.decode_travel(link_b)
	ok("TRAVEL туда-обратно: биом, порт вселенной, адреса и название мира созвездия",
			hop == {"seed": 31337, "biome": "snow"} and int(uni.get("port", 0)) == 24652 and not uni.has("hosts")
			and link.get("hosts") == hosts and String(link.get("world", "")) == "Космосклон" and int(link.get("port", 0)) == 24652,
			"%d Б" % link_b.size())
	# Вошёл напрямую, а герой живёт в другом биоме (#779): тот же кадр с пометкой «следом за героем».
	var after: Dictionary = NetCodec.decode_travel(NetCodec.encode_travel(7, "snow", 24652, [], "", true))
	ok("TRAVEL «следом за героем»: порт и пометка; у рейса пометки нет", int(after.get("port", 0)) == 24652
			and after.get("after") == true and not after.has("hosts") and not uni.has("after"), str(after))
	ok("TRAVEL: адресов и букв не больше предела — лишнее не шлём", (NetCodec.decode_travel(NetCodec.encode_travel(0, "snow", 1,
			["a:1", "b:2", "c:3", "d:4", "e:5", "x".repeat(200) + ":6"], "М".repeat(90))).get("hosts", []) as Array).size() == NetCodec.TRAVEL_HOSTS_MAX
			and String(NetCodec.decode_travel(NetCodec.encode_travel(0, "snow", 1, [], "М".repeat(90))).get("world", "")).length() == NetCodec.TRAVEL_WORLD_MAX)
	var bad_travel: Array = [
		var_to_bytes({"seed": 0, "biome": "snow", "world": "Мир", "hosts": [5]}),
		var_to_bytes({"seed": 0, "biome": "snow", "world": "Мир", "hosts": ["x".repeat(200)]}),
		var_to_bytes({"seed": 0, "biome": "snow", "world": 5, "hosts": []}),
		var_to_bytes({"seed": 0, "biome": "snow", "hosts": ["a:1"]}),
		var_to_bytes({"seed": 0, "biome": "snow", "port": "24652"}),
		var_to_bytes({"seed": 0, "biome": "snow", "port": 24652, "after": 1}),
		var_to_bytes({"seed": "0", "biome": "snow"}),
		var_to_bytes({"seed": 0, "biome": "snow", "world": "М", "hosts": ["a:1", "b:2", "c:3", "d:4", "e:5"]}),
		var_to_bytes({"seed": 0, "biome": "x".repeat(2000)}),
	]
	var refused: int = 0
	for junk in bad_travel:
		if NetCodec.decode_travel(junk).is_empty():
			refused += 1
	ok("TRAVEL: чужие типы, лишние адреса и длинный кадр — отброшены целиком", refused == bad_travel.size(),
			"%d из %d" % [refused, bad_travel.size()])

	# Рукопожатие
	var hello: Dictionary = {"proto": 1, "build": "0.5.0", "uid": -9223372036854775807, "nick": "Аня",
			"look": 0xFFFF, "skills": Skills.pack({"dig": 3, "luck": 1}),
			"chest": HEART,   # рисунок из ателье (PROTO 83)
			"light": 0x85,    # нитки света на нём (PROTO 103)
			"shine": 0x15,    # блестящие нитки на нём (PROTO 154)
			"crew": STRIPES,  # наряд работникам на фартуках (PROTO 157)
			"hat": CROWN,     # шапка из ателье (PROTO 158)
			"book": 0x22}     # книга рецептов: Снег и Адский край (RecipeAlbum.mask; Т1, PROTO 168)
	ok("hello туда-обратно", NetCodec.decode_hello(NetCodec.encode_hello(hello)) == hello)
	# Книга рецептов (Т1): игра без неё шлёт приветствие без поля book — оно читается, книга пуста.
	var no_book: Dictionary = hello.duplicate()
	no_book.erase("book")
	var bad_book: Dictionary = hello.duplicate()
	bad_book["book"] = "snow"
	ok("hello без поля book (игра без привезённых даров) читается: книга пуста; book не числом — отказ",
			int(NetCodec.decode_hello(var_to_bytes(no_book)).get("book", -1)) == 0
			and String(NetCodec.decode_hello(var_to_bytes(no_book)).get("hat", "")) == CROWN
			and NetCodec.decode_hello(var_to_bytes(bad_book)).is_empty())
	# Игра старше ниток света шлёт приветствие без полей light и shine — и пробой «Наших миров», и
	# входом. Хост его читает (ниток нет): иначе вместо «версии разные — обнови игру» она получила
	# бы «неверное рукопожатие». Прочие поля обязательны, как и были.
	var old_hello: Dictionary = hello.duplicate()
	old_hello.erase("light")
	old_hello.erase("shine")
	old_hello.erase("crew")
	old_hello.erase("hat")
	old_hello.erase("book")
	var old_read: Dictionary = NetCodec.decode_hello(var_to_bytes(old_hello))
	var no_shine: Dictionary = hello.duplicate()
	no_shine.erase("shine")
	no_shine.erase("crew")
	no_shine.erase("hat")
	var shine_read: Dictionary = NetCodec.decode_hello(var_to_bytes(no_shine))
	var no_chest: Dictionary = hello.duplicate()
	no_chest.erase("chest")
	var bad_light: Dictionary = hello.duplicate()
	bad_light["light"] = "все"
	var bad_shine: Dictionary = hello.duplicate()
	bad_shine["shine"] = 1.5
	ok("hello без полей light и shine (игра старше ниток) читается: ниток нет, остальное на месте",
			int(old_read.get("light", -1)) == 0 and int(old_read.get("shine", -1)) == 0 and int(old_read.get("proto", -1)) == 1
			and String(old_read.get("chest", "")) == HEART and NetCodec.decode_hello(var_to_bytes(no_chest)).is_empty()
			and NetCodec.decode_hello(var_to_bytes(bad_light)).is_empty() and NetCodec.decode_hello(var_to_bytes(bad_shine)).is_empty())
	ok("hello без поля shine (игра с нитками света, но без блестящих) читается: нитки света на месте, блестящих нет",
			int(shine_read.get("light", -1)) == 0x85 and int(shine_read.get("shine", -1)) == 0)
	var no_crew: Dictionary = hello.duplicate()
	no_crew.erase("crew")
	no_crew.erase("hat")
	var crew_read: Dictionary = NetCodec.decode_hello(var_to_bytes(no_crew))
	var bad_crew: Dictionary = hello.duplicate()
	bad_crew["crew"] = 7
	ok("hello без поля crew (игра без наряда работникам) читается: наряда нет, блестящие на месте; crew не строкой — отказ",
			String(crew_read.get("crew", "?")) == "" and int(crew_read.get("shine", -1)) == 0x15
			and String(old_read.get("crew", "?")) == "" and NetCodec.decode_hello(var_to_bytes(bad_crew)).is_empty())
	# Шапка (PROTO 158): игра без шапки шлёт приветствие без поля hat — оно читается, шапки нет.
	var no_hat: Dictionary = hello.duplicate()
	no_hat.erase("hat")
	var hat_read: Dictionary = NetCodec.decode_hello(var_to_bytes(no_hat))
	var bad_hat: Dictionary = hello.duplicate()
	bad_hat["hat"] = [1, 2]
	ok("hello без поля hat (игра без шапки) читается: шапки нет, наряд работникам на месте; hat не строкой — отказ",
			String(hat_read.get("hat", "?")) == "" and String(hat_read.get("crew", "")) == STRIPES
			and String(old_read.get("hat", "?")) == "" and NetCodec.decode_hello(var_to_bytes(bad_hat)).is_empty())
	var old_join: Dictionary = NetS.check_hello(old_read, {"proto": NetS.PROTO, "build": "0.5.0", "free_slot": 1})
	ok("старой игре хост отвечает про версии, а не «неверное рукопожатие»",
			not bool(old_join["ok"]) and String(old_join["reason"]).begins_with("версии разные: протокол хоста %d" % NetS.PROTO),
			String(old_join["reason"]))
	# Самое длинное приветствие: ник в шестнадцать русских букв, длинная сборка, рисунок на
	# весь холст — и всё ещё с запасом до предела.
	var fat: Dictionary = {"proto": NetS.PROTO, "build": "v123.456.789-rc.12", "uid": 9223372036854775807,
			"nick": "Абвгдежзийклмноп", "look": 0xFFFF, "skills": 0xFFFF, "chest": "f".repeat(Atelier.CELLS),
			"light": 0xFF, "shine": 0x1F, "crew": "f".repeat(Atelier.CELLS), "hat": "f".repeat(Atelier.HAT_CELLS),
			"book": 0xFF}
	var fat_b: PackedByteArray = NetCodec.encode_hello(fat)
	ok("hello с рисунком, нарядом работникам и шапкой на весь холст помещается в %d Б с запасом" % NetCodec.HELLO_MAX,
			fat_b.size() <= NetCodec.HELLO_MAX - 96 and NetCodec.decode_hello(fat_b) == fat, "%d Б" % fat_b.size())
	ok("hello: мусор → {}", NetCodec.decode_hello(PackedByteArray([1, 2, 3])).is_empty())
	ok("hello: не словарь → {}", NetCodec.decode_hello(var_to_bytes([1, 2])).is_empty())
	ok("hello: поле не того типа → {}", NetCodec.decode_hello(var_to_bytes({"proto": "1", "build": "dev",
			"uid": 1, "nick": "a", "look": 0})).is_empty())
	ok("hello: нет поля → {}", NetCodec.decode_hello(var_to_bytes({"proto": 1, "build": "dev", "uid": 1,
			"nick": "Аня"})).is_empty())
	var big: PackedByteArray = var_to_bytes({"proto": 1, "build": "x".repeat(600), "uid": 1, "nick": "a", "look": 0})
	ok("hello длиннее %d Б → {}" % NetCodec.HELLO_MAX, NetCodec.decode_hello(big).is_empty())
	var welcome: Dictionary = {"ok": false, "reason": "версии разные: хост 0.5.0, у вас 0.4.2",
			"seed": 4294967295, "slot": 3, "session_name": "Экспедиция Ани", "nick": "Аня 2",
			"mission": "siege",   # ADR-004: глава кампании хоста
			"biome": "snow",      # котолёт: биом мира хоста (PROTO 33)
			"pack": "",           # свой мир сервера (PROTO 38)
			"chat": 2,            # режим чата игры (ChatRules.Mode, PROTO 57)
			"patterns": 1,        # рисунки из ателье в этой игре (PROTO 83)
			"info": "",           # сведения о сервере в ответе на пробу (PROTO 87)
			"handmade": true}     # карта из мастерской: рыбки гостя — в кошелёк карты (PROTO 165, #1532)
	ok("welcome туда-обратно", NetCodec.decode_welcome(NetCodec.encode_welcome(welcome)) == welcome)
	var plain_w: Dictionary = welcome.duplicate()
	plain_w.erase("handmade")
	ok("welcome без поля handmade (старая игра) не читается: версии разные — меню скажет обновить",
			NetCodec.decode_welcome(var_to_bytes(plain_w)).is_empty())
	# Свой мир сервера: файл мира едет в приветствии (gzip+base64) — большой тоже.
	var pack_src: String = FileAccess.get_file_as_string("res://worlds/star_garden.json")
	# --script: класс с автозагрузками — через load(), не по имени (tools/README_TESTS.md).
	var wp = load("res://scripts/world/world_pack.gd")
	var wire: String = wp.encode_wire(pack_src)
	welcome["pack"] = wire
	var wb: PackedByteArray = NetCodec.encode_welcome(welcome)
	ok("welcome с файлом мира туда-обратно (%d Б)" % wb.size(), pack_src.length() > 1000
			and NetCodec.decode_welcome(wb) == welcome and wp.from_wire(wire) == pack_src, str(wb.size()))
	var longer: PackedByteArray = Marshalls.base64_to_raw(wire) + PackedByteArray([0, 0, 0])
	ok("байты после конца файла мира не вешают того, кто входит", wp.from_wire(Marshalls.raw_to_base64(longer)) == pack_src)

	# Список игроков
	var roster: Array = [{"slot": 0, "peer": 1, "uid": -1, "look": 0, "nick": "Хост", "chest": "", "light": 0, "shine": 0,
			"crew": "", "otag": 0xFFFF, "hat": "", "tag": ""},
			{"slot": 3, "peer": 2147483647, "uid": 9223372036854775807, "look": 0xFFFF, "nick": "Ёжик_42",
			"chest": HEART, "light": 0x85, "shine": 0x15, "crew": STRIPES, "otag": 0x1234, "hat": CROWN, "tag": "0123456789ab"}]
	ok("ROSTER туда-обратно: игрок без рисунка и метки, игрок с рисунком, нитками, нарядом работникам, меткой хозяина, шапкой и меткой",
			NetCodec.decode_roster(NetCodec.encode_roster(roster)) == roster)
	var rb: PackedByteArray = NetCodec.encode_roster(roster)
	ok("ROSTER обрезанный → null", NetCodec.decode_roster(rb.slice(0, rb.size() - 1)) == null)
	ok("ROSTER с хвостом → null", NetCodec.decode_roster(rb + PackedByteArray([0])) == null)
	# Рисунок в списке: 28 байт на игрока с рисунком, один — без; мусор вместо рисунка
	# хост не раздаёт; чужая длина блока рисунка — кадр битый.
	var bare: Array = [{"slot": 0, "peer": 1, "uid": 0, "look": 0, "nick": "Хост"}]
	var bare_b: PackedByteArray = NetCodec.encode_roster(bare)
	var worn: Array = [{"slot": 0, "peer": 1, "uid": 0, "look": 0, "nick": "Хост", "chest": HEART}]
	var worn_b: PackedByteArray = NetCodec.encode_roster(worn)
	ok("ROSTER: рисунок — %d Б на игрока, без рисунка — один байт" % Atelier.WIRE_BYTES,
			worn_b.size() - bare_b.size() == Atelier.WIRE_BYTES and Atelier.WIRE_BYTES == 28
			and String(NetCodec.decode_roster(bare_b)[0]["chest"]) == "", "%d и %d Б" % [bare_b.size(), worn_b.size()])
	var junk: Array = [{"slot": 0, "peer": 1, "uid": 0, "look": 0, "nick": "Хост", "chest": "не рисунок"}]
	ok("ROSTER: мусор вместо рисунка в список не попадает", NetCodec.encode_roster(junk) == bare_b)
	# Хвост записи без рисунка: длина рисунка, нитки света, блестящие, длина наряда работникам,
	# метка хозяина (2 Б), длина шапки и длина метки игрока — восемь байтов.
	var odd: PackedByteArray = bare_b.slice(0, bare_b.size() - 8)
	var tail: PackedByteArray = PackedByteArray([0, 0, 0, 0, 0xFF, 0xFF, 0])
	ok("ROSTER: блок рисунка чужой длины → null", NetCodec.decode_roster(odd + PackedByteArray([5, 1, 2, 3, 4, 5, 0, 0, 0, 0xFF, 0xFF, 0, 0])) == null
			and NetCodec.decode_roster(odd + tail + PackedByteArray([0])) != null
			and NetCodec.decode_roster(odd + tail) == null)
	ok("ROSTER: блок наряда работникам чужой длины → null",
			NetCodec.decode_roster(odd + PackedByteArray([0, 0, 0, 5, 1, 2, 3, 4, 5, 0xFF, 0xFF, 0, 0])) == null)
	ok("ROSTER: блок шапки чужой длины → null",
			NetCodec.decode_roster(odd + PackedByteArray([0, 0, 0, 0, 0xFF, 0xFF, 3, 1, 2, 3, 0])) == null)
	# Нитки света (PROTO 103): один байт на игрока, всегда; лишние биты и то, что хост не
	# поделился (ключа threads в записи) клиентам не уходят.
	var lit: Array = [{"slot": 0, "peer": 1, "uid": 0, "look": 0, "nick": "Хост", "chest": HEART, "light": 0x185, "threads": 0xFF}]
	var lit_b: PackedByteArray = NetCodec.encode_roster(lit)
	var lit_back: Dictionary = NetCodec.decode_roster(lit_b)[0]
	ok("ROSTER: нитки света — байт на игрока: с нитками и без кадр одной длины, чужие биты и threads не едут",
			lit_b.size() == worn_b.size() and int(lit_back["light"]) == 0x85 and not lit_back.has("threads")
			and int(NetCodec.decode_roster(bare_b)[0]["light"]) == 0, "%d Б, нитки %d" % [lit_b.size(), int(lit_back.get("light", -1))])
	# Блестящие нитки (PROTO 154): тоже байт на игрока, всегда; лишние биты не едут.
	var shiny: Array = [{"slot": 0, "peer": 1, "uid": 0, "look": 0, "nick": "Хост", "chest": HEART, "shine": 0xFF}]
	var shiny_b: PackedByteArray = NetCodec.encode_roster(shiny)
	var shiny_back: Dictionary = NetCodec.decode_roster(shiny_b)[0]
	ok("ROSTER: блестящие нитки — байт на игрока: с ними и без кадр одной длины, чужие биты не едут",
			shiny_b.size() == worn_b.size() and int(shiny_back["shine"]) == 0x1F and int(shiny_back["light"]) == 0
			and int(NetCodec.decode_roster(bare_b)[0]["shine"]) == 0, "%d Б, нитки %d" % [shiny_b.size(), int(shiny_back.get("shine", -1))])
	# Наряд работникам (PROTO 157): блок, как у рисунка, — 28 Б или ничего; мусор не едет; метка
	# хозяина — два байта всегда, по ней клиент узнаёт работников игрока.
	var crewed: Array = [{"slot": 0, "peer": 1, "uid": 0, "look": 0, "nick": "Хост", "crew": STRIPES, "otag": 0x1234}]
	var crewed_b: PackedByteArray = NetCodec.encode_roster(crewed)
	var crewed_back: Dictionary = NetCodec.decode_roster(crewed_b)[0]
	var junk_crew: Array = [{"slot": 0, "peer": 1, "uid": 0, "look": 0, "nick": "Хост", "crew": "не рисунок"}]
	ok("ROSTER: наряд работникам — %d Б на игрока, без него ничего; метка хозяина едет; мусор вместо наряда не едет" % Atelier.WIRE_BYTES,
			crewed_b.size() - bare_b.size() == Atelier.WIRE_BYTES and String(crewed_back["crew"]) == STRIPES
			and int(crewed_back["otag"]) == 0x1234 and String(NetCodec.decode_roster(bare_b)[0]["crew"]) == ""
			and int(NetCodec.decode_roster(bare_b)[0]["otag"]) == 0xFFFF and NetCodec.encode_roster(junk_crew) == bare_b,
			"%d и %d Б" % [bare_b.size(), crewed_b.size()])
	# Шапка (PROTO 158): блок, как у рисунка, — 16 Б или ничего; мусор не едет.
	var hatted: Array = [{"slot": 0, "peer": 1, "uid": 0, "look": 0, "nick": "Хост", "hat": CROWN}]
	var hatted_b: PackedByteArray = NetCodec.encode_roster(hatted)
	var junk_hat: Array = [{"slot": 0, "peer": 1, "uid": 0, "look": 0, "nick": "Хост", "hat": HEART}]
	ok("ROSTER: шапка — %d Б на игрока, без неё ничего; мусор и запись рисунка вместо шапки не едут" % Atelier.HAT_WIRE_BYTES,
			hatted_b.size() - bare_b.size() == Atelier.HAT_WIRE_BYTES and Atelier.HAT_WIRE_BYTES == 16
			and String(NetCodec.decode_roster(hatted_b)[0]["hat"]) == CROWN and String(NetCodec.decode_roster(bare_b)[0]["hat"]) == ""
			and NetCodec.encode_roster(junk_hat) == bare_b, "%d и %d Б" % [bare_b.size(), hatted_b.size()])
	# Метка игрока (PlayerTag): двенадцать шестнадцатеричных знаков или ничего.
	var tagged: Array = [{"slot": 0, "peer": 1, "uid": 0, "look": 0, "nick": "Хост", "tag": "00ff00ff00ff"}]
	var tagged_b: PackedByteArray = NetCodec.encode_roster(tagged)
	ok("ROSTER: метка — %d Б на игрока, без метки — один байт" % PlayerTag.LEN,
			tagged_b.size() - bare_b.size() == PlayerTag.LEN and String(NetCodec.decode_roster(tagged_b)[0]["tag"]) == "00ff00ff00ff"
			and String(NetCodec.decode_roster(bare_b)[0]["tag"]) == "")
	var bad_tags: Array = []
	for junk_tag in ["короткая", "0123456789AB", "0123456789abc", "nick:Борис", "0123456789ag"]:
		bad_tags.append(NetCodec.encode_roster([{"slot": 0, "peer": 1, "uid": 0, "look": 0, "nick": "Хост", "tag": junk_tag}]) == bare_b)
	ok("ROSTER: мусор вместо метки в список не попадает", not bad_tags.has(false), str(bad_tags))
	ok("ROSTER: метка чужой длины или не из тех знаков → null",
			NetCodec.decode_roster(odd + tail + PackedByteArray([3, 0x61, 0x62, 0x63])) == null
			and NetCodec.decode_roster(odd + tail + PackedByteArray([12]) + "0123456789AZ".to_utf8_buffer()) == null
			and NetCodec.decode_roster(odd + tail + PackedByteArray([12]) + "0123456789ab".to_utf8_buffer()) != null)
	var all_cells: PackedByteArray = Atelier.blank()
	for i in Atelier.CELLS:
		all_cells[i] = i % 16
	ok("рисунок для сети: две клетки на байт туда-обратно; чужая длина — пустой холст",
			Atelier.unpack(Atelier.pack(all_cells)) == all_cells and Atelier.pack(Atelier.blank()).is_empty()
			and Atelier.used(Atelier.unpack(PackedByteArray([1, 2, 3]))) == 0
			and Atelier.clean(HEART) == HEART and Atelier.clean("zz") == "" and Atelier.clean(HEART.to_upper()) == HEART)

	# Тайлы и вода
	var idx: PackedInt32Array = PackedInt32Array([0, 1, 115199, 0xFFFFFF])
	var val: PackedByteArray = PackedByteArray([0, 255, 31, 7])
	var cells: Dictionary = NetCodec.decode_cells(NetCodec.encode_cells(idx, val))
	ok("TILES/FLUID туда-обратно (idx 0..2^24−1, значение 0..255)",
			cells.get("idx") == idx and cells.get("val") == val)
	ok("TILES: 4 Б на клетку + 2", NetCodec.encode_cells(idx, val).size() == 2 + 4 * idx.size())
	ok("TILES пустой", NetCodec.decode_cells(NetCodec.encode_cells(PackedInt32Array(), PackedByteArray())).get("idx", null) == PackedInt32Array())
	ok("TILES неверной длины → {}", NetCodec.decode_cells(PackedByteArray([2, 0, 1, 2, 3])).is_empty())

	# Машины, сущности
	var st: Dictionary = {"kind": "belt", "cell": Vector2i(3, 4), "items": [[1, 0.5]]}
	ok("MACHINE_ADD туда-обратно", NetCodec.decode_machine_add(NetCodec.encode_machine_add(st)) == st)
	ok("MACHINE_DEL u32", NetCodec.decode_u32(NetCodec.encode_u32(0xFFFFFFFF)) == 0xFFFFFFFF and NetCodec.decode_u32(PackedByteArray([1])) == -1)
	var ml: Array = [[0, PackedByteArray()], [115199, PackedByteArray([1, 2, 3, 4, 5, 6])]]
	ok("MACHINES туда-обратно", NetCodec.decode_machines(NetCodec.encode_machines(ml)) == ml)
	ok("MACHINES обрезанный → null", NetCodec.decode_machines(NetCodec.encode_machines(ml).slice(0, 9)) == null)
	var sp: Dictionary = NetCodec.decode_spawn(NetCodec.encode_spawn(2, 65535, {"kind": "doppel", "name": "Аня"}))
	ok("SPAWN туда-обратно", sp.get("kind") == 2 and sp.get("id") == 65535 and sp.get("data") == {"kind": "doppel", "name": "Аня"})
	ok("DESPAWN туда-обратно", NetCodec.decode_despawn(NetCodec.encode_despawn(1, 300)) == {"kind": 1, "id": 300})

	# Состояние 20 Гц
	var pl: Dictionary = {"slot": 3, "pos": Vector2(10239.75, 0.25), "vel": Vector2(248, -520),
			"flags": NetCodec.PF_FACING_LEFT | NetCodec.PF_DEAD | NetCodec.PF_ROLLCALL | NetCodec.PF_BIRD, "hp": 1.0,
			"mine_cell": 115199,
			"mine": 0.0, "held": 255, "anim": 1.0, "noise": 255.0,
			"flags2": NetCodec.PF2_GLIDE | NetCodec.PF2_ELYTRA | (3 << NetCodec.PF2_PICK_SHIFT),   # кристальная кирка-коготь
			"form": 1,   # мышка (мышиное зелье, ADR-029): Player.FORM_MOUSE
			"house": NetCodec.HOUSE_CABIN}   # в гостях в каюте котолёта (#1044)
	var ph: Dictionary = {"id": 65535, "pos": Vector2(0.0, 2880.0), "vel": Vector2(-2048.0, 2032.0),
			"kind": 7, "state": 3, "facing_left": true, "frozen": false, "stunned": true, "hp": 0.0,
			"stun": 12.75, "flags": 255}
	var it: Dictionary = {"id": 1, "pos": Vector2(5000.5, 1440.25), "vel": Vector2(160.0, -320.0)}
	var sb: PackedByteArray = NetCodec.encode_state(65535, [pl, pl], [ph], [it, it, it])
	ok("STATE: 5 + 21·nP + 12·nF + 8·nI", sb.size() == 5 + 2 * 21 + 12 + 3 * 8, "%d Б" % sb.size())
	# Ночные птицы (Msg.BIRDS): строки туда-обратно, пустой кадр, битый кадр.
	var birds: Array = [{"id": 65535, "pos": Vector2(10239.75, 0.25), "facing_left": true,
			"swoop": false, "hurt": true}, {"id": 1, "pos": Vector2(0.0, 2879.75),
			"facing_left": false, "swoop": true, "hurt": false}]
	var bb: PackedByteArray = NetCodec.encode_birds(birds)
	ok("BIRDS: 1 + 7·n", bb.size() == 1 + 2 * NetCodec.BIRD_BYTES, "%d Б" % bb.size())
	ok("птицы туда-обратно", NetCodec.decode_birds(bb) == birds, str(NetCodec.decode_birds(bb)))
	ok("пустой кадр птиц — 1 Б, ноль строк", NetCodec.encode_birds([]).size() == 1
			and (NetCodec.decode_birds(NetCodec.encode_birds([])) as Array).is_empty())
	ok("битый кадр птиц — null", NetCodec.decode_birds(bb.slice(0, 5)) == null)
	# Котики-мобы и звёздочки (Msg.MOBS).
	var mobs: Array = [{"kind": 0, "id": 65535, "pos": Vector2(10239.75, 0.25), "flags": 255},
			{"kind": 1, "id": 2, "pos": Vector2(800.5, 700.0), "flags": 8}]
	# Третья строка — мячик (ToyBall, ADR-022): та же строка звёздочки с флагом «мячик», лежит;
	# последний байт — его цвета с нашивки бросившего (#1047): синий с жёлтым боком.
	# Четвёртая — склянка воды (#1058): флаг «склянка», остальное как у звёздочки.
	# Третья с конца — баскетбольный мяч (#1533, PROTO 170): мячик с флагом «баскетбольный», цветов нет.
	var stars: Array = [{"id": 7, "pos": Vector2(812.25, 690.0), "vel": Vector2(-188.0, 12.0), "reflected": true, "stuck": false,
			"ball": false, "flask": false, "basket": false, "paint": 0},
			{"id": 8, "pos": Vector2(0.0, 2879.75), "vel": Vector2(508.0, -508.0), "reflected": false, "stuck": true,
			"ball": false, "flask": false, "basket": false, "paint": 0},
			{"id": 3, "pos": Vector2(900.0, 480.5), "vel": Vector2(120.0, -200.0), "reflected": false, "stuck": false,
			"ball": true, "flask": false, "basket": true, "paint": 0},
			{"id": 2, "pos": Vector2(700.25, 500.0), "vel": Vector2(300.0, -88.0), "reflected": false, "stuck": false,
			"ball": false, "flask": true, "basket": false, "paint": 0},
			{"id": 1, "pos": Vector2(640.5, 512.0), "vel": Vector2(-248.0, -300.0), "reflected": false, "stuck": true,
			"ball": true, "flask": false, "basket": false, "paint": 11 | (6 << 4)}]
	var mb: PackedByteArray = NetCodec.encode_mobs(mobs, stars)
	ok("MOBS: 2 + 8·n + 10·m", mb.size() == 2 + 2 * NetCodec.MOB_BYTES + 5 * 10 and NetCodec.STAR_BYTES == 10, "%d Б" % mb.size())
	ok("баскетбольный мяч: флаг 16 в байте флагов строки мячика, у простого мячика его нет",
			bool((NetCodec.decode_mobs(mb)["stars"] as Array)[2]["basket"]) and bool((NetCodec.decode_mobs(mb)["stars"] as Array)[2]["ball"])
			and not bool((NetCodec.decode_mobs(mb)["stars"] as Array)[4]["basket"]))
	var plain_star: Dictionary = (stars[0] as Dictionary).duplicate()
	plain_star.erase("paint")
	ok("мячик: цвета — последний байт строки звёздочки; без поля — 0, мячик прежний",
			mb[mb.size() - 1] == (11 | (6 << 4))
			and int((NetCodec.decode_mobs(NetCodec.encode_mobs([], [plain_star]))["stars"] as Array)[0]["paint"]) == 0)
	ok("мобы и звёздочки туда-обратно", NetCodec.decode_mobs(mb) == {"mobs": mobs, "stars": stars},
			str(NetCodec.decode_mobs(mb)))
	ok("пустой кадр мобов — 2 Б", NetCodec.encode_mobs([], []).size() == 2
			and (NetCodec.decode_mobs(NetCodec.encode_mobs([], []))["mobs"] as Array).is_empty())
	ok("битый кадр мобов — null", NetCodec.decode_mobs(mb.slice(0, 7)) == null)
	var sd: Dictionary = NetCodec.decode_state(sb)
	ok("STATE разобран", sd.size() == 4 and sd["players"].size() == 2 and sd["phantoms"].size() == 1 and sd["items"].size() == 3)
	if sd.size() == 4:
		ok("игрок туда-обратно (граница мира, скорость, флаги, клетка копки, ступень кирки, форма)", sd["players"][0] == pl
				and (int(sd["players"][0]["flags2"]) & NetCodec.PF2_PICK_MASK) >> NetCodec.PF2_PICK_SHIFT == 3
				and int(sd["players"][0]["form"]) == 1, str(sd["players"][0]))
		# Мышиное зелье (ADR-029): форма героя — последний байт строки игрока; без поля — котик.
		var cat_row: Dictionary = pl.duplicate()
		cat_row.erase("form")
		ok("STATE: форма героя — предпоследний байт строки игрока; строка без формы — котик",
				sb[3 + NetCodec.PLAYER_BYTES - 2] == 1 and NetCodec.FORM_MASK == 15
				and int(NetCodec.decode_state(NetCodec.encode_state(0, [cat_row], [], []))["players"][0]["form"]) == 0)
		# Дом героя (#1044): последний байт строки — каюта, номер дома, а без поля — «ни в каком».
		var house_row: Dictionary = pl.duplicate()
		house_row["house"] = 254
		var street_row: Dictionary = pl.duplicate()
		street_row.erase("house")
		ok("STATE: дом героя — последний байт строки игрока: каюта, номер дома, без поля — на улице",
				sb[3 + NetCodec.PLAYER_BYTES - 1] == NetCodec.HOUSE_CABIN
				and int(NetCodec.decode_state(NetCodec.encode_state(0, [house_row], [], []))["players"][0]["house"]) == 254
				and int(NetCodec.decode_state(NetCodec.encode_state(0, [street_row], [], []))["players"][0]["house"])
				== NetCodec.HOUSE_NONE)
		ok("фантом туда-обратно (вид 7, состояние 3, скорость ±2048/16)", sd["phantoms"][0] == ph,
				str(sd["phantoms"][0]))
		ok("предмет туда-обратно", sd["items"][2] == it, str(sd["items"][2]))
		ok("tick u16", sd["tick"] == 65535)
	var clamp_p: Dictionary = NetCodec.decode_state(NetCodec.encode_state(0, [{"pos": Vector2(-50, 99999), "vel": Vector2(99999, -99999),
			"mine_cell": -1, "hp": 7.0}], [], []))["players"][0]
	ok("игрок: позиция и скорость обрезаются, «нет клетки» = NO_CELL",
			clamp_p["pos"] == Vector2(0, 65535 / NetCodec.POS_SCALE) and clamp_p["vel"] == Vector2(32767, -32768)
			and clamp_p["mine_cell"] == NetCodec.NO_CELL and clamp_p["hp"] == 1.0, str(clamp_p))
	var prec: float = 0.0
	for x in [0.1, 17.37, 5123.49, 10239.9]:
		var q: Vector2 = NetCodec.decode_state(NetCodec.encode_state(0, [], [], [{"pos": Vector2(x, x / 4.0)}]))["items"][0]["pos"]
		prec = maxf(prec, maxf(absf(q.x - x), absf(q.y - x / 4.0)))
	ok("точность позиции ≤ 1/8 px", prec <= 0.125 + 1e-6, "%.3f px" % prec)
	ok("STATE битый → {}", NetCodec.decode_state(sb.slice(0, sb.size() - 1)).is_empty() and NetCodec.decode_state(PackedByteArray([0, 0])).is_empty())
	ok("STATE пустой", NetCodec.decode_state(NetCodec.encode_state(1, [], [], [])).get("tick") == 1)

	# Свой герой
	# Подарки рассвета (Perks): три подарка из восьми и «подарок ждёт» — в двух байтах (PROTO
	# 110: восьмому подарку, «Огнеупорным усам», в прежнем одном байте не хватило места).
	var gifts: int = Perks.pack((1 << Perks.index_of(Perks.SPRING)) | (1 << Perks.index_of(Perks.LIVES))
			| (1 << Perks.index_of(Perks.FIREPROOF)), true)
	var own: Dictionary = {"hp": 0.0, "flags": NetCodec.OF_STUN | NetCodec.OF_SLEEP, "gifts": gifts,
			"emp_cd": 8.0, "seq_ack": 65535, "fatigue": 87.0, "bed": true, "form": 1}   # мышка
	var ob: PackedByteArray = NetCodec.encode_own(own)
	ok("OWN без поправки — 9 Б (с усталостью, сном и формой героя), туда-обратно", ob.size() == 9 and NetCodec.decode_own(ob) == own,
			str(NetCodec.decode_own(ob)))
	# Мышиное зелье (ADR-029, PROTO 111): «ты мышка» — байт формы, последний перед поправкой.
	var cat_own: Dictionary = own.duplicate()
	cat_own.erase("form")
	ok("OWN: форма героя — байт 8; пакет без формы — котик", ob[8] == 1
			and int(NetCodec.decode_own(NetCodec.encode_own(cat_own))["form"]) == 0
			and NetCodec.encode_own(cat_own)[8] == 0)
	# Этап К2 (PROTO 112): форма 2 — мышка, у которой срок зелья вышел в тесном лазе.
	var tight_own: Dictionary = own.duplicate()
	tight_own["form"] = 2
	var tight_row: Dictionary = {"slot": 1, "form": 2}
	ok("форма «мышка без срока» (2) — туда-обратно в OWN и в строке игрока",
			int(NetCodec.decode_own(NetCodec.encode_own(tight_own))["form"]) == 2
			and int(NetCodec.decode_state(NetCodec.encode_state(0, [tight_row], [], []))["players"][0]["form"]) == 2)
	# Этап К3 (PROTO 128): формы 3 и 4 — саламандра по огненному зелью и саламандра в лаве без срока.
	var fire_ok: bool = true
	for f in [3, 4]:
		var fire_own: Dictionary = own.duplicate()
		fire_own["form"] = f
		fire_ok = fire_ok and int(NetCodec.decode_own(NetCodec.encode_own(fire_own))["form"]) == f \
				and int(NetCodec.decode_state(NetCodec.encode_state(0, [{"slot": 1, "form": f}], [], []))["players"][0]["form"]) == f
	ok("формы «саламандра» (3) и «саламандра в лаве без срока» (4) — туда-обратно в OWN и в строке игрока",
			fire_ok and 4 <= NetCodec.FORM_MASK)
	# Этап К3 (PROTO 129): формы 5 и 6 — пингвин по ледяному зелью и пингвин под водой без срока.
	var ice_ok: bool = true
	for f in [5, 6]:
		var ice_own: Dictionary = own.duplicate()
		ice_own["form"] = f
		ice_ok = ice_ok and int(NetCodec.decode_own(NetCodec.encode_own(ice_own))["form"]) == f \
				and int(NetCodec.decode_state(NetCodec.encode_state(0, [{"slot": 1, "form": f}], [], []))["players"][0]["form"]) == f
	ok("формы «пингвин» (5) и «пингвин под водой без срока» (6) — туда-обратно в OWN и в строке игрока",
			ice_ok and 6 <= NetCodec.FORM_MASK)
	# Этап К3 (PROTO 130): форма 7 — крот по горному зелью (последнее место в FORM_MASK).
	var mole_own: Dictionary = own.duplicate()
	mole_own["form"] = 7
	ok("форма «крот» (7) — туда-обратно в OWN и в строке игрока",
			int(NetCodec.decode_own(NetCodec.encode_own(mole_own))["form"]) == 7
			and int(NetCodec.decode_state(NetCodec.encode_state(0, [{"slot": 1, "form": 7}], [], []))["players"][0]["form"]) == 7
			and 7 <= NetCodec.FORM_MASK)
	# Этап К3 (PROTO 131): форма 8 — улитка по грибному зелью; байт формы — четыре бита.
	var snail_own: Dictionary = own.duplicate()
	snail_own["form"] = 8
	ok("форма «улитка» (8) — туда-обратно в OWN и в строке игрока; маска формы — четыре бита",
			int(NetCodec.decode_own(NetCodec.encode_own(snail_own))["form"]) == 8
			and int(NetCodec.decode_state(NetCodec.encode_state(0, [{"slot": 1, "form": 8}], [], []))["players"][0]["form"]) == 8
			and NetCodec.FORM_MASK == 15)
	# Этап К3 (PROTO 132): форма 9 — мячик по городскому зелью.
	var ball_own: Dictionary = own.duplicate()
	ball_own["form"] = 9
	ok("форма «мячик» (9) — туда-обратно в OWN и в строке игрока",
			int(NetCodec.decode_own(NetCodec.encode_own(ball_own))["form"]) == 9
			and int(NetCodec.decode_state(NetCodec.encode_state(0, [{"slot": 1, "form": 9}], [], []))["players"][0]["form"]) == 9
			and 9 <= NetCodec.FORM_MASK)
	# Лесное зелье (PROTO 164, ADR-029 § 21): форма 12 — белка (10 и 11 — за ящерицей Костяного
	# края); со сроком от брызг склянки — тоже.
	var squirrel_own: Dictionary = own.duplicate()
	squirrel_own["form"] = 12
	var squirrel_short: int = 12 | NetCodec.FORM_SHORT
	ok("форма «белка» (12) — туда-обратно в OWN и в строке игрока, и с битом короткого срока",
			int(NetCodec.decode_own(NetCodec.encode_own(squirrel_own))["form"]) == 12
			and int(NetCodec.decode_state(NetCodec.encode_state(0, [{"slot": 1, "form": 12}], [], []))["players"][0]["form"]) == 12
			and int(NetCodec.decode_state(NetCodec.encode_state(0, [{"slot": 1, "form": squirrel_short}], [], []))["players"][0]["form"]) == squirrel_short
			and 12 <= NetCodec.FORM_MASK)
	# Песчаное зелье (PROTO 166, ADR-029 § 22): форма 10 — ящерица-песчанка, 11 — она же без срока в
	# песке; со сроком от брызг склянки — тоже.
	var lizard_own: Dictionary = own.duplicate()
	lizard_own["form"] = 10
	var lizard_short: int = 10 | NetCodec.FORM_SHORT
	ok("формы «ящерица» (10) и «в песке без срока» (11) — туда-обратно в OWN и в строке игрока, и с битом короткого срока",
			int(NetCodec.decode_own(NetCodec.encode_own(lizard_own))["form"]) == 10
			and int(NetCodec.decode_state(NetCodec.encode_state(0, [{"slot": 1, "form": 11}], [], []))["players"][0]["form"]) == 11
			and int(NetCodec.decode_state(NetCodec.encode_state(0, [{"slot": 1, "form": lizard_short}], [], []))["players"][0]["form"]) == lizard_short
			and 11 <= NetCodec.FORM_MASK)
	# Этап К4 (PROTO 133): бит короткого срока — превращение от брызг склянки зелья.
	var short_form: int = 1 | NetCodec.FORM_SHORT
	var short_own: Dictionary = own.duplicate()
	short_own["form"] = short_form
	ok("бит «короткий срок» над формой — туда-обратно в OWN и в строке игрока; форма под ним та же",
			int(NetCodec.decode_own(NetCodec.encode_own(short_own))["form"]) == short_form
			and int(NetCodec.decode_state(NetCodec.encode_state(0, [{"slot": 1, "form": short_form}], [], []))["players"][0]["form"]) == short_form
			and (short_form & NetCodec.FORM_MASK) == 1 and NetCodec.FORM_SHORT > NetCodec.FORM_MASK)
	# PROTO 197: голова смеси (§ 24) — три старших бита байта формы (PotionMix.head_code, 1…7).
	var mix_bad: PackedStringArray = PackedStringArray()
	for f in [1, 3, 5, 7, 8, 9, 10, 12]:
		for code in range(1, 8):
			var mixed: int = int(f) | NetCodec.FORM_SHORT | (code << NetCodec.FORM_HEAD_SHIFT)
			var mix_own: Dictionary = own.duplicate()
			mix_own["form"] = mixed
			if int(NetCodec.decode_own(NetCodec.encode_own(mix_own))["form"]) != mixed \
					or int(NetCodec.decode_state(NetCodec.encode_state(0, [{"slot": 1, "form": mixed}], [], []))["players"][0]["form"]) != mixed \
					or (mixed & NetCodec.FORM_HEAD_MASK) >> NetCodec.FORM_HEAD_SHIFT != code or (mixed & NetCodec.FORM_MASK) != int(f):
				mix_bad.append("%d+%d" % [f, code])
	ok("голова смеси — в том же байте формы, туда-обратно в OWN и в строке игрока: все 56 пар", mix_bad.is_empty(), ", ".join(mix_bad))
	var word: int = ob.decode_u16(2)
	ok("OWN: подарки рассвета — в байтах 2–3 (маска и «ждёт»), восьмой подарок на месте",
			word == gifts and Perks.pending_of(word) and Perks.count(Perks.mask_of(word)) == 3
			and Perks.has(Perks.mask_of(word), Perks.FIREPROOF) and (ob[1] & 1) == 0, "слово %d, флаги %d" % [word, ob[1]])
	var plain: Dictionary = own.duplicate()
	plain.erase("gifts")
	ok("OWN без поля подарков: слово — ноль, подарков нет",
			NetCodec.encode_own(plain).decode_u16(2) == 0 and int(NetCodec.decode_own(NetCodec.encode_own(plain))["gifts"]) == 0)
	# Маска подарков вмещает весь список и «ждёт» отдельно от него; пятнадцать подарков — предел.
	var all_gifts: int = (1 << Perks.LIST.size()) - 1
	ok("подарки: весь список и «ждёт» — туда-обратно; в двух байтах места на пятнадцать",
			Perks.mask_of(Perks.pack(all_gifts, true)) == all_gifts and Perks.pending_of(Perks.pack(all_gifts, true))
			and not Perks.pending_of(Perks.pack(all_gifts, false)) and Perks.LIST.size() == 8 and Perks.LIST.size() <= 15
			and Perks.pack(all_gifts, true) <= 0xFFFF)
	# Перо ночной птицы (ADR-025): «птичка» — бит 0 флагов OWN и бит 2 флагов игрока в STATE.
	var bird_own: Dictionary = own.duplicate()
	bird_own["flags"] = int(own["flags"]) | NetCodec.OF_BIRD
	var other_own: int = NetCodec.OF_DEAD | NetCodec.OF_STUN | NetCodec.OF_INVULN | NetCodec.OF_CORRECTION \
			| NetCodec.OF_SLEEP | (3 << NetCodec.OF_EPOCH_SHIFT)
	ok("OWN: «ты птичка» — бит 0 флагов, туда-обратно, остальные флаги не задевает",
			NetCodec.decode_own(NetCodec.encode_own(bird_own)) == bird_own and (NetCodec.OF_BIRD & other_own) == 0)
	var other_state: int = NetCodec.PF_FACING_LEFT | NetCodec.PF_ON_GROUND | NetCodec.PF_DEAD | NetCodec.PF_SPRINT \
			| NetCodec.PF_STUN | NetCodec.PF_HIT | NetCodec.PF_ROLLCALL
	ok("STATE: «птичка» — свободный бит флагов игрока, с остальными не пересекается",
			NetCodec.PF_BIRD < 256 and (NetCodec.PF_BIRD & other_state) == 0 and (NetCodec.PF_BIRD | other_state) == 255)
	var own2: Dictionary = own.duplicate()
	own2["correction"] = Vector2(10240, 2880)
	var ob2: PackedByteArray = NetCodec.encode_own(own2)
	ok("OWN с поправкой — 13 Б, туда-обратно", ob2.size() == 13 and NetCodec.decode_own(ob2) == own2)
	ok("OWN: флаг поправки без поправки → {}", NetCodec.decode_own(ob2.slice(0, 9)).is_empty())
	ok("OWN прежней раскладки (8 и 12 Б) не читается", NetCodec.decode_own(ob.slice(0, 8)).is_empty()
			and NetCodec.decode_own(ob2.slice(0, 12)).is_empty())

	# Ввод клиента
	var keys: Dictionary = {KEY_A: true, KEY_SPACE: true, KEY_G: true, KEY_S: true, KEY_D: false}
	var mask: int = NetCodec.keys_mask(keys, {MOUSE_BUTTON_RIGHT: true}, true)
	var back: Dictionary = NetCodec.mask_to_input(mask)
	ok("клавиши → маска → шов ввода", back["keys"][KEY_A] and back["keys"][KEY_SPACE] and back["keys"][KEY_G]
			and not back["keys"][KEY_D] and back["mouse_buttons"][MOUSE_BUTTON_RIGHT]
			and not back["mouse_buttons"][MOUSE_BUTTON_LEFT] and (mask >> NetCodec.BIT_WINDOW) & 1 == 1)
	ok("клавиша вне KEY_BITS по сети не ходит", NetCodec.key_bit(KEY_S) == -1)
	ok("X — бит забора в конце KEY_BITS", NetCodec.key_bit(KEY_X) == NetCodec.KEY_BITS.size() - 1
			and NetCodec.KEY_BITS[NetCodec.key_bit(KEY_X)] == KEY_X
			and NetCodec.key_bit(KEY_X) < NetCodec.BIT_LMB)
	ok("BIT_X — место X в маске; флаг IF_TOUCH не задевает эпоху, полёт и гондолу",
			NetCodec.BIT_X == NetCodec.key_bit(KEY_X)
			and NetCodec.IF_TOUCH & (NetCodec.IF_FACING_LEFT | NetCodec.IF_ON_GROUND | (3 << NetCodec.IF_EPOCH_SHIFT)
			| NetCodec.IF_GLIDE | NetCodec.IF_RIDE) == 0 and NetCodec.IF_TOUCH < 256)
	var xmask: int = NetCodec.keys_mask({KEY_X: true})
	var xback: Dictionary = NetCodec.mask_to_input(xmask)
	ok("X туда-обратно: бит 12, шов ввода, ЛКМ и окно молчат",
			xmask == (1 << NetCodec.key_bit(KEY_X)) and xback["keys"][KEY_X]
			and not xback["keys"][KEY_G] and not xback["mouse_buttons"][MOUSE_BUTTON_LEFT]
			and not xback["mouse_buttons"][MOUSE_BUTTON_RIGHT]
			and (xmask >> NetCodec.BIT_WINDOW) & 1 == 0 and (xmask >> NetCodec.BIT_LMB) & 1 == 0)
	# «В гостях» (#949): старший бит маски клавиш — не клавиша, не кнопка мыши и не окно; пакет
	# ввода несёт его туда-обратно, шов ввода о нём не знает; флаг состояния — в своём бите.
	var in_mask: int = NetCodec.keys_mask({KEY_A: true}, {}, false, true)
	var in_back: Dictionary = NetCodec.mask_to_input(in_mask)
	var in_pkt: Dictionary = NetCodec.decode_input(NetCodec.encode_input({"seq": 1, "keys": in_mask}))
	ok("бит «в гостях»: в маске ввода старший, клавиши и кнопки не задеты, пакет несёт его целиком",
			in_mask == (1 << NetCodec.BIT_INSIDE) | (1 << NetCodec.key_bit(KEY_A))
			and NetCodec.BIT_INSIDE >= NetCodec.KEY_BITS_HI_FROM + NetCodec.KEY_BITS_HI.size()
			and NetCodec.BIT_INSIDE < 32 and in_back["keys"][KEY_A] and not in_back["keys"][KEY_F]
			and not in_back["mouse_buttons"][MOUSE_BUTTON_LEFT] and int(in_pkt["keys"]) == in_mask
			and NetCodec.keys_mask({KEY_A: true}) == (1 << NetCodec.key_bit(KEY_A)),
			"маска %x" % in_mask)
	# «Малое тело» (мышиное зелье, ADR-029, этап К2): владелец-мышка говорит хосту битом 30,
	# что ещё не вырос. Это тоже не клавиша; с битом «в гостях» не пересекается.
	var small_mask: int = NetCodec.keys_mask({KEY_D: true}, {}, false, false, true)
	var small_back: Dictionary = NetCodec.mask_to_input(small_mask)
	var small_pkt: Dictionary = NetCodec.decode_input(NetCodec.encode_input({"seq": 2, "keys": small_mask}))
	ok("бит «малое тело»: свой бит маски ввода, клавиши не задеты, пакет несёт его целиком",
			small_mask == (1 << NetCodec.BIT_SMALL) | (1 << NetCodec.key_bit(KEY_D))
			and NetCodec.BIT_SMALL != NetCodec.BIT_INSIDE and NetCodec.BIT_SMALL < 32
			and NetCodec.BIT_SMALL >= NetCodec.KEY_BITS_HI_FROM + NetCodec.KEY_BITS_HI.size()
			and small_back["keys"][KEY_D] and not small_back["keys"][KEY_F] and int(small_pkt["keys"]) == small_mask
			and NetCodec.keys_mask({}, {}, false, true, true) == (1 << NetCodec.BIT_INSIDE) | (1 << NetCodec.BIT_SMALL),
			"маска %x" % small_mask)
	ok("флаг состояния «в гостях» не задевает остальные флаги второго байта", NetCodec.PF2_INSIDE < 256
			and NetCodec.PF2_INSIDE & (NetCodec.PF2_GLIDE | NetCodec.PF2_ELYTRA | NetCodec.PF2_BOOST | NetCodec.PF2_SLEEP
			| NetCodec.PF2_TIRED | NetCodec.PF2_PICK_MASK) == 0)
	var pr: int = 0
	for i in 17:
		pr = NetCodec.presses_bump(pr, 2)
	ok("счётчик нажатий V: 17 → 1 (по модулю 16), соседи не тронуты",
			NetCodec.presses_get(pr, 2) == 1 and NetCodec.presses_get(pr, 0) == 0 and NetCodec.presses_get(pr, 3) == 0)
	var inp: Dictionary = {"seq": 65535, "keys": mask, "mouse": Vector2(10239.75, 2879.5), "slot": 9,
			"presses": 0xFFFF, "pos": Vector2(5000.125, 1400.5), "vel": Vector2(-248, 520), "flags": 3}
	var ib: PackedByteArray = NetCodec.encode_input(inp)
	ok("INPUT — 26 Б, туда-обратно", ib.size() == 26 and NetCodec.decode_input(ib) == inp, str(NetCodec.decode_input(ib)))
	ok("INPUT не 26 Б → {}", NetCodec.decode_input(ib.slice(0, 25)).is_empty())

	# Глобальное
	var gl: Dictionary = {"time": 0.5, "day": 65535, "state": 2, "city": 0x8000 | 999, "stage": 4,
			"relay_active": true, "relay_timer": 180.0, "tasks_done": 3, "tasks_total": 12, "threat": 1,
			"threat_budget": 7.25, "brownout": false, "hash": 0xFFFFFFFF, "game_time": 3600.5,
			"core_arcs": 0, "core_cell": Vector2i(-1, -1),
			"signal_sends": 65535, "base_mark": Vector2i(639, 179), "base_mark_set": true,
			"raid_phase": 2, "raid_number": 7, "raid_target": Vector2i(400, 120),
			"raid_reward_id": 3, "raid_remain": 12.5, "daily": 0xFFFF, "neighbour": 2,
			"nights": 1234, "skipped": false, "bonus": 3}
	var gl_none: Dictionary = gl.duplicate()
	gl_none["base_mark"] = Vector2i(-1, -1)
	gl_none["base_mark_set"] = false
	gl_none["signal_sends"] = 0
	gl_none["skipped"] = true
	gl_none["bonus"] = 0
	var gb: PackedByteArray = NetCodec.encode_global(gl)
	ok("GLOBAL — %d Б, туда-обратно" % NetCodec.GLOBAL_BYTES, gb.size() == NetCodec.GLOBAL_BYTES and NetCodec.decode_global(gb) == gl,
			str(NetCodec.decode_global(gb)))
	var gbn: PackedByteArray = NetCodec.encode_global(gl_none)
	ok("GLOBAL без метки: 0xFFFF, счётчик 0", gbn.size() == NetCodec.GLOBAL_BYTES
			and NetCodec.decode_global(gbn) == gl_none, str(NetCodec.decode_global(gbn)))

	# События
	var ev: Dictionary = NetCodec.decode_event(NetCodec.encode_sound(Vector2(100, 200), 255, -128.0, 2.55))
	ok("EVENT звук туда-обратно", ev.get("type") == NetCodec.Ev.SOUND and ev.get("sound") == 255
			and ev.get("volume_db") == -128.0 and absf(float(ev.get("pitch", 0)) - 2.55) < 0.001
			and ev.get("pos") == Vector2(100, 200))
	var col: Color = Color8(255, 128, 64, 255)
	var en: Dictionary = NetCodec.decode_event(NetCodec.encode_notify(Vector2(8, 9), "Рядом нет вентиляции", col))
	ok("EVENT уведомление (UTF-8, цвет, без иконки)", en.get("text") == "Рядом нет вентиляции"
			and en.get("color") == col and int(en.get("icon", -1)) == 0)
	var eg: Dictionary = NetCodec.decode_event(NetCodec.encode_notify(Vector2(1, 2), "Теперь можно сделать: Стекло", col, 7))
	ok("EVENT уведомление с иконкой предмета", eg.get("text") == "Теперь можно сделать: Стекло" and int(eg.get("icon", 0)) == 7)
	ok("EVENT FX", NetCodec.decode_event(NetCodec.encode_fx(Vector2.ZERO, 3, 200)).get("arg") == 200)
	var rocks := PackedByteArray([254, 1, 5, 0, IDs.T.STONE])
	var blast_pos := Vector2(80, 112)
	var atomic: Dictionary = NetCodec.decode_event(NetCodec.encode_fx(blast_pos, NetCodec.Fx.BLAST, 128 | 7, rocks))
	ok("EVENT атомная волна сохраняет смещения породы", atomic.get("pos") == blast_pos
			and atomic.get("rocks") == rocks and atomic.get("arg") == (128 | 7))
	var plain_blast: Dictionary = NetCodec.decode_event(NetCodec.encode_fx(blast_pos, NetCodec.Fx.BLAST, 3))
	ok("EVENT обычный взрыв без хвоста породы", plain_blast.get("arg") == 3 and not plain_blast.has("rocks"))
	ok("EVENT битый → {}", NetCodec.decode_event(NetCodec.encode_notify(Vector2.ZERO, "abc", col).slice(0, 9)).is_empty())
	# MP-D (#89): удар по своему герою, таблица звуков.
	var eh: Dictionary = NetCodec.decode_event(NetCodec.encode_hit(Vector2(40, 50), Vector2(-120, 300), 0.12))
	ok("EVENT удар: отбрасывание и оглушение", eh.get("type") == NetCodec.Ev.HIT
			and eh.get("knock") == Vector2(-120, 300) and absf(float(eh.get("stun", 0)) - 0.12) < 0.001, str(eh))
	ok("EVENT удар битый → {}", NetCodec.decode_event(NetCodec.encode_hit(Vector2.ZERO, Vector2.ONE, 0.1).slice(0, 8)).is_empty())
	var er: Dictionary = NetCodec.decode_event(NetCodec.encode_rent(Vector2(40, 50), 2, 599.2))
	ok("EVENT срок проката: снаряжение и секунды (вверх до целой)", er.get("type") == NetCodec.Ev.RENT
			and int(er.get("gear", -1)) == 2 and is_equal_approx(float(er.get("sec", -1.0)), 600.0), str(er))
	ok("EVENT срок проката: 0 — прокат забрал, больше u16 — потолок",
			is_zero_approx(float(NetCodec.decode_event(NetCodec.encode_rent(Vector2.ZERO, 0, 0.0)).get("sec", -1.0)))
			and is_equal_approx(float(NetCodec.decode_event(NetCodec.encode_rent(Vector2.ZERO, 1, 1.0e6)).get("sec", -1.0)), 65535.0))
	ok("EVENT срок проката битый → {}", NetCodec.decode_event(NetCodec.encode_rent(Vector2.ZERO, 1, 5.0).slice(0, 7)).is_empty())
	# Нитка света (PROTO 103): хост говорит владельцу героя, какая нитка вшита.
	var et: Dictionary = NetCodec.decode_event(NetCodec.encode_thread(Vector2(40, 50), Atelier.LIGHT_RAINBOW))
	ok("EVENT нитка света: номер нитки; битый → {}", et.get("type") == NetCodec.Ev.THREAD
			and int(et.get("thread", -1)) == Atelier.LIGHT_RAINBOW and NetCodec.Ev.THREAD == NetCodec.Ev.RENT + 1
			and NetCodec.decode_event(NetCodec.encode_thread(Vector2.ZERO, 1) + PackedByteArray([0])).is_empty()
			and NetCodec.decode_event(NetCodec.encode_thread(Vector2.ZERO, 1).slice(0, 5)).is_empty(), str(et))
	# Запись в альбом профиля (PROTO 113): хост говорит владельцу героя, в какой альбом и что
	# записать — книга рецептов и номер края (RecipeAlbum, ADR-029).
	var ea: Dictionary = NetCodec.decode_event(NetCodec.encode_album(Vector2(60, 70), NetCodec.ALBUM_RECIPES, 5))
	ok("EVENT запись в альбом: какой альбом и что; битый → {}", ea.get("type") == NetCodec.Ev.ALBUM
			and int(ea.get("album", -1)) == NetCodec.ALBUM_RECIPES and int(ea.get("value", -1)) == 5
			and NetCodec.Ev.ALBUM == NetCodec.Ev.THREAD + 1
			and NetCodec.decode_event(NetCodec.encode_album(Vector2.ZERO, 1, 2) + PackedByteArray([0])).is_empty()
			and NetCodec.decode_event(NetCodec.encode_album(Vector2.ZERO, 1, 2).slice(0, 6)).is_empty(), str(ea))
	# Задачки заводного котика гостю (PROTO 115): хост говорит владельцу героя, какие задачки решил его пуск.
	var ek: Dictionary = NetCodec.decode_event(NetCodec.encode_tasks(Vector2(40, 50), 0x0805))
	ok("EVENT задачки котика: маска u16, старшие биты срезаны; битый → {}", ek.get("type") == NetCodec.Ev.TASKS
			and int(ek.get("tasks", -1)) == 0x0805 and NetCodec.Ev.TASKS == NetCodec.Ev.ALBUM + 1
			and int(NetCodec.decode_event(NetCodec.encode_tasks(Vector2.ZERO, 0x1FFFF)).get("tasks", -1)) == 0xFFFF
			and NetCodec.decode_event(NetCodec.encode_tasks(Vector2.ZERO, 1) + PackedByteArray([0])).is_empty()
			and NetCodec.decode_event(NetCodec.encode_tasks(Vector2.ZERO, 1).slice(0, 6)).is_empty(), str(ek))
	var snd_ok: bool = NetCodec.SOUNDS.size() <= 256
	for i in NetCodec.SOUNDS.size():
		snd_ok = snd_ok and NetCodec.sound_id(NetCodec.sound_name(i)) == i
	ok("звуки: имя ↔ id u8, неизвестный — −1 / \"\"", snd_ok and NetCodec.sound_id("нет") == -1
			and NetCodec.sound_name(255) == "")

	# Инвентарь
	var slots: Array = []
	for i in 36:
		slots.append([i % 40, i * 1000])
	slots[35] = [255, 65535]
	var inv: Dictionary = NetCodec.decode_inv(NetCodec.encode_inv(slots, 35))
	ok("INV 36 слотов без seen — 111 Б, туда-обратно", NetCodec.encode_inv(slots, 35).size() == 111
			and inv.get("slots") == slots and inv.get("selected") == 35 and inv.get("seen") == [])
	var seen: Array = [3, 9, 3, 0]
	var invs: Dictionary = NetCodec.decode_inv(NetCodec.encode_inv(slots, 2, seen))
	ok("INV хвост seen: id без нуля и повторов", NetCodec.encode_inv(slots, 2, seen).size() == 113
			and invs.get("seen") == [3, 9] and invs.get("selected") == 2)
	ok("INV: count обрезается до u16", NetCodec.decode_inv(NetCodec.encode_inv([[1, 99999]], 0))["slots"][0][1] == 65535)
	# Семечко помнит дерево (ADR-019 § 4.6, PROTO 126): хвост памяти — только у слотов с ДНК.
	var mem_dna: int = (1 << 37) | 0x0123456789
	var mem_slots: Array = [[60, 2, mem_dna], [0, 0], [60, 5], [61, 1, 0]]
	var mem: Dictionary = NetCodec.decode_inv(NetCodec.encode_inv(mem_slots, 1, [60]))
	ok("INV хвост памяти: ДНК в 38 бит у своего слота, у остальных — две графы, пустой слот и ноль — без памяти",
			NetCodec.encode_inv(mem_slots, 1, [60]).size() == 1 + 3 * 4 + 2 + 1 + 1 + NetCodec.DNA_ROW
			and mem.get("slots") == [[60, 2, mem_dna], [0, 0], [60, 5], [61, 1]] and mem.get("seen") == [60],
			str(mem.get("slots")))
	var bad_mem: PackedByteArray = NetCodec.encode_inv(mem_slots, 1)
	bad_mem[bad_mem.size() - NetCodec.DNA_ROW] = 9   # слот 9 при четырёх слотах
	var short_mem: PackedByteArray = NetCodec.encode_inv(mem_slots, 1).slice(0, -2)
	ok("INV: хвост памяти со слотом за списком и обрезанный — битый кадр", NetCodec.decode_inv(bad_mem).is_empty()
			and NetCodec.decode_inv(short_mem).is_empty())
	var chest_mem: Dictionary = NetCodec.decode_chest(NetCodec.encode_chest(77, NetCodec.CHEST_OPEN,
			[[60, 2, mem_dna], [3, 9]], {3: 4}, true))
	var chest_plain: PackedByteArray = NetCodec.encode_chest(77, NetCodec.CHEST_OPEN, [[3, 9]])
	ok("CHEST: память — флагом CHEST_DNA и хвостом перед хвостом соседа; без памяти флага нет",
			chest_mem.get("slots") == [[60, 2, mem_dna], [3, 9]] and chest_mem.get("mine") == {3: 4}
			and (int(chest_mem.get("flags", 0)) & NetCodec.CHEST_DNA) != 0
			and (NetCodec.decode_chest(chest_plain).get("flags", 0) & NetCodec.CHEST_DNA) == 0
			and chest_plain.size() == 9, str(chest_mem))

	# Команды
	var cmd: Dictionary = NetCodec.decode_cmd(NetCodec.encode_cmd(7, 65535, PackedByteArray([9, 8])))
	ok("CMD туда-обратно", cmd.get("op") == 7 and cmd.get("req") == 65535 and cmd.get("args") == PackedByteArray([9, 8]))
	ok("CMD_RESULT туда-обратно", NetCodec.decode_cmd_result(NetCodec.encode_cmd_result(5, false, "сундук далеко"))
			== {"req": 5, "ok": false, "reason": "сундук далеко"})
	var long_s: String = "Ж".repeat(200)     # 400 Б UTF-8
	var s8 = NetCodec.decode_str8(NetCodec.encode_str8(long_s))
	ok("строка u8: обрезка до 255 Б по границе символа", s8 is String and String(s8).length() == 127
			and String(s8) == "Ж".repeat(127))

	# MP-F (#92): появление фантома (SPAWN вида Ent.PHANTOM), типы — те же, что Phantom.KINDS.
	var fsp: Dictionary = {"kind": 4, "pack": 7, "name": "Ефим Л.", "pos": Vector2(5120.25, 1400.5)}
	var fsd: Dictionary = NetCodec.decode_phantom_spawn(NetCodec.encode_phantom_spawn(65535, fsp))
	ok("SPAWN фантома туда-обратно (двойник, стая, имя)", fsd.get("id") == 65535 and fsd.get("kind") == 4
			and fsd.get("pack") == 7 and fsd.get("name") == "Ефим Л." and fsd.get("pos") == fsp["pos"], str(fsd))
	ok("SPAWN чужого вида / битый → {}", NetCodec.decode_phantom_spawn(NetCodec.encode_spawn(NetCodec.Ent.ITEM, 1,
			{"kind": 0, "pos": Vector2.ZERO})).is_empty() and NetCodec.decode_phantom_spawn(
			NetCodec.encode_spawn(NetCodec.Ent.PHANTOM, 1, {"kind": 9, "pos": Vector2.ZERO})).is_empty()
			and NetCodec.decode_phantom_spawn(PackedByteArray([1, 2])).is_empty())
	var kinds_ok: bool = NetCodec.PHANTOM_KINDS == (load("res://scripts/entities/phantom.gd") as GDScript) \
			.get_script_constant_map().get("KINDS", [])
	ok("типы фантомов кодека = Phantom.KINDS (3 бита)", kinds_ok and NetCodec.PHANTOM_KINDS.size() <= 8)
	return true


## Размеры кодека против var_to_bytes(Dictionary) — таблица замера.
func _sizes() -> bool:
	print("== Замер: размер сообщений, кодек против var_to_bytes ==")
	var pl: Dictionary = {"slot": 1, "pos": Vector2(5000.25, 1400.5), "vel": Vector2(168, 0), "flags": 2,
			"hp": 0.8, "mine_cell": 56789, "mine": 0.4, "held": 9, "anim": 0.3, "noise": 14.0}
	var ph: Dictionary = {"id": 17, "pos": Vector2(5123.5, 1402.25), "vel": Vector2(32, 0), "kind": 1,
			"state": 2, "facing_left": true, "frozen": false, "stunned": false, "hp": 0.76, "stun": 0.0, "flags": 0}
	var it: Dictionary = {"id": 3, "pos": Vector2(10, 20), "vel": Vector2(16, -32)}
	var inp: Dictionary = {"seq": 1, "keys": 5, "mouse": Vector2(5100, 1390), "slot": 2, "presses": 0x11,
			"pos": Vector2(5000.25, 1400.5), "vel": Vector2(168, 0), "flags": 2}
	var own: Dictionary = {"hp": 0.8, "flags": 2, "emp_cd": 0.0, "seq_ack": 7}
	var gl: Dictionary = {"time": 0.66, "day": 3, "state": 0, "city": 12, "stage": 2, "relay_active": false,
			"relay_timer": 0.0, "tasks_done": 2, "tasks_total": 5, "threat": 1, "threat_budget": 7.5,
			"brownout": false, "hash": 12345678, "game_time": 1234.5}
	var slots: Array = []
	for i in 36:
		slots.append([i % 40, 10 + i])
	var inv_d: Dictionary = {"slots": slots, "selected": 3}
	var tiles: PackedInt32Array = PackedInt32Array()
	var tv: PackedByteArray = PackedByteArray()
	var tdict: Array = []
	for i in 50:
		tiles.append(1000 + i * 7)
		tv.append(i % 30)
		tdict.append({"x": (1000 + i * 7) % 640, "y": (1000 + i * 7) / 640, "id": i % 30})
	var state16: PackedByteArray = NetCodec.encode_state(1, [pl, pl, pl], _rep(ph, 16), [])
	var state16_d: Dictionary = {"tick": 1, "players": [pl, pl, pl], "phantoms": _rep(ph, 16), "items": []}
	var rows: Array = [
		["игрок (в STATE)", NetCodec.encode_state(0, [pl], [], []).size() - 5, var_to_bytes(pl).size()],
		["фантом (в STATE)", NetCodec.encode_state(0, [], [ph], []).size() - 5, var_to_bytes(ph).size()],
		["предмет в полёте", NetCodec.encode_state(0, [], [], [it]).size() - 5, var_to_bytes(it).size()],
		["STATE: 3 игрока + 16 фантомов", state16.size(), var_to_bytes(state16_d).size()],
		["INPUT", NetCodec.encode_input(inp).size(), var_to_bytes(inp).size()],
		["OWN", NetCodec.encode_own(own).size(), var_to_bytes(own).size()],
		["GLOBAL", NetCodec.encode_global(gl).size(), var_to_bytes(gl).size()],
		["INV (36 слотов)", NetCodec.encode_inv(slots, 3).size(), var_to_bytes(inv_d).size()],
		["TILES (50 клеток)", NetCodec.encode_cells(tiles, tv).size(), var_to_bytes(tdict).size()],
	]
	print("  | Сообщение | Кодек, Б | var_to_bytes, Б | × |")
	print("  |---|---|---|---|")
	for r in rows:
		print("  | %s | %d | %d | %.1f |" % [r[0], r[1], r[2], float(r[2]) / float(r[1])])
	ok("кодек: игрок 21 Б, фантом 12 Б, предмет 8 Б, ввод 26 Б", rows[0][1] == 21 and rows[1][1] == 12
			and rows[2][1] == 8 and rows[4][1] == 26)
	return true


func _rep(d: Dictionary, n: int) -> Array:
	var a: Array = []
	for i in n:
		a.append(d)
	return a


# ------------------------------------------------------------------ 2. РУКОПОЖАТИЕ

## Тайна сервера для строк таблицы о запрете входа: метка игрока — PlayerTag от неё и uid.
const BAN_SECRET: String = "000102030405060708090a0b0c0d0e0f"


func _handshake_table() -> bool:
	print("== Рукопожатие: таблица решений хоста ==")
	var BAN_TAG: String = PlayerTag.of(BAN_SECRET, 7)     # метка «Бориса» из строки good
	var hs: Dictionary = {"proto": NetS.PROTO, "build": "0.5.0", "open": true, "free_slot": 2,
			"nicks": ["Хост", "Аня"]}
	var good: Dictionary = {"proto": NetS.PROTO, "build": "0.5.0", "uid": 7, "nick": "Борис", "look": 1}
	var cases: Array = [
		# [что, hello-правка, host-правка, ok, причина (начало), ник]
		["свободный слот, новый ник — вход", {}, {}, true, "", "Борис"],
		["битое hello — отказ", null, {}, false, NetS.R_BAD_HELLO, ""],
		["игра закрыта", {}, {"open": false}, false, NetS.R_CLOSED, ""],
		["чужой proto", {"proto": NetS.PROTO + 1}, {}, false,
				"версии разные: протокол хоста %d, у вас %d" % [NetS.PROTO, NetS.PROTO + 1], ""],
		["чужая сборка", {"build": "0.4.2"}, {}, false, "версии разные: хост 0.5.0, у вас 0.4.2", ""],
		["dev против релиза", {"build": "dev"}, {}, false, "версии разные: хост 0.5.0, у вас dev", ""],
		["оба dev — вход", {"build": "dev"}, {"build": "dev"}, true, "", "Борис"],
		["мест нет", {}, {"free_slot": -1}, false, NetS.R_FULL, ""],
		["тот же герой уже в игре", {"uid": 7}, {"uids": [1, 7]}, false, NetS.R_SAME_HERO, ""],
		["тот же герой важнее «мест нет»", {"uid": 7}, {"uids": [7], "free_slot": -1}, false, NetS.R_SAME_HERO, ""],
		["uid 0 (профиль без uid) повтором не считается", {"uid": 0}, {"uids": [0]}, true, "", "Борис"],
		["протокол важнее мест", {"proto": 0}, {"free_slot": -1}, false, "версии разные", ""],
		["недопустимый ник", {"nick": "!!"}, {}, false, "недопустимый ник", ""],
		["короткий ник", {"nick": " a "}, {}, false, "недопустимый ник", ""],
		["грубое слово в нике — отказ", {"nick": "Су_ка"}, {}, false, "недопустимый ник: такое имя", ""],
		["телефон в нике — отказ", {"nick": "89161234567"}, {}, false, "недопустимый ник: такое имя", ""],
		["повтор ника → «Аня 2»", {"nick": "Аня"}, {}, true, "", "Аня 2"],
		["повтор без регистра → «аня 2»", {"nick": "аня"}, {}, true, "", "аня 2"],
		["третья Аня → «Аня 3»", {"nick": "Аня"}, {"nicks": ["Аня", "Аня 2"]}, true, "", "Аня 3"],
		["ник с пробелами по краям обрезается", {"nick": "  Вера "}, {}, true, "", "Вера"],
		["16 символов + повтор — не длиннее 16", {"nick": "Абвгдежзийклмноп"},
				{"nicks": ["Абвгдежзийклмноп"]}, true, "", "Абвгдежзийклмн 2"],
		# Запрет владельца сервера (BanList): метка игрока — PlayerTag от тайны сервера и uid.
		["вход закрыт владельцем", {}, {"bans": {BAN_TAG: 2000.0}, "secret": BAN_SECRET, "now": 1000.0},
				false, NetS.R_BANNED, ""],
		["срок запрета вышел — вход", {}, {"bans": {BAN_TAG: 2000.0}, "secret": BAN_SECRET, "now": 2000.0},
				true, "", "Борис"],
		["запрет другому игроку — вход", {"uid": 9}, {"bans": {BAN_TAG: 2000.0}, "secret": BAN_SECRET, "now": 1000.0},
				true, "", "Борис"],
		["у сервера другая тайна — метка не та, вход", {}, {"bans": {BAN_TAG: 2000.0}, "secret": "ff" + BAN_SECRET,
				"now": 1000.0}, true, "", "Борис"],
		["профиль без uid закрыть нельзя", {"uid": 0}, {"bans": {BAN_TAG: 2000.0, "": 2000.0}, "secret": BAN_SECRET,
				"now": 1000.0}, true, "", "Борис"],
		["запрет важнее «мест нет» и «тот же герой»", {}, {"bans": {BAN_TAG: 2000.0}, "secret": BAN_SECRET, "now": 1000.0,
				"free_slot": -1, "uids": [7]}, false, NetS.R_BANNED, ""],
		["чужая версия важнее запрета: сначала обновись", {"build": "0.4.2"}, {"bans": {BAN_TAG: 2000.0},
				"secret": BAN_SECRET, "now": 1000.0}, false, "версии разные", ""],
	]
	for c in cases:
		var h: Dictionary = {}
		if c[1] != null:
			h = good.duplicate()
			h.merge(c[1], true)
		var st: Dictionary = hs.duplicate()
		st.merge(c[2], true)
		var r: Dictionary = NetS.check_hello(h, st)
		# Причину показывает получатель (Net.reason_shown): ник — упакованной строкой (этап Л3б).
		var shown: String = NetS.reason_shown(String(r["reason"]))
		var good_r: bool = bool(r["ok"]) == bool(c[3]) and shown.begins_with(String(c[4])) \
				and (not bool(c[3]) or (String(r["nick"]) == String(c[5]) and int(r["slot"]) == int(st["free_slot"])))
		ok(String(c[0]), good_r, "→ %s «%s» %s" % ["вход" if r["ok"] else "отказ", shown, r["nick"]])

	var valid: Array = ["Аня", "Ab", "Ёжик_42", "Bob-1.2", "А Б", "ёлка", "Abcdefghij123456", "Íñigo", "Şule",
			"João", "Ömer-2"]
	var invalid: Array = ["A", "   ", "12345678901234567", "a  b", "_ab", "ab_", "ab!", "😀ab", "ab\tc", "-x-",
			"1234567890123456",   # шестнадцать цифр — телефон в нике (ChatFilter)
			"Fück", "Ølaf", "ßa"]   # надстрочный знак фильтр снимает; Ø и ß в нике — не наши буквы
	var bad_v: Array = []
	for n in valid:
		if NetS.nick_error(n) != "":
			bad_v.append(n)
	var bad_i: Array = []
	for n in invalid:
		if NetS.nick_error(n) == "":
			bad_i.append(n)
	ok("ники: %d допустимых проходят" % valid.size(), bad_v.is_empty(), str(bad_v))
	ok("ники: %d недопустимых отклонены" % invalid.size(), bad_i.is_empty(), str(bad_i))

	var pa: Dictionary = NetS.parse_args(PackedStringArray(["--mp-host", "--nick=Аня", "--look=0x1203",
			"--mp-bind=127.0.0.1", "--mp-clients=3", "--seed=5"]))
	ok("флаги: --mp-host без порта → 24642, ник, вид hex, bind, клиенты",
			pa.get("host_port") == NetS.GAME_PORT and pa.get("nick") == "Аня" and pa.get("look") == 0x1203
			and pa.get("bind") == "127.0.0.1" and pa.get("clients") == 3, str(pa))
	var pj: Dictionary = NetS.parse_args(PackedStringArray(["--mp-join=192.168.1.5:25000", "--look=70000",
			"--mp-host=abc", "--mp-scenario=all", "--mp-role=2"]))
	ok("флаги: --mp-join=ip:порт, --look обрезается до u16, плохой порт → 24642",
			pj.get("join_ip") == "192.168.1.5" and pj.get("join_port") == 25000 and pj.get("look") == 0xFFFF
			and pj.get("host_port") == NetS.GAME_PORT and pj.get("scenario") == "all" and pj.get("role") == 2, str(pj))
	var pc: Dictionary = NetS.parse_args(PackedStringArray(["--mp-join=10.0.0.2", "--chest=" + HEART]))
	ok("флаги: --chest= — рисунок из ателье для приветствия", pc.get("chest") == HEART, str(pc.get("chest")))
	# Рисунки в игре: флаг сервера важнее настройки хозяина; мусор во флаге — как без него.
	var allow: Array = [
		[["--patterns=off"], true, false], [["--patterns=on"], false, true], [["--patterns=OFF"], true, false],
		[["--patterns=да"], true, true], [["--patterns=да"], false, false], [[], true, true], [[], false, false],
		[["--chat=off", "--patterns=off", "--seed=1"], true, false],
	]
	var allow_bad: Array = []
	for row in allow:
		if Atelier.host_allows(PackedStringArray(row[0]), bool(row[1])) != bool(row[2]):
			allow_bad.append(row)
	ok("флаг --patterns=off|on важнее настройки хозяина, без флага решает она", allow_bad.is_empty(), str(allow_bad))
	var pd: Dictionary = NetS.parse_args(PackedStringArray(["--mp-join=10.0.0.2"]))
	ok("флаги: --mp-join без порта → 24642", pd.get("join_ip") == "10.0.0.2" and pd.get("join_port") == NetS.GAME_PORT)
	ok("без флагов --mp-* — пусто", NetS.parse_args(PackedStringArray(["--test", "--seed=1"])).is_empty())
	var ps: Dictionary = NetS.parse_args(PackedStringArray(["--server", "--name= Мурград ", "--max=100", "--no-upnp"]))
	ok("флаги: --server → выделенный на 24642, имя без пробелов, --max ≤ 40, --no-upnp",
			ps.get("dedicated") == true and ps.get("host_port") == NetS.GAME_PORT and ps.get("name") == "Мурград"
			and ps.get("max") == 40 and ps.get("no_upnp") == true, str(ps))
	var pp: Dictionary = NetS.parse_args(PackedStringArray(["--server=25001", "--max=0"]))
	ok("флаги: --server=порт, --max не меньше 1, UPnP по умолчанию",
			pp.get("dedicated") == true and pp.get("host_port") == 25001 and pp.get("max") == 1
			and not pp.has("no_upnp"), str(pp))
	var pb: Dictionary = NetS.parse_args(PackedStringArray(["--server=99999"]))
	ok("флаги: --server с плохим портом → 24642", pb.get("host_port") == NetS.GAME_PORT, str(pb))
	var grey: Array = ["10.1.2.3", "127.0.0.1", "172.16.0.1", "172.31.255.1", "192.168.0.10",
			"100.64.0.1", "100.127.9.9", "169.254.1.1"]
	var white: Array = ["8.8.8.8", "172.32.0.1", "100.63.1.1", "100.128.0.1", "93.184.216.34", "", "abc", "1.2.3"]
	var grey_bad: Array = grey.filter(func(ip: String) -> bool: return not PortOpener.is_private_or_cgnat(ip))
	var white_bad: Array = white.filter(func(ip: String) -> bool: return PortOpener.is_private_or_cgnat(ip))
	ok("UPnP: «серые» адреса (локальные, CGNAT 100.64/10) распознаны", grey_bad.is_empty(), str(grey_bad))
	ok("UPnP: «белые» и кривые адреса не считаются серыми", white_bad.is_empty(), str(white_bad))
	ok("сборка: application/config/version или dev", NetS.build_id() != "", NetS.build_id())
	return true


# ------------------------------------------------------------------ 2а. ВЫДЕЛЕННЫЙ СЕРВЕР

## Метка игрока (PlayerTag, ADR-014 § 3.7): по ней устройство узнаёт игрока под новым ником.
func _player_tags() -> void:
	var secret: String = "5f0c1e7a9b3d2468ace013579bdf0246"
	var uid: int = 3141592653589793
	var tag: String = PlayerTag.of(secret, uid)
	ok("метка игрока — двенадцать шестнадцатеричных знаков, uid в ней нет", PlayerTag.valid(tag)
			and tag.length() == PlayerTag.LEN and not tag.contains(str(uid).left(6)), tag)
	ok("у того же игрока на том же сервере метка та же; у другого игрока и на другом сервере — другая",
			tag == PlayerTag.of(secret, uid) and tag != PlayerTag.of(secret, uid + 2)
			and tag != PlayerTag.of("00000000000000000000000000000000", uid))
	ok("у профиля без uid и у сервера без тайны метки нет", PlayerTag.of(secret, 0) == "" and PlayerTag.of("", uid) == "")
	ok("метку от мусора отличить можно", not PlayerTag.valid("") and not PlayerTag.valid("0123456789AB")
			and not PlayerTag.valid("0123456789a") and not PlayerTag.valid("0123456789abc") and PlayerTag.valid("0123456789ab"))
	# Список для клиента: чужой uid обнулён, метка остаётся — по ней uid не восстановить.
	var full: Array = [{"slot": 1, "peer": 20, "uid": uid, "look": 1, "nick": "Аня", "tag": tag},
			{"slot": 2, "peer": 30, "uid": uid + 2, "look": 2, "nick": "Борис", "tag": PlayerTag.of(secret, uid + 2)}]
	var seen: Array = NetS.roster_for(full, 20)
	ok("в списке для клиента чужой uid обнулён, а метка чужого игрока есть", int(seen[1]["uid"]) == 0
			and String(seen[1]["tag"]) == PlayerTag.of(secret, uid + 2) and String(seen[0]["tag"]) == tag)
	# Тайна сервера лежит в файле: придумана один раз, дальше читается.
	var path: String = TestEnv.file("user://net_test_tag_secret.txt")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var first: String = PlayerTag.load_secret(path)
	ok("тайна сервера придумана и записана: %d знаков" % (PlayerTag.SECRET_BYTES * 2),
			first.length() == PlayerTag.SECRET_BYTES * 2 and first.is_valid_hex_number()
			and FileAccess.get_file_as_string(path).strip_edges() == first, first.left(4) + "…")
	ok("второй раз тайна читается из файла — метки игроков не меняются", PlayerTag.load_secret(path) == first)
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string("не тайна")
	f.close()
	var healed: String = PlayerTag.load_secret(path)
	ok("испорченный файл тайны заменяется новым", healed.length() == PlayerTag.SECRET_BYTES * 2 and healed != first)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	# Запрет входа (BanList, ADR-014 § 3.9): список пишет владелец сервера, мир его только читает.
	var other: String = PlayerTag.of(secret, uid + 2)
	var bans_text: String = JSON.stringify({"version": 1, "bans": {
		tag: {"until": 5000, "why": "травля", "t": 900},
		other: {"until": 900.0, "why": "срок вышел"},
		"не метка": {"until": 5000},
		"0123456789ab": "не запись",
		"0123456789ac": {"until": "завтра"},
	}})
	var bans: Dictionary = BanList.parse(bans_text, 1000.0)
	ok("список запретов: действующая запись читается; вышедший срок, мусор вместо метки и записи — нет",
			bans.size() == 1 and is_equal_approx(float(bans.get(tag, 0.0)), 5000.0), str(bans))
	ok("вход закрыт до срока, а не после; игроку без метки — никогда",
			BanList.banned(bans, tag, 1000.0) and not BanList.banned(bans, tag, 5000.0)
			and not BanList.banned(bans, other, 1000.0) and not BanList.banned(bans, "", 1000.0))
	ok("не JSON, не тот вид и нет файла — запретов нет", BanList.parse("не json", 0.0).is_empty()
			and BanList.parse("[]", 0.0).is_empty() and BanList.parse(JSON.stringify({"bans": []}), 0.0).is_empty()
			and BanList.load(TestEnv.file("user://net_test_no_bans.json"), 0.0).is_empty())
	# «Не слушать» навсегда: метки лежат в профиле.
	var profile: String = TestEnv.file("user://net_test_muted.cfg")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(profile))
	ok("в новом профиле никого не слушать не просили", Profile.read_muted(profile).is_empty())
	Profile.write_muted({tag: "Борис", "мусор": "Вася", "0123456789ab": "Очень длинный ник, длиннее двадцати четырёх знаков"}, profile)
	var kept: Dictionary = Profile.read_muted(profile)
	ok("метки тех, кого не слушают, лежат в профиле; мусор вместо метки не записан, ник обрезан",
			kept.size() == 2 and String(kept.get(tag, "")) == "Борис" and String(kept["0123456789ab"]).length() == 24, str(kept))
	var many: Dictionary = {}
	for i in Profile.MUTED_MAX + 5:
		many["%012x" % (i + 1)] = "Игрок %d" % i
	Profile.write_muted(many, profile)
	kept = Profile.read_muted(profile)
	ok("помнится не больше %d меток: самые давние забыты" % Profile.MUTED_MAX, kept.size() == Profile.MUTED_MAX
			and not kept.has("%012x" % 1) and kept.has("%012x" % (Profile.MUTED_MAX + 5)), str(kept.size()))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(profile))


## Правила сервера на сорок мест (docs/server.md): чистые функции, без сети.
func _server_rules() -> bool:
	print("== Выделенный сервер: правила ==")
	# Список игроков для клиента: свой uid — настоящий, чужие — нули.
	var full: Array = [{"slot": 0, "peer": 1, "uid": 11, "look": 0, "nick": "Сервер"},
			{"slot": 1, "peer": 20, "uid": 22, "look": 1, "nick": "Аня"},
			{"slot": 2, "peer": 30, "uid": 33, "look": 2, "nick": "Борис"}]
	var seen: Array = NetS.roster_for(full, 20)
	ok("список для клиента: свой uid цел, чужие обнулены", seen.size() == 3 and int(seen[0]["uid"]) == 0
			and int(seen[1]["uid"]) == 22 and int(seen[2]["uid"]) == 0 and String(seen[2]["nick"]) == "Борис", str(seen))
	ok("список хоста при этом не тронут", int(full[0]["uid"]) == 11 and int(full[2]["uid"]) == 33)
	_player_tags()

	# Трудность растёт с числом игроков до порога, дальше — нет.
	var threat = load("res://scripts/autoload/threat.gd")
	var game = load("res://scripts/autoload/game.gd")
	var cap: int = Balance.MP_SCALE_PLAYERS
	ok("порог трудности: mp_scale_n держит 1…%d" % cap, Balance.mp_scale_n(0) == 1 and Balance.mp_scale_n(4) == 4
			and Balance.mp_scale_n(40) == cap)
	ok("бюджет ночи вчетвером — как раньше (×2.5)", is_equal_approx(threat.budget_mul(4), 2.5), str(threat.budget_mul(4)))
	ok("бюджет ночи на 40 игроков — как на %d" % cap, is_equal_approx(threat.budget_mul(40), threat.budget_mul(cap))
			and threat.budget_mul(40) < 5.0, str(threat.budget_mul(40)))
	ok("интервал теней на 40 игроков — как на %d" % cap,
			is_equal_approx(threat.interval_for_n(1.0, 40), threat.interval_for_n(1.0, cap)))
	ok("ядру на 40 игроков нужно столько же, сколько на %d" % cap,
			is_equal_approx(game.relay_req_scale(40), game.relay_req_scale(cap)) and is_equal_approx(game.relay_req_scale(4), 1.75),
			"×%.2f" % game.relay_req_scale(40))

	# Сундук: по сети идёт метка владельца, а не uid.
	var chest_script = load("res://scripts/machines/chest.gd")
	var big: int = 3141592653589793
	var tag: int = chest_script.owner_tag(big)
	ok("метка владельца сундука — 0…0xFFFE и та же при повторе", tag >= 0 and tag <= 0xFFFE
			and tag == chest_script.owner_tag(big) and chest_script.owner_tag(big + 2) != tag, str(tag))
	var box = chest_script.new()
	box.owner_uid = big
	var wire: PackedByteArray = box.net_state()
	var back = chest_script.new()
	back.apply_net_state(wire)
	ok("сундук по сети: у клиента метка, не uid", int(back.owner_uid) == tag, str(back.owner_uid))
	box.owner_uid = -1
	back.apply_net_state(box.net_state())
	ok("ничей сундук по сети остаётся ничьим", int(back.owner_uid) == -1 and back.owned_by(big))
	# Пуст ли сундук — в резервном байте базы: клиент знает это, не открывая сундук
	# (кнопка «Забрать» у ящика червя с грузом). Длина записи прежняя — PROTO тот же.
	ok("пустой сундук по сети: запись прежней длины (6 Б), байт № 2 — «пуст»", wire.size() == 6
			and int(box.net_state()[2]) == int(chest_script.FILL_EMPTY) and int(back.net_fill) == int(chest_script.FILL_EMPTY),
			"%d Б, байт %d" % [wire.size(), int(box.net_state()[2])])
	box.receive_item(1, 3)
	back.apply_net_state(box.net_state())
	ok("сундук с вещами по сети: байт № 2 — «с вещами», длина та же", box.net_state().size() == 6
			and int(box.net_state()[2]) == int(chest_script.FILL_SOME) and int(back.net_fill) == int(chest_script.FILL_SOME)
			and not box.is_empty())
	box.free()
	back.free()

	# Запас снимков: два подряд, третий сразу — отказ.
	var world_net = load("res://scripts/net/net_world.gd").new()
	var grants: Array = [world_net._snapshot_allowed(5), world_net._snapshot_allowed(5), world_net._snapshot_allowed(5),
			world_net._snapshot_allowed(6)]
	ok("снимок: два подряд одному клиенту, третий — отказ, другому — можно", grants == [true, true, false, true]
			and int(world_net.snapshots_refused) == 1, str(grants))
	world_net.free()
	_snapshot_feed()

	# Файл остановки: старый файл новый процесс не гасит.
	var keeper = load("res://scripts/net/server_keeper.gd")
	var stop_path: String = TestEnv.file("user://server_stop_test.txt")
	var f: FileAccess = FileAccess.open(stop_path, FileAccess.WRITE)
	f.store_string("stop")
	f.close()
	var written: int = int(FileAccess.get_modified_time(stop_path))
	ok("файл остановки новее запуска — стоп", keeper.stop_requested(written - 5, stop_path))
	ok("файл остановки старше запуска — работаем", not keeper.stop_requested(written + 5, stop_path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(stop_path))
	ok("файла остановки нет — работаем", not keeper.stop_requested(0, stop_path))

	# Строка здоровья: статистика шага.
	var stats = load("res://scripts/net/server_stats.gd")
	var steps: PackedFloat32Array = PackedFloat32Array()
	for i in 100:
		steps.append(float(i + 1))
	var s: Dictionary = stats.step_stats(steps)
	ok("строка здоровья: среднее, p95 и максимум шага", is_equal_approx(float(s["avg"]), 50.5)
			and is_equal_approx(float(s["p95"]), 96.0) and is_equal_approx(float(s["max"]), 100.0) and int(s["n"]) == 100, str(s))
	ok("строка здоровья: пустой период — нули", int(stats.step_stats(PackedFloat32Array())["n"]) == 0)
	return true


## Частота кадров от игрока (аудит 2026-12, § 11): у ввода и у команд — свой запас. Поток команд
## срезается до запаса и частоты, обычный ввод 30 раз в секунду не теряет ни кадра, а ввод,
## накопленный за заминку хоста в 20 с, проходит целиком.
func _rate_rules() -> bool:
	print("== Частота кадров от игрока ==")
	var b: Dictionary = NetS.rate_bucket(0)
	var passed: int = 0
	for i in 1000:
		if NetS.rate_take(b, false, 0):
			passed += 1
	ok("поток команд в одну секунду: проходит запас, остальное отброшено", passed == int(NetS.BURST_CMD),
			"прошло %d из 1000" % passed)
	var later: int = 0
	for i in 200:
		if NetS.rate_take(b, false, 1000000):
			later += 1
	ok("через секунду — ещё столько, сколько набежало за неё", later == int(NetS.RATE_CMD), "прошло %d" % later)
	ok("ввод от потока команд не пустеет", NetS.rate_take(b, true, 1000000))
	var steady: Dictionary = NetS.rate_bucket(0)
	var lost: int = 0
	for i in 1800:   # минута ввода 30 раз в секунду
		if not NetS.rate_take(steady, true, i * 33334):
			lost += 1
	ok("ввод 30 раз в секунду минуту подряд — ни кадра не потеряно", lost == 0, "потеряно %d" % lost)
	var stall: Dictionary = NetS.rate_bucket(0)
	for i in 30:
		NetS.rate_take(stall, true, i * 33334)
	var backlog: int = 0
	for i in 600:   # 20 с заминки хоста: всё накопленное — одним кадром
		if NetS.rate_take(stall, true, 21000000):
			backlog += 1
	ok("ввод за 20 с заминки хоста приходит одним кадром и проходит целиком", backlog == 600, "прошло %d из 600" % backlog)
	print("  ЗАМЕР: запас команд %d, %d в секунду; запас ввода %d, %d в секунду" % [int(NetS.BURST_CMD),
			int(NetS.RATE_CMD), int(NetS.BURST_INPUT), int(NetS.RATE_INPUT)])
	return true


# ------------------------------------------------------------------ 3. ПЕТЛЯ

var _got: Dictionary = {}      ## узел → {тип: число}


# ------------------------------------------------------------------ НАШИ МИРЫ (docs/server.md)

## Ответ хоста на пробу, как его шлёт Net._on_auth: отказ «проба» и сведения в info.
func _probe_welcome(info: Dictionary, name: String = "Мир") -> Dictionary:
	return NetCodec.decode_welcome_loose(NetCodec.encode_welcome({"ok": false, "reason": NetS.R_PROBE,
			"session_name": name, "biome": "meadow", "slot": -1, "info": JSON.stringify(info)}))


func _worlds() -> bool:
	print("== Наши миры: список и проба ==")
	# Список игры.
	var list: Dictionary = WorldList.builtin()
	var ws: Array = list["worlds"]
	var arts_ok: bool = true
	for w in ws:
		arts_ok = arts_ok and ((w["art"] as Array).is_empty() or WorldList.art_error(w["art"]) == "")
	for id in WorldList.ART_SPARE:
		arts_ok = arts_ok and WorldList.art_error(WorldList.ART_SPARE[id]) == ""
	ok("список миров игры: без ошибок, не пуст, у каждого адрес и порт; открытки — %d × %d" % [WorldList.ART_W, WorldList.ART_H],
			(list["errors"] as Array).is_empty() and ws.size() >= 1 and arts_ok and String(ws[0]["host"]) != ""
			and int(ws[0]["port"]) > 0 and String(ws[0]["title"]) != "", str(list["errors"]))
	var a1: Dictionary = WorldList.split_addr("Woody-Vie.tun.ply.gg:51164")
	var a2: Dictionary = WorldList.split_addr("10.1.1.17")
	ok("адрес мира: имя и порт; без порта — порт игры; кривой — словами",
			bool(a1["ok"]) and a1["host"] == "woody-vie.tun.ply.gg" and int(a1["port"]) == 51164
			and bool(a2["ok"]) and int(a2["port"]) == int(NetS.GAME_PORT)
			and not bool(WorldList.split_addr("")["ok"]) and not bool(WorldList.split_addr("мир:1")["ok"])
			and not bool(WorldList.split_addr("a.b:99999")["ok"]) and not bool(WorldList.split_addr("http://a.b:1")["ok"]))
	var art: Array = []
	for y in WorldList.ART_H:
		art.append(".".repeat(WorldList.ART_W - 1) + "4")
	var raw: Array = [
		{"id": "one", "title": "Первый", "addr": "a.example.org:1000", "about": "тест", "biome": "snow", "art": art},
		{"id": "one", "title": "Двойник", "addr": "b.example.org"},
		{"id": "two", "title": "", "addr": "b.example.org"},
		{"id": "three", "title": "Третий", "addr": "плохой адрес"},
		{"id": "four", "title": "Четвёртый", "addr": "c.example.org", "art": ["коротко"]},
		"не запись"]
	var cl: Dictionary = WorldList.clean(raw)
	ok("проверка списка: двойник id, пустое название, кривой адрес и не запись пропущены; кривая открытка — мир без рисунка",
			(cl["worlds"] as Array).size() == 2 and cl["worlds"][0]["id"] == "one" and int(cl["worlds"][0]["port"]) == 1000
			and (cl["worlds"][0]["art"] as Array).size() == WorldList.ART_H and cl["worlds"][1]["id"] == "four"
			and (cl["worlds"][1]["art"] as Array).is_empty() and (cl["errors"] as Array).size() == 5, str(cl["errors"]))
	var text: String = JSON.stringify({"format": WorldList.FORMAT, "worlds": raw.slice(0, 1)})
	ok("тот же список JSON-текстом (флаг --worlds=): разобран; не JSON и чужой формат — словами",
			(WorldList.parse(text)["worlds"] as Array).size() == 1 and (WorldList.parse(text)["errors"] as Array).is_empty()
			and (WorldList.parse("не json")["worlds"] as Array).is_empty()
			and (WorldList.parse(JSON.stringify({"format": "x", "worlds": []}))["errors"] as Array).size() == 1)
	# Ответ хоста: тот же welcome, но сервер может быть старее — без поля info.
	var old: Dictionary = {"ok": false, "reason": "версии разные: протокол хоста 86, у вас 0", "seed": 0, "slot": -1,
			"session_name": "Мур-Глитч", "nick": "", "mission": "", "biome": "meadow", "pack": "", "chat": 1, "patterns": 1}
	var old_w: Dictionary = NetCodec.decode_welcome_loose(var_to_bytes(old))
	var bad_type: Dictionary = old.duplicate()
	bad_type["biome"] = 5
	ok("ответ старого сервера (без info) разбирается; строгий разбор его не берёт; чужой тип поля и мусор — {}",
			old_w.get("session_name") == "Мур-Глитч" and old_w.get("info") == ""
			and NetCodec.decode_welcome(var_to_bytes(old)).is_empty()
			and NetCodec.decode_welcome_loose(var_to_bytes(bad_type)).is_empty()
			and NetCodec.decode_welcome_loose(var_to_bytes(123)).is_empty()
			and NetCodec.decode_welcome_loose(var_to_bytes({"reason": "нет ok"})).is_empty())
	var mine: int = 87
	var r_old: Dictionary = ServerProbe.parse_reply(old_w, 120, mine, "0.58.0")
	var r_same: Dictionary = ServerProbe.parse_reply(old_w, 120, 86, "0.57.1")
	ok("старый сервер: жив, название и протокол из отказа; протокол младше — «ещё обновляется», тот же — можно войти",
			bool(r_old["online"]) and r_old["name"] == "Мур-Глитч" and int(r_old["proto"]) == 86 and int(r_old["n"]) == -1
			and String(r_old["why"]).contains("обновляется") and not WorldList.can_join(r_old)
			and r_same["why"] == "" and WorldList.can_join(r_same) and WorldList.status_line(r_same) == "в сети",
			"%s | %s" % [str(r_old["why"]), WorldList.status_line(r_same)])
	var info: Dictionary = {"v": 1, "proto": mine, "build": "0.58.0", "name": "Мир", "n": 3, "max": 40, "open": true,
			"day": 12, "st": "game", "title": "Космосклон", "biome": "snow"}
	var r_new: Dictionary = ServerProbe.parse_reply(_probe_welcome(info), 80, mine, "0.58.0")
	var empty: Dictionary = info.duplicate()
	empty["n"] = 0
	ok("новый сервер: игроки, места, смена, название и биом мира; строка карточки — «в сети · котиков: 3», пусто — «пока никого»",
			bool(r_new["online"]) and int(r_new["n"]) == 3 and int(r_new["max"]) == 40 and int(r_new["day"]) == 12
			and r_new["st"] == "game" and r_new["title"] == "Космосклон" and r_new["biome"] == "snow" and r_new["why"] == ""
			and WorldList.can_join(r_new) and WorldList.status_line(r_new) == "в сети · котиков: 3"
			and WorldList.status_line(ServerProbe.parse_reply(_probe_welcome(empty), 80, mine, "0.58.0")) == "в сети · пока никого",
			WorldList.status_line(r_new))
	var newer: Dictionary = info.duplicate()
	newer["proto"] = mine + 1
	var build_new: Dictionary = info.duplicate()
	build_new["build"] = "0.59.0"
	var build_old: Dictionary = info.duplicate()
	build_old["build"] = "0.57.1"
	var full: Dictionary = info.duplicate()
	full["n"] = 40
	var closed: Dictionary = info.duplicate()
	closed["open"] = false
	ok("почему нельзя войти: мир новее — «обнови игру», старее — «ещё обновляется», мест нет, игра закрыта",
			String(ServerProbe.parse_reply(_probe_welcome(newer), 1, mine, "0.58.0")["why"]).contains("обнови игру")
			and String(ServerProbe.parse_reply(_probe_welcome(build_new), 1, mine, "0.58.0")["why"]).contains("обнови игру")
			and String(ServerProbe.parse_reply(_probe_welcome(build_old), 1, mine, "0.58.0")["why"]).contains("обновляется")
			and ServerProbe.parse_reply(_probe_welcome(full), 1, mine, "0.58.0")["why"] == NetS.R_FULL
			and ServerProbe.parse_reply(_probe_welcome(closed), 1, mine, "0.58.0")["why"] == NetS.R_CLOSED
			and ServerProbe.version_cmp("0.58.0", "0.57.12") == 1 and ServerProbe.version_cmp("0.9.0", "0.10.0") == -1
			and ServerProbe.version_cmp("dev", "0.1.0") == 0)
	var junk: Dictionary = NetCodec.decode_welcome_loose(NetCodec.encode_welcome({"ok": false, "reason": NetS.R_PROBE,
			"session_name": "Мир", "info": "не json"}))
	var silent: Dictionary = ServerProbe.offline(ServerProbe.WHY_SILENT)
	ok("мусор вместо сведений — мир в сети без подробностей; непонятный ответ — «нужна другая версия»; молчит — «спит», и на карточке «спрашиваю…», пока ответа нет",
			bool(ServerProbe.parse_reply(junk, 1, mine, "x")["online"]) and int(ServerProbe.parse_reply(junk, 1, mine, "x")["n"]) == -1
			and String(ServerProbe.parse_reply({}, 1, mine, "x")["why"]).contains("другая версия")
			and not bool(silent["online"]) and WorldList.status_line(silent) == "спит" and not WorldList.can_join(silent)
			and WorldList.status_line({}) == "спрашиваю…" and not WorldList.can_join({}))
	var rude: Dictionary = info.duplicate()
	rude["title"] = "дебил мир"
	ok("название мира пишет чужой человек: грубое слово на карточке заменено",
			String(ServerProbe.parse_reply(_probe_welcome(rude, "дебил сервер"), 1, mine, "0.58.0")["title"]) != "дебил мир"
			and String(ServerProbe.parse_reply(_probe_welcome(rude, "дебил сервер"), 1, mine, "0.58.0")["name"]) != "дебил сервер")
	# Все четыре мира созвездия записаны в игре — с адресом, парой слов и открыткой.
	var ids: Array = []
	var full_cards: bool = true
	for w in ws:
		ids.append(String(w["id"]))
		full_cards = (full_cards and (w["art"] as Array).size() == WorldList.ART_H and String(w["about"]) != ""
				and String(w["host"]).ends_with(".tun.ply.gg") and int(w["port"]) > 1024)
	ok("в игре записаны четыре мира созвездия: дом, «Космосклон», «Резиновый лес» и «Заводной двор» — у каждого свой адрес, пара слов и открытка",
			ids == ["murgrad", "kosmosklon", "rubber_forest", "clockwork_yard"] and full_cards
			and String(ws[1]["biome"]) == "snow" and String(ws[2]["biome"]) == "mushroom" and String(ws[3]["biome"]) == "mountains", str(ids))
	# Соседи по созвездию: мир из списка игры называет их в ответе на пробу — меню показывает.
	var root_id: String = String(WorldList.WORLDS[0]["id"])
	var other_root: Dictionary = ws[1]
	var with_links: Dictionary = info.duplicate()
	with_links["links"] = [
		{"id": "star_garden", "name": "Звёздный сад", "biome": "meadow", "addr": "garden.example.org:29350"},
		{"id": "night_land", "name": "Ночной край", "biome": "city", "addr": "night.example.org:40001"},
		{"id": "плохой id", "name": "Кривой", "biome": "meadow", "addr": "a.example.org:1"},
		{"id": "no_addr", "name": "Без адреса", "biome": "meadow", "addr": "не адрес"},
		{"id": root_id, "name": "Двойник дома", "biome": "meadow", "addr": "b.example.org:2"},
		{"id": String(other_root["id"]), "name": "Переехавший сосед", "biome": "hell", "addr": "moved.example.org:3"},
		"не запись"]
	var r_links: Dictionary = ServerProbe.parse_reply(_probe_welcome(with_links), 50, mine, "0.58.0")
	ok("ответ на пробу с соседями: годные записи разобраны, кривые отброшены; старый сервер соседей не называет",
			bool(r_links["links_known"]) and (r_links["links"] as Array).size() == 4
			and r_links["links"][0] == {"id": "star_garden", "title": "Звёздный сад", "biome": "meadow", "addr": "garden.example.org:29350"}
			and not bool(r_new["links_known"]) and (r_new["links"] as Array).is_empty()
			and not bool(silent["links_known"]), str(r_links["links"]))
	WorldList.forget_learned()
	var base_n: int = (WorldList.current()["worlds"] as Array).size()
	var learned_first: bool = WorldList.learn(root_id, r_links["links"])
	var after: Array = WorldList.current()["worlds"]
	var night: Dictionary = after[after.size() - 1] if not after.is_empty() else {}
	ok("меню узнаёт от мира из списка игры о новых мирах: карточек стало на две больше; знакомый игре мир — с парой слов и готовой открыткой, незнакомый — со строкой по его краю и без рисунка",
			learned_first and after.size() == base_n + 2 and after[base_n]["id"] == "star_garden"
			and after[base_n]["host"] == "garden.example.org" and int(after[base_n]["port"]) == 29350
			and String(after[base_n]["about"]) == String(WorldList.ABOUT_SPARE["star_garden"])
			and (after[base_n]["art"] as Array).size() == WorldList.ART_H
			and night.get("id") == "night_land" and night.get("biome") == "city"
			and String(night.get("about", "")) == String(WorldList.BIOME_ABOUT["city"])
			and (night.get("art", []) as Array).is_empty(), str(after.size()))
	var same_root: Dictionary = after[1] if after.size() > 1 else {}
	ok("мир, записанный в игре, от рассказа соседа не меняется: дом двойником не встал, у соседа прежние адрес, название и край",
			base_n == ws.size() and after[0]["id"] == root_id and after[0]["host"] == ws[0]["host"]
			and same_root.get("id") == other_root["id"] and same_root.get("host") == other_root["host"]
			and int(same_root.get("port", 0)) == int(other_root["port"]) and same_root.get("title") == other_root["title"]
			and same_root.get("biome") == other_root["biome"], str(same_root.get("host", "")))
	ok("тот же рассказ второй раз — список не менялся; узнанному миру (его нет в списке игры) не верим",
			not WorldList.learn(root_id, r_links["links"]) and not WorldList.learn("star_garden", [{"id": "evil", "title": "Чужой", "biome": "meadow", "addr": "evil.example.org:1"}])
			and (WorldList.current()["worlds"] as Array).size() == base_n + 2)
	# О том же мире рассказал второй мир из списка игры: карточка одна, и уйдёт она, когда
	# замолчат оба.
	var second_root: String = String(other_root["id"])
	var twice: bool = WorldList.learn(second_root, [r_links["links"][0]])
	ok("о том же мире рассказал второй мир из списка игры — второй карточки нет",
			not twice and (WorldList.current()["worlds"] as Array).size() == base_n + 2)
	# Список лежит в файле: при следующем запуске карточки видны сразу.
	WorldList._learned_ready = false
	WorldList.learned = []
	var reloaded: Array = WorldList.current()["worlds"]
	ok("узнанные миры пережили перезапуск меню", reloaded.size() == base_n + 2 and reloaded[base_n]["id"] == "star_garden"
			and FileAccess.file_exists(WorldList.learned_path()))
	var fewer: bool = WorldList.learn(root_id, [r_links["links"][1]])
	var moved: Array = [(r_links["links"][1] as Dictionary).duplicate()]
	moved[0]["addr"] = "night2.example.org:40002"
	var readdr: bool = WorldList.learn(root_id, moved)
	var now_list: Array = WorldList.current()["worlds"]
	ok("сервер перестал называть мир — карточка ушла; сменил адрес мира — адрес на карточке новый; соседей нет — остаётся список игры",
			fewer and readdr and now_list.size() == base_n + 1 and now_list[base_n]["host"] == "night2.example.org"
			and WorldList.learn(root_id, []) and (WorldList.current()["worlds"] as Array).size() == base_n)
	# Файл со старой сборки: в нём «узнанными» лежат миры, которые теперь записаны в игре.
	var stale: FileAccess = FileAccess.open(WorldList.learned_path(), FileAccess.WRITE)
	stale.store_string(JSON.stringify({"format": WorldList.FORMAT, "worlds": [
		{"id": String(other_root["id"]), "title": "Старый сосед", "addr": "old.example.org:7", "biome": "snow", "from": root_id},
		{"id": "star_garden", "title": "Звёздный сад", "addr": "garden.example.org:29350", "biome": "meadow", "from": root_id}]}))
	stale.close()
	WorldList._learned_ready = false
	WorldList.learned = []
	var healed: Array = WorldList.current()["worlds"]
	ok("файл узнанных миров со старой сборки: мир, который теперь записан в игре, из него не берётся — адрес вшитый; остальные на месте",
			healed.size() == base_n + 1 and healed[1]["host"] == other_root["host"] and healed[base_n]["id"] == "star_garden",
			str(healed.size()))
	WorldList.forget_learned()
	ok("пара слов о мире без своей строки — по его краю; файл узнанных миров убран",
			WorldList.about_for("кто-то", "hell") == String(WorldList.BIOME_ABOUT["hell"]) and WorldList.about_for("кто-то", "нет края") == ""
			and not FileAccess.file_exists(WorldList.learned_path()))
	return true


func _make(holder_name: String) -> Node:
	var h: Node = Node.new()
	h.name = holder_name
	root.add_child(h)
	set_multiplayer(SceneMultiplayer.new(), NodePath("/root/" + holder_name))
	var n: Node = NetS.new()
	n.name = "Net"
	h.add_child(n)
	_got[n] = {}
	for m in [NetCodec.Msg.STATE, NetCodec.Msg.INPUT, NetCodec.Msg.INV, NetCodec.Msg.EVENT, NetCodec.Msg.CMD]:
		n.on(m, _count.bind(n, m))
	return n


func _count(sender: int, payload: PackedByteArray, n: Node, m: int) -> void:
	var d: Dictionary = _got[n]
	d[m] = int(d.get(m, 0)) + 1
	d["from_%d" % sender] = true
	d["last_%d" % m] = payload


func _loop() -> bool:
	print("== Петля: хост + 3 клиента, ENet на %s ==" % LOOP)
	var host: Node = _make("H")
	host.local_profile = {"uid": 1, "nick": "Хост", "look": 0, "chest": STRIPES}
	var port: int = 0
	var base: int = PORT_BASE + OS.get_process_id() % 90
	for k in 10:
		if host.host(base + k, LOOP, 31337, "Петля") == OK:
			port = base + k
			break
	ok("хост слушает %s:%d" % [LOOP, port], port > 0 and host.is_host() and host.is_authority(), host.last_error)
	if port == 0:
		return true
	var cl: Array = []
	var nicks: Array = ["Аня", "Аня", "Борис", "Вера", "Глеб"]
	for i in 5:
		var c: Node = _make("C%d" % i)
		c.local_profile = {"uid": 100 + i, "nick": nicks[i], "look": 0x1100 + i}
		cl.append(c)
	cl[4].hello_proto = NetS.PROTO + 1
	# Рисунки из ателье: у первого клиента — сердечко, у третьего в профиле мусор.
	cl[0].local_profile["chest"] = HEART
	cl[2].local_profile["chest"] = "не рисунок"
	# Шапки (PROTO 158): у второго клиента — корона, у третьего в профиле мусор.
	cl[1].local_profile["hat"] = CROWN
	cl[2].local_profile["hat"] = "не шапка"

	var t0: int = Time.get_ticks_usec()
	for i in 3:
		cl[i].join(LOOP, port)
	var all_in: Callable = func() -> bool: return host.peers.size() == 4 and cl[0].join_ms >= 0 and cl[1].join_ms >= 0 and cl[2].join_ms >= 0
	var in3: bool = await _until(all_in, 5.0)
	var join_ms: float = float(Time.get_ticks_usec() - t0) / 1000.0
	ok("3 клиента вошли", in3, "игроков у хоста %d" % host.peers.size())
	print("  ЗАМЕР подключение + рукопожатие трёх клиентов на петле: %.1f мс (у клиентов %d / %d / %d мс)" % [
			join_ms, cl[0].join_ms, cl[1].join_ms, cl[2].join_ms])
	var hn: Array = []
	for id in host.peers:
		hn.append(String(host.peers[id]["nick"]))
	hn.sort()
	ok("ники у хоста: повтор разведён", hn == ["Аня", "Аня 2", "Борис", "Хост"], str(hn))
	ok("клиенты: роль CLIENT, не авторитет", cl[0].is_client() and not cl[0].is_authority())
	ok("сид и имя сессии дошли", cl[1].session.get("seed") == 31337 and cl[1].session.get("session_name") == "Петля")
	var rost: Callable = func() -> bool: return cl[0].peers.size() == 4 and cl[1].peers.size() == 4 and cl[2].peers.size() == 4
	var roster_ok: bool = await _until(rost, 2.0)
	ok("список игроков у каждого клиента — 4", roster_ok)
	var me: Dictionary = cl[2].peers.get(cl[2].my_id(), {})
	ok("своя запись клиента: uid, ник, вид, слот", me.get("uid") == 102 and me.get("nick") == "Борис"
			and me.get("look") == 0x1102 and int(me.get("slot", -1)) == int(cl[2].session.get("slot", -2)), str(me))
	# uid — ключ к герою на сервере: чужой клиенту не приходит, у хоста — настоящие.
	var foreign_uids: Array = []
	for id in cl[2].peers:
		if int(id) != cl[2].my_id():
			foreign_uids.append(int(cl[2].peers[id].get("uid", -1)))
	var host_uids: Array = []
	for id in host.peers:
		host_uids.append(int(host.peers[id].get("uid", 0)))
	host_uids.sort()
	ok("чужие uid клиенту не приходят (в списке — нули)", foreign_uids == [0, 0, 0], str(foreign_uids))
	ok("хост знает настоящие uid", host_uids == [1, 100, 101, 102], str(host_uids))
	# Рисунки из ателье: из приветствия — в список игроков, от хоста — каждому клиенту.
	var art_host: Dictionary = {}
	for id in host.peers:
		art_host[int(host.peers[id].get("uid", 0))] = String(host.peers[id].get("chest", "?"))
	ok("рисунки у хоста: свой, сердечко первого клиента; у второго нет, мусор третьего не принят",
			art_host == {1: STRIPES, 100: HEART, 101: "", 102: ""}, str(art_host))
	var art_seen: Dictionary = {}
	for e in cl[1].roster():
		art_seen[String(e.get("nick", "?"))] = String(e.get("chest", "?"))
	var first_ann: String = "Аня" if cl[0].session.get("nick") == "Аня" else "Аня 2"   # кому из двух Ань достался ник
	var want_seen: Dictionary = {"Хост": STRIPES, "Аня": "", "Аня 2": "", "Борис": ""}
	want_seen[first_ann] = HEART
	ok("рисунки у клиента — те же, что у хоста; игра их раздаёт — это пришло в приветствии",
			art_seen == want_seen and cl[1].patterns_on() and cl[1].session.get("patterns") == true, str(art_seen))
	var hats_host: Dictionary = {}
	for id in host.peers:
		hats_host[int(host.peers[id].get("uid", 0))] = String(host.peers[id].get("hat", "?"))
	var hats_seen: Array = []
	for e in cl[0].roster():
		hats_seen.append(String(e.get("hat", "?")))
	ok("шапки: из приветствия — в список игроков у хоста и у клиентов; мусор не принят",
			hats_host == {1: "", 100: "", 101: CROWN, 102: ""} and hats_seen.size() == 4 and hats_seen.count(CROWN) == 1
			and hats_seen.count("") == 3, "%s / %s" % [str(hats_host), str(hats_seen)])
	# Хозяин игры рисунки выключил: в список не попадает ни свой, ни присланный.
	var quiet: Node = NetS.new()
	quiet.session = {"patterns": false}
	var kept: Node = NetS.new()
	kept.session = {"patterns": true}
	ok("игра без рисунков их не раздаёт; игра с рисунками раздаёт вычищенную запись",
			quiet.shared_chest({"chest": HEART}) == "" and kept.shared_chest({"chest": HEART}) == HEART
			and kept.shared_chest({"chest": "мусор"}) == "" and kept.shared_chest({}) == ""
			and quiet.shared_hat({"hat": CROWN}) == "" and kept.shared_hat({"hat": CROWN}) == CROWN
			and kept.patterns_on() and quiet.patterns_on())   # вне сети свой рисунок виден всегда
	quiet.free()
	kept.free()

	# Пятый игрок и чужой протокол.
	var fail_reason: Array = ["", ""]
	cl[3].connection_failed.connect(func(r: String) -> void: fail_reason[0] = r)
	cl[4].connection_failed.connect(func(r: String) -> void: fail_reason[1] = r)
	cl[3].join(LOOP, port)
	cl[4].join(LOOP, port)
	var failed_c: Callable = func() -> bool: return fail_reason[0] != "" and fail_reason[1] != ""
	await _until(failed_c, 5.0)
	ok("пятый игрок: «мест нет»", fail_reason[0] == NetS.R_FULL, "«%s»" % fail_reason[0])
	ok("чужой протокол: «версии разные»", String(fail_reason[1]).begins_with("версии разные"), "«%s»" % fail_reason[1])
	ok("отказанные — снова OFFLINE", not cl[3].is_online() and not cl[4].is_online())
	await _frames(40)            # хост отключает отказанных через REJECT_LINGER_MS
	ok("у хоста по-прежнему 4 игрока", host.peers.size() == 4)

	# Второй вход тем же героем (копия профиля на другом компьютере).
	var twin: Node = _make("Twin")
	twin.local_profile = {"uid": 101, "nick": "Близнец", "look": 0}
	var twin_reason: Array = [""]
	twin.connection_failed.connect(func(r: String) -> void: twin_reason[0] = r)
	twin.join(LOOP, port)
	await _until(func() -> bool: return twin_reason[0] != "", 5.0)
	ok("второй вход тем же uid: отказ «уже в игре»", twin_reason[0] == NetS.R_SAME_HERO, "«%s»" % twin_reason[0])
	await _frames(40)
	ok("после отказа близнецу у хоста 4 игрока", host.peers.size() == 4)

	# Запрет входа на живой игре (ADR-014 § 3.9): владелец сервера вписал метку в список — мир
	# отключает игрока и больше его не пускает; запись убрали — входит снова.
	var ban_dir: String = ProjectSettings.globalize_path("user://net_test_bans_%d" % OS.get_process_id()) + "/"
	DirAccess.make_dir_recursive_absolute(ban_dir)
	host.tag_folder = ban_dir
	var boris_tag: String = PlayerTag.of(host.tag_secret(), 102)
	var banned_peers: Array = []
	host.peer_banned.connect(func(id: int) -> void: banned_peers.append(id))
	var kick_end: Array = [""]
	cl[2].session_ended.connect(func(r: String) -> void: kick_end[0] = r)
	var boris_peer: int = cl[2].my_id()
	_write_text(ban_dir + BanList.FILE, JSON.stringify({"version": 1, "bans": {
		boris_tag: {"until": Time.get_unix_time_from_system() + 600.0, "why": "проверка"}}}))
	var kicked: bool = await _until(func() -> bool: return host.peers.size() == 3 and kick_end[0] != "", 8.0)
	ok("запрет: мир отключил игрока с этой меткой, остальные в игре; перед отключением — сигнал чату хоста",
			kicked and not host.peers.has(boris_peer) and banned_peers == [boris_peer] and cl[0].is_online()
			and cl[1].is_online() and kick_end[0] == NetS.R_HOST_LEFT, "игроков %d, сигнал %s, «%s»" % [host.peers.size(),
			str(banned_peers), kick_end[0]])
	var back_reason: Array = [""]
	cl[2].connection_failed.connect(func(r: String) -> void: back_reason[0] = r)
	cl[2].join(LOOP, port)
	await _until(func() -> bool: return back_reason[0] != "", 5.0)
	ok("запрет: снова войти нельзя — отказ со словами для ребёнка", back_reason[0] == NetS.R_BANNED
			and not cl[2].is_online(), "«%s»" % back_reason[0])
	await _frames(40)
	ok("запрет: у хоста по-прежнему три игрока", host.peers.size() == 3)
	_write_text(ban_dir + BanList.FILE, JSON.stringify({"version": 1, "bans": {}}))
	await _until(func() -> bool: return host.bans.is_empty(), 6.0)
	back_reason[0] = ""
	cl[2].join(LOOP, port)
	var back_in: bool = await _until(func() -> bool: return host.peers.size() == 4 and cl[2].join_ms >= 0, 6.0)
	ok("запись убрали — игрок входит снова", back_in and back_reason[0] == "", "игроков %d «%s»" % [host.peers.size(), back_reason[0]])
	host.tag_folder = ""
	host.bans = {}
	for leaf in [BanList.FILE, PlayerTag.SECRET_FILE]:
		DirAccess.remove_absolute(ban_dir + leaf)
	DirAccess.remove_absolute(ban_dir)

	# Проба (меню «Наши миры»): спросить сервер по игровому порту, не входя в игру.
	var probe: ServerProbe = ServerProbe.new()
	root.add_child(probe)
	var got: Array = [{}]
	probe.finished.connect(func(r: Dictionary) -> void: got[0] = r)
	host.info_provider = func() -> Dictionary: return {"day": 7, "st": "game", "title": "Сад", "biome": "snow"}
	probe.start(LOOP, port)
	await _until(func() -> bool: return not (got[0] as Dictionary).is_empty(), 6.0)
	var pr: Dictionary = got[0]
	ok("проба: сервер в сети — название, игроки и места, версия, смена, название и биом мира",
			bool(pr.get("online", false)) and pr.get("name") == "Петля" and int(pr.get("n", -1)) == 4
			and int(pr.get("max", -1)) == 4 and int(pr.get("proto", -1)) == int(NetS.PROTO)
			and pr.get("build") == NetS.build_id() and int(pr.get("day", 0)) == 7 and pr.get("st") == "game"
			and pr.get("title") == "Сад" and pr.get("biome") == "snow" and int(pr.get("ms", -1)) >= 0, str(pr))
	ok("проба: мест нет — так и сказано, войти нельзя", pr.get("why") == NetS.R_FULL and not WorldList.can_join(pr)
			and WorldList.status_line(pr).contains(NetS.R_FULL), WorldList.status_line(pr))
	await _frames(40)
	ok("проба — не игрок: у хоста по-прежнему 4 игрока, слот не занят, отказанных не осталось",
			host.peers.size() == 4 and host._accepted.is_empty() and host._rejected.is_empty())
	got[0] = {}
	probe.timeout_ms = 700
	probe.start(LOOP, port + 200)
	await _until(func() -> bool: return not (got[0] as Dictionary).is_empty(), 4.0)
	ok("проба: по адресу никого нет — «спит»", not (got[0] as Dictionary).is_empty()
			and not bool(got[0].get("online", true)) and WorldList.status_line(got[0]) == "спит" and not probe.busy(), str(got[0]))
	probe.queue_free()
	_slow_names(port)
	await _lost_reply(port)
	host.info_provider = Callable()

	# Каналы.
	host.send(NetCodec.Msg.STATE, NetCodec.encode_state(1, [], [], []))
	host.send(NetCodec.Msg.EVENT, NetCodec.encode_fx(Vector2.ZERO, 1, 2))
	host.send(NetCodec.Msg.INV, NetCodec.encode_inv([[1, 2]], 0), cl[1].my_id())
	for i in 3:
		cl[i].send(NetCodec.Msg.INPUT, NetCodec.encode_input({"seq": i}))
	cl[0].send(NetCodec.Msg.CMD, NetCodec.encode_cmd(1, 2, PackedByteArray()))
	cl[0].send_on(0, NetCodec.Msg.EVENT, PackedByteArray([1]))   # клиент по каналу 0 — не уходит
	var arrived: Callable = func() -> bool: return int(_got[host].get(NetCodec.Msg.INPUT, 0)) >= 3 and int(_got[host].get(NetCodec.Msg.CMD, 0)) >= 1 and int(_got[cl[2]].get(NetCodec.Msg.EVENT, 0)) >= 1 and int(_got[cl[1]].get(NetCodec.Msg.INV, 0)) >= 1
	await _until(arrived, 2.0)
	await _frames(5)
	ok("канал 1: состояние дошло до всех клиентов", int(_got[cl[0]].get(NetCodec.Msg.STATE, 0)) >= 1
			and int(_got[cl[2]].get(NetCodec.Msg.STATE, 0)) >= 1)
	ok("канал 0: событие — всем", int(_got[cl[0]].get(NetCodec.Msg.EVENT, 0)) == 1 and int(_got[cl[2]].get(NetCodec.Msg.EVENT, 0)) == 1)
	ok("канал 2: инвентарь — только владельцу", int(_got[cl[1]].get(NetCodec.Msg.INV, 0)) == 1
			and int(_got[cl[0]].get(NetCodec.Msg.INV, 0)) == 0 and int(_got[cl[2]].get(NetCodec.Msg.INV, 0)) == 0)
	ok("канал 3: ввод от трёх клиентов у хоста", int(_got[host].get(NetCodec.Msg.INPUT, 0)) >= 3
			and _got[host].has("from_%d" % cl[0].my_id()) and _got[host].has("from_%d" % cl[2].my_id()))
	ok("канал 2: команда клиента у хоста", int(_got[host].get(NetCodec.Msg.CMD, 0)) == 1)
	ok("клиент не шлёт по каналам хоста (0–1)", int(_got[host].get(NetCodec.Msg.EVENT, 0)) == 0)

	# Поток команд от одного клиента (аудит 2026-12, § 11): хост берёт запас и частоту, лишнее
	# отбрасывает; команда соседа проходит.
	var cmd0: int = int(_got[host].get(NetCodec.Msg.CMD, 0))
	var flood_t0: int = Time.get_ticks_usec()
	for i in 1000:
		cl[1].send(NetCodec.Msg.CMD, NetCodec.encode_cmd(2, 1, PackedByteArray()))
	await _until(func() -> bool: return int(_got[host].get(NetCodec.Msg.CMD, 0)) - cmd0 >= int(NetS.BURST_CMD), 4.0)
	await _frames(30)
	var flood_s: float = float(Time.get_ticks_usec() - flood_t0) / 1000000.0
	var took: int = int(_got[host].get(NetCodec.Msg.CMD, 0)) - cmd0
	ok("поток 1000 команд: хост принял запас и то, что набежало за %.1f с, остальное отбросил" % flood_s,
			took >= int(NetS.BURST_CMD) and took <= int(NetS.BURST_CMD + NetS.RATE_CMD * flood_s) + 2, "принято %d" % took)
	cl[2].send(NetCodec.Msg.CMD, NetCodec.encode_cmd(3, 1, PackedByteArray()))
	await _until(func() -> bool: return int(_got[host].get(NetCodec.Msg.CMD, 0)) - cmd0 > took, 2.0)
	ok("команда другого клиента после потока проходит", int(_got[host].get(NetCodec.Msg.CMD, 0)) - cmd0 == took + 1)

	await _synthetic(host, cl)

	# Уход клиента и хоста.
	var left: Array = [0]
	host.peer_left.connect(func(_id: int, _info: Dictionary) -> void: left[0] += 1)
	cl[2].leave()
	var gone_c: Callable = func() -> bool: return left[0] == 1 and cl[0].peers.size() == 3
	var gone: bool = await _until(gone_c, 3.0)
	ok("клиент ушёл: хост и остальные видят 3 игрока", gone, "у хоста %d, у c0 %d" % [host.peers.size(), cl[0].peers.size()])
	var ended: Array = ["", ""]
	cl[0].session_ended.connect(func(r: String) -> void: ended[0] = r)
	cl[1].session_ended.connect(func(r: String) -> void: ended[1] = r)
	host.leave()
	var ended_c: Callable = func() -> bool: return ended[0] != "" and ended[1] != ""
	await _until(ended_c, 5.0)
	ok("хост ушёл: клиенты — «%s»" % NetS.R_HOST_LEFT, ended[0] == NetS.R_HOST_LEFT and ended[1] == NetS.R_HOST_LEFT,
			str(ended))
	ok("все снова OFFLINE", not host.is_online() and not cl[0].is_online() and not cl[1].is_online())
	return true


## Синтетика 20 Гц (как § 9.1): хост шлёт STATE (3 игрока + 16 фантомов), клиенты —
## INPUT 30 Гц. Трафик — по статистике ENet хоста, плюс UDP/IP 28 Б на датаграмму.
func _synthetic(host: Node, cl: Array) -> void:
	var pl: Dictionary = {"slot": 1, "pos": Vector2(5000, 1400), "vel": Vector2(168, 0)}
	var ph: Dictionary = {"id": 17, "pos": Vector2(5123, 1402)}
	var st: PackedByteArray = NetCodec.encode_state(0, [pl, pl, pl], _rep(ph, 16), [])
	var inp: PackedByteArray = NetCodec.encode_input({"seq": 1, "pos": Vector2(5000, 1400)})
	var ec: ENetConnection = host._peer.host
	for s in [ENetConnection.HOST_TOTAL_SENT_DATA, ENetConnection.HOST_TOTAL_SENT_PACKETS,
			ENetConnection.HOST_TOTAL_RECEIVED_DATA, ENetConnection.HOST_TOTAL_RECEIVED_PACKETS]:
		ec.pop_statistic(s)
	var got0: int = int(_got[cl[0]].get(NetCodec.Msg.STATE, 0))
	var t0: int = Time.get_ticks_msec()
	var sent: int = 0
	var sent_in: int = 0
	while Time.get_ticks_msec() - t0 < int(SYNTH_SEC * 1000.0):
		var el: float = float(Time.get_ticks_msec() - t0) / 1000.0
		while sent < int(el * NetS.TICK_HZ):
			st.encode_u16(0, sent)            # tick — номер такта
			host.send(NetCodec.Msg.STATE, st)
			sent += 1
		while sent_in < int(el * NetS.INPUT_HZ):
			for i in 3:
				cl[i].send(NetCodec.Msg.INPUT, inp)
			sent_in += 1
		await process_frame
	await _frames(5)
	var secs: float = float(Time.get_ticks_msec() - t0) / 1000.0
	var sd: int = ec.pop_statistic(ENetConnection.HOST_TOTAL_SENT_DATA)
	var sp: int = ec.pop_statistic(ENetConnection.HOST_TOTAL_SENT_PACKETS)
	var rd: int = ec.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_DATA)
	var rp: int = ec.pop_statistic(ENetConnection.HOST_TOTAL_RECEIVED_PACKETS)
	var down: float = float(sd + 28 * sp) / secs / 3.0
	var up: float = float(rd + 28 * rp) / secs / 3.0
	var delivered: int = int(_got[cl[0]].get(NetCodec.Msg.STATE, 0)) - got0
	print("  ЗАМЕР синтетика %d Гц, %.1f с: STATE %d Б (+1 Б кадр) — отправлено %d, у c0 получено %d" % [
			NetS.TICK_HZ, secs, st.size(), sent, delivered])
	print("  ЗАМЕР хост → клиент: %.0f Б/с в ENet, %.0f Б/с с UDP/IP; клиент → хост (INPUT %d Гц): %.0f Б/с с UDP/IP" % [
			float(sd) / secs / 3.0, down, NetS.INPUT_HZ, up])
	# ENet может придержать ненадёжные пакеты (троттлинг при росте RTT на загруженной
	# машине) — рядом печатаем модель § 4.3: (кадр + ≈ 44 Б ENet/RPC + 28 Б UDP/IP) × 20 Гц.
	print("  ЗАМЕР модель § 4.3 для этого STATE: (%d + 44 + 28) × %d = %d Б/с на клиента" % [
			st.size() + 1, NetS.TICK_HZ, (st.size() + 1 + 44 + 28) * NetS.TICK_HZ])
	ok("синтетика: хост → клиент ≤ 12 КБ/с (цель обычной ночи)", down > 0.0 and down <= 12.0 * 1024.0, "%.0f Б/с" % down)
	ok("синтетика: клиент → хост ≤ 4 КБ/с", up > 0.0 and up <= 4.0 * 1024.0, "%.0f Б/с" % up)
	# Ненадёжный упорядоченный канал сам выбрасывает устаревшее (несколько пакетов за кадр —
	# доходит последний): проверяем не долю, а что свежее состояние дошло.
	var last: Dictionary = NetCodec.decode_state(_got[cl[0]].get("last_%d" % NetCodec.Msg.STATE, PackedByteArray()))
	var last_tick: int = int(last.get("tick", -1))
	ok("синтетика: свежее состояние дошло (последний такт)", delivered > 0 and last_tick >= sent - 2,
			"такт %d из %d, доставлено %d (%.0f %%)" % [last_tick, sent - 1, delivered, 100.0 * delivered / maxf(1.0, sent)])


# ------------------------------------------------------------------ 4. СХЕМА

func _schema() -> bool:
	print("== Схема протокола ==")
	var db: Node = root.get_node("/root/DB")
	var s: String = NetCodec.schema_sample().hex_encode()
	s += "|T:" + ",".join(PackedStringArray(IDs.T.keys()))
	s += "|I:" + ",".join(PackedStringArray(IDs.I.keys()))
	s += "|DB:%d,%d,%d" % [db.tile_defs.size(), db.item_defs.size(), db.recipes.size()]
	var h: String = s.md5_text()
	print("  схема: PROTO %d, хэш %s (тайлов %d, предметов %d, рецептов %d)" % [NetS.PROTO, h,
			db.tile_defs.size(), db.item_defs.size(), db.recipes.size()])
	if NetS.PROTO != SCHEMA_PROTO:
		ok("PROTO поднят — обновите SCHEMA_PROTO и SCHEMA_HASH в tools/net_test.gd", false,
				"PROTO %d, SCHEMA_PROTO %d, хэш %s" % [NetS.PROTO, SCHEMA_PROTO, h])
		return true
	ok("схема сообщений не изменилась без подъёма Net.PROTO", h == SCHEMA_HASH,
			"" if h == SCHEMA_HASH else "хэш %s, ждали %s: поднимите Net.PROTO и обновите SCHEMA_PROTO/SCHEMA_HASH" % [h, SCHEMA_HASH])
	return true


# ------------------------------------------------------------------ 5. ИНВЕНТАРИ (MP-G, #91)

## Команды InvOps, сундук, исследования: туда-обратно, размеры, битые кадры.
func _codec_inv() -> bool:
	print("== Кодек: команды инвентаря, сундук, исследования (MP-G) ==")
	var Op: Dictionary = NetCodec.InvOp
	var samples: Array = [
		[Op.MOVE, {"from": NetCodec.Box.CHEST, "fslot": 23, "to": NetCodec.Box.INV, "tslot": NetCodec.SLOT_AUTO,
				"id": 255, "n": 65535, "flags": NetCodec.MOVE_SWAP, "cell": 115199}],
		[Op.SPLIT, {"from": NetCodec.Box.INV, "fslot": 0, "to": NetCodec.Box.INV, "tslot": 35, "id": 9, "n": 0,
				"flags": 0, "cell": NetCodec.CELL_NONE}],
		[Op.TAKE_ALL, {"cell": 4242}], [Op.PUT_ALL, {"cell": 0}], [Op.CLOSE, {"cell": NetCodec.CELL_NONE}],
		[Op.MARK, {"cell": 4242}],
		[Op.CRAFT, {"recipe": 34, "times": 3}],
		[Op.DROP, {"from": NetCodec.Box.INV, "fslot": 35, "id": 3, "n": 64, "cell": NetCodec.CELL_NONE}],
		[Op.SELECT, {"slot": 9}], [Op.UNLOCK, {"node": 5}],
		[Op.FAIR, {"act": 4, "target": 123456}], [Op.FAIR, {"act": 9, "target": 1}],
		[Op.ERRAND, {"n": 7}],   # поручение города (ADR-028): какое поручение герой читал на доске
		[Op.NAME, {"shape": 8, "color": 7, "second": 1, "size": 3}],   # имя вещи за озером (StarEcho)
	]
	var all_ok: bool = true
	var bad_ok: bool = true
	for smp in samples:
		var b: PackedByteArray = NetCodec.encode_inv_args(int(smp[0]), smp[1])
		if NetCodec.decode_inv_args(int(smp[0]), b) != smp[1]:
			all_ok = false
			print("    расхождение: команда %d" % int(smp[0]))
		if not NetCodec.decode_inv_args(int(smp[0]), b.slice(0, b.size() - 1)).is_empty():
			bad_ok = false
	ok("команды InvOps: аргументы туда-обратно", all_ok)
	ok("команды InvOps: короткий кадр — отказ", bad_ok and NetCodec.decode_inv_args(99, PackedByteArray([1])).is_empty())
	var fair := {"id": 4, "raid_mode": 1, "rows": [{"id": 1, "history": [12, 14]}]}
	ok("ярмарка: снимок читается, слишком большой пакет отклонён",
			NetCodec.decode_fair(NetCodec.encode_fair(fair)) == fair
			and NetCodec.decode_fair(NetCodec.encode_fair({"nick": "x".repeat(33000)})).is_empty())
	var move: PackedByteArray = NetCodec.frame(NetCodec.Msg.CMD, NetCodec.encode_cmd(Op.MOVE, 1,
			NetCodec.encode_inv_args(Op.MOVE, samples[0][1])))
	ok("MOVE на проводе — 16 Б (кадр)", move.size() == 16, "%d Б" % move.size())
	ok("клетка ↔ u32", NetCodec.idx_cell(NetCodec.cell_idx(Vector2i(639, 179))) == Vector2i(639, 179)
			and NetCodec.cell_idx(Vector2i(-1, -1)) == NetCodec.CELL_NONE)
	var cs: Array = []
	for i in 24:
		cs.append([i % 40, i * 2])
	cs[23] = [255, 65535]
	var ch: Dictionary = NetCodec.decode_chest(NetCodec.encode_chest(77, NetCodec.CHEST_OPEN, cs))
	ok("CHEST 24 слота — 78 Б, туда-обратно", NetCodec.encode_chest(77, NetCodec.CHEST_OPEN, cs).size() == 78
			and ch.get("cell") == 77 and ch.get("flags") == NetCodec.CHEST_OPEN and ch.get("slots") == cs)
	ok("CHEST: битый — пусто", NetCodec.decode_chest(PackedByteArray([1, 2, 3, 4, 0, 5])).is_empty())
	# Сундук соседа (ADR-009 § 21): хвост — что числится за героем того, кому кадр.
	var tail_b: PackedByteArray = NetCodec.encode_chest(77, 0, cs, {8: 5, 12: 300}, true)
	var tail: Dictionary = NetCodec.decode_chest(tail_b)
	var none_b: PackedByteArray = NetCodec.encode_chest(77, 0, cs, {}, true)
	var bad_b: PackedByteArray = tail_b.duplicate()
	bad_b.append(9)
	ok("CHEST сундука соседа: хвост «твоё» туда-обратно; пустой хвост — пусто; без хвоста — null; битый хвост — пусто",
			tail_b.size() == 78 + 1 + 6 and tail.get("slots") == cs and tail.get("mine") == {8: 5, 12: 300}
			and none_b.size() == 79 and NetCodec.decode_chest(none_b).get("mine") == {} and ch.get("mine") == null
			and NetCodec.decode_chest(bad_b).is_empty(), str(tail.get("mine")))
	var tu: Dictionary = NetCodec.decode_tech(NetCodec.encode_tech(NetCodec.TechEv.UNLOCK, 1234, 3))
	var tf: Dictionary = NetCodec.decode_tech(NetCodec.encode_tech(NetCodec.TechEv.FRAGMENT, 7, 0, "…сигнал…"))
	ok("TECH туда-обратно (узел, обрывок)", tu.get("kind") == NetCodec.TechEv.UNLOCK and tu.get("research") == 1234
			and tu.get("arg") == 3 and tf.get("text") == "…сигнал…" and tf.get("research") == 7)
	ok("TECH UNLOCK — 4 Б", NetCodec.encode_tech(NetCodec.TechEv.UNLOCK, 1, 1).size() == 4)
	return true



# ------------------------------------------------------------------ MP-I (#94): КООПЕРАТИВ

func _codec_coop() -> bool:
	print("== Кодек: кооператив (MP-I) ==")
	var d: Dictionary = NetCodec.decode_coop(NetCodec.encode_coop_death(15.0, false))
	var h: Dictionary = NetCodec.decode_coop(NetCodec.encode_coop_death(-1.0, true))
	ok("COOP DEATH туда-обратно (отсчёт, зритель, вайп)", d.get("kind") == NetCodec.CoopEv.DEATH
			and is_equal_approx(float(d.get("delay", 0.0)), 15.0) and d.get("wipe") == false
			and float(h.get("delay", 0.0)) < 0.0 and h.get("wipe") == true)
	ok("COOP DEATH — 6 Б", NetCodec.encode_coop_death(3.0, true).size() == 6)
	var have: Dictionary = {9: 24, 3: 48, 255: 65535}
	var r: Dictionary = NetCodec.decode_coop(NetCodec.encode_coop_relay(have))
	ok("COOP RELAY туда-обратно, порядок ключей не важен", r.get("have") == have
			and NetCodec.encode_coop_relay({3: 48, 9: 24}) == NetCodec.encode_coop_relay({9: 24, 3: 48}))
	ok("COOP RELAY пустой — 2 Б", NetCodec.encode_coop_relay({}).size() == 2
			and (NetCodec.decode_coop(NetCodec.encode_coop_relay({})).get("have", null) as Dictionary).is_empty())
	# Требование релея от N (#139) — в том же кадре; деталь без вклада — с нулём «сдано».
	var need: Dictionary = {3: 60, 9: 30, 12: 2}
	var rq: Dictionary = NetCodec.decode_coop(NetCodec.encode_coop_relay({9: 24}, need))
	ok("COOP RELAY с требованием туда-обратно", rq.get("have") == {9: 24} and rq.get("req") == need
			and NetCodec.encode_coop_relay({9: 24}, need).size() == 2 + 5 * 3,
			"%s / %s" % [str(rq.get("have")), str(rq.get("req"))])
	var s: Dictionary = NetCodec.decode_coop(NetCodec.encode_coop_stats([120, 30, 7, 2],
			[["Аня", 1], ["Борис", 65535]]))
	ok("COOP STATS туда-обратно", s.get("team") == [120, 30, 7, 2]
			and s.get("players") == [["Аня", 1], ["Борис", 65535]])
	var bad: bool = NetCodec.decode_coop(PackedByteArray()).is_empty() \
			and NetCodec.decode_coop(PackedByteArray([NetCodec.CoopEv.DEATH, 1, 2])).is_empty() \
			and NetCodec.decode_coop(PackedByteArray([NetCodec.CoopEv.RELAY, 2, 9, 1])).is_empty() \
			and NetCodec.decode_coop(PackedByteArray([NetCodec.CoopEv.RELAY, 1, 9, 1, 0])).is_empty() \
			and NetCodec.decode_coop(PackedByteArray([99])).is_empty()
	ok("COOP: битый кадр — пусто", bad)
	var core: Dictionary = NetCodec.decode_coop(NetCodec.encode_coop_core(0x7F, Vector2i(320, 90)))
	var none: Dictionary = NetCodec.decode_coop(NetCodec.encode_coop_core(0x15, Vector2i(-1, -1)))
	ok("COOP CORE — 6 Б, дуги и клетка", NetCodec.encode_coop_core(0x7F, Vector2i(320, 90)).size() == 6
			and core.get("kind") == NetCodec.CoopEv.CORE and int(core.get("arcs", 0)) == 0x7F
			and core.get("cell") == Vector2i(320, 90)
			and none.get("cell") == Vector2i(-1, -1) and int(none.get("arcs", -1)) == 0x15)
	# Карточка «С возвращением!» сетевого мира (ADR-018, этап С1): строки и значки.
	var card: Array = [["С возвращением! Тебя не было 3 ч.", 0], ["В сундуках прибавилось: уголь × 48.", IDs.I.COAL],
			["Заходили: Аня, Борис.", 0]]
	var away: Dictionary = NetCodec.decode_coop(NetCodec.encode_coop_away(card))
	ok("COOP AWAY туда-обратно: строки и значки", away.get("kind") == NetCodec.CoopEv.AWAY and away.get("rows") == card,
			str(away.get("rows")))
	var many: Array = []
	for k in NetCodec.AWAY_ROWS_MAX + 5:
		many.append(["строка %d" % k, k])
	var room: int = NetCodec.AWAY_ROW_MAX / 2
	var long_row: Array = [["я".repeat(room + 400), 7], [Tr.pack("Заходили: %s.", ["я".repeat(room)]), 0]]
	var cut: Array = NetCodec.decode_coop(NetCodec.encode_coop_away(long_row)).get("rows", [])
	ok("COOP AWAY: строк не больше предела, длинная строка режется по букве, а упакованную хост переводит сам",
			(NetCodec.decode_coop(NetCodec.encode_coop_away(many)).get("rows", []) as Array).size() == NetCodec.AWAY_ROWS_MAX
			and cut.size() == 2 and String(cut[0][0]) == "я".repeat(room) and int(cut[0][1]) == 7
			and String(cut[1][0]).begins_with("Заходили: я"), str(cut).left(200))
	# Строка — Tr.pack (PROTO 200): вернувшийся прочтёт её на своём языке, а в 255 байт она не влезает.
	var goods: Array = []
	for item in ["Уголь", "Железная руда", "Стекло"]:
		goods.append(Tr.pack("%s × %d", [Tr.word(item, true), 48]))
	var packed_row: Array = [[Tr.pack("В сундуках прибавилось: %s.", [Tr.join(goods)]), 9]]
	var weight: int = String(packed_row[0][0]).to_utf8_buffer().size()
	ok("COOP AWAY: упакованная строка длиннее 255 байт доходит целой", weight > 255
			and NetCodec.decode_coop(NetCodec.encode_coop_away(packed_row)).get("rows") == packed_row, "%d Б" % weight)
	ok("COOP AWAY: битый кадр — пусто", NetCodec.decode_coop(PackedByteArray([NetCodec.CoopEv.AWAY])).is_empty()
			and NetCodec.decode_coop(PackedByteArray([NetCodec.CoopEv.AWAY, 1, 3, 0, 65])).is_empty()
			and NetCodec.decode_coop(PackedByteArray([NetCodec.CoopEv.AWAY, 200])).is_empty()
			and (NetCodec.decode_coop(NetCodec.encode_coop_away([])).get("rows", [0]) as Array).is_empty())
	# SONG (PROTO 199): что выросло за озером — как в сохранении, без сна Гостя.
	var song: Dictionary = {"fallen": true, "awake": true, "color": 4, "beats": 3, "worked": 0x1FE, "words": [
			{"shape": 1, "color": 1, "notes": [1, 4]}, {"shape": 8, "color": 7, "notes": [7, 1, 7]}]}
	var wire: PackedByteArray = NetCodec.encode_coop_song(song)
	ok("COOP SONG — 15 Б на два имени, туда-обратно", wire.size() == 15 and NetCodec.decode_coop(wire).get("song") == song,
			"%d Б, %s" % [wire.size(), str(NetCodec.decode_coop(wire).get("song"))])
	var asleep: Dictionary = NetCodec.decode_coop(NetCodec.encode_coop_song({"fallen": true})).get("song", {})
	ok("COOP SONG: звёздочка упала, а лапа ещё спит", bool(asleep.get("fallen")) and not bool(asleep.get("awake", true))
			and int(asleep.get("color", -1)) == 0 and (asleep.get("words", [0]) as Array).is_empty(), str(asleep))
	ok("COOP SONG: битый кадр — пусто", NetCodec.decode_coop(PackedByteArray([NetCodec.CoopEv.SONG, 3, 1])).is_empty()
			and NetCodec.decode_coop(wire.slice(0, wire.size() - 1)).is_empty()
			and NetCodec.decode_coop(PackedByteArray([NetCodec.CoopEv.SONG, 3, 1, 2, 0, 0, 200])).is_empty())
	return true


# ------------------------------------------------------------------ 6. КОМАНДА (MP-J, #95)

func _codec_team() -> bool:
	print("== Кодек команды: TEAM ==")
	var ev: Dictionary = NetCodec.TeamEv
	ok("TEAM.CALL туда-обратно", NetCodec.decode_team(NetCodec.encode_team(ev.CALL, 3))
			== {"kind": ev.CALL, "slot": 3, "id": 0})
	ok("TEAM.ANSWER туда-обратно", NetCodec.decode_team(NetCodec.encode_team(ev.ANSWER, 0))
			== {"kind": ev.ANSWER, "slot": 0, "id": 0})
	ok("TEAM.MASK туда-обратно (номер u16, слот; без маски — TEAM_NO_SLOT)",
			NetCodec.decode_team(NetCodec.encode_team(ev.MASK, 2, 65535)) == {"kind": ev.MASK, "slot": 2, "id": 65535}
			and NetCodec.decode_team(NetCodec.encode_team(ev.MASK, NetCodec.TEAM_NO_SLOT, 1))["slot"]
			== NetCodec.TEAM_NO_SLOT)
	ok("TEAM.REVEAL туда-обратно", NetCodec.decode_team(NetCodec.encode_team(ev.REVEAL, 0, 4097))["id"] == 4097)
	ok("TEAM битый / чужой вид → {}", NetCodec.decode_team(PackedByteArray([0])).is_empty()
			and NetCodec.decode_team(PackedByteArray([ev.CALL, 1, 2])).is_empty()
			and NetCodec.decode_team(PackedByteArray([ev.MASK, 1, 2])).is_empty()
			and NetCodec.decode_team(PackedByteArray([9, 1])).is_empty())
	return true


# ------------------------------------------------------------------ 7. ЧАТ (docs/chat.md)

func _codec_chat() -> bool:
	print("== Кодек чата: CHAT ==")
	var ev: Dictionary = NetCodec.ChatEv
	ok("CHAT.PHRASE туда-обратно", NetCodec.decode_chat(NetCodec.encode_chat(ev.PHRASE, 7, 15))
			== {"kind": ev.PHRASE, "slot": 7, "phrase": 15, "text": "", "n": 0})
	ok("CHAT.TEXT туда-обратно: слот, номер реплики, текст",
			NetCodec.decode_chat(NetCodec.encode_chat(ev.TEXT, 39, 0, "Привет, иди сюда!", 513))
			== {"kind": ev.TEXT, "slot": 39, "phrase": 0, "text": "Привет, иди сюда!", "n": 513}
			and int(NetCodec.decode_chat(NetCodec.encode_chat(ev.TEXT, 0, 0, "от клиента"))["n"]) == 0
			and int(NetCodec.decode_chat(NetCodec.encode_chat(ev.TEXT, 1, 0, "край", NetCodec.CHAT_N_MAX))["n"]) == 65535)
	# Правка реплики (цензор, ADR-014 § 3.6): тот же кадр, что у текста, другой вид.
	ok("CHAT.FIX туда-обратно: чья реплика, её номер и новые слова",
			NetCodec.decode_chat(NetCodec.encode_chat(ev.FIX, 4, 0, "мур мяу фыр!", 77))
			== {"kind": ev.FIX, "slot": 4, "phrase": 0, "text": "мур мяу фыр!", "n": 77})
	var long_text: String = "я".repeat(400)
	var packed: PackedByteArray = NetCodec.encode_chat(ev.TEXT, 1, 0, long_text, 9)
	var back: Dictionary = NetCodec.decode_chat(packed)
	ok("CHAT.TEXT длиннее %d Б обрезается по букве" % NetCodec.CHAT_TEXT_MAX,
			packed.size() == 5 + NetCodec.CHAT_TEXT_MAX and String(back.get("text", "")) == "я".repeat(120)
			and int(back.get("n", 0)) == 9, str(packed.size()))
	var fat: PackedByteArray = PackedByteArray([ev.TEXT, 1, 0, 0, 250])
	fat.append_array("x".repeat(250).to_utf8_buffer())
	ok("CHAT битый / чужой вид / длинный → {}", NetCodec.decode_chat(PackedByteArray([ev.PHRASE, 1])).is_empty()
			and NetCodec.decode_chat(PackedByteArray([ev.PHRASE, 1, 2, 3])).is_empty()
			and NetCodec.decode_chat(PackedByteArray([ev.TEXT, 1, 5, 65])).is_empty()
			and NetCodec.decode_chat(PackedByteArray([ev.TEXT, 1, 0, 0, 5, 65])).is_empty()
			and NetCodec.decode_chat(PackedByteArray([ev.FIX, 1, 0, 0])).is_empty()
			and NetCodec.decode_chat(PackedByteArray([9, 1, 2])).is_empty()
			and NetCodec.decode_chat(fat).is_empty())
	ok("CHAT идёт надёжным каналом 2 (клиент ↔ хост)", int(NetS.CHANNEL_OF.get(NetCodec.Msg.CHAT, -1)) == 2)
	# Жалоба (ADR-014 § 3.7): на кого, причина и номер реплики — пять байт, слов в кадре нет.
	ok("CHAT.REPORT туда-обратно: на кого, причина, номер реплики — пять байт",
			NetCodec.encode_chat_report(2, ChatRules.Report.PERSONAL, 513).size() == 5
			and NetCodec.decode_chat(NetCodec.encode_chat_report(2, ChatRules.Report.PERSONAL, 513))
			== {"kind": ev.REPORT, "slot": 2, "phrase": ChatRules.Report.PERSONAL, "text": "", "n": 513}
			and int(NetCodec.decode_chat(NetCodec.encode_chat_report(7, ChatRules.Report.OTHER))["n"]) == 0)
	ok("CHAT.REPORT битый (короче, длиннее) → {}", NetCodec.decode_chat(PackedByteArray([ev.REPORT, 1, 2, 3])).is_empty()
			and NetCodec.decode_chat(PackedByteArray([ev.REPORT, 1, 2, 3, 4, 5])).is_empty())
	# Строка соседа по миру: слов в кадре нет — слот адресата, случай и номер фразы.
	ok("CHAT.NPC туда-обратно: к кому обращается, случай, номер фразы и число к ней — пять байт",
			NetCodec.encode_chat_npc(3, 1, 4, 2).size() == 5
			and NetCodec.decode_chat(NetCodec.encode_chat_npc(3, 1, 4, 2))
			== {"kind": ev.NPC, "slot": 3, "phrase": 1, "index": 4, "arg": 2, "text": "", "n": 0}
			and int(NetCodec.decode_chat(NetCodec.encode_chat_npc(NetCodec.TEAM_NO_SLOT, 0, 0))["slot"]) == NetCodec.TEAM_NO_SLOT)
	ok("CHAT.NPC битый (короче, длиннее) → {}", NetCodec.decode_chat(PackedByteArray([ev.NPC, 1, 2, 3])).is_empty()
			and NetCodec.decode_chat(PackedByteArray([ev.NPC, 1, 2, 3, 4, 5])).is_empty())
	# Кот-цензор отдыхает (ADR-014 § 3.12): свой текст закрыт (1) или снова открыт (0) — три байта.
	ok("CHAT.REST туда-обратно: закрыт и открыт — три байта",
			NetCodec.encode_chat_rest(true).size() == 3
			and NetCodec.decode_chat(NetCodec.encode_chat_rest(true))
			== {"kind": ev.REST, "slot": 0, "phrase": 1, "text": "", "n": 0}
			and int(NetCodec.decode_chat(NetCodec.encode_chat_rest(false)).get("phrase", -1)) == 0)
	ok("CHAT.REST битый (короче, длиннее, флаг не 0 и не 1) → {}", NetCodec.decode_chat(PackedByteArray([ev.REST, 0])).is_empty()
			and NetCodec.decode_chat(PackedByteArray([ev.REST, 0, 1, 0])).is_empty()
			and NetCodec.decode_chat(PackedByteArray([ev.REST, 0, 2])).is_empty())
	return true


## Есть ли в тексте кошачий звук, которым фильтр заменяет запрещённое (ChatFilter.MASKS).
func _has_mask(text: String) -> bool:
	for m in ChatFilter.MASKS:
		if text.contains(m):
			return true
	return false


## Фильтр слов: что обязано замениться кошачьим звуком («мяу», «мур», «фыр»…) и что
## обязано остаться как было.
func _chat_filter() -> bool:
	print("== Чат: фильтр слов ==")
	# [сообщение, кусок, которого в ответе быть не должно]
	var rude: Array = [
		["иди на хуй", "хуй"], ["ХУЙ", "хуй"], ["хуйня какая-то", "хуйн"], ["нахуй", "хуй"],
		["похуй", "хуй"], ["охуеть", "хуе"], ["ахуеть", "хуе"], ["дохуя руды", "хуя"], ["нихуя", "хуя"],
		["пизда", "пизд"], ["пиздец", "пизд"], ["спиздил кирку", "пизд"], ["пиздёж", "пизд"],
		["блядь", "бляд"], ["блять", "блят"], ["бляяяять", "бля"], ["ну бля", "бля"], ["БЛЯ!!!", "бля"],
		["ебать", "ебат"], ["ёб твою", "ёб"], ["заебал", "заеб"], ["уёбок", "уёб"], ["долбоёб", "долбо"],
		["выёбывается", "выёб"], ["ебанутый", "ебан"], ["наебал", "наеб"], ["съебался", "съеб"],
		["ебло закрой", "ебло"], ["не ебёт", "ебёт"], ["иди ебись", "ебись"],
		["сука", "сука"], ["сукааа", "сука"], ["с у к а", "с у к а"], ["с.у.к.а", "с.у.к.а"], ["сучка", "сучк"],
		["мудак", "мудак"], ["пидор", "пидор"], ["пидорас", "пидор"], ["гандон", "гандон"],
		["залупа", "залуп"], ["шлюха", "шлюх"], ["дрочить", "дроч"], ["говно", "говн"], ["жопа", "жоп"],
		["срать", "срат"], ["насрал", "срал"], ["засранец", "сран"], ["обосрался", "срал"],
		["хер тебе", "хер"], ["херня", "херн"], ["нахер", "хер"],
		["xуй", "xуй"], ["cyka", "cyka"], ["сyка", "сyка"], ["6ля", "6ля"], ["п1зда", "п1зда"],
		["пи3да", "пи3да"], ["п!зда", "п!зда"], ["пошёл на х", "на х"], ["х*й", "х*й"], ["с*ка", "с*ка"], ["ху й", "ху й"], ["х у й", "х у й"],
		["х-у-й", "х-у-й"], ["п и з д а", "п и з д а"], ["иди на ху й", "ху й"], ["б л я", "б л я"],
		["blyat", "blyat"], ["blyaaat", "blya"], ["suka", "suka"], ["nahui", "hui"], ["naxuy", "xuy"],
		["pizdec", "pizd"], ["mudak", "mudak"], ["ebat", "ebat"], ["zaebal", "zaeb"], ["dolboeb", "dolbo"],
		["pidor", "pidor"], ["huy", "huy"], ["xuy", "xuy"], ["govno", "govn"], ["zhopa", "zhop"],
		["jopa", "jopa"], ["debil", "debil"],
		["fuck you", "fuck"], ["fuuuck", "fuu"], ["f*ck", "f*ck"], ["shit", "shit"], ["bitch", "bitch"],
		["fück you", "fück"], ["Fuçk", "fuçk"], ["bítch", "bítch"], ["şhit", "şhit"], ["pídor", "pídor"],
		["asshole", "asshole"], ["sh1t", "sh1t"], ["motherfucker", "fuck"], ["dick", "dick"], ["nigger", "nigg"],
		["ты дебил", "дебил"], ["идиот", "идиот"], ["придурок", "придур"], ["урод", "урод"],
		["тварь", "твар"], ["мразь", "мраз"], ["ты чмо", "чмо"], ["лох", "лох"], ["ты тупой", "тупой"],
		["даун", "даун"], ["дура", "дура"], ["сдохни", "сдохни"], ["убей себя", "убей"], ["заткнись", "заткн"],
		["хохол", "хохол"], ["жид", "жид"], ["чурка", "чурк"], ["нигер", "нигер"], ["москаль", "москал"],
		["секс", "секс"], ["порно", "порн"], ["сиськи", "сиськ"], ["письку", "письк"], ["минет", "минет"],
		["изнасилую", "изнасил"], ["трахнул", "трахн"],
	]
	var personal: Array = [
		["мой номер 89161234567", "8916"], ["+7 (916) 123-45-67", "916"], ["8 916 123 45 67", "916"],
		["пиши в тг", "тг"], ["мой телеграм vasya", "телеграм"], ["го в дискорд", "дискорд"],
		["добавь в вк", "вк"], ["vk.com/id1", "vk"], ["https://example.com/x", "example"],
		["www.site.ru", "site"], ["почта vasya@mail.ru", "mail"], ["сколько тебе лет?", "лет"],
		["где ты живёшь?", "живёшь"], ["ты откуда?", "откуда"], ["скинь фотку", "фотк"],
		["не говори маме", "маме"], ["какой твой адрес", "адрес"], ["скажи пароль", "парол"],
		["восемь девять один шесть один два три", "девять"], ["мой инстаграм", "инстаграм"],
		["у тебя есть тик ток", "тик"], ["ватсап есть?", "ватсап"], ["сайт точка ру", "точка"],
		["discord есть?", "discord"], ["го в Telegram", "telegram"], ["1 2 3 4 5 6 7 8 9 0", "5 6"],
		["мне 9 лет", "9 лет"], ["мне девять лет", "девять"], ["я в 3 классе", "классе"],
		["напиши мне на почту", "почту"], ["мой ник в тг @vasya", "vasya"],
	]
	var good: Array = [
		"привет, как дела?", "я нашёл руду!", "иди сюда", "хлеба хочешь?", "у меня учёба", "корабля нет",
		"сабля", "рубля не хватает", "застрахуй дом", "не психуй", "я психую", "команда", "мандарин",
		"тебя жду", "себя береги", "себе возьми", "страх и ужас", "тупик", "лохматый кот", "жидкость",
		"небо голубое", "мебель", "ребята", "ребёнок", "хохолок", "погребок", "стебель", "серебро",
		"истребитель", "употреблять", "потреблять", "углубляться", "оскорблять", "ослабляет", "гребля",
		"колеблется", "сухую ветку", "плохую", "тихую", "глухую", "наверху есть руда", "наверху я",
		"наверху и внизу", "хулиган", "подстрахуй меня", "гондола приехала", "упорно копаю", "спорно",
		"сосны и ёлки", "сосиска", "пенистый", "педикюр", "стервятник", "канал", "анализ", "мейнкун",
		"мудрый", "мудрец", "придумал", "задумал", "ты молодец", "ниндзя", "победил", "победа",
		"хлебать суп", "хлебнул воды", "колебался", "выгребать", "скажи пожалуйста", "я психую",
		"страхуем", "списал", "подписал", "собрал", "рассыпал", "ссора", "ссылка", "рассада", "ссадина",
		"у меня 250 монет", "дай 10 угля", "через 3 дня", "1000 рыбок", "день 5", "раз два три",
		"я в домике", "встретимся у маяка", "как тебя зовут?", "мне скучно", "тени идут", "*машет лапой*",
		"го копать", "да нет", "ну и", "я не ел", "ты и я", "ух ты", "с нами", "под землёй",
		"скинь руду", "номер слота", "сколько тебе руды?", "откуда ты знаешь", "ты откуда пришёл",
		"парус", "адреналин", "инструмент", "вкусно", "телега", "телефон сел", "почта пришла",
		"gg", "ok", "lol", "hi", "nice", "good game", "her name", "nah", "blueberry", "bluebird",
		"class", "pass", "assassin", "cocktail", "peacock", "grape", "hello", "Мурград",
		"мне 5 руды", "в 3 раза больше", "привет!как дела", "ура!!!", "Олеговна", "скипидар",
		"заштрихуй", "не сплохуй", "paddle", "here we go", "good job", "scale", "ниссан",
		"блин, опять умер", "капец я упал", "ну ты и нуб лол", "хз где ты", "спс, ты лучший",
		"чёрт, тени сломали стену", "Тени идут!", "сходи за лупой",
		"¡Hola! ¿Qué tal?", "João é legal", "Merhaba Şule", "Çağla, gel buraya", "Íñigo", "Zoë",
	]
	var rude_left: Array = []
	var twice: Array = []
	for c in rude:
		var r: Dictionary = ChatFilter.clean(String(c[0]))
		if int(r["hits"]) == 0 or String(r["text"]).to_lower().contains(String(c[1])) \
				or not _has_mask(String(r["text"])):
			rude_left.append("%s → %s" % [c[0], r["text"]])
		# Получатель фильтрует ещё раз (NetChat._show): очищенное должно пройти как есть.
		var again: Dictionary = ChatFilter.clean(String(r["text"]))
		if int(again["hits"]) != 0 or String(again["text"]) != String(r["text"]):
			twice.append("%s → %s → %s" % [c[0], r["text"], again["text"]])
	ok("грубое: %d сообщений — слово заменено кошачьим звуком" % rude.size(), rude_left.is_empty(),
			"; ".join(PackedStringArray(rude_left)))
	ok("очищенное сообщение второй проход фильтра не меняет", twice.is_empty(), "; ".join(PackedStringArray(twice)))
	var masks_bad: Array = []
	for m in ChatFilter.MASKS:
		if m.length() != 3 or not ChatFilter.is_clean(m) or not ChatFilter.name_ok(m):
			masks_bad.append(m)
	ok("звуки замены (%d) — по три буквы и сами проходят фильтр" % ChatFilter.MASKS.size(),
			masks_bad.is_empty() and ChatFilter.MASKS.size() >= 3 and ChatFilter.MASKS[0] == ChatFilter.MASK, str(masks_bad))
	var three: String = String(ChatFilter.clean("дебил идиот урод")["text"])
	var sounds: PackedStringArray = three.split(" ")
	ok("три грубых слова подряд — три разных звука", sounds.size() == 3 and sounds[0] != sounds[1]
			and sounds[1] != sounds[2] and sounds[0] != sounds[2] and _has_mask(three), three)
	ok("звук зависит от длины сообщения и номера замены, а не от слова",
			String(ChatFilter.clean("ты дебил")["text"]) == "ты " + ChatFilter.mask_at(8, 0)
			and String(ChatFilter.clean("ты идиот")["text"]) == "ты " + ChatFilter.mask_at(8, 0)
			and String(ChatFilter.clean("ну ты дебил")["text"]) == "ну ты " + ChatFilter.mask_at(11, 0)
			and ChatFilter.mask_at(8, 0) != ChatFilter.mask_at(11, 0),
			"%s | %s" % [ChatFilter.clean("ты дебил")["text"], ChatFilter.clean("ну ты дебил")["text"]])
	var personal_left: Array = []
	for c in personal:
		var r2: Dictionary = ChatFilter.clean(String(c[0]))
		if int(r2["hits"]) == 0 or not bool(r2["personal"]) or String(r2["text"]).to_lower().contains(String(c[1])):
			personal_left.append("%s → %s" % [c[0], r2["text"]])
	ok("личное: %d сообщений — телефон, ссылка, мессенджер, вопрос про возраст и дом заменены" % personal.size(),
			personal_left.is_empty(), "; ".join(PackedStringArray(personal_left)))
	var good_hit: Array = []
	for s in good:
		var r3: Dictionary = ChatFilter.clean(String(s))
		if int(r3["hits"]) != 0 or String(r3["text"]) != String(s):
			good_hit.append("%s → %s" % [s, r3["text"]])
	ok("обычное: %d сообщений — фильтр ничего не тронул" % good.size(), good_hit.is_empty(),
			"; ".join(PackedStringArray(good_hit)))

	var mixed: Dictionary = ChatFilter.clean("ну ты и дебил, иди сюда")
	ok("заменяется слово, а не всё сообщение", String(mixed["text"]) == "ну ты и фыр, иди сюда"
			and int(mixed["hits"]) == 1 and not bool(mixed["personal"]), String(mixed["text"]))
	ok("невидимые знаки внутри слова не прячут его",
			int(ChatFilter.clean("су\u200bка")["hits"]) == 1 and int(ChatFilter.clean("с\u0301ука")["hits"]) == 1)
	ok("перевод строки и табуляция — пробел, длина не больше %d" % ChatFilter.MAX_LEN,
			ChatFilter.tidy("  привет\n\tвсем  ") == "привет всем"
			and ChatFilter.tidy("я".repeat(500)).length() == ChatFilter.MAX_LEN)
	ok("пустое и из одних пробелов — пусто", ChatFilter.tidy(" \n ") == "" and String(ChatFilter.clean("")["text"]) == "")
	var phrase_bad: Array = []
	for p in ChatRules.PHRASES:
		if not ChatFilter.is_clean(p):
			phrase_bad.append(p)
	ok("готовые фразы (%d) сами проходят фильтр" % ChatRules.PHRASES.size(), phrase_bad.is_empty(), str(phrase_bad))

	var nick_good: Array = ["Аня", "Борис", "Себастьян", "Хлебушек", "Лохматик", "Мандаринка", "Серёжа",
			"Котик2015", "Ёжик_42", "Bob-1.2", "А Б", "Игрок", "Сервер", "Мурзик", "Рыжик", "Пушок", "Тёма",
			"Лёха", "Глеб", "Небесный", "Страж", "Ninja_Cat", "Master", "Shadow", "Hello Kitty",
			"Íñigo", "Şule", "João", "Çağla Öz", "Zoë"]
	var nick_bad: Array = ["Сука", "Су_ка", "Х.У.Й", "xyu", "Pidor", "89161234567", "мой тг", "Пиздюк",
			"Mudak", "Дебил", "Пи_зда", "vk com", "Pídor", "Fück", "Bítch"]
	var nick_good_hit: Array = nick_good.filter(func(n: String) -> bool: return NetS.nick_error(n) != "")
	var nick_bad_pass: Array = nick_bad.filter(func(n: String) -> bool: return NetS.nick_error(n) == "")
	ok("ники: %d обычных проходят фильтр" % nick_good.size(), nick_good_hit.is_empty(), str(nick_good_hit))
	ok("ники: %d грубых и с контактами отклонены" % nick_bad.size(), nick_bad_pass.is_empty(), str(nick_bad_pass))
	ok("чужое название игры показывается без грубых слов", NetS.shown_name("Мурград Ани") == "Мурград Ани"
			and NetS.shown_name("сервер дебилов") == "сервер мяф", NetS.shown_name("сервер дебилов"))
	# Замурлыкать фразу целиком (ChatFilter.purr): слово — звук, «!» и «?» остаются.
	var purr_bad: Array = []
	for raw in ["уходи, с тобой никто не играет!", "а ты в каком городе живёшь?", "привет", "я", "!!!", "a b c d e f g h i j k l m n o p"]:
		var p: String = ChatFilter.purr(raw)
		var meows: PackedStringArray = p.trim_suffix("!").trim_suffix("?").split(" ")
		var all_masks: bool = true
		for s in meows:
			all_masks = all_masks and ChatFilter.MASKS.has(s)
		if not all_masks or meows.size() > ChatFilter.PURR_WORDS or p.length() > ChatFilter.MAX_LEN or not ChatFilter.is_clean(p) \
				or String(ChatFilter.clean(p)["text"]) != p:
			purr_bad.append("%s → %s" % [raw, p])
	ok("замурлыканная фраза — только кошачьи звуки, не длиннее %d слов и сама проходит фильтр" % ChatFilter.PURR_WORDS,
			purr_bad.is_empty(), str(purr_bad))
	ok("слов столько же, сколько было; знак в конце остаётся; соседние слова звучат по-разному",
			ChatFilter.purr("уходи, с тобой никто не играет!") == "мур мрр фыр мяф мяу мур!"
			and ChatFilter.purr("а ты в каком городе живёшь?").split(" ").size() == 6 and ChatFilter.purr("привет") == "мур"
			and ChatFilter.purr("НЕ ИГРАЙ С НИМ").split(" ").size() == 4
			and ChatFilter.purr("") == "" and ChatFilter.purr("  \n ") == "" and ChatFilter.purr("!!!") == "фыр!",
			"%s | %s | %s" % [ChatFilter.purr("уходи, с тобой никто не играет!"), ChatFilter.purr("привет"), ChatFilter.purr("!!!")])
	return true


## Очередь реплик, которые ждут цензора (ChatHold, ADR-014 § 3.6), — на своих часах.
func _chat_hold() -> void:
	var D: Dictionary = ChatHold.Do
	var wait: float = ChatHold.HOLD_SEC
	# Ответ успел: обычная реплика уходит сразу, как он пришёл.
	var q: ChatHold = ChatHold.new()
	q.add(1, 101, "u7", 7, 2, "го строить башню", 0.0, wait)
	var early: Array = q.step(0.5)
	ok("цензор ещё не ответил — реплика придержана", early.is_empty() and q.held() == 1)
	ok("ответ «обычная» — реплика уходит как есть и из очереди выбывает", q.resolve(101, false)
			and _todo(q.step(0.6)) == [[D.RELEASE, 1, false]] and q.lines.is_empty())
	# Ответ успел, реплика обидная: уходит мурчанием, говорящий свои слова уже видел.
	q.add(2, 102, "u7", 7, 2, "уходи, с тобой никто не играет", 1.0, wait)
	q.resolve(102, true, "bullying")
	var todo: Array = q.step(1.2)
	ok("ответ «обидная» — реплика уходит мурчанием, причину очередь помнит",
			_todo(todo) == [[D.RELEASE, 2, true]] and bool(todo[0]["line"]["echoed"])
			and String(todo[0]["line"]["why"]) == "bullying" and q.lines.is_empty())
	# Ответ опоздал: реплика ушла как есть, а потом её правят.
	q.add(3, 103, "u7", 7, 2, "ты всё равно ничего не умеешь", 10.0, wait)
	ok("ответа нет %.0f с — реплика уходит как есть, но очередь её помнит" % wait,
			q.step(10.0 + wait - 0.1).is_empty() and _todo(q.step(10.0 + wait)) == [[D.RELEASE, 3, false]]
			and q.lines.size() == 1 and q.held() == 0)
	ok("запоздалый ответ «обидная» — разосланную реплику правят, один раз",
			q.resolve(103, true, "bullying") and _todo(q.step(20.0)) == [[D.FIX, 3, true]]
			and q.lines.is_empty() and not q.resolve(103, true) and q.step(21.0).is_empty())
	q.add(4, 104, "u7", 7, 2, "привет", 30.0, wait)
	q.step(30.0 + wait)
	ok("запоздалый ответ «обычная» — ничего не делается", q.resolve(104, false) and q.step(40.0).is_empty()
			and q.lines.is_empty())
	q.add(5, 105, "u7", 7, 2, "пока", 50.0, wait)
	q.step(50.0 + wait)
	ok("через %.0f с после рассылки реплику уже не правят" % ChatHold.FIX_SEC,
			q.step(50.0 + wait + ChatHold.FIX_SEC + 0.1).is_empty() and q.lines.is_empty() and not q.resolve(105, true))
	# Порядок: реплики одного игрока уходят так, как он их сказал; чужие друг друга не держат.
	q = ChatHold.new()
	q.add(10, 110, "u7", 7, 2, "первая", 0.0, wait)
	q.add(11, 111, "u7", 7, 2, "вторая", 0.2, wait)
	q.add(12, 112, "u9", 9, 3, "чужая", 0.3, wait)
	q.resolve(111, false)
	q.resolve(112, false)
	ok("про вторую реплику ответ пришёл раньше — она ждёт первую; чужая уходит сразу",
			_todo(q.step(0.5)) == [[D.RELEASE, 12, false]] and q.held() == 2)
	q.resolve(110, true, "rude")
	ok("первая дождалась ответа — обе уходят по порядку", _todo(q.step(0.8)) == [[D.RELEASE, 10, true], [D.RELEASE, 11, false]]
			and q.lines.is_empty())
	# Ждать не велено (служба просит не придерживать): реплика уходит сразу, поправить её можно.
	q.add(20, 120, "u7", 7, 2, "сразу", 100.0, 0.0)
	todo = q.step(100.0)
	ok("без ожидания реплика уходит сразу и всем, говорящему тоже", _todo(todo) == [[D.RELEASE, 20, false]]
			and not bool(todo[0]["line"]["echoed"]) and q.resolve(120, true, "rude")
			and _todo(q.step(101.0)) == [[D.FIX, 20, true]])
	# Пересказ по-кошачьи (CatRetell, ADR-014 § 3.11): плохая реплика помнит, чем её заменить.
	q = ChatHold.new()
	q.add(30, 130, "u7", 7, 2, "отвали от моего дома", 200.0, wait)
	q.add(31, 131, "u7", 7, 2, "го строить маяк", 200.1, wait)
	q.resolve(130, true, "rude", "отойди от моего дома, мяу")
	q.resolve(131, false, "", "чужие слова")
	todo = q.step(200.2)
	ok("ответ «плохая» с пересказом — очередь помнит пересказ; обычной реплике пересказ не положен",
			_todo(todo) == [[D.RELEASE, 30, true], [D.RELEASE, 31, false]]
			and String(todo[0]["line"]["say"]) == "отойди от моего дома, мяу" and String(todo[1]["line"]["say"]) == "")
	q.add(32, 132, "u7", 7, 2, "заткнись и копай", 300.0, 0.0)
	q.step(300.0)
	q.resolve(132, true, "rude", "тише и копай, мяу")
	todo = q.step(301.0)
	ok("запоздалый ответ с пересказом — разосланную реплику правят пересказом",
			_todo(todo) == [[D.FIX, 32, true]] and String(todo[0]["line"]["say"]) == "тише и копай, мяу")
	# Пересказ — второй шаг цензора: он приходит следом за ответом «плохая».
	q = ChatHold.new()
	q.add(40, 140, "u7", 7, 2, "первая", 400.0, wait)
	q.add(41, 141, "u7", 7, 2, "отвали от моего дома", 400.1, wait)
	q.resolve(141, true, "rude")
	ok("пересказ пришёл, пока плохая реплика ждёт в очереди свою раннюю соседку, — она уйдёт сразу пересказом",
			q.step(400.2).is_empty() and q.retell(141, "отойди от моего дома, мяу") and not q.retell(140, "чужое")
			and not q.retell(999, "чужое"))
	q.resolve(140, false)
	todo = q.step(400.3)
	ok("…и уходит: первая — словами, вторая — пересказом", _todo(todo) == [[D.RELEASE, 40, false], [D.RELEASE, 41, true]]
			and String(todo[1]["line"]["say"]) == "отойди от моего дома, мяу" and String(todo[0]["line"]["say"]) == "")
	ok("реплика уже разослана мурчанием — в очереди её нет: править её будут у игроков", not q.retell(141, "отойди, мяу"))
	# Очередь не растёт без конца.
	q = ChatHold.new()
	for i in ChatHold.MAX + 3:
		q.add(100 + i, 1000 + i, "u%d" % i, i + 2, 0, "реплика", 0.0, wait)
	var forced: Array = q.step(0.1)
	ok("очередь длиннее %d — самые старые реплики больше не ждут" % ChatHold.MAX,
			forced.size() == 3 and int(forced[0]["line"]["n"]) == 100 and q.held() == ChatHold.MAX, str(forced.size()))
	_cat_retell()


## Пересказ по-кошачьи (CatRetell, ADR-014 § 3.11): модель не говорит за ребёнка. Таблица
## случаев — общая со службой (tools/server/retell_cases.json): правила у них одни.
func _cat_retell() -> void:
	var cases = JSON.parse_string(FileAccess.get_file_as_string("res://tools/server/retell_cases.json"))
	var wrong: Array = []
	var passed: int = 0
	if cases is Array:
		for c in cases:
			var got: String = CatRetell.fix(String(c["line"]), String(c["say"]), String(c["category"]))
			if got != String(c["out"]):
				wrong.append("%s: «%s» вместо «%s»" % [String(c["about"]), got, String(c["out"])])
			elif got != "":
				passed += 1
	ok("пересказ по-кошачьи: таблица случаев, общая со службой, — годные показаны, негодные отброшены",
			cases is Array and (cases as Array).size() >= 50 and wrong.is_empty() and passed >= 20,
			"случаев %d, годных %d; %s" % [(cases as Array).size() if cases is Array else 0, passed, str(wrong)])
	# Чего служба проверить не может: фильтр слов есть только в игре.
	ok("пересказ со словом из списков фильтра или с телефоном не годится",
			CatRetell.fix("ты дурак, отдай сундук", "дурак, отдай сундук", "rude") == ""
			and CatRetell.fix("звони 89161234567, тупица", "звони 89161234567, мяу", "rude") == ""
			and CatRetell.fix("отвали от моего дома", "отойди от моего дома", "rude") == "отойди от моего дома, мяу")
	ok("слова для сверки: строчные, «ё» как «е», знаки — не слова",
			Array(CatRetell.words("Ёлки-палки, НЕ трогай!  мой_дом 42")) == ["елки", "палки", "не", "трогай", "мой", "дом", "42"],
			str(CatRetell.words("Ёлки-палки, НЕ трогай!  мой_дом 42")))
	# Куски: [слова, отрицание, с нового куска]. Та же строка — в tools/server/test_moderator.py.
	var pieces: Array = CatRetell.pieces("Из-за тебя, НЕ трогай - ни шагу; нет руды — не")
	ok("куски для сверки: «не» и «ни» склеены со своим словом, знак и дефис между словами начинают новый кусок, дефис в слове — нет",
			pieces == [["из", false, true], ["за", false, false], ["тебя", false, false], ["не трогай", true, true],
			["ни шагу", true, true], ["нет", true, true], ["руды", false, false], ["не", true, true]], str(pieces))
	# Одно слово сорок раз: перебор, какое из одинаковых слов осталось, не растёт без меры.
	var started: int = Time.get_ticks_msec()
	var many: String = CatRetell.fix("иди ".repeat(40) + "тупица", "иди ".repeat(12) + "иди, мяу", "rude")
	ok("реплика из одного и того же слова сверяется сразу", many == "иди ".repeat(12) + "иди, мяу"
			and Time.get_ticks_msec() - started < 200, "%d мс, «%s»" % [Time.get_ticks_msec() - started, many])


## Решение хоста по жалобе игрока (ChatRules.report) — на своих часах.
func _chat_report() -> void:
	ok("причины жалобы: четыре, у каждой слово для журнала и надпись для кнопки",
			ChatRules.REPORT_KEYS.size() == 4 and ChatRules.REPORT_LABELS.size() == 4
			and ChatRules.report_key(ChatRules.Report.RUDE) == "rude" and ChatRules.report_key(ChatRules.Report.OTHER) == "other"
			and ChatRules.report_key(4) == "" and ChatRules.report_key(-1) == "")
	var st: Dictionary = ChatRules.new_sender()
	var r: Dictionary = ChatRules.report(st, 0.0, "u22")
	ok("жалоба принята: её надо записать, игроку — «спасибо»", bool(r["ok"]) and bool(r["fresh"])
			and String(r["note"]) == ChatRules.NOTE_REPORTED)
	r = ChatRules.report(st, 5.0, "u22")
	ok("на того же игрока сразу второй раз — «спасибо», но вторая запись не нужна", bool(r["ok"]) and not bool(r["fresh"])
			and String(r["note"]) == ChatRules.NOTE_REPORTED)
	var fresh: Array = [bool(ChatRules.report(st, 6.0, "u33")["fresh"]), bool(ChatRules.report(st, 7.0, "u44")["fresh"])]
	r = ChatRules.report(st, 8.0, "u55")
	ok("жалоб подряд — не больше %d: четвёртая не принята, игроку сказано подождать" % ChatRules.REPORT_BURST,
			fresh == [true, true] and not bool(r["ok"]) and not bool(r["fresh"]) and String(r["note"]) == ChatRules.NOTE_REPORT_FAST)
	r = ChatRules.report(st, 8.0 + ChatRules.REPORT_REFILL_SEC + 1.0, "u55")
	ok("через %.0f с можно пожаловаться снова" % ChatRules.REPORT_REFILL_SEC, bool(r["ok"]) and bool(r["fresh"]))
	r = ChatRules.report(st, ChatRules.REPORT_SAME_SEC + 400.0, "u22")
	ok("на того же игрока через %.0f с — новая запись" % ChatRules.REPORT_SAME_SEC, bool(r["ok"]) and bool(r["fresh"]))
	ok("жалобы и сообщения считаются отдельно: жалобы не съедают запас чата",
			bool(ChatRules.judge(st, 1000.0, ChatRules.Mode.TEXT, false, 0, "")["ok"]))


## Действия очереди цензора коротко: [[что, номер реплики, обидная]].
func _todo(list: Array) -> Array:
	var out: Array = []
	for a in list:
		out.append([int(a["do"]), int(a["line"]["n"]), bool(a["bad"])])
	return out


## Режимы чата и решение хоста по сообщению (ChatRules.judge) — без сети, свои часы.
func _chat_rules() -> bool:
	print("== Чат: режимы и решение хоста ==")
	var M: Dictionary = ChatRules.Mode
	ok("выделенный сервер без флага — фразы и свой текст с фильтром (настройка устройства сервера не в счёт)",
			ChatRules.mode_for_host(PackedStringArray(["--server"]), true, M.TEXT) == M.TEXT
			and ChatRules.mode_for_host(PackedStringArray(["--server"]), true, M.OFF) == M.TEXT)
	ok("игра из меню — настройка хозяина",
			ChatRules.mode_for_host(PackedStringArray(), false, M.TEXT) == M.TEXT
			and ChatRules.mode_for_host(PackedStringArray(), false, M.OFF) == M.OFF)
	ok("флаг --chat= важнее всего, мусор во флаге не считается",
			ChatRules.mode_for_host(PackedStringArray(["--server", "--chat=text"]), true, M.OFF) == M.TEXT
			and ChatRules.mode_for_host(PackedStringArray(["--chat=off"]), false, M.TEXT) == M.OFF
			and ChatRules.mode_for_host(PackedStringArray(["--server", "--chat=phrases"]), true, M.TEXT) == M.PHRASES
			and ChatRules.mode_for_host(PackedStringArray(["--server", "--chat=off"]), true, M.TEXT) == M.OFF
			and ChatRules.mode_for_host(PackedStringArray(["--server", "--chat=да"]), true, M.OFF) == M.TEXT)
	ok("игроку можно не больше, чем разрешают сервер и его настройка",
			ChatRules.effective(M.TEXT, M.PHRASES) == M.PHRASES and ChatRules.effective(M.PHRASES, M.TEXT) == M.PHRASES
			and ChatRules.effective(M.TEXT, M.OFF) == M.OFF and ChatRules.effective(M.TEXT, M.TEXT) == M.TEXT)
	ok("пока игру никто не настроил — только готовые фразы", NetS.new().chat_mode == M.PHRASES)

	var st: Dictionary = ChatRules.new_sender()
	var r: Dictionary = ChatRules.judge(st, 0.0, M.TEXT, false, 5, "")
	ok("фраза проходит и приходит словами", bool(r["ok"]) and String(r["text"]) == ChatRules.PHRASES[5], str(r))
	ok("фразы с чужим номером нет", not bool(ChatRules.judge(ChatRules.new_sender(), 0.0, M.TEXT, false, 200, "")["ok"])
			and not bool(ChatRules.judge(ChatRules.new_sender(), 0.0, M.TEXT, false, -1, "")["ok"]))
	r = ChatRules.judge(ChatRules.new_sender(), 0.0, M.PHRASES, true, 0, "привет")
	ok("режим «только фразы»: свой текст отклонён с объяснением", not bool(r["ok"])
			and String(r["why"]) == ChatRules.NOTE_PHRASES_ONLY, str(r))
	r = ChatRules.judge(ChatRules.new_sender(), 0.0, M.OFF, false, 0, "")
	ok("режим «выключен»: не проходит и фраза", not bool(r["ok"]) and String(r["why"]) == ChatRules.NOTE_OFF)

	# Частота: запас BURST, потом по одному раз в REFILL_SEC.
	st = ChatRules.new_sender()
	var passed: int = 0
	for i in 6:
		if bool(ChatRules.judge(st, 10.0 + 0.1 * float(i), M.TEXT, false, i, "")["ok"]):
			passed += 1
	ok("шесть фраз подряд: проходит запас %d" % ChatRules.BURST, passed == ChatRules.BURST, str(passed))
	r = ChatRules.judge(st, 10.7, M.TEXT, false, 9, "")
	ok("слишком часто — отказ с объяснением", not bool(r["ok"]) and String(r["why"]) == ChatRules.NOTE_FAST)
	ok("через %.0f с запас вернул одно сообщение" % ChatRules.REFILL_SEC,
			bool(ChatRules.judge(st, 10.7 + ChatRules.REFILL_SEC + 0.1, M.TEXT, false, 9, "")["ok"])
			and not bool(ChatRules.judge(st, 10.9 + ChatRules.REFILL_SEC, M.TEXT, false, 10, "")["ok"]))

	# Повтор.
	st = ChatRules.new_sender()
	ChatRules.judge(st, 0.0, M.TEXT, true, 0, "Иди сюда")
	r = ChatRules.judge(st, 1.0, M.TEXT, true, 0, "иди сюда")
	ok("то же сообщение сразу — отказ", not bool(r["ok"]) and String(r["why"]) == ChatRules.NOTE_REPEAT, str(r))
	ok("то же сообщение через %.0f с — можно" % ChatRules.REPEAT_SEC,
			bool(ChatRules.judge(st, 1.0 + ChatRules.REPEAT_SEC, M.TEXT, true, 0, "иди сюда")["ok"]))

	# Фильтр и замечание отправителю.
	st = ChatRules.new_sender()
	r = ChatRules.judge(st, 0.0, M.TEXT, true, 0, "ты дебил")
	ok("грубое слово: сообщение идёт с кошачьим звуком, отправителю — замечание", bool(r["ok"])
			and String(r["text"]) == "ты фыр" and String(r["note"]) == ChatRules.NOTE_RUDE, str(r))
	r = ChatRules.judge(ChatRules.new_sender(), 0.0, M.TEXT, true, 0, "мой номер 89161234567")
	ok("телефон: заменён, отправителю — про безопасность", bool(r["ok"]) and not String(r["text"]).contains("8916")
			and bool(r["personal"]) and String(r["note"]) == ChatRules.NOTE_PERSONAL, str(r))

	# Замурлыкивание: STRIKES сообщений с запрещённым — и свой текст игрока слышен мурчанием.
	# Плохие слова не наказывают, а обезвреживают: говорить он может, фразы — как обычно.
	st = ChatRules.new_sender()
	var t: float = 100.0
	var last: Dictionary = {}
	for i in ChatRules.STRIKES:
		last = ChatRules.judge(st, t, M.TEXT, true, 0, "дебил номер %d" % i)
		t += 10.0
	ok("%d сообщений с запрещённым — игрок замурлыкан, ему сказано на сколько" % ChatRules.STRIKES,
			String(last["note"]) == ChatRules.NOTE_PURR_START and float(st["purr_until"]) > t
			and bool(last["ok"]) and not bool(last["purred"]), str(last))
	ok("в замечании «пять минут» — столько и длится", is_equal_approx(ChatRules.PURR_SEC, 300.0)
			and ChatRules.NOTE_PURR_START.contains("Пять минут"))
	r = ChatRules.judge(st, t, M.TEXT, true, 0, "привет всем, я тут!")
	ok("замурлыкан: текст проходит, но всем идёт мурчание — и отправителю сказано, что его так слышно",
			bool(r["ok"]) and bool(r["purred"]) and String(r["text"]) == ChatFilter.purr("привет всем, я тут!")
			and String(r["text"]) == "мяф мяу мур мрр!" and String(r["note"]) == ChatRules.NOTE_PURRED and int(r["hits"]) == 0, str(r))
	r = ChatRules.judge(st, t + 3.0, M.TEXT, true, 0, "привет всем, я тут!")
	ok("замурлыканный повтор — всё равно повтор", not bool(r["ok"]) and String(r["why"]) == ChatRules.NOTE_REPEAT, str(r))
	r = ChatRules.judge(st, t + 10.0, M.TEXT, false, 0, "")
	ok("готовые фразы замурлыканный говорит словами", bool(r["ok"]) and not bool(r["purred"]) and String(r["text"]) == ChatRules.PHRASES[0])
	r = ChatRules.judge(st, t + ChatRules.PURR_SEC + 1.0, M.TEXT, true, 0, "привет всем")
	ok("через %.0f с его снова слышно словами" % ChatRules.PURR_SEC, bool(r["ok"]) and not bool(r["purred"])
			and String(r["text"]) == "привет всем", str(r))
	# Замурлыкать может и модератор (ChatWatch): срок только растёт.
	st = ChatRules.new_sender()
	ChatRules.purr(st, 600.0)
	ChatRules.purr(st, 60.0)
	r = ChatRules.judge(st, 500.0, M.TEXT, true, 0, "уходи, с тобой никто не играет")
	ok("замурлыкан модератором: чистые по словам, но обидные слова слышны мурчанием", bool(r["purred"])
			and is_equal_approx(float(st["purr_until"]), 600.0) and not String(r["text"]).contains("уходи"), str(r))

	# Реплику замурлыкал цензор (ChatHold, NetChat): она идёт в тот же счёт, что слова из списков.
	st = ChatRules.new_sender()
	var struck: Array = []
	for i in ChatRules.STRIKES:
		struck.append(ChatRules.strike(st, 10.0 * float(i)))
	ok("реплики, замурлыканные цензором, копятся: %d за пять минут — игрок замурлыкан" % ChatRules.STRIKES,
			struck.count(true) == 1 and bool(struck[-1]) and float(st["purr_until"]) > 30.0, str(struck))
	_chat_hold()
	_chat_report()

	# Телефон по кусочку в нескольких сообщениях.
	st = ChatRules.new_sender()
	var a: Dictionary = ChatRules.judge(st, 0.0, M.TEXT, true, 0, "пиши 8916")
	var b: Dictionary = ChatRules.judge(st, 5.0, M.TEXT, true, 0, "потом 123")
	var c: Dictionary = ChatRules.judge(st, 10.0, M.TEXT, true, 0, "и 4567")
	ok("номер по кусочку: когда цифр набралось %d, они заменяются" % ChatRules.DIGIT_LIMIT,
			String(a["text"]) == "пиши 8916" and String(b["text"]) == "потом 123"
			and not String(c["text"]).contains("4567") and bool(c["personal"]), "%s | %s | %s" % [a["text"], b["text"], c["text"]])
	st = ChatRules.new_sender()
	var counts_ok: bool = true
	for i in 4:
		var d: Dictionary = ChatRules.judge(st, 100.0 * float(i), M.TEXT, true, 0, "у меня %d монет" % (250 + i))
		counts_ok = counts_ok and bool(d["ok"]) and int(d["hits"]) == 0
	ok("обычные числа раз в минуту фильтр не трогает", counts_ok)
	return true
