class_name PhoneSwitch
extends RefCounted
## Выключатель зова на телефон (ADR-018 § 2.6): можно ли звать, включён ли зов, память зова в
## профиле и модуль Android. Кого и когда звать считает PhoneCalls, наследник: ему нужны хозяйство
## и часы мира, а кнопке в «Настройках» — только это (быстрый старт, #1516).
##
## Память зова — в профиле, раздел [calls]: on — включён ли, told и last — память CallPlan,
## plan — что поставлено сейчас, asked — предлагали ли включить.

## Синглтон модуля уведомлений (godot-notification-scheduler).
const SINGLETON: String = "NotificationSchedulerPlugin"
## Канал уведомлений Android: в настройках телефона его можно выключить отдельно.
const CHANNEL: String = "farm_calls"
## Важность канала: обычная (со звуком, без всплывающего окна поверх экрана).
const IMPORTANCE: int = 3
## Номера уведомлений: ID_BASE + место в плане (их не больше Balance.CALL_ROW_MAX).
const ID_BASE: int = 7100
## Значок в строке состояния — ресурс сборки (assets/NotificationSchedulerPlugin/android).
const ICON: String = "ic_default_notification"
const SECTION: String = "calls"

## Сценарии: вместо модуля — журнал [{op, id, delay, title, text}].
static var dry: bool = false
static var dry_log: Array = []
## Сценарии: свой файл профиля ("" — профиль игрока).
static var path: String = ""
static var _plugin: Object = null


## Можно ли звать на этом устройстве: есть модуль уведомлений (или сухой режим сценария).
static func available() -> bool:
	return dry or Engine.has_singleton(SINGLETON)


static func _module() -> Object:
	if _plugin == null and not dry and Engine.has_singleton(SINGLETON):
		_plugin = Engine.get_singleton(SINGLETON)
		_plugin.initialize()
		_plugin.create_notification_channel({"channel_id": CHANNEL, "channel_name": Tr.s("Зов хозяйства"),
				"channel_description": Tr.s("Когда твоё дело ждёт тебя"),
				"channel_importance": IMPORTANCE, "badge_enabled": false})
	return _plugin


static func _path() -> String:
	return path if path != "" else Profile.default_path()


## Память зова из профиля (только известные поля).
static func memo() -> Dictionary:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path())
	var told = cfg.get_value(SECTION, "told", [])
	var last = cfg.get_value(SECTION, "last", {})
	var plan = cfg.get_value(SECTION, "plan", [])
	return {"on": bool(cfg.get_value(SECTION, "on", false)), "told": told if told is Array else [],
			"last": last if last is Dictionary else {}, "plan": plan if plan is Array else [],
			"asked": bool(cfg.get_value(SECTION, "asked", false))}


static func _store(m: Dictionary) -> void:
	var cfg: ConfigFile = ConfigFile.new()
	Profile.fetch(cfg, _path())
	for key in ["on", "told", "last", "plan", "asked"]:
		cfg.set_value(SECTION, key, m.get(key))
	Profile.store(cfg, _path())


static func is_on() -> bool:
	return bool(memo()["on"])


## Включить или выключить зов (выключатель в «Настройках», ответ на карточке «С возвращением!»).
## Выключил — поставленное снимается. Включил — модуль просит у Android разрешение на
## уведомления: в деле, после объяснения, а не при первом запуске (ADR-018 § 2.1).
static func set_on(on: bool) -> void:
	var m: Dictionary = memo()
	m["on"] = on
	m["asked"] = true
	if not on:
		_cancel(m["plan"])
		m["plan"] = []
	_store(m)
	var mod: Object = _module()
	if on and mod != null and not mod.has_post_notifications_permission():
		mod.request_post_notifications_permission()


## Предложить ли включить зов: модуль есть, зов выключен и об этом ещё не спрашивали.
static func should_ask() -> bool:
	if not available():
		return false
	var m: Dictionary = memo()
	return not bool(m["on"]) and not bool(m["asked"])


static func _cancel(calls: Array) -> void:
	for k in calls.size():
		if dry:
			dry_log.append({"op": "cancel", "id": ID_BASE + k})
			continue
		var mod: Object = _module()
		if mod != null:
			mod.cancel(ID_BASE + k)
