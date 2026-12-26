extends Node
## Лёгкая часть состояния игры: то, что о ней спрашивают меню и общие скрипты (DB, Net), пока сама
## игра ещё не догрузилась. Полная (game.gd) её продолжает и встаёт на её место (Late,
## docs/adr/0040-light-start.md). Чужих классов и автозагрузок здесь быть не должно — как и в
## world_light.gd.

var day_number: int = 1
var player = null                      ## Ссылка на игрока (без типа — цикла зависимостей).
## Глава кампании (Mission, scripts/campaign/) или null — свободная игра. Без типа —
## как player: цикл autoload → class_name. Цель главы заменяет четыре этапа релея:
## update_objective молчит, трекер HUD показывает задачи главы.
var mission = null
## Свой герой этого процесса (без типа — цикла зависимостей).
var local_player = null


## Идёт ли глава кампании (Game.mission жив).
func in_mission() -> bool:
	return mission != null and is_instance_valid(mission)


## Чертежи знает полная игра (game.gd): до неё их нет ни у кого.
func has_blueprint(_item_id) -> bool:
	return false


func blueprint_name(_item_id: int) -> String:
	return ""
