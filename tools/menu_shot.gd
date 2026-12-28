extends SceneTree
## Кадр главного меню (для глаз): окно за экраном, PNG в --out=.
##   godot --path . --windowed --position -10000,-10000 --resolution 1280x720 \
##         --script res://tools/menu_shot.gd -- --out=res://.work/menu.png [--hero]
## --hero — открыть экран героя (вид, лавка); --ui=2 — «Размер надписей» 200 % (телефон);
## --try=часть — примерить следующий вариант части (платный: под строками «Купить»).
## --screen=имя — открыть экран меню (settings, together, …).
## --update=1.2.3 — будто вышла такая версия: кнопка обновления видна; --touch — телефон;
## с ней --screen=update — экран «Новая версия» с шагами, --system=Android — какие показать (Windows).
## --atelier=маска — экран ателье с вышитым сердечком и нитками света по маске (Atelier.light_bit):
## 0 — ниток нет, 65 — красная и белая. Профиль у прогона свой (TestEnv), профиль игрока цел.
## --outfits=2 (с --atelier) — наряды про запас (#1335): открыто два, в первом сердечко, на котике
## второй — звезда.
## --shine=маска (с --atelier) — блестящие нитки (#1340, Atelier.shine_bit): 6 — серебряная и
## рубиновая; --fish=N — столько рыбок в кошельке; --offer=цвет — выбрать цвет палитры и нажать
## блёстку: под котиком — вопрос про его нитку.
## --stamps=id,id — штампы паспорта (#1346) для экрана «Наши миры» (--screen=worlds): миры с
## этими id уже со штемпелем, а пробы серверов в кадр не ходят — карточки «спрашиваю…»;
## --helped=id,id — у этих миров на штемпеле звёздочка за помощь соседу (§ 23).
## --hat (с --atelier) — шапка (ADR-010, А4): в профиле корона из схем шапок, катушек хватает и на неё;
## экран ателье открыт на холсте шапки.
## --date=ГГГГ-ММ-ДД — какой сегодня день (кнопка «Мир дня» экрана free, docs/adr/0023-daily-world.md);
## --daily=N — мир этого дня уже начат и дошёл до смены N: кнопка его продолжает;
## --done — и задание дня в нём выполнено (§ 7); --yesterday=N — вчерашний мир дня дошёл до
## смены N, задание в нём выполнено: под кнопкой — итог вчерашнего мира.

var _out: String = "res://.work/menu.png"
var _hero: bool = false
var _ui: float = 0.0
var _try: int = -1
var _screen: String = ""
var _update: String = ""
var _system: String = "Windows"
var _atelier: int = -1
## Нарядов про запас открыто (--outfits=N, с --atelier): носится последний, в нём звезда.
var _outfits: int = 1
## Блестящие нитки (--shine=маска), рыбки (--fish=N) и цвет, про чью нитку спросить (--offer=цвет).
var _shine: int = 0
var _fish: int = 0
var _offer: int = -1
## Штампы паспорта (--stamps=id,id): миры, где котик уже был; --helped=id,id — где помог соседу.
var _stamps: PackedStringArray = PackedStringArray()
var _helped: PackedStringArray = PackedStringArray()
## Шапка (--hat, с --atelier): корона в профиле, ателье — на холсте шапки.
var _hat: bool = false
var _daily: int = 0
var _done: bool = false
var _yesterday: int = 0
var _frames: int = 0
var _menu: Node = null


func _initialize() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			_out = a.substr(6)
		elif a == "--hero":
			_hero = true
		elif a.begins_with("--ui="):
			_ui = float(a.substr(5))
		elif a.begins_with("--try="):
			_try = int(a.substr(6))
		elif a.begins_with("--screen="):
			_screen = a.substr(9)
		elif a.begins_with("--update="):
			_update = a.substr(9)
		elif a.begins_with("--system="):
			_system = a.substr(9)
		elif a.begins_with("--atelier="):
			_atelier = int(a.substr(10))
		elif a.begins_with("--stamps="):
			_stamps = a.substr(9).split(",", false)
		elif a.begins_with("--helped="):
			_helped = a.substr(9).split(",", false)
		elif a.begins_with("--outfits="):
			_outfits = clampi(int(a.substr(10)), 1, Atelier.OUTFITS)
		elif a.begins_with("--shine="):
			_shine = int(a.substr(8))
		elif a.begins_with("--fish="):
			_fish = int(a.substr(7))
		elif a.begins_with("--offer="):
			_offer = int(a.substr(8))
		elif a == "--hat":
			_hat = true
		elif a.begins_with("--date="):
			var parts: PackedStringArray = a.substr(7).split("-")
			if parts.size() == 3:
				DailyWorld.fake_today = {"year": int(parts[0]), "month": int(parts[1]), "day": int(parts[2])}
		elif a.begins_with("--daily="):
			_daily = int(a.substr(8))
		elif a == "--done":
			_done = true
		elif a.begins_with("--yesterday="):
			_yesterday = int(a.substr(12))
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	root.position = Vector2i(-10000, -10000)
	if _daily > 0:
		_start_daily(DailyWorld.today(), _daily, _done)
	if _yesterday > 0:
		_start_daily(DailyWorld.day_before(DailyWorld.today()), _yesterday, true)
	_menu = load("res://scenes/menu.tscn").instantiate()
	root.add_child(_menu)


