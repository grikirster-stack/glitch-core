class_name Licenses
extends RefCounted
## Лицензии, которые положено показывать вместе с игрой (ADR-017 § 3.6, #1337). Godot — под MIT:
## строка авторских прав и текст лицензии идут с игрой; его сторонние части (FreeType, ENet,
## Mbed TLS и другие) — авторы и лицензия каждой. В сборке для Android ещё модуль уведомлений
## (ADR-018 § 2.6) и библиотека AndroidX, которую он тянет. Тексты движка берём у самого движка
## (Engine.get_license_text и соседи): обновился Godot — список обновился сам. Юридический текст
## не переводим: он остаётся как есть, по-английски.

## Модуль уведомлений Android — LICENSE из его репозитория (godot-mobile-plugins).
const NOTIFY_NAME: String = "godot-notification-scheduler"
const NOTIFY_LICENSE: String = """MIT License

Copyright (c) 2025 Godot Mobile Plugins (https://github.com/godot-mobile-plugins)

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE."""
## Зависимость модуля в сборке: androidx.appcompat и то, что она тянет. Текст Apache 2.0 — среди
## полных текстов лицензий (его же носят части движка).
const ANDROIDX: String = "AndroidX (androidx.appcompat and its dependencies)\n  © The Android Open Source Project\n  Apache-2.0"


## Лицензия Godot целиком: строки авторских прав и текст MIT.
static func godot() -> String:
	return Engine.get_license_text()


## Сторонние части движка: имя и для каждой части — авторы и лицензия (Engine.get_copyright_info).
## Сам Godot пропускаем: его текст — godot().
static func parts() -> String:
	var lines: PackedStringArray = PackedStringArray()
	for c in Engine.get_copyright_info():
		var name: String = String(c["name"])
		if name == "Godot Engine":
			continue
		lines.append(name)
		for p in c["parts"]:
			for who in p["copyright"]:
				lines.append("  © %s" % String(who))
			lines.append("  %s" % String(p["license"]))
	return "\n".join(lines)


## Имена полных текстов лицензий по алфавиту (Engine.get_license_info).
static func license_names() -> Array:
	var names: Array = Engine.get_license_info().keys()
	names.sort()
	return names


## Полный текст лицензии по имени из списка частей ("Expat", "Apache-2.0", "FTL"…).
static func license_text(name: String) -> String:
	return String(Engine.get_license_info().get(name, ""))


## Есть ли в этой сборке модуль уведомлений и AndroidX: сборка для Android.
static func android() -> bool:
	return OS.has_feature("android")


## Части сборки для Android: модуль уведомлений с его MIT и AndroidX.
static func android_parts() -> String:
	return "%s\n%s\n\n%s" % [NOTIFY_NAME, NOTIFY_LICENSE, ANDROIDX]
