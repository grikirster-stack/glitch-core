//! Новая версия игры: где о ней спросить, что в ответе и куда ведёт «Обновить» (перенос
//! scripts/core/update_check.gd). Здесь только разбор и порядок шагов: в сеть ходит и браузер открывает система,
//! кнопку и страницу рисует меню. Игра умеет и больше, чем на Godot: сама качает [`Package`]. На Windows и Linux она
//! потом встаёт на место старой, а на Android отдаёт файл установщику телефона.
//!
//! Каждый выпуск обновляет файл канала (docs/adr/0015-release-channels.md, § 4.4): какая версия последняя, её страница
//! и файл для каждой системы. `releases/latest` спрашивает версия на Godot, и пока главным выпуском может быть она сама.
mod package;

use mur_glitch_core::godot::Variant;
pub use package::Package;
use std::sync::OnceLock;

/// Файл канала. Адрес постоянный: его кладёт выпуск (`engine/release/release.py`).
const CHANNEL: &str =
    "https://github.com/grikirster-stack/glitch-core/releases/download/rust-channel/rust.json";
const FORMAT: &str = "glitch-channel/1";
/// Как зовут программу в архиве для этой системы (`engine/release/release.py`).
pub(crate) fn program(system: &str) -> &'static str {
    match system {
        "linux" => "mur-glitch",
        _ => "mur-glitch.exe",
    }
}

/// На Android игр две: одна встала рядом с версией на Godot, другая — на её место, с её миром и её пакетом. Телефон считает
/// их разными, и файл в канале у второй свой.
const INSTEAD_OF_GODOT: &str = "android-game";
/// Нажали «Обновить»: перед скачиванием спрашиваем ещё раз, вдруг вышла версия свежее. Ждём недолго — без ответа
/// открываем ту, о которой уже знаем.
const PATIENCE: u32 = 5_000;
/// В главном меню спрашиваем и без кнопки, но не чаще раза в столько секунд. Сеть промолчала — в первый раз ждём
/// [`RETRY`], потом каждый раз вдвое дольше.
const AGAIN: i64 = 3_600;
const RETRY: i64 = 20;

static LAUNCH_VERSION: OnceLock<String> = OnceLock::new();
static LAUNCH_CHANNEL: OnceLock<String> = OnceLock::new();

/// Назваться другой версией на один запуск: проверить кнопку «Обновить», не дожидаясь следующего выпуска.
pub fn set_launch_version(version: &str) {
    let _ = LAUNCH_VERSION.set(version.into());
}

/// Спрашивать о версии по этому адресу. Только для проверок: в сборке из выпуска ключа нет.
pub fn set_launch_channel(address: &str) {
    let _ = LAUNCH_CHANNEL.set(address.into());
}

/// Версия, о которой рассказал канал.
#[derive(Clone, Debug, PartialEq)]
pub(crate) struct Release {
    /// «0.94.1», без «v».
    pub version: String,
    /// Страница выпуска.
    page: String,
    /// Файл для этой системы. Нет его — ведём на страницу.
    file: Option<String>,
    /// Он же, если игра может поставить его сама.
    package: Option<Package>,
}

impl Release {
    pub fn link(&self) -> &str {
        self.file.as_deref().unwrap_or(&self.page)
    }

