//! Сеть и браузер для кнопки «Обновить». Своего шифрования в игре нет, а системных библиотек она не ждёт, поэтому на сайт
//! ходит `curl` или `wget`: хоть один из них стоит на любом Linux. Нет обоих — новую версию скачает браузер.
use std::{
    io::Read,
    process::{Command, Stdio},
};

/// Столько секунд ждём короткий ответ и весь пакет. Сеть бывает и медленной, лишь бы шла.
const PATIENCE: u32 = 20;
const LONG_PATIENCE: u32 = 1800;
/// Файл канала занимает меньше килобайта. Длиннее — это не он.
pub const LONGEST: usize = 1 << 16;
/// Игра называет себя, как и версия на Godot. Больше в запросе ничего нет (docs/privacy.md).
pub const AGENT: &str = "glitch-core-update-check";

/// Как попросить страницу у каждой из программ. С https на http они не уходят и своих настроек игрока не читают.
fn commands(address: &str, patience: u32) -> [Command; 2] {
    let is_secure = address.starts_with("https://");
    let mut curl = Command::new("curl");
    curl.args(["-q", "-fsSL", "--connect-timeout", "8"]);
    curl.args(["--max-time", &patience.to_string(), "-A", AGENT]);
    if is_secure {
        curl.args(["--proto", "=https", "--proto-redir", "=https"]);
    }
    let mut wget = Command::new("wget");
    wget.args([
        "--no-config",
        "-q",
        "-O",
        "-",
        "--tries=1",
        "--timeout=30",
        "-U",
        AGENT,
    ]);
    if is_secure {
        wget.arg("--https-only");
    }
    [curl, wget].map(|mut command| {
        command.args(["--", address]);
        command
    })
}

/// Файл канала. `None` — сети нет или ответ не тот.
pub fn get(address: &str) -> Option<Vec<u8>> {
    load(address, LONGEST, PATIENCE, |_| {})
}

/// Пакет целиком. `arrived` узнаёт, сколько байт уже пришло.
pub fn download(address: &str, size: usize, arrived: impl FnMut(usize)) -> Option<Vec<u8>> {
    load(address, size, LONG_PATIENCE, arrived)
}

/// Страница целиком. `None` — сети нет, ответ не «200» или он длиннее `most`.
fn load(
    address: &str,
    most: usize,
    patience: u32,
    mut arrived: impl FnMut(usize),
) -> Option<Vec<u8>> {
    if !address.starts_with("https://") && !address.starts_with("http://") {
        return None;
    }
    let mut started = commands(address, patience)
        .into_iter()
        .filter_map(|mut command| {
            let command = command.stdin(Stdio::null()).stderr(Stdio::null());
            command.stdout(Stdio::piped()).spawn().ok()
        });
    let mut visit = started.next()?;
    let mut page = visit.stdout.take()?;
    let mut body = Vec::new();
    let mut part = vec![0; 1 << 16];
    let is_whole = loop {
        match page.read(&mut part) {
            Ok(0) => break true,
            Ok(read) => body.extend_from_slice(&part[..read]),
            Err(_) => break false,
        }
        if body.len() > most {
            break false;
        }
        arrived(body.len());
    };
    if !is_whole {
        let _ = visit.kill();
    }
    let status = visit.wait().ok()?;
    (is_whole && status.success()).then_some(body)
}

/// Открыть ссылку в браузере игрока. `false` — не вышло.
pub fn open(address: &str) -> bool {
    super::launch(Command::new("xdg-open").arg(address))
}
