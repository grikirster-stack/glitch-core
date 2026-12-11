class_name ChatHold
extends RefCounted
## Очередь реплик хоста, которые ждут цензора (docs/adr/0014-kids-safety.md, § 3.6).
##
## Цензор — служба с моделью (tools/server/moderator.py) — отвечает про реплику через
## секунду-другую, а иногда и через полминуты. Хост придерживает свой текст игрока не дольше
## HOLD_SEC: успел ответ — обидное не увидел никто; не успел — реплика уходит как есть, а когда
## ответ придёт, хост правит её у тех, кто её получил (кадр CHAT.FIX). Здесь только очередь и
## часы — их проверяет tools/net_test.gd на своих часах; рассылает NetChat.
##
## Порядок. Реплики одного игрока уходят в том порядке, в каком он их сказал: вторая ждёт
## первую, даже если про неё цензор ответил раньше.

## Сколько секунд реплика ждёт ответа цензора.
const HOLD_SEC: float = 3.0
## Сколько секунд после рассылки реплику ещё можно поправить: дольше её уже никто не читает.
const FIX_SEC: float = 90.0
## Не больше стольких реплик в очереди: сверх того самые старые уходят без ответа.
const MAX: int = 64

## Что делать с репликой — step(): разослать (bad — мурчанием) или поправить уже разосланную.
enum Do { RELEASE, FIX }
## Ответ цензора про реплику.
enum Verdict { NONE = -1, FINE, BAD }

## Реплики по порядку: {n — номер в протоколе, wn — номер в окне цензора, key — говорящий,
## peer, slot, text — после фильтра слов, at, until — до какого времени ждёт, echoed —
## говорящий свои слова уже видел, out — разослана, verdict, why — категория цензора, say —
## пересказ по-кошачьи вместо мурчания ("" — его нет)}.
var lines: Array = []


## Реплика пошла к цензору. wait — сколько секунд её придержать (0 — разослать сразу и только
## помнить: ответ придёт — поправим). extra — что ещё помнить о реплике (пометка для журнала).
func add(n: int, wn: int, key: String, peer: int, slot: int, text: String, now: float, wait: float,
		extra: Dictionary = {}) -> void:
	var line: Dictionary = {"n": n, "wn": wn, "key": key, "peer": peer, "slot": slot, "text": text, "at": now,
			"until": now + maxf(0.0, wait), "echoed": wait > 0.0, "out": false, "sent": 0.0,
			"verdict": Verdict.NONE, "why": "", "say": ""}
	line.merge(extra)
	lines.append(line)
	# Очередь переполнена: сначала забываем самые старые из разосланных (их уже не поправить),
	# потом самые старые из придержанных перестают ждать — step их разошлёт.
	var over: int = lines.size() - MAX
	var i: int = 0
	while over > 0 and i < lines.size():
		if bool(lines[i]["out"]):
			lines.remove_at(i)
			over -= 1
		else:
			i += 1
	for e in lines:
		if over <= 0:
			break
		if float(e["until"]) > now:
			e["until"] = now
		over -= 1


## Цензор ответил про реплику с номером окна wn. say — её пересказ по-кошачьи, уже проверенный
## (CatRetell): плохая реплика прозвучит им, а не мурчанием. false — такой реплики в очереди
## нет (ответ опоздал больше чем на FIX_SEC или пришёл дважды).
func resolve(wn: int, bad: bool, why: String = "", say: String = "") -> bool:
	for e in lines:
		if int(e["wn"]) == wn and int(e["verdict"]) == Verdict.NONE:
			e["verdict"] = Verdict.BAD if bad else Verdict.FINE
			e["why"] = why
			e["say"] = say if bad else ""
			return true
	return false


## Пересказ пришёл после ответа «плохая», а реплика ещё в очереди (ждёт более раннюю реплику
## того же игрока): она уйдёт сразу пересказом. false — в очереди её уже нет: она разослана
## мурчанием, и править её надо у игроков.
func retell(wn: int, say: String) -> bool:
	for e in lines:
		if int(e["wn"]) == wn and int(e["verdict"]) == Verdict.BAD and not bool(e["out"]):
			e["say"] = say
			return true
	return false


## Что пора сделать: [{do — Do, line — реплика, bad}]. Зовётся каждый кадр, пока очередь не пуста.
func step(now: float) -> Array:
	var todo: Array = []
	var keep: Array = []
	var blocked: Dictionary = {}       # говорящий → его более ранняя реплика ещё ждёт
	for e in lines:
		var verdict: int = int(e["verdict"])
		if not bool(e["out"]):
			if blocked.has(e["key"]) or (verdict == Verdict.NONE and now < float(e["until"])):
				blocked[e["key"]] = true
				keep.append(e)
				continue
			e["out"] = true
			e["sent"] = now
			todo.append({"do": Do.RELEASE, "line": e, "bad": verdict == Verdict.BAD})
			if verdict == Verdict.NONE:
				keep.append(e)       # ответа нет: ушла как есть, ждём — вдруг придётся править
			continue
		if verdict == Verdict.BAD:
			todo.append({"do": Do.FIX, "line": e, "bad": true})
		elif verdict == Verdict.NONE and now - float(e["sent"]) < FIX_SEC:
			keep.append(e)
	lines = keep
	return todo


## Сколько реплик ещё придержано.
func held() -> int:
	var count: int = 0
	for e in lines:
		if not bool(e["out"]):
			count += 1
	return count