    /// Ведёт ли ссылка прямо к файлу игры.
    pub fn has_file(&self) -> bool {
        self.file.is_some()
    }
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
pub(crate) fn is_version(text: &str) -> bool {
    parts(text).is_some()
}

/// Новее ли `other`, чем `current`. Не номер версии — не новее. 0.6.10 новее 0.6.9.
fn is_newer(current: &str, other: &str) -> bool {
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

/// Можно ли идти по этой ссылке. У проверки со своим файлом канала файлы лежат рядом с ним.
fn is_trusted(address: &str) -> bool {
    let beside = |channel: &String| {
        let folder = channel.rsplit_once('/').map_or("", |(folder, _)| folder);
        !folder.is_empty()
            && address
                .strip_prefix(folder)
                .is_some_and(|rest| rest.starts_with('/'))
    };
    is_github(address) || LAUNCH_CHANNEL.get().is_some_and(beside)
}

/// Ответ канала. `None` — это не он.
fn open(text: &str) -> Option<Variant> {
    let file = Variant::from_json(text)?;
    let is_ours = file.text("format", "") == FORMAT && file.text("channel", "") == "rust";
    is_ours.then_some(file)
}

/// Последняя версия из файла канала. `build` — чей файл из него взять. `None` — в нём нет версии и страницы.
fn read(file: &Variant, build: &str) -> Option<Release> {
    let version = file.text("build", "").trim();
    let version = version.strip_prefix(['v', 'V']).unwrap_or(version);
    let page = file.text("page", "");
    if !is_version(version) || !is_github(page) {
        return None;
    }
    let file = file.get("files").and_then(|files| files.get(build));
    let file = file.map(|file| (file, file.text("url", "")));
    let file = file.filter(|(_, link)| is_trusted(link));
    Some(Release {
        version: version.into(),
        page: page.into(),
        package: file.and_then(|(file, link)| Package::read(file, link)),
        file: file.map(|(_, link)| link.into()),
    })
}

/// Как идёт своя загрузка.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub(crate) enum Load {
    /// Не начиналась: или рано, или качает браузер.
    #[default]
    Idle,
    /// Пришло столько байт из стольких.
    Going(usize, usize),
    /// Новая программа проверена и лежит рядом со старой.
    Ready,
    /// Не скачалась, оказалась не той или не записалась.
    Failed,
}

/// Что игра знает о новых версиях. Спрашивает при запуске, когда нажали «Обновить», и изредка в главном меню — больше
/// ничего и никуда (docs/privacy.md).
#[derive(Default)]
pub(crate) struct Updates {
    /// Как зовут эту версию и эту систему.
    current: String,
    system: &'static str,
    /// Чей файл в канале — для этой сборки.
    build: &'static str,
    /// Вопрос, который система ещё не забрала.
    asking: bool,
    /// Который час, секунды Unix, и когда спросили в последний раз.
    now: i64,
    asked: Option<i64>,
    /// Ответа ещё ждём.
    is_waiting: bool,
    /// Сколько раз подряд сеть промолчала.
    silences: u32,
    /// Нажали «Обновить»: столько ещё ждём ответа.
    patience: Option<u32>,
    found: Option<Release>,
    /// Что открыть в браузере.
    link: Option<String>,
    /// Умеет ли эта программа скачать новую и поставить её или отдать установщику. Нет — качает браузер.
    installs: bool,
    /// Игрок выбрал браузер, хотя можно и без него.
    by_browser: bool,
    load: Load,
    /// Пакет, который программа ещё не забрала качать.
    package: Option<Package>,
    restarting: bool,
    /// Наши миры на сервере Rust из ответа, который игра ещё не разобрала.
    worlds: Option<Vec<Variant>>,
}

impl Updates {
    pub fn new(release: &str) -> Self {
        let version = LAUNCH_VERSION.get().map_or(release, String::as_str);
        Self::of(version, std::env::consts::OS)
    }

    pub fn of(version: &str, system: &'static str) -> Self {
        Self {
            current: version.trim().into(),
            system,
            build: system,
            asking: is_version(version),
            ..Self::default()
        }
    }

    /// Номер этой версии. `None` — сборка без номера.
    pub fn current(&self) -> Option<&str> {
        is_version(&self.current).then_some(&self.current)
    }

    pub fn system(&self) -> &'static str {
        self.system
    }

    /// Эта сборка встала на место версии на Godot.
    pub fn replace_godot(&mut self) {
        self.build = INSTEAD_OF_GODOT;
    }

    /// Вышедшая версия, если она новее этой.
    pub fn found(&self) -> Option<&Release> {
        self.found.as_ref()
    }

    /// Нажали «Обновить», и ответа ещё нет.
    pub fn is_busy(&self) -> bool {
        self.patience.is_some()
    }

