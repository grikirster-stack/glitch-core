class_name PhoneCalls
extends PhoneSwitch
## Зов закрытой игры на телефоне (ADR-018 § 2.6, этап В9в, #915): ставит и снимает уведомления.
##
## Когда игру сворачивают или выходят из забега в меню (leaving), игра прикидывает, какие дела
## кончатся без игрока (CallDeeds), считает, когда и о чём звать (CallPlan), и ставит уведомления
## модулю Android godot-notification-scheduler (он есть только в сборке через Gradle,
## release.yml). Вернулся — что успело прозвучать, запоминается, остальное снимается (returned).
##
## Модуля нет (ПК, сборка без Gradle) — ничего не ставится и не предлагается. Сценарии включают
## «сухой» режим (dry): вместо модуля — журнал dry_log.
##
## Выключатель, память зова в профиле и сам модуль Android — в основе, PhoneSwitch.

## Когда началась эта игра, секунды Unix: её час и есть привычный час зова (−1 — не знаем).
static var started: int = -1


## Вопрос для карточки «С возвращением!» (ADR-018 § 2.2): предлагаем один раз — когда хозяйство
## впервые позвало, пока игрока не было: червь сходил в рейсы и встал или раскрылся цветок
## света. got — итог отдыха мира (Away.got). "" — не предлагаем.
static func offer(got: Dictionary) -> String:
	if got.is_empty() or not should_ask():
		return ""
	var farm: Dictionary = got.get("farm", {})
	for w in farm.get("worms", []):
		var why: int = int((w as Dictionary).get("why", WormBurrow.Why.NONE))
		if int(w.get("trips", 0)) > 0 and (why == WormBurrow.Why.HUNGRY or why == WormBurrow.Why.BOX_FULL):
			return Tr.s("Позвать тебя, когда %s вернётся из рейсов?") % String(w.get("name", ""))
	var light: Dictionary = got.get("light", {})
	if int(light.get("opened", 0)) > 0:
		return Tr.s("Позвать тебя, когда раскроется следующий цветок света?")
	return ""


## Началась игра: её час — привычный час следующего зова; что было поставлено с прошлого раза,
## снимается — игрок уже здесь.
static func game_started(now: int = -1) -> void:
	started = now if now >= 0 else Away.now()
	returned(started)


## Игру сворачивают или выходят из забега в меню: поставить уведомления о делах, которые
## кончатся без игрока. Итог — поставленный план (пусто — звать не о чем или зов выключен).
static func leaving(now: int = -1) -> Array:
	if not available() or not Net.is_authority() or Net.is_client() or Game.creative or Game.in_mission():
		return []
	var t: int = now if now >= 0 else Away.now()
	var m: Dictionary = memo()
	_cancel(m["plan"])
	var calls: Array = []
	if bool(m["on"]):
		calls = CallPlan.plan(started if started >= 0 else t, t, bias(), CallDeeds.of_world(t), m)
	for k in calls.size():
		_schedule(ID_BASE + k, calls[k], t)
	m["plan"] = calls
	_store(m)
	return calls


## Игра снова на экране (открыли, развернули, начали игру): что успело прозвучать — в память,
## остальное снимается.
static func returned(now: int = -1) -> void:
	var m: Dictionary = memo()
	var calls: Array = m["plan"]
	if calls.is_empty():
		return
	var settled: Dictionary = CallPlan.settle(m, calls, now if now >= 0 else Away.now())
	_cancel(calls)
	settled["plan"] = []
	settled["asked"] = m["asked"]
	_store(settled)


## Сдвиг местного времени, минуты (CallPlan).
static func bias() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0))


static func _schedule(id: int, call: Dictionary, now: int) -> void:
	var data: Dictionary = {"notification_id": id, "channel_id": CHANNEL, "title": String(call["title"]),
			"content": String(call["text"]), "delay": maxi(1, int(call["at"]) - now), "small_icon_name": ICON,
			"restart_app": true}
	if dry:
		dry_log.append({"op": "schedule", "id": id, "delay": data["delay"], "title": data["title"], "text": data["content"]})
		return
	var mod: Object = _module()
	if mod != null:
		mod.schedule(data)
