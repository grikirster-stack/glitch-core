class_name GlitchCalm
extends CanvasLayer
## Настройка «Меньше глитча и мерцания» (доступность, ADR-003 V7): флаг и кнопка меню. Сами
## эффекты — GlitchFx, наследник: ему нужен мир, а кнопке в меню — только профиль (быстрый
## старт, #1516). Флаг читают все через GlitchFx.calm.

## Меньше глитча и мерцания (доступность). Общий флаг: читают и фантомы.
static var calm: bool = false
## Флаг уже взят из профиля (меню или первый запуск сцены).
static var _calm_known: bool = false


## Переключатель «Меньше глитча и мерцания» для меню: настраивает данную кнопку
## (её создаёт меню — в своей теме), пишет выбор в профиль и в GlitchFx.calm.
static func menu_toggle(btn: Button, p: Profile, path: String) -> Button:
	set_calm(p.less_glitch)
	btn.toggle_mode = true
	btn.button_pressed = p.less_glitch
	btn.text = _toggle_text(p.less_glitch)
	btn.tooltip_text = "Без экранных глитч-эффектов; тени не мерцают"
	btn.toggled.connect(func(on: bool) -> void:
			btn.text = _toggle_text(on)
			p.less_glitch = on
			p.save_to(path)
			set_calm(on))
	return btn


static func _toggle_text(on: bool) -> String:
	return Tr.s("Меньше глитча и мерцания: %s") % (Tr.s("да") if on else Tr.s("нет"))


static func set_calm(on: bool) -> void:
	calm = on
	_calm_known = true