    /// Открыто главное меню, а на часах столько секунд Unix. Прошлый ответ устарел — спрашиваем снова: при запуске сети
    /// могло не быть, а телефон держит игру открытой неделями.
    pub fn remind(&mut self, now: i64) {
        self.now = now;
        // Пока новая версия качается или уже лежит рядом, другую не ищем.
        let is_free = matches!(self.load, Load::Idle | Load::Failed) && !self.is_busy();
        let wait = match self.silences {
            count if count > 0 && !self.is_waiting => (RETRY << (count - 1).min(8)).min(AGAIN),
            _ => AGAIN,
        };
        // Часы могли и перевести назад.
        let is_stale = |asked: i64| !(0..wait).contains(&(now - asked));
        self.asking |= is_free && self.asked.is_some_and(is_stale);
    }

    /// Адрес, по которому пора спросить. Ответ — в [`Updates::answered`].
    pub fn asks(&mut self) -> Option<&'static str> {
        if !std::mem::take(&mut self.asking) {
            return None;
        }
        (self.asked, self.is_waiting) = (Some(self.now), true);
        Some(LAUNCH_CHANNEL.get().map_or(CHANNEL, String::as_str))
    }

    /// Пришёл ответ, `None` — сети нет. `true` — «Обновить» его и ждало: пора открывать.
    pub fn answered(&mut self, body: Option<&[u8]>) -> bool {
        let text = body.and_then(|body| std::str::from_utf8(body).ok());
        let file = text.and_then(open);
        self.is_waiting = false;
        self.silences = if file.is_some() { 0 } else { self.silences + 1 };
        let release = file.as_ref().and_then(|file| read(file, self.build));
        // Свежее той, о которой уже знаем.
        let known = self.found.as_ref().map_or(&self.current, |f| &f.version);
        if let Some(release) = release.filter(|release| is_newer(known, &release.version)) {
            self.found = Some(release);
        }
        self.worlds = file.map(|file| file.list("worlds").to_vec());
        // Забытый в пути ответ на вопрос при запуске ничего не открывает.
        !self.asking && self.patience.take().is_some()
    }

    /// Нажали «Обновить»: меню могло простоять открытым долго, поэтому сначала спрашиваем ещё раз.
    pub fn press(&mut self) {
        if self.found.is_some() && !self.is_busy() {
            (self.asking, self.patience) = (true, Some(PATIENCE));
        }
    }

    /// Прошло столько миллисекунд. `true` — ждать ответа хватит, открываем ту версию, о которой знаем.
    pub fn advance(&mut self, ms: u32) -> bool {
        let Some(left) = self.patience else {
            return false;
        };
        self.patience = left.checked_sub(ms).filter(|&left| left > 0);
        self.patience.is_none()
    }

    /// Забрать найденную версию: самим, если умеем, иначе отдать ссылку браузеру.
    pub fn launch(&mut self) {
        let Some(found) = &self.found else { return };
        let own = self.installs && !self.by_browser;
        match found.package.as_ref().filter(|_| own) {
            Some(package) => {
                self.load = Load::Going(0, package.size);
                self.package = Some(package.clone());
            }
            None => self.link = Some(found.link().into()),
        }
    }

    /// «Через браузер»: до конца разговора о версии качает он.
    pub fn browse(&mut self) {
        self.by_browser = true;
        self.launch();
    }

    /// Качает ли эту версию браузер.
    pub fn is_by_browser(&self) -> bool {
        self.by_browser
            || !self.installs
            || self.found().is_none_or(|found| found.package.is_none())
    }

    /// Игрок ушёл со страницы или из меню: «Обновить» он нажмёт ещё раз, когда вернётся. Своя загрузка идёт дальше.
    pub fn cancel(&mut self) {
        (self.patience, self.link, self.by_browser) = (None, None, false);
    }

    /// Программа умеет скачать и поставить новую.
    pub fn installs(&mut self) {
        self.installs = true;
    }

    pub fn load(&self) -> Load {
        self.load
    }

    /// Пакет, который пора качать. О том, как идёт, — в [`Updates::arrived`] и [`Updates::loaded`].
    pub fn asks_package(&mut self) -> Option<Package> {
        self.package.take()
    }

    /// Пришло уже столько байт.
    pub fn arrived(&mut self, bytes: usize) {
        if let Load::Going(got, size) = &mut self.load {
            *got = bytes.min(*size);
        }
    }

    /// Новая программа скачана и проверена — или не вышло: не скачалась, не легла рядом, не открылся установщик.
    pub fn loaded(&mut self, done: bool) {
        if self.load != Load::Idle {
            self.load = if done { Load::Ready } else { Load::Failed };
        }
    }

    /// Нажали «Перезапустить», а на телефоне — «Установить».
    pub fn restart(&mut self) {
        self.restarting = self.load == Load::Ready;
    }

    pub fn asks_restart(&mut self) -> bool {
        std::mem::take(&mut self.restarting)
    }

    /// Наши миры, о которых рассказал ответ. `None` — ответа с тех пор не было.
    pub fn take_worlds(&mut self) -> Option<Vec<Variant>> {
        self.worlds.take()
    }

    /// Адрес, который пора открыть в браузере.
    pub fn asks_link(&mut self) -> Option<String> {
        self.link.take()
    }
}

