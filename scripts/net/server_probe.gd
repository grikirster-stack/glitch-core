class_name ServerProbe
extends Node
## Проба сервера (меню «Наши миры», docs/server.md): спросить у сервера по его игровому порту,
## кто он, — не входя в игру. Туннель (Playit) пробрасывает один порт UDP, поэтому поиск в
## локальной сети (LanDiscovery, свой порт) до такого сервера не достаёт: спрашиваем там же,
## куда входят игроки.
##
## Как идёт проба. Имя хоста — в IPv4 (DNS в фоне). Соединение ENet, рукопожатие: hello с
## номером протокола Net.PROBE_PROTO (такого у игры не бывает). Хост отвечает отказом
## «проба» и сведениями о себе (welcome.info — Net.server_info): название, игроков и мест,
## версия, смена. Места проба не занимает и в игру не попадает. Сервер старее пробы отвечает
## обычным отказом «версии разные: протокол хоста N…» — по нему видно, что он жив, как
## называется и какой у него протокол.
##
## Сроки — по времени, когда процесс работал, и по ходу очереди: имена движок ищет по одному, и на медленной связи
## до четвёртого мира очередь доходила через восемь секунд. Срок у всех был общий, шесть, — и живые миры
## «спали» (проба четырёх наших миров, 28.12.2026). Теперь срок имени — от прошлого ответа DNS.
##
## Сервер ждёт приветствия Net.AUTH_TIMEOUT, а сказав о себе, через Net.REJECT_LINGER_MS закрывает дверь. Стоял в
## это время сам процесс — ответ пропал вместе с соединением. Но раз соединение было, мир жив: переспрашиваем (_silent).
##
## Итог — сигнал finished(result) и поле result (parse_reply):
##   {online, name, title, biome, n, max, day, st, proto, build, ms, why}
## online = false — сервер не ответил (why — почему); why у живого сервера — почему нельзя
## войти ("" — можно): другая версия, мест нет, игра закрыта.
##
## Узел сам себя опрашивает (_process): к дереву сцены его сеть не привязана, обычной сессии
## Net он не мешает. Скрипт не обращается к автозагрузкам по имени: его грузят и
## инструменты в режиме --script.

signal finished(result: Dictionary)

const NetScript = preload("res://scripts/autoload/net.gd")

## Сколько ждать ответа сервера и ответа DNS на одно имя, мс.
const TIMEOUT_MS: int = 5000
const DNS_TIMEOUT_MS: int = 6000
## Кадр длиннее — это стоял сам процесс (грузится игра, телефон занят): ответа в это время никто не разбирал,
## и в срок идёт не больше этого, мс.
const STALL_MS: int = 250
## Сколько раз переспросить, если ответ пропал не по вине сервера.
const RETRIES: int = 2
# Причины — ключи: их переводит показ (карточка мира, WorldList.status_line).
const WHY_SILENT: String = "не отвечает"   # i18n: таблица
const WHY_DNS_SLOW: String = "DNS не ответил"   # i18n: таблица
const WHY_DNS_NONE: String = "имя не найдено (DNS)"   # i18n: таблица

enum St { IDLE, RESOLVE, CONNECT }

var state: int = St.IDLE
var result: Dictionary = {}
## Что спрашивали: адрес как в списке и порт.
var host: String = ""
var port: int = 0
## Своя версия — с ней сверяется ответ (тесты подставляют другую).
var my_proto: int = NetScript.PROTO
var my_build: String = NetScript.build_id()
## Сколько ждать ответа сервера, мс (тесты ждут меньше).
var timeout_ms: int = TIMEOUT_MS

var _api: SceneMultiplayer = null
var _peer: ENetMultiplayerPeer = null
var _t0: int = 0
var _ip: String = ""
## Прошлый кадр и сколько ждём этого ответа, мс.
var _last: int = 0
var _waited: int = 0
## Который раз переспрашиваем; было ли в этот раз соединение и стоял ли сам процесс.
var _tries: int = 0
var _heard: bool = false
var _stood: bool = false
var _dns_id: int = -1
## Сколько имён DNS уже разобрал для всех проб — и сколько было, когда эта начала ждать.
static var _dns_steps: int = 0
var _dns_seen: int = 0
## Итог, пришедший из обратного вызова сети: соединение закрываем не внутри её опроса, а после.
var _pending: Dictionary = {}


func _ready() -> void:
	set_process(state != St.IDLE)


func _exit_tree() -> void:
	_close()


## Начать пробу. p_host — IPv4 или имя хоста. Итог придёт сигналом finished.
func start(p_host: String, p_port: int) -> void:
	_close()
	host = p_host.strip_edges().to_lower()
	port = p_port
	result = {}
	_t0 = Time.get_ticks_msec()
	_last = _t0
	_waited = 0
	_tries = 0
	_dns_seen = _dns_steps
	if host == "" or port < 1 or port > 65535:
		_finish(offline("неверный адрес"))   # i18n: таблица
		return
	set_process(true)
	if LanDiscovery.is_ipv4(host):
		_connect(host)
		return
	_dns_id = IP.resolve_hostname_queue_item(host, IP.TYPE_IPV4)
	if _dns_id == IP.RESOLVER_INVALID_ID:
		_finish(offline(WHY_DNS_NONE))
		return
	state = St.RESOLVE


