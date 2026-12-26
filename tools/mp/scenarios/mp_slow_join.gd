extends "res://tools/mp/scenarios/mp_coop_base.gd"
## mp_slow_join (ADR-002, «Транспорт»): вход со слабого устройства. Пока клиент строит мир по сиду
## и разбирает снимок, кадр у него стоит секунды, а на слабом телефоне — дольше обычного таймаута
## связи (3–8 с). Раньше сервер отключал такого игрока на входе: у сервера «вышел, ничего не
## сделав», у игрока «Связь с хостом прерывается…». Теперь связь на входе терпеливая:
##  * клиент замирает на FREEZE_SEC при входе, ещё до снимка (так слабый телефон строит мир), —
##    сервер его дожидается и отдаёт снимок;
##  * сразу после снимка он замирает на SHORT_SEC (снимок разбирается, первые кадры) — и остаётся
##    в игре;
##  * после заминок у обоих срок повтора потерянного пакета быстро становится обычным
##    (Net.RETRY_CALM_MS). Раньше он оставался в десятки секунд: потерялся пакет — и вошедшего
##    игрока отключало через полминуты (CI 26.12.2026);
##  * вход позади (Net.JOIN_GRACE_MS после снимка) — связь у обоих снова обычная: игрок замирает
##    на LATE_SEC, и сервер отключает его, как всегда (таймаут ENet 3–8 с; под нагрузкой ENet
##    ждёт и дольше — повтор пакета у него растёт с разбросом задержки, поэтому замер длинный).
## Своя заминка — не обрыв связи (NetPlayers.STALL_MS): тишина считается по времени, когда процесс
## работал.
##  * у клиента после заминок при входе в ленте нет «Связь с хостом прерывается…» (раньше строка
##    была при каждом входе: пока мир строился, кадр стоял дольше Net.LINK_WARN);
##  * сервер замирает сам на QUIET_SEC — герой клиента не становится «без связи» (раньше после
##    заминки дольше NetPlayers.LINK_LOST ввод сбрасывался, и фантомы теряли цель);
##  * а клиент, который в это время работал, тишину замечает: строка в ленте есть.
## Между тишиной сервера и последней заминкой связь успокаивается SETTLE_SEC: иначе срок повтора
## пакета у ENet раздут, и клиент замечает обрыв за 15–18 с вместо 3–8 с (так сценарий упал в CI).

## Дольше обычного таймаута (Net.PEER_TIMEOUT_MAX_MS) и короче терпеливого (Net.PATIENT_MIN_MS).
const FREEZE_SEC: float = 12.0
## Короче Net.JOIN_GRACE_MS: заминка сразу после снимка.
const SHORT_SEC: float = 5.0
## Заминка, когда вход позади: обычная связь рвётся (8 с, а под нагрузкой — когда истечёт повтор
## пакета), терпеливая выдержала бы — ей нужно 20 с и шесть повторов.
const LATE_SEC: float = 18.0
## Сервер молчит: дольше NetPlayers.LINK_LOST и Net.LINK_WARN, короче Net.PEER_TIMEOUT_MIN_MS.
const QUIET_SEC: float = 2.0
## После тишины сервера связь успокаивается. Ответы на пинги клиента пришли с опозданием до
## QUIET_SEC, и ENet поднял оценку задержки, а с ней срок повтора пакета — до 2–2,5 с вместо
## десятков миллисекунд; с каждым пингом (раз в полсекунды) оценка падает на восьмую.
const SETTLE_SEC: float = 10.0
## Сколько клиент ждёт обрыва после своей заминки. Таймаут ENet проверяет в моменты повтора
## пакета: через 1, 3, 7, 15… сроков повтора, обрыв — на первой проверке после 8 с. Пока срок
## повтора не больше 2,6 с, это не позже 18,7 с. Терпеливая связь (Net.PATIENT_MIN_MS) ждала бы
## не меньше 20 с.
const LOST_WAIT_SEC: float = 19.0
## За сколько связь успокаивается после заминки: на свободном ПК — доли секунды, раннер CI бывает забит.
const CALM_WAIT_SEC: float = 5.0
const LINK_NOTE: String = "Связь с хостом прерывается…"


func _init() -> void:
	early_client = true   # первая заминка — ещё до снимка


# ------------------------------------------------------------------ ХОСТ