/// Файл канала для проверок: такой же кладёт выпуск.
#[cfg(test)]
pub(crate) fn channel(version: &str) -> String {
    let releases = "https://github.com/grikirster-stack/glitch-core/releases";
    let (size, sum) = (package::tests::ARCHIVE.len(), package::tests::SUM);
    let file = |end: &str| {
        let name = format!("mur-glitch-v{version}-{end}");
        format!(
            r#"{{"url": "{releases}/download/v{version}/{name}", "size": {size}, "sha256": "{sum}"}}"#
        )
    };
    format!(
        r#"{{"format": "glitch-channel/1", "channel": "rust", "build": "v{version}",
        "page": "{releases}/tag/v{version}",
        "files": {{"windows": {}, "linux": {}, "android": {}, "android-game": {}}}}}"#,
        file("windows-update.zip"),
        file("linux.zip"),
        file("android-beside.apk"),
        file("android.apk"),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    const DOWNLOAD: &str =
        "https://github.com/grikirster-stack/glitch-core/releases/download/v0.94.1/";

    fn read(text: &str, build: &str) -> Option<Release> {
        super::read(&open(text)?, build)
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
    fn the_channel_names_a_file_for_each_build() {
        let text = channel("0.94.1");
        for (system, is_instead, end) in [
            ("windows", false, "windows-update.zip"),
            ("linux", false, "linux.zip"),
            ("android", false, "android-beside.apk"),
            ("android", true, "android.apk"),
        ] {
            let mut updates = Updates::of("0.94.0", system);
            if is_instead {
                updates.replace_godot();
            }
            updates.asks();
            updates.answered(Some(text.as_bytes()));
            assert_eq!(updates.system(), system);
            let release = updates.found().unwrap();
            assert_eq!(release.version, "0.94.1");
            assert!(release.has_file());
            let link = format!("{DOWNLOAD}mur-glitch-v0.94.1-{end}");
            assert_eq!(release.link(), link);
            assert_eq!(release.package.as_ref().unwrap().url, link);
        }
        // Файла для этой системы в выпуске нет — ведём на его страницу.
        let release = read(&text, "macos").unwrap();
        assert!(!release.has_file() && release.link().ends_with("/releases/tag/v0.94.1"));
    }

    #[test]
    fn a_wrong_or_foreign_answer_is_not_an_update() {
        let good = channel("0.94.1");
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
        let alien = good.replace(DOWNLOAD, "https://evil.example/");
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
            assert!(!is_github(address), "{address}");
        }
    }

    #[test]
    fn the_same_answer_names_our_worlds() {
        let mut updates = Updates::of("0.94.1", "windows");
        assert!(updates.take_worlds().is_none());
        let bare = channel("0.94.1");
        let listed = bare.replacen(
            '{',
            r#"{"worlds": [{"id": "murgrad", "addr": "a.b:1"}, 7], "#,
            1,
        );
        for (text, count) in [(&listed, Some(2)), (&bare, Some(0)), (&"{}".into(), None)] {
            updates.answered(Some(text.as_bytes()));
            let worlds = updates.take_worlds();
            assert_eq!(worlds.map(|worlds| worlds.len()), count, "{text}");
        }
        // Сети нет — о мирах ничего нового, и знакомые остаются.
        updates.answered(None);
        assert!(updates.take_worlds().is_none() && updates.found().is_none());
    }

    #[test]
    fn a_released_game_asks_once_and_offers_only_a_newer_version() {
        let mut updates = Updates::of("0.94.0", "windows");
        assert_eq!(updates.asks(), Some(CHANNEL));
        assert_eq!(updates.asks(), None);
        for same in ["0.94.0", "0.93.9"] {
            assert!(!updates.answered(Some(channel(same).as_bytes())));
            assert_eq!(updates.found(), None);
        }
        assert!(!updates.answered(None) && updates.found().is_none());
        // Нажимать ещё нечего.
        updates.press();
        assert!(!updates.is_busy() && updates.asks().is_none());
        assert!(!updates.answered(Some(channel("0.94.1").as_bytes())));
        assert_eq!(updates.found().unwrap().version, "0.94.1");
        assert_eq!(updates.asks_link(), None, "без нажатия ничего не открываем");
    }

    /// Меню открыто долго: спрашиваем снова — через час, а когда сети не было, то скорее, но каждый раз реже.
    #[test]
    fn an_open_menu_asks_again_and_a_silent_net_is_asked_less_and_less() {
        let mut updates = Updates::of("0.94.0", "android");
        let mut now = 1_000_000;
        // Сколько секунд пройдёт до следующего вопроса.
        let mut quiet = |updates: &mut Updates| {
            let from = now;
            loop {
                updates.remind(now);
                if updates.asks().is_some() {
                    return now - from;
                }
                now += 1;
            }
        };
        assert_eq!(quiet(&mut updates), 0, "при запуске");
        for wait in [20, 40, 80, 160, 320, 640, 1280, 2560, 3600, 3600] {
            updates.answered(None);
            assert_eq!(quiet(&mut updates), wait);
        }
        updates.answered(Some(channel("0.94.0").as_bytes()));
        assert_eq!(quiet(&mut updates), 3600);
        // Ответ потерялся по дороге — это не повод спрашивать чаще.
        assert_eq!(quiet(&mut updates), 3600);
        updates.answered(None);
        assert_eq!(quiet(&mut updates), 20);
        updates.answered(Some(channel("0.94.1").as_bytes()));
        assert_eq!(updates.found().unwrap().version, "0.94.1");

        // Часы перевели назад: спрашиваем сразу, но один раз.
        updates.remind(500);
        assert!(updates.asks().is_some());
        updates.answered(Some(channel("0.94.1").as_bytes()));
        updates.remind(501);
        assert!(updates.asks().is_none());
        // Пока новая версия качается и ждёт перезапуска, другую не ищем.
        updates.installs();
        updates.launch();
        updates.remind(9_000);
        assert!(updates.asks().is_none());
        updates.loaded(true);
        updates.remind(90_000);
        assert!(updates.asks().is_none());
        updates.loaded(false);
        updates.remind(90_000);
        assert!(updates.asks().is_some());
    }

    #[test]
    fn a_game_without_a_number_never_goes_to_the_net() {
        for version in ["", "№449", "dev"] {
            let mut updates = Updates::of(version, "windows");
            assert_eq!(updates.current(), None);
            updates.remind(1_000_000);
            assert_eq!(updates.asks(), None);
            assert!(!updates.answered(Some(channel("9.9.9").as_bytes())));
            assert_eq!(updates.found(), None);
        }
    }

    #[test]
    fn before_a_download_the_game_looks_for_an_even_newer_version() {
        let ready = || {
            let mut updates = Updates::of("0.94.0", "android");
            updates.asks();
            updates.answered(Some(channel("0.94.1").as_bytes()));
            updates.press();
            assert!(updates.is_busy());
            updates
        };
        // Вышла ещё свежее — открываем её.
        let mut updates = ready();
        assert_eq!(updates.asks(), Some(CHANNEL));
        assert!(updates.answered(Some(channel("0.94.2").as_bytes())));
        updates.launch();
        let link = updates.asks_link().unwrap();
        assert!(link.ends_with("mur-glitch-v0.94.2-android-beside.apk"));
        assert!(updates.asks_link().is_none() && !updates.is_busy());
        // Ответ старее, сети нет или молчит — остаётся та, о которой знаем.
        for answer in [Some(channel("0.93.9")), None] {
            let mut updates = ready();
            updates.asks();
            assert!(updates.answered(answer.as_ref().map(|text| text.as_bytes())));
            assert_eq!(updates.found().unwrap().version, "0.94.1");
        }
        let mut updates = ready();
        updates.asks();
        assert!(!updates.advance(PATIENCE - 1));
        assert!(updates.advance(1), "ждать хватит");
        assert!(!updates.advance(1), "и второй раз не открываем");
        // Опоздавший ответ узнаём, но сам он ничего не открывает.
        assert!(!updates.answered(Some(channel("0.95.0").as_bytes())));
        assert_eq!(updates.found().unwrap().version, "0.95.0");
        // Ушёл из меню — ссылка не выскочит посреди игры.
        updates.press();
        updates.launch();
        updates.cancel();
        assert!(updates.asks_link().is_none() && !updates.advance(PATIENCE));
    }

    /// Там, где игра умеет встать на место старой, она качает пакет сама, а браузер остаётся запасным путём.
    #[test]
    fn a_game_that_can_install_downloads_the_package_itself() {
        let ready = || {
            let mut updates = Updates::of("0.94.0", "windows");
            updates.installs();
            updates.asks();
            updates.answered(Some(channel("0.94.1").as_bytes()));
            updates.press();
            updates.asks();
            assert!(updates.answered(None));
            updates.launch();
            updates
        };
        let mut updates = ready();
        let package = updates.asks_package().unwrap();
        assert!(package.url.ends_with("v0.94.1-windows-update.zip"));
        assert!(updates.asks_package().is_none() && updates.asks_link().is_none());
        assert_eq!(updates.load(), Load::Going(0, package.size));
        updates.arrived(100);
        assert_eq!(updates.load(), Load::Going(100, package.size));
        // Со страницы ушли — загрузка идёт дальше. Перезапускать ещё нечего.
        updates.cancel();
        updates.restart();
        assert!(!updates.asks_restart());
        updates.arrived(package.size + 5);
        assert_eq!(updates.load(), Load::Going(package.size, package.size));
        assert!(package.open(package::tests::ARCHIVE).is_some());
        updates.loaded(true);
        assert_eq!(updates.load(), Load::Ready);
        updates.restart();
        assert!(updates.asks_restart() && !updates.asks_restart());

        // Не вышло — можно ещё раз или через браузер. Из браузера уже не возвращаемся, пока не закрыли страницу.
        let mut updates = ready();
        updates.asks_package();
        updates.loaded(false);
        assert_eq!(updates.load(), Load::Failed);
        updates.browse();
        assert!(updates.is_by_browser() && updates.asks_package().is_none());
        assert!(updates.asks_link().unwrap().ends_with(".zip"));
        updates.launch();
        assert!(updates.asks_link().is_some());
        updates.cancel();
        updates.launch();
        assert!(!updates.is_by_browser() && updates.asks_package().is_some());

        // Без размера или суммы пакету веры нет: его качает браузер.
        let mut updates = Updates::of("0.94.0", "windows");
        updates.installs();
        let bare = channel("0.94.1").replace("sha256", "sum");
        updates.answered(Some(bare.as_bytes()));
        updates.launch();
        assert!(updates.asks_package().is_none() && updates.asks_link().is_some());
        assert!(updates.is_by_browser());
    }
}
