extends Node
## Самая первая автозагрузка: скрипты игры собираются в несколько раз быстрее.
##
## Собирая скрипт, движок на каждом обращении к автозагрузке (Game, World…) и к чужому классу
## спрашивает тип файла (ResourceLoader.get_resource_type), а тот обходит загрузчики по очереди.
## Загрузчик импорта каждый раз открывает на диске «файл.gd.import», которого нет: около 1 мс на
## обращение, а обращений в игре больше двадцати тысяч — почти весь старт до меню. Наш загрузчик
## стоит в очереди первым и отвечает сразу — то же, что ответил бы загрузчик GDScript. Сам он
## ничего не загружает.
##
## Стоит раньше Boot: тот сам тянет десяток скриптов. Чужих классов и автозагрузок здесь быть
## не должно — они собирались бы ещё по-старому. class_name загрузчику давать нельзя: движок
## поставил бы его сам, но в конец очереди.

var _loader: ResourceFormatLoader = null


func _init() -> void:
	_loader = ScriptType.new()
	ResourceLoader.add_resource_format_loader(_loader, true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _loader != null:
		ResourceLoader.remove_resource_format_loader(_loader)
		_loader = null


class ScriptType extends ResourceFormatLoader:
	func _get_resource_type(path: String) -> String:
		return "GDScript" if path.ends_with(".gd") else ""

	func _recognize_path(_path: String, _type: StringName) -> bool:
		return false

	func _handles_type(_type: StringName) -> bool:
		return false

	func _get_recognized_extensions() -> PackedStringArray:
		return PackedStringArray()
