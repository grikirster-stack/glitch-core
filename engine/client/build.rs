mod resources;

fn main() {
    lexicon();
    version();
    appearance();
    // cdylib нужен для JNI на Android. В Windows программа использует rlib.
    // Без явных экспортов MinGW пытается экспортировать все символы Rust
    // и в отладочной сборке выходит за пределы таблицы имён DLL.
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows")
        && std::env::var("CARGO_CFG_TARGET_ENV").as_deref() == Ok("gnu")
    {
        println!("cargo:rustc-cdylib-link-arg=-Wl,--exclude-all-symbols");
    }
}

/// Какая это сборка: её называет отчёт «Сообщить о проблеме». В CI коммит берём из `GITHUB_SHA`,
/// а выпуск может назвать себя в `MUR_VERSION`. Дома — коммит, который покажет git, если он есть.
fn version() {
    println!("cargo:rerun-if-env-changed=MUR_VERSION");
    println!("cargo:rerun-if-env-changed=GITHUB_SHA");
    let commit = std::env::var("GITHUB_SHA").ok().or_else(|| {
        let out = std::process::Command::new("git")
            .args(["rev-parse", "HEAD"])
            .output()
            .ok()?;
        out.status
            .success()
            .then(|| String::from_utf8_lossy(&out.stdout).trim().to_owned())
    });
    let commit: String = commit.unwrap_or_default().chars().take(9).collect();
    let release = std::env::var("MUR_VERSION").unwrap_or_default();
    println!("cargo:rustc-env=MUR_COMMIT={commit}");
    println!("cargo:rustc-env=MUR_RELEASE={release}");
}

/// Значок и сведения о версии у программы Windows. Номера у сборки нет — в сведениях нули: с пустой строкой вместо
/// номера .NET не показывает и остальное.
fn appearance() {
    use std::{env, fs, path::Path};
    const ICON: &str = "../../assets/icon/icon.ico";
    println!("cargo:rerun-if-changed={ICON}");
    let target = |name: &str| env::var(format!("CARGO_CFG_TARGET_{name}")).unwrap_or_default();
    let is_64 = match target("ARCH").as_str() {
        "x86_64" => true,
        "x86" => false,
        _ => return,
    };
    if target("OS") != "windows" {
        return;
    }
    let release = env::var("MUR_VERSION").unwrap_or_default();
    let release = if release.is_empty() {
        "0.0.0"
    } else {
        &release
    };
    let mut parts = release.split('.').map(|part| part.parse().unwrap_or(0));
    let version = [(); 3].map(|()| parts.next().unwrap_or(0));
    let words = [
        // Так игру назовут диспетчер задач и вопрос брандмауэра.
        ("FileDescription", "Мур-Глитч"),
        ("ProductName", "Мур-Глитч на Rust"),
        ("ProductVersion", release),
        ("FileVersion", release),
        ("OriginalFilename", "mur-glitch.exe"),
    ];
    let object = resources::object(is_64, &fs::read(ICON).unwrap(), version, &words);
    let file = Path::new(&env::var("OUT_DIR").unwrap()).join("resources.obj");
    fs::write(&file, object).unwrap();
    println!("cargo:rustc-link-arg-bins={}", file.display());
}

/// Для экрана берём только обычные строки gettext. Контексты и формы числа не подменяют
/// одноимённую надпись. Пустой или черновой перевод означает «показать исходный текст».
fn po(source: &str) -> impl Iterator<Item = (String, String)> + '_ {
    source.split("\n\n").filter_map(|entry| {
        let mut key = String::new();
        let mut value = String::new();
        let mut part = None;
        for line in entry.lines() {
            if line.starts_with("msgctxt ")
                || line.starts_with("msgid_plural ")
                || line
                    .strip_prefix("#,")
                    .is_some_and(|flags| flags.split(',').any(|s| s.trim() == "fuzzy"))
            {
                return None;
            }
            let quoted = if let Some(s) = line.strip_prefix("msgid ") {
                part = Some(false);
                s
            } else if let Some(s) = line.strip_prefix("msgstr ") {
                part = Some(true);
                s
            } else if line.starts_with('"') {
                line
            } else {
                continue;
            };
            let body = quoted.strip_prefix('"')?.strip_suffix('"')?;
            let out = if part? { &mut value } else { &mut key };
            let mut chars = body.chars();
            while let Some(ch) = chars.next() {
                out.push(if ch == '\\' {
                    match chars.next()? {
                        'n' => '\n',
                        't' => '\t',
                        'r' => '\r',
                        '"' => '"',
                        '\\' => '\\',
                        other => panic!("Неизвестная подстановка PO: \\{other}"),
                    }
                } else {
                    ch
                });
            }
        }
        (!key.is_empty() && !value.is_empty()).then_some((key, value))
    })
}

