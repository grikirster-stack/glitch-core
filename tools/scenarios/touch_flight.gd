extends ScenarioBase
## Телефон: во время полёта котолёта — ни джойстика, ни кнопок (#1485). Экран в звёздах
## (FlightFx), котик в кабине: палец не берёт джойстик и не жмёт кнопки, слой их не рисует.
## Сел — всё на месте.


func run() -> void:
	player.invuln = 1.0e9
	var tc = get_tree().get_first_node_in_group("touch_controls")
	ok("сенсорный слой есть", tc != null)
	if tc == null:
		finish()
		return
	var was: bool = bool(tc.get("enabled"))
	tc.call("set_enabled", true)
	await wait(0.3)
	var stick: Vector2 = tc.get("stick_center")
	ok("до полёта палец берёт джойстик", bool(tc.call("_finger_down", 0, stick)) and int(tc.get("_stick_finger")) == 0)
	tc.call("release_all")
	tc.set("force_flight", 1)
	await wait(0.2)
	var jump: Vector2 = (tc.get("btn_center") as Dictionary).get("jump", Vector2(-1, -1))
	ok("полёт: джойстика и кнопок нет — палец не берёт ни джойстик, ни «прыжок»",
			not bool(tc.call("_active")) and not bool(tc.call("_finger_down", 0, stick))
			and not bool(tc.call("_finger_down", 1, jump)) and not bool(tc.call("held", "jump")))
	tc.call("_fill_key")
	ok("полёт: ключ слоя сменился — кнопки перерисуются (их нет)", int(tc.get("_key")[0]) == 0)
	tc.set("force_flight", 0)
	await wait(0.2)
	ok("сели — палец снова берёт джойстик", bool(tc.call("_active")) and bool(tc.call("_finger_down", 0, stick)))
	tc.call("release_all")
	tc.set("force_flight", -1)
	ok("без полёта котолёта экрана полёта нет", not bool(tc.call("flight_screen")))
	tc.call("set_enabled", was)
	finish()