## Мир дня date будто уже начат: в его слоте — сохранение со сменой day; done — задание дня в
## нём выполнено. Файл — свой у прогона (TestEnv), сохранения игрока целы.
func _start_daily(date: Dictionary, day: int, done: bool) -> void:
	var save_s: GDScript = load("res://scripts/core/save.gd")
	var title: String = DailyWorld.title(date)
	var key: String = String(DailyWorld.task_of(DailyWorld.number(date)).get("key", ""))
	var file: FileAccess = FileAccess.open(save_s.path_for(save_s.title_slot(title)), FileAccess.WRITE)
	file.store_buffer(save_s.encode({"version": save_s.VERSION, "seed": DailyWorld.number(date), "title": title,
			"game": {"day_number": day, "daily_key": key, "daily_done": done}, "world": {}, "player": {}}))
	file.close()


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames == 5 and _ui > 0.0:
		var ui: Node = root.get_node("UI")
		ui.call("set_ui_scale", _ui, false)
		_menu.call("_fit_menu")
	if _frames == 8 and _update != "":
		_menu.call("_apply_update", {"tag": _update,
				"html_url": "https://github.com/grikirster-stack/glitch-core/releases/tag/v%s" % _update, "files": {}})
	if _frames == 12 and _screen == "load":
		_menu.call("show_load", "single")   # список сохранений читается при открытии
	elif _frames == 12 and _screen == "update":
		_menu.call("show_update_steps", _system)   # собирается по нажатию кнопки, ссылка не открывается
	elif _frames == 12 and _screen != "" and _menu.has_method("show_screen"):
		_menu.call("show_screen", _screen)
		if _screen == "worlds":
			# Штампы паспорта — разные дни, как бывает у ребёнка; пробы в сеть не ходят.
			var day: int = int(Time.get_unix_time_from_system()) - 86400 * _stamps.size()
			for id in _stamps:
				Passport.stamp(id, day, String(_menu.get("profile_path")))
				day += 86400
			for id in _helped:
				Passport.help(id, day, String(_menu.get("profile_path")))
			for p in _menu.get("world_probes"):
				p.cancel()
			_menu.call("_refresh_passport")
	if _frames == 12 and _atelier >= 0:
		# Сердечко — 32 клетки: подарок и три катушки. Нитки света — как вшитые в мире.
		var cfg: ConfigFile = ConfigFile.new()
		Profile.fetch(cfg, Profile.default_path())
		cfg.set_value(Atelier.SECTION, "spools", 3)
		if _outfits > 1:
			# Сердечко в первом наряде, звезда — в последнем, он и на котике: ниток на оба.
			var all: Array = []
			for k in _outfits:
				all.append(Atelier.encode(Atelier.guide_cells(0 if k == 0 else 1)))
			cfg.set_value(Atelier.SECTION, "spools", 7)
			cfg.set_value(Atelier.SECTION, "outfits", _outfits)
			cfg.set_value(Atelier.SECTION, "outfit", _outfits - 1)
			cfg.set_value(Atelier.SECTION, "wardrobe", all)
			cfg.set_value(Atelier.SECTION, "chest", String(all[_outfits - 1]))
		Profile.store(cfg, Profile.default_path())
		if _outfits <= 1:
			Atelier.write(Atelier.guide_cells(0))
		if _hat:
			# Корона — 26 клеток: ещё четыре катушки сверх сердечка.
			Profile.fetch(cfg, Profile.default_path())
			cfg.set_value(Atelier.SECTION, "spools", int(cfg.get_value(Atelier.SECTION, "spools", 3)) + 4)
			Profile.store(cfg, Profile.default_path())
			Atelier.write_hat(Atelier.hat_guide_cells(0))
		Atelier.write_light(_atelier)
		Atelier.write_shine(_shine)
		if _fish > 0:
			Profile.add_fish(_fish)
		_menu.call("show_atelier")
		if _hat:
			(_menu.get("atelier_hat_button") as Button).pressed.emit()
		if _offer >= 0:
			var ed: AtelierEditor = _menu.get("atelier_editor")
			ed.select(_offer)
			(_menu.get("atelier_shine_button") as Button).pressed.emit()
	if _frames == 15 and _try >= 0:
		_menu.call("step_part", _try, 1)
	if _frames == 10 and _hero:
		if _menu.has_method("_show_hero"):
			_menu.call("_show_hero")
		elif _menu.get("hero_button") != null:
			(_menu.get("hero_button") as Button).pressed.emit()
	if _frames == 40:
		var img: Image = root.get_texture().get_image()
		var path: String = ProjectSettings.globalize_path(_out)
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		print("menu_shot: %s (%d)" % [path, img.save_png(path)])
		return true
	return false
