class_name PortOpener
extends Node
## Игра через интернет: хост просит роутер открыть порт игры (UPnP) и узнаёт свой
## внешний адрес — его друзья вводят в «По IP». Работает в отдельном потоке: поиск
## роутера занимает до пары секунд, меню не замирает.
##
## Не вышло (UPnP выключен в роутере, провайдер без «белого» адреса — CGNAT) — хост
## видит понятную причину и ссылку на варианты в docs/server.md: проброс порта руками,
## виртуальная сеть (Radmin VPN, ZeroTier, Tailscale) или свой сервер на VPS.

## Готово: ok — порт открыт; ip — внешний адрес (может быть пустым); note — что сказать.
signal finished(ok: bool, ip: String, note: String)

## Как называется проброс в списке роутера.
const MAPPING_NAME: String = "Mur-Glitch"
## Сколько ждать ответа роутера, мс.
const DISCOVER_MS: int = 2000

var port: int = 0
var opened: bool = false
var external_ip: String = ""
var note: String = ""
var _thread: Thread = null
var _upnp: UPNP = null


## Открыть UDP-порт p на роутере. Итог — сигнал finished.
func open(p: int) -> void:
	if _thread != null:
		return
	port = p
	_thread = Thread.new()
	_thread.start(_work)


func _work() -> void:
	var u: UPNP = UPNP.new()
	# Причина — ключ, числа к ней — args: переводит _done в главном потоке.
	var res: Dictionary = {"ok": false, "ip": "", "note": "", "args": []}
	var err: int = u.discover(DISCOVER_MS, 2, "InternetGatewayDevice")
	if err != UPNP.UPNP_RESULT_SUCCESS:
		res["note"] = "роутер не ответил на UPnP (выключен или не поддерживается)"   # i18n: таблица
	elif u.get_gateway() == null or not u.get_gateway().is_valid_gateway():
		res["note"] = "роутер найден, но UPnP в нём выключен"   # i18n: таблица
	else:
		var m: int = u.add_port_mapping(port, port, MAPPING_NAME, "UDP", 0)
		if m != UPNP.UPNP_RESULT_SUCCESS:
			res["note"] = "роутер не открыл порт %d (код %d)"   # i18n: таблица
			res["args"] = [port, m]
		else:
			res["ok"] = true
			res["ip"] = u.query_external_address()
			if is_private_or_cgnat(String(res["ip"])):
				res["note"] = "у провайдера нет «белого» адреса (%s) — друзья из интернета не войдут; см. docs/server.md"   # i18n: таблица
				res["args"] = [String(res["ip"])]
	call_deferred("_done", res, u)


func _done(res: Dictionary, u: UPNP) -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	_upnp = u
	opened = bool(res["ok"])
	external_ip = String(res["ip"])
	var args: Array = res.get("args", [])
	note = String(res["note"])
	if note != "":
		note = tr(note) % args if not args.is_empty() else tr(note)
	finished.emit(opened, external_ip, note)


## Закрыть проброс (конец игры). Быстро: роутер уже найден.
func close() -> void:
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	if opened and _upnp != null:
		_upnp.delete_port_mapping(port, "UDP")
	opened = false


func _exit_tree() -> void:
	close()


## Адрес из «серых» диапазонов: локальная сеть или CGNAT провайдера (100.64/10).
static func is_private_or_cgnat(ip: String) -> bool:
	var p: PackedStringArray = ip.split(".")
	if p.size() != 4:
		return false
	var a: int = int(p[0])
	var b: int = int(p[1])
	return a == 10 or a == 127 or (a == 172 and b >= 16 and b <= 31) or (a == 192 and b == 168) \
			or (a == 100 and b >= 64 and b <= 127) or (a == 169 and b == 254)
