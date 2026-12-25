# Ядро «Мур-Глитч» на Rust

На третьем этапе [ADR-037](../docs/adr/0037-rust-engine.md) переносим системы игры.
В [клиенте для Windows и Android](client/README.md) уже можно открыть атлас миров
и сыграть в эпизод со шлюзом без Godot. Для проверки всех пакетов из корня выполните

```sh
cargo test --manifest-path engine/Cargo.toml --workspace --locked --offline
```

Ядро работает с `no_std` без внешних пакетов Cargo. Для клеток мира и списка деревьев
нужен `alloc`. [Пульт световой почты](src/flight_beam.rs) обходится без выделения памяти.
Действующая игра пока использует GDScript. Код шума перенесён из FastNoiseLite.
[Лицензия MIT](THIRD_PARTY.txt) входит в архив Windows и в каталог `assets` тестового APK.

## Рельеф мира

[Terrain::generate](src/terrain.rs) получает сид мира и биом. На шагах 1–7 из
[World.generate](../scripts/autoload/world.gd) он строит карту 640 × 180 с пещерами,
тоннелями, жилами руд, залежами пород, водой, лавой и мхом. Позиции будущих деревьев
хранятся отдельно. Номера клеток соответствуют `IDs.T`, индекс равен `y * 640 + x`.
Работают стандартные параметры биомов. Настройки серверных миров `WorldPack` остаются
в Godot.

Для сверки установите Godot 4.7.2 и выполните из корня

```sh
godot --headless --path . --import
python3 -B tools/ci_tool.py res://tools/terrain_reference.gd --quit-after 2
cargo run --manifest-path engine/Cargo.toml --release --locked --offline --example verify_terrain -- engine/target/terrain.bin
```

[Инструмент Godot](../tools/terrain_reference.gd) каждый раз строит все восемь биомов
на сидах `31337`, `4242`, `12345` и выгружает данные до выравнивания площадок.
[Проверка Rust](examples/verify_terrain.rs) независимо генерирует те же карты
и сравнивает 2 764 800 клеток, 15 360 высот, списки мест деревьев и состояние ГСЧ
перед руинами. Файл `terrain.bin` нужен только для сверки. [Тесты биомов](tests/terrain.rs)
работают и без него, в том числе проверяют голые вершины Гор на сиде `7331`.

## Мастерские, лагерь и вентиляция

[World::generate](src/worldgen.rs) продолжает рельеф шагами 8–10 из
[World._place_stations](../scripts/autoload/world.gd). Он вырезает в породе семь
мастерских Первой семёрки с терминалами, тайниками и ходом в пещеру, выравнивает
площадку лагеря со стартовым сундуком и ставит вентиляцию на пол пещер. На вентиляции
кончается общая последовательность случайных чисел мира. Дальше у каждого шага своя.

[Lore::generate](src/lore.rs) собирает котиков семёрки и названия мест, как
[Lore](../scripts/autoload/lore.gd). Роль хозяина решает, что лежит в тайнике.
Главы дневника, деревня, озёра и растения пока остаются в Godot.

```sh
python3 -B tools/ci_tool.py res://tools/world_reference.gd --quit-after 2
cargo run --manifest-path engine/Cargo.toml --release --locked --offline --example verify_world -- engine/target/world.bin
```

[Инструмент Godot](../tools/world_reference.gd) выгружает 24 мира (восемь биомов на трёх
сидах) с клетками, высотами, комнатами, предметами в сундуках, именами и состоянием ГСЧ.
[Проверка Rust](examples/verify_world.rs) строит те же миры и сверяет их целиком. Другие
сиды задаёт флаг `-- --seeds=1,2,3` у инструмента. [Тесты](tests/worldgen.rs) работают
и без выгрузки.

## Как проверить пульт

Достаточно стабильной версии Rust с Cargo. Из корня репозитория запустите

```sh
cargo test --manifest-path engine/Cargo.toml --locked --offline
cargo run --manifest-path engine/Cargo.toml --example flight_beam -- beam 1 2
```

Пример поворачивает первое и второе зеркала, печатает путь луча до клетки `(7,1)`
и сообщает «Попадание». После имени схемы (`beam`, `beam_short`, `beam_return`)
можно указать любую последовательность номеров от 1 до 4, как на пульте.
Повторный поворот возвращает зеркало в исходное положение. Внутри игры кнопки
нумеруются с нуля, а кнопка 4 проверяет решение.

## Как сверяем световую почту с игрой

В [эталоне](tests/flight_beam.tsv) одна строка на каждое из 16 положений зеркал
для каждой из трёх схем. Поля через табуляцию — имя схемы, маска, ответ кнопки
«Проверить» (0 или 1) и все клетки пути от источника по порядку, включая повторы.
Тест Rust сопоставляет с эталоном все 48 путей и ответов. Независимо от него CI
сверяет тот же файл с [правилами Godot](../scripts/campaign/flight_instrument.gd).

Для проверки со стороны Godot 4.7.2 импортируйте проект и запустите

```sh
godot --headless --path . --import
python3 -B tools/ci_tool.py res://tools/flight_beam_reference.gd
```

Если правила игры изменились намеренно, обновите эталон командой ниже.
Проверьте изменения путей в Git и снова запустите обе проверки.

```sh
python3 -B tools/ci_tool.py res://tools/flight_beam_reference.gd -- --write
```

## Старые миры

[LegacySave::read](src/legacy_save.rs) открывает миры, записанные версией на Godot, —
слот `save_*.sav`, а [Bundle::read](src/legacy_save.rs) — файл для друга `.mursave`
и записи истории `auto_*.gcpk`. Доступны все разделы файла, слои карты и сведения
для меню «Загрузить». Старые файлы только читаются. Постройки, предметы и героя
расставят по миру Rust те системы, которые их переносят.

Внутри файла лежит словарь Godot, сжатый ZSTD. Оба формата ядро читает само, без
внешних пакетов — [распаковка](src/godot/zstd.rs) и [двоичный Variant](src/godot/variant.rs).
Через `Variant::decode` можно прочитать и любой эталон, который Godot выгрузил
функцией `var_to_bytes`.

[Тесты](tests/legacy_save.rs) открывают [настоящие сохранения](../tools/fixtures/saves/)
версий 0.20.0, 0.60.0 и 0.93.4 и сверяют их с описью мира, которую составила сама старая
версия, — постройки по клеткам, вещи в сундуках и у героя, его место и здоровье.
Сверка с действующей игрой запускается так

```sh
python3 -B tools/ci_tool.py res://tools/save_reference.gd
cargo run --manifest-path engine/Cargo.toml --release --locked --offline --example verify_save -- engine/target/save.bin
```

[Инструмент Godot](../tools/save_reference.gd) описывает значения всех типов, наборы
сжатых данных, целые миры и файлы для друга, в том числе испорченные, с причиной отказа.
[Проверка Rust](examples/verify_save.rs) читает те же байты и сравнивает описания.
