//! Как подняли сервер. Флаги те же, что у сервера на Godot (docs/server.md), поэтому служба меняет только программу.

use mur_glitch_core::{chat::Mode, terrain::Biome, world::FairRule};
use mur_glitch_net::SERVER;
use std::{
    net::Ipv4Addr,
    path::{Path, PathBuf},
};

/// Сколько котиков пустит сервер, если не сказать.
const ROOM: usize = 4;
const TITLE: &str = "Мур-Глитч";

pub const HELP: &str = "\
Сервер «Мур-Глитч»: мир, в который котики приходят играть.

  mur-server --name=Мурград --max=8

  --server=ПОРТ        на каком порту ждать игроков, UDP (24642)
  --name=ИМЯ           как зовут мир. По имени сервер находит и его файл
  --max=N              сколько котиков помещается, до 31 (4)
  --seed=N             число, по которому построят новый мир (случайное)
  --biome=КРАЙ         край нового мира: meadow, snow, mushroom, city, mountains, hell, forest, bones
  --new-world          начать заново: прежний файл останется рядом с хвостом .bak
  --load=ФАЙЛ          взять мир из этого файла, если своего у сервера ещё нет. Подойдёт и сохранение игры на Godot
  --folder=ПАПКА       где лежат миры
  --chat=text          чем говорят: text — фразы и свой текст с фильтром, phrases — только фразы, off — ничем
  --fair, --no-fair    есть ли в новом мире ярмарка с соседями
  --rentals=N          сколько прокатов курорта можно поставить (1)
  --rent-time=МИН      на сколько минут выдают лыжи (10)
  --server-stats=СЕК   как часто писать строку здоровья, 0 — не писать (60)
  --mp-bind=АДРЕС      слушать только этот адрес

Остановить с сохранением: Ctrl+C, systemctl stop или свежий файл server_stop в папке миров.";

#[derive(Clone, Debug, PartialEq)]
pub struct Flags {
    pub port: u16,
    pub bind: Ipv4Addr,
    pub title: String,
    pub room: usize,
    pub seed: Option<i64>,
    pub biome: Biome,
    pub is_new: bool,
    pub load: Option<PathBuf>,
    pub folder: PathBuf,
    pub chat: Mode,
    pub fair: Option<FairRule>,
    pub rentals: i32,
    pub rent_minutes: i32,
    /// Раз в столько секунд — строка здоровья. Ноль — никогда.
    pub report: u32,
    /// Флаги, которых сервер не понял: сказать о них, но мир поднять.
    pub strange: Vec<String>,
}

impl Flags {
    /// `Err` — поднимать нельзя, и почему. `home` — папка миров, если её не назвали.
    pub fn read(args: impl Iterator<Item = String>, home: &Path) -> Result<Self, String> {
        let mut flags = Self {
            port: SERVER,
            bind: Ipv4Addr::UNSPECIFIED,
            title: TITLE.into(),
            room: ROOM,
            seed: None,
            biome: Biome::Meadow,
            is_new: false,
            load: None,
            folder: home.into(),
            chat: Mode::Text,
            fair: None,
            rentals: 1,
            rent_minutes: 10,
            report: 60,
            strange: Vec::new(),
        };
        for arg in args {
            let (key, value) = arg.split_once('=').unwrap_or((&arg, ""));
            let value = value.trim();
            let wrong = || format!("{key}: не понимаю «{value}»");
            match key {
                "--server" if value.is_empty() => {}
                "--server" => flags.port = value.parse().map_err(|_| wrong())?,
                "--name" if !value.is_empty() => flags.title = value.into(),
                "--max" => flags.room = value.parse::<usize>().map_err(|_| wrong())?.max(1),
                "--seed" => flags.seed = Some(value.parse().map_err(|_| wrong())?),
                "--biome" => {
                    let mut lands = Biome::ALL.into_iter();
                    flags.biome = lands.find(|land| land.id() == value).ok_or_else(wrong)?;
                }
                "--new-world" => flags.is_new = true,
                "--load" => flags.load = Some(value.into()),
                "--folder" => flags.folder = value.into(),
                "--chat" => {
                    flags.chat = match value {
                        "text" => Mode::Text,
                        "phrases" => Mode::Phrases,
                        "off" => Mode::Off,
                        _ => return Err(wrong()),
                    }
                }
                "--fair" => flags.fair = Some(FairRule::Fair),
                "--no-fair" => flags.fair = Some(FairRule::Off),
                "--rentals" => flags.rentals = value.parse().map_err(|_| wrong())?,
                "--rent-time" => flags.rent_minutes = value.parse().map_err(|_| wrong())?,
                "--server-stats" => flags.report = value.parse().map_err(|_| wrong())?,
                "--mp-bind" if value == "*" => flags.bind = Ipv4Addr::UNSPECIFIED,
                "--mp-bind" => flags.bind = value.parse().map_err(|_| wrong())?,
                // Мир другого вида этими правилами не построить, и вместо него поднялся бы обычный.
                "--world" => return Err("файлы миров этот сервер ещё не читает: --world".into()),
                "--universe" => return Err("вселенную этот сервер не поднимает: --universe".into()),
                // Окна у него нет, а порт на роутере открывают руками.
                "--" | "--headless" | "--no-upnp" => {}
                _ => flags.strange.push(arg),
            }
        }
        Ok(flags)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn read(line: &str) -> Result<Flags, String> {
        let args = line.split_whitespace().map(String::from);
        Flags::read(args, Path::new("миры"))
    }

    #[test]
    fn the_command_of_the_old_server_works_as_it_is() {
        let flags = read(
            "--headless -- --server=24652 --mp-bind=127.0.0.1 --no-upnp --name=Космосклон --max=40 \
             --seed=31337 --chat=phrases --rentals=3 --rent-time=20 --server-stats=0 --diary=on",
        );
        let flags = flags.unwrap();
        assert_eq!((flags.port, flags.bind), (24652, Ipv4Addr::LOCALHOST));
        assert_eq!((&*flags.title, flags.room), ("Космосклон", 40));
        assert_eq!((flags.seed, flags.chat), (Some(31337), Mode::Phrases));
        assert_eq!(
            (flags.rentals, flags.rent_minutes, flags.report),
            (3, 20, 0)
        );
        assert_eq!(flags.strange, ["--diary=on"]);
        assert_eq!(flags.folder, Path::new("миры"));
        assert_eq!(read("--server").unwrap().port, SERVER);
    }

    #[test]
    fn a_wrong_flag_says_what_is_wrong() {
        assert_eq!(
            read("--max=много").unwrap_err(),
            "--max: не понимаю «много»"
        );
        assert_eq!(
            read("--biome=луна").unwrap_err(),
            "--biome: не понимаю «луна»"
        );
        assert!(read("--world=worlds/star.json").is_err());
        assert_eq!(read("--biome=snow").unwrap().biome, Biome::Snow);
    }
}