func run_host() -> void:
	var left: Array = []
	var on_left: Callable = func(id: int, _info: Dictionary) -> void: left.append(id)
	Net.peer_left.connect(on_left)
	ok("клиент принят", await wait_players(2, 45.0))
	var peer: int = peer_of_uid(client_uid(0))
	ok("пока клиент входит, связь с ним терпеливая", peer > 0 and Net.is_joining(peer))
	await barrier("frozen", -1, 90.0)
	ok("клиент замирал при входе на %d с — сервер его дождался и отдал снимок" % int(FREEZE_SEC),
			left.is_empty() and Net.peers.has(peer) and Game.net_world.synced.has(peer), "ушли: %s" % str(left))
	await _calm(peer, "с клиентом")
	ok("вход позади — связь с клиентом снова обычная", await wait_until(func() -> bool:
		return not Net.is_joining(peer), Net.JOIN_GRACE_MS / 1000.0 + 5.0))
	var pp: ENetPacketPeer = Net._peer.get_peer(peer) if Net._peer != null else null
	if pp != null:
		print("  ЗАМЕР задержка связи с клиентом перед заминкой: %d мс" % pp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
	await barrier("quiet", -1, 30.0)
	await wait(0.5)          # отпускание барьера уходит клиенту
	var proxy: Player = hero_of(0)
	OS.delay_msec(int(QUIET_SEC * 1000.0))
	var unlinked: int = 0
	for _k in 12:           # такты до опроса сети и первые после него
		await get_tree().physics_frame
		if proxy != null and not proxy.net_linked:
			unlinked += 1
	ok("сервер сам замирал на %d с — герой клиента не стал «без связи»" % int(QUIET_SEC),
			proxy != null and unlinked == 0 and Net.peers.has(peer), "тактов «без связи»: %d" % unlinked)
	await barrier("settled", -1, 30.0)
	var t0: float = now()
	ok("клиент замер, когда вход позади, — сервер отключил его по обычному таймауту", await wait_until(func() -> bool:
		return not Net.peers.has(peer), LATE_SEC + 8.0))
	print("  ЗАМЕР обрыв вошедшего замечен через %.1f с (таймаут ENet %d–%d мс)" % [now() - t0,
			Net.PEER_TIMEOUT_MIN_MS, Net.PEER_TIMEOUT_MAX_MS])
	Net.peer_left.disconnect(on_left)
	finish()


# ------------------------------------------------------------------ КЛИЕНТ

func run_client(_i: int) -> void:
	# Мир по сиду только что построен (main.gd), снимка ещё нет: заминка придётся на вход.
	ok("клиент начал до снимка, связь с сервером терпеливая", Game.net_world != null
			and not Game.net_world.is_joined and Net.is_joining(1))
	OS.delay_msec(int(FREEZE_SEC * 1000.0))
	ok("после заминки при входе клиент в игре и получил снимок", await wait_until(func() -> bool:
		return Net.is_client() and Game.net_world.is_joined, 30.0))
	if not Net.is_client():
		finish()
		return
	await wait(0.5)
	ok("заминка при входе — в ленте нет «%s»" % LINK_NOTE, _link_notes() == 0, "строк: %d" % _link_notes())
	OS.delay_msec(int(SHORT_SEC * 1000.0))
	await wait(1.0)
	ok("заминка сразу после снимка связь не рвёт", Net.is_client())
	ok("своя заминка после входа — в ленте тоже нет «%s»" % LINK_NOTE, _link_notes() == 0,
			"строк: %d" % _link_notes())
	await _calm(1, "с сервером")
	await barrier("frozen")
	ok("вход позади — связь с сервером снова обычная", await wait_until(func() -> bool:
		return not Net.is_joining(1), Net.JOIN_GRACE_MS / 1000.0 + 5.0))
	var before: int = _link_notes()
	await barrier("quiet")
	ok("сервер молчит %d с — в ленте «%s»" % [int(QUIET_SEC), LINK_NOTE], await wait_until(func() -> bool:
		return _link_notes() > before, QUIET_SEC + 4.0))
	print("  ЗАМЕР строк «%s» в ленте клиента: при входе %d, при тишине сервера %d" % [LINK_NOTE, before,
			_link_notes() - before])
	await wait(SETTLE_SEC)
	var link: ENetPacketPeer = Net._peer.get_peer(1) if Net._peer != null and Net.is_client() else null
	if link != null:
		print("  ЗАМЕР задержка связи с сервером перед заминкой: %d мс, разброс %d мс" % [
				link.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME),
				link.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME_VARIANCE)])
	await barrier("settled")
	OS.delay_msec(int(LATE_SEC * 1000.0))
	var t0: float = now()
	ok("долгая заминка, когда вход позади, рвёт связь, как раньше", await wait_until(func() -> bool:
		return not Net.is_client(), LOST_WAIT_SEC))
	print("  ЗАМЕР клиент заметил обрыв через %.1f с после заминки (терпеливая связь ждала бы от %.0f с)" % [
			now() - t0, Net.PATIENT_MIN_MS / 1000.0])
	finish()


## Заминки позади: потерянный пакет снова повторят скоро, а не через десятки секунд.
func _calm(id: int, who: String) -> void:
	var pp: ENetPacketPeer = Net._peer.get_peer(id) if Net._peer != null else null
	var from: int = Net.retry_ms(pp) if pp != null else -1
	var t0: float = now()
	ok("после заминок при входе связь %s снова быстрая: срок повтора до %d мс" % [who, Net.RETRY_CALM_MS],
			pp != null and await wait_until(func() -> bool:
		return Net.retry_ms(pp) <= Net.RETRY_CALM_MS, CALM_WAIT_SEC), "%d мс → %d мс за %.1f с" % [from,
			Net.retry_ms(pp) if pp != null else -1, now() - t0])


## Сколько раз игрок видел в ленте предупреждение о связи.
func _link_notes() -> int:
	return notes_with(String(Tr.shown(LINK_NOTE)))
