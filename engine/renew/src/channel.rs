//! Файл канала (docs/adr/0015-release-channels.md, § 4.4). Его обновляет каждый выпуск: какая версия последняя, её страница и
//! файл для каждой сборки. `releases/latest` спрашивает версия на Godot, и пока главным выпуском может быть она сама.
use crate::Package;
use mur_glitch_core::godot::Variant;

/// Адрес постоянный: файл сюда кладёт выпуск (`engine/release/release.py`).
pub const CHANNEL: &str =
    "https://github.com/grikirster-stack/glitch-core/releases/download/rust-channel/rust.json";
const FORMAT: &str = "glitch-channel/1";

/// Версия, о которой рассказал канал.
#[derive(Clone, Debug, PartialEq)]
pub struct Release {
    /// «0.94.1», без «v».
    pub version: String,
    /// Страница выпуска.
    page: String,
    /// Файл для этой сборки. Нет его — ведём на страницу.
    file: Option<String>,
    /// Он же, если его можно поставить самим.
    pub package: Option<Package>,
}

impl Release {
    /// Последняя версия из файла канала. `build` — чей файл из него взять. `None` — в нём нет версии и страницы.
    pub fn read(file: &Variant, build: &str, is_trusted: impl Fn(&str) -> bool) -> Option<Self> {
        let version = file.text("build", "").trim();
        let version = version.strip_prefix(['v', 'V']).unwrap_or(version);
        let page = file.text("page", "");
        if !is_version(version) || !is_github(page) {
            return None;
        }
        let file = file.get("files").and_then(|files| files.get(build));
        let file = file.map(|file| (file, file.text("url", "")));
        let file = file.filter(|(_, link)| is_trusted(link));
        Some(Self {
            version: version.into(),
            page: page.into(),
            package: file.and_then(|(file, link)| Package::read(file, link)),
            file: file.map(|(_, link)| link.into()),
        })
    }

    pub fn link(&self) -> &str {
        self.file.as_deref().unwrap_or(&self.page)
    }

    /// Ведёт ли ссылка прямо к файлу.
    pub fn has_file(&self) -> bool {
        self.file.is_some()
    }
}

/// Ответ канала. `None` — это не он.
pub fn open(text: &str) -> Option<Variant> {
    let file = Variant::from_json(text)?;
    let is_ours = file.text("format", "") == FORMAT && file.text("channel", "") == "rust";
    is_ours.then_some(file)
}

/// «1.2.3» или «v1.2.3» по частям. `None` — это не номер версии: «dev», «№449», «1.2», «1.2.3-rc», «1.02.3».
fn parts(version: &str) -> Option<[u32; 3]> {
    let version = version.trim();
    let version = version.strip_prefix(['v', 'V']).unwrap_or(version);
    let mut bits = version.split('.').map(|bit| {
        let is_number = !bit.is_empty() && bit.bytes().all(|b| b.is_ascii_digit());
        let is_plain = bit.len() == 1 || !bit.starts_with('0');
        (is_number && is_plain).then(|| bit.parse().ok()).flatten()
    });
    let parts = [bits.next()??, bits.next()??, bits.next()??];
    bits.next().is_none().then_some(parts)
}

/// Номер версии ли это. Сборку без номера — из PR или домашнюю — обновлять не на что.
pub fn is_version(text: &str) -> bool {
    parts(text).is_some()
}

/// Новее ли `other`, чем `current`. Не номер версии — не новее. 0.6.10 новее 0.6.9.
pub fn is_newer(current: &str, other: &str) -> bool {
    matches!((parts(current), parts(other)), (Some(a), Some(b)) if b > a)
}

/// Только https и только github.com: другую ссылку игра не откроет, что бы ни стояло в файле. Пробелов, кавычек и
/// букв не из адреса в ней тоже не бывает: ссылка уйдёт в строку запуска браузера.
fn is_github(address: &str) -> bool {
    let path = address.strip_prefix("https://github.com/");
    path.is_some_and(|path| {
        path.bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"-._~/%+=&?".contains(&b))
    })
}