## Идёт ли проба.
func busy() -> bool:
	return state != St.IDLE


## Бросить пробу без итога.
func cancel() -> void:
	_close()
	state = St.IDLE
	set_process(false)


func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	var spent: int = now - _last
	_last = now
	_stood = _stood or spent > STALL_MS
	_step(mini(spent, STALL_MS))


## Ещё spent мс ожидания: разобрать, что пришло, а не пришло — свериться со сроком.
func _step(spent: int) -> void:
	_waited += spent
	match state:
		St.RESOLVE:
			var status: int = _dns_status()
			if status == IP.RESOLVER_STATUS_WAITING:
				if _dns_seen != _dns_steps:   # очередь идёт: ищут уже следующее имя
					_dns_seen = _dns_steps
					_waited = 0
				if _waited > DNS_TIMEOUT_MS:
					_finish(offline(WHY_DNS_SLOW))
				return
			_dns_steps += 1
			var ip: String = IP.get_resolve_item_address(_dns_id) if status == IP.RESOLVER_STATUS_DONE else ""
			IP.erase_resolve_item(_dns_id)
			_dns_id = -1
			if ip == "" or not LanDiscovery.is_ipv4(ip):
				_finish(offline(WHY_DNS_NONE))
				return
			_connect(ip)
		St.CONNECT:
			if _api != null:
				_api.poll()
			if not _pending.is_empty() and bool(_pending["online"]):
				_finish(_pending)
			elif not _pending.is_empty() or _waited > timeout_ms:
				_silent()


## Нашлось ли имя (IP.RESOLVER_STATUS_*). Отдельно, чтобы тест обошёлся без интернета.
func _dns_status() -> int:
	return IP.get_resolve_item_status(_dns_id)


## Ответа нет. Соединение было или стоял сам процесс — мир тут ни при чём, спрашиваем снова; иначе он спит.
func _silent() -> void:
	if (_heard or _stood) and _tries < RETRIES:
		_tries += 1
		_connect(_ip)
	else:
		_finish(offline(WHY_SILENT))


func _connect(ip: String) -> void:
	_close()
	_ip = ip
	_t0 = Time.get_ticks_msec()   # время ответа сервера считаем без DNS
	_waited = 0
	_heard = false
	_stood = false
	_peer = ENetMultiplayerPeer.new()
	if _peer.create_client(ip, port) != OK:
		_peer = null
		_finish(offline("не удалось открыть соединение"))   # i18n: таблица
		return
	_api = SceneMultiplayer.new()
	_api.auth_callback = _on_auth
	_api.auth_timeout = float(timeout_ms) / 1000.0
	_api.server_relay = false
	_api.peer_authenticating.connect(_on_authenticating)
	_api.peer_authentication_failed.connect(_on_gone)
	_api.connection_failed.connect(_on_failed)
	_api.server_disconnected.connect(_on_failed)
	_api.multiplayer_peer = _peer
	state = St.CONNECT


## Соединение есть — спрашиваем: hello с номером протокола пробы.
func _on_authenticating(id: int) -> void:
	if id != 1 or _api == null:
		return
	_heard = true
	_api.send_auth(1, NetCodec.encode_hello({"proto": NetScript.PROBE_PROTO, "build": my_build, "uid": 0,
			"nick": "проба", "look": 0, "skills": 0, "chest": ""}))   # i18n: нет — ник пробы, его никто не видит


## Ответ хоста. Зовётся из опроса сети — итог только запоминаем (_pending).
func _on_auth(id: int, data: PackedByteArray) -> void:
	if id != 1 or state != St.CONNECT or not _pending.is_empty():
		return
	_pending = parse_reply(NetCodec.decode_welcome_loose(data), Time.get_ticks_msec() - _t0, my_proto, my_build)


func _on_gone(_id: int) -> void:
	if state == St.CONNECT and _pending.is_empty():
		_pending = offline(WHY_SILENT)


func _on_failed() -> void:
	if state == St.CONNECT and _pending.is_empty():
		_pending = offline(WHY_SILENT)


func _finish(res: Dictionary) -> void:
	_close()
	state = St.IDLE
	set_process(false)
	result = res
	finished.emit(res)


func _close() -> void:
	_pending = {}
	if _dns_id >= 0:
		IP.erase_resolve_item(_dns_id)
		_dns_id = -1
	if _api != null:
		_api.multiplayer_peer = null
		_api = null
	if _peer != null:
		_peer.close()
		_peer = null


# ------------------------------------------------------------------ ОТВЕТ (чистые функции)

