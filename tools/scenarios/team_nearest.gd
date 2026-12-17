extends ScenarioBase
## Плашка команды (аудит 2026-12, § 11: «интерфейс рассчитан на четверых — в HUD видны три
## товарища»). На сервере игроков бывает сорок, и плашка брала первых трёх по списку игроков,
## где бы они ни были. Теперь — трёх ближайших к герою, в порядке списка (строки не прыгают,
## пока товарищи ходят рядом), а шапка говорит, сколько ещё в игре: «КОМАНДА +N». Трое и
## меньше — все, без «+N», как было.
##
## Товарищи здесь — герои вне дерева сцены: плашке нужны их место, ник, вид и здоровье.

var _made: Array = []


func run() -> void:
	var hud: HUD = UI.hud
	if hud == null:
		ok("HUD на месте", false)
		finish()
		return
	var here: Vector2 = player.global_position
	for d in [400.0, 60.0, 900.0, 120.0, 30.0]:
		_made.append(_mate("Т%d" % int(d), here + Vector2(d, 0.0)))
	_refresh(hud)
	ok("пятеро товарищей: в плашке трое ближайших (30, 60, 120 px) — в порядке списка игроков",
			_names(hud) == ["Т60", "Т120", "Т30"], str(_names(hud)))
	ok("шапка говорит, сколько ещё: +2", hud.team_more == 2, str(hud.team_more))
	ok("маячки на миникарте — у всех пятерых", hud.team_beacons.size() == 5, str(hud.team_beacons.size()))
	# Дальний подошёл ближе всех: он в плашке, а дальний из трёх — нет.
	(_made[2] as Node2D).position = here + Vector2(10.0, 0.0)
	_refresh(hud)
	ok("подошёл дальний — он в плашке вместо самого дальнего из трёх", _names(hud) == ["Т60", "Т900", "Т30"],
			str(_names(hud)))
	# Двое вышли: трое товарищей — все в плашке, «+N» нет.
	for k in [0, 3]:
		Game.players.erase(_made[k])
	_refresh(hud)
	ok("трое товарищей — все в плашке, без «+N»", _names(hud) == ["Т60", "Т900", "Т30"] and hud.team_more == 0,
			"%s, +%d" % [str(_names(hud)), hud.team_more])
	_cleanup(hud)
	finish()


func _mate(nick: String, at: Vector2) -> Player:
	var p: Player = Player.new()
	p.nick = nick
	p.position = at
	Game.players.append(p)
	return p


func _refresh(hud: HUD) -> void:
	hud._team_t = 0.0
	hud._update_team(0.1)


func _names(hud: HUD) -> Array:
	var out: Array = []
	for m in hud.team_mates:
		out.append(String(m.nick))
	return out


func _cleanup(hud: HUD) -> void:
	for p in _made:
		Game.players.erase(p)
		if is_instance_valid(p):
			p.free()
	_made.clear()
	_refresh(hud)