/// Можно ли идти по этой ссылке. У проверки со своим файлом канала, `own`, файлы лежат рядом с ним.
pub fn is_trusted(address: &str, own: Option<&str>) -> bool {
    let is_beside = |channel: &str| {
        let folder = channel.rsplit_once('/').map_or("", |(folder, _)| folder);
        !folder.is_empty()
            && address
                .strip_prefix(folder)
                .is_some_and(|rest| rest.starts_with('/'))
    };
    is_github(address) || own.is_some_and(is_beside)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::sample::{ARCHIVE, SUM};

    const PAGE: &str = "https://github.com/grikirster-stack/glitch-core/releases/download/v0.94.1/";

    fn channel() -> String {
        let size = ARCHIVE.len();
        format!(
            r#"{{"format": "glitch-channel/1", "channel": "rust", "build": "v0.94.1", "page": "{PAGE}",
            "files": {{"windows": {{"url": "{PAGE}a.zip", "size": {size}, "sha256": "{SUM}"}}}}}}"#
        )
    }

    fn read(text: &str, build: &str) -> Option<Release> {
        Release::read(&open(text)?, build, |address| is_trusted(address, None))
    }

    #[test]
    fn versions_are_compared_by_numbers() {
        // Те же случаи, что в tools/menu_test.gd.
        let newer = [
            ("0.6.5", "0.6.6"),
            ("0.6.9", "0.6.10"),
            ("0.6.5", "v0.7.0"),
            ("0.93.23", "0.94.0"),
        ];
        for (current, other) in newer {
            assert!(is_newer(current, other), "{other} новее {current}");
            assert!(!is_newer(other, current), "{current} не новее {other}");
        }
        for (current, other) in [("0.6.5", "0.6.5"), ("dev", "0.6.5"), ("0.6.5", "dev")] {
            assert!(!is_newer(current, other), "{current} → {other}");
        }
        for text in [
            "",
            "dev",
            "nightly",
            "№449",
            "1.2",
            "1.2.3.4",
            "1.2.3-rc",
            "1.02.3",
            "1..3",
            "1.2.99999999999",
        ] {
            assert!(!is_version(text), "{text:?}");
        }
        assert!(is_version("0.94.0") && is_version(" v1.0.10 "));
    }

    #[test]
    fn a_wrong_or_foreign_answer_is_not_an_update() {
        let good = channel();
        let release = read(&good, "windows").unwrap();
        assert!(release.has_file() && release.package.is_some());
        // Файла для этой сборки в выпуске нет — ведём на его страницу.
        let other = read(&good, "macos").unwrap();
        assert!(!other.has_file() && other.link() == PAGE);
        for (part, other) in [
            ("glitch-channel/1", "glitch-channel/2"),
            (r#""rust""#, r#""stable""#),
            ("v0.94.1", "nightly"),
            (r#""page": "https://"#, r#""page": "http://"#),
            (
                r#""page": "https://github.com/"#,
                r#""page": "https://github.com.example/"#,
            ),
            (r#""page""#, r#""other""#),
            ("{", "["),
        ] {
            let text = good.replacen(part, other, 1);
            assert_ne!(text, good);
            assert_eq!(read(&text, "windows"), None, "{other}");
        }
        for text in ["", "не json", "[]", "null", "{}"] {
            assert_eq!(read(text, "windows"), None, "{text:?}");
        }
        // Файл с чужого сайта не берём, а страница остаётся.
        let alien = good.replace(&format!("{PAGE}a.zip"), "https://evil.example/a.zip");
        let release = read(&alien, "windows").unwrap();
        assert!(!release.has_file() && release.package.is_none());
        for address in [
            "https://github.com@evil.example/",
            "https://evil.example/github.com/",
            "https://github.com:8443/",
            "https://github.com\\evil.example/",
            "https://github.com",
            "https://github.com/a b",
            "https://github.com/a\" --flag",
            "file:///C:/Windows",
        ] {
            assert!(!is_trusted(address, None), "{address}");
        }
    }

    #[test]
    fn a_trial_channel_trusts_only_what_lies_beside_it() {
        let own = Some("http://127.0.0.1:80/a/rust.json");
        assert!(is_trusted("http://127.0.0.1:80/a/b.zip", own));
        assert!(is_trusted("https://github.com/a/b.zip", own));
        for address in [
            "http://127.0.0.1:80/b.zip",
            "http://127.0.0.1:80/abc/b.zip",
            "http://127.0.0.2:80/a/b.zip",
        ] {
            assert!(!is_trusted(address, own), "{address}");
        }
        assert!(!is_trusted("http://127.0.0.1:80/a/b.zip", None));
    }
}