## Итог «сервер не ответил».
static func offline(why: String) -> Dictionary:
	return {"online": false, "name": "", "title": "", "biome": "", "n": -1, "max": -1, "day": 0, "st": "",
			"proto": -1, "build": "", "ms": -1, "why": why, "links_known": false, "links": []}


## Проба не дошла и до сервера: имя не нашлось. Мир тут ни при чём — нет интернета или он очень медленный.
static func lost(r: Dictionary) -> bool:
	return not bool(r.get("online", false)) and String(r.get("why", "")) in [WHY_DNS_SLOW, WHY_DNS_NONE]


## Итог из ответа хоста w (NetCodec.decode_welcome_loose): {} — ответили не по-нашему.
## ms — сколько шёл ответ; my_proto и my_build — версия этой игры.
static func parse_reply(w: Dictionary, ms: int, my_proto: int, my_build: String) -> Dictionary:
	var out: Dictionary = offline("")
	out["online"] = true
	out["ms"] = ms
	if w.is_empty():
		out["why"] = "ответил непонятно — нужна другая версия игры"   # i18n: таблица
		return out
	# Название пишет чужой человек, а видит ребёнок: грубое слово и телефон заменяются.
	out["name"] = NetScript.shown_name(String(w.get("session_name", "")).substr(0, 64))
	out["biome"] = String(w.get("biome", "")).substr(0, 24)
	var reason: String = String(w.get("reason", ""))
	var info = null
	if String(w.get("info", "")) != "":
		var j: JSON = JSON.new()
		if j.parse(String(w["info"])) == OK:
			info = j.data
	if info is Dictionary:
		out["proto"] = _int(info.get("proto"), -1)
		out["build"] = String(info.get("build", "")).substr(0, 32) if info.get("build") is String else ""
		out["n"] = clampi(_int(info.get("n"), -1), -1, 999)
		out["max"] = clampi(_int(info.get("max"), -1), -1, 999)
		out["day"] = clampi(_int(info.get("day"), 0), 0, 1000000)
		out["st"] = "game" if String(info.get("st", "")) == "game" else "lobby"
		if info.get("title") is String:
			out["title"] = NetScript.shown_name(String(info["title"]).substr(0, 64))
		if info.get("biome") is String and String(info["biome"]) != "":
			out["biome"] = String(info["biome"]).substr(0, 24)
		if info.get("name") is String and String(out["name"]) == "":
			out["name"] = NetScript.shown_name(String(info["name"]).substr(0, 64))
		if info.get("open") is bool and not bool(info["open"]):
			out["why"] = NetScript.R_CLOSED
		# Соседи по созвездию (Links.public_list): меню покажет их карточками (WorldList.learn).
		# links_known — сервер умеет их называть: пустой список значит «соседей нет».
		if info.has("links"):
			out["links_known"] = true
			out["links"] = WorldList.clean_links(info["links"])
	else:
		# Сервер старее пробы: «версии разные: протокол хоста N, у вас 0».
		var re: RegEx = RegEx.create_from_string("протокол хоста ([0-9]+)")   # i18n: нет — разбирает строку хоста
		var m: RegExMatch = re.search(reason)
		if m != null:
			out["proto"] = int(m.get_string(1))
	if String(out["why"]) == "":
		out["why"] = why_not(out, my_proto, my_build)
	return out


## Почему в этот мир сейчас не войти ("" — можно): версия, места.
static func why_not(r: Dictionary, my_proto: int, my_build: String) -> String:
	var proto: int = int(r.get("proto", -1))
	if proto >= 0 and proto != my_proto:
		return "мир обновился — обнови игру" if proto > my_proto else "мир ещё обновляется — загляни через пять минут"   # i18n: таблица
	var build: String = String(r.get("build", ""))
	if build != "" and build != my_build:
		var c: int = version_cmp(build, my_build)
		if c > 0:
			return Tr.s("у мира версия %s, у тебя %s — обнови игру") % [build, my_build]
		if c < 0:
			return Tr.s("у мира версия %s, у тебя %s — мир ещё обновляется, загляни через пять минут") % [build, my_build]
		return Tr.s("версии разные: у мира %s, у тебя %s") % [build, my_build]
	if int(r.get("max", -1)) > 0 and int(r.get("n", 0)) >= int(r.get("max", 0)):
		return NetScript.R_FULL
	return ""


## Сравнение версий «0.13.18»: −1, 0, 1. «dev» и всё, что не числа через точку, — неизвестно (0).
static func version_cmp(a: String, b: String) -> int:
	var pa: PackedStringArray = a.split(".")
	var pb: PackedStringArray = b.split(".")
	for part in pa + pb:
		if not part.is_valid_int():
			return 0
	for i in maxi(pa.size(), pb.size()):
		var x: int = int(pa[i]) if i < pa.size() else 0
		var y: int = int(pb[i]) if i < pb.size() else 0
		if x != y:
			return -1 if x < y else 1
	return 0


static func _int(v, fallback: int) -> int:
	return int(v) if (v is int or v is float) else fallback