/// Одна таблица ключей, по столбцу на язык, без комментариев и путей из PO. В игру не нужно
/// устанавливать ни gettext, ни Python. Строки клиента, которых нет в PO: `menu.tsv` — меню,
/// `pause.tsv` — пауза, `world.tsv` — плашки и подсказки мира, `things.tsv` — слова о вещах и постройках,
/// `windows.tsv` — окна построек, журнал, имя и мастерская, `yard.tsv` — двор: удочка, копилка, прилавок,
/// `one_life.tsv` — игра с одной жизнью, `story.tsv` — главы истории, которых нет в Godot. Первая строка у
/// каждого файла — те же языки.
fn lexicon() {
    use std::{collections::BTreeMap, env, fs, path::PathBuf};
    let mut codes: Vec<String> = Vec::new();
    let mut extra: Vec<String> = Vec::new();
    let files = [
        "i18n/menu.tsv",
        "i18n/pause.tsv",
        "i18n/world.tsv",
        "i18n/things.tsv",
        "i18n/windows.tsv",
        "i18n/yard.tsv",
        "i18n/one_life.tsv",
        "i18n/story.tsv",
    ];
    for file in files {
        println!("cargo:rerun-if-changed={file}");
        let supplement = fs::read_to_string(file).unwrap();
        let mut rows = supplement
            .lines()
            .filter(|line| !line.is_empty() && !line.starts_with('#'));
        let head: Vec<String> = rows.next().unwrap().split('\t').map(Into::into).collect();
        if codes.is_empty() {
            codes = head;
        } else {
            assert_eq!(codes, head, "Языки в {file}");
        }
        extra.extend(rows.map(Into::into));
    }
    assert_eq!(codes.first().map(String::as_str), Some("ru"));
    let mut table = BTreeMap::<String, Vec<String>>::new();
    for (i, code) in codes[1..].iter().enumerate() {
        let path = format!("../../i18n/{code}.po");
        println!("cargo:rerun-if-changed={path}");
        let source = fs::read_to_string(path).unwrap().replace("\r\n", "\n");
        for (key, words) in po(&source) {
            let row = table
                .entry(key)
                .or_insert_with(|| vec![String::new(); codes.len() - 1]);
            row[i] = words;
        }
    }
    for line in &extra {
        let cells: Vec<_> = line.split('\t').collect();
        assert_eq!(cells.len(), codes.len(), "Число языков: {line}");
        let row = table
            .entry(cells[0].into())
            .or_insert_with(|| vec![String::new(); codes.len() - 1]);
        for (old, new) in row.iter_mut().zip(&cells[1..]) {
            if !new.is_empty() {
                *old = (*new).into();
            }
        }
    }
    let dir = PathBuf::from(env::var_os("OUT_DIR").unwrap());
    // Нуль не встречается в показанном тексте. По нему отделяем соседние строки, в том числе пустые.
    for (i, code) in codes.iter().enumerate() {
        let cells: Vec<_> = table
            .iter()
            .map(|(key, words)| {
                if i == 0 {
                    key.as_str()
                } else {
                    words[i - 1].as_str()
                }
            })
            .collect();
        assert!(cells.iter().all(|s| !s.contains('\0')));
        fs::write(dir.join(format!("{code}.strings")), cells.join("\0")).unwrap();
    }
    let mut generated = String::from("const COLUMNS: &[(&str, &str)] = &[\n");
    for code in &codes {
        assert!(code.bytes().all(|c| c.is_ascii_lowercase()));
        generated += &format!(
            "({code:?}, include_str!(concat!(env!(\"OUT_DIR\"), \"/{code}.strings\"))),\n"
        );
    }
    generated += "];\n";
    fs::write(dir.join("lexicon.rs"), generated).unwrap();
}
