//! Как подняли сервер. Понятна часть флагов прежней службы; с незнакомыми условиями мир не поднимаем.

use crate::{links, moderation};
use mur_glitch_core::{
    catalog::balance::FARM_LAPSE_DAYS,
    chat::Mode,
    terrain::Biome,
    world::{FairRule, FARM_TERM},
};
use mur_glitch_net::{SERVER, SERVER_SEATS};
use std::{
    net::Ipv4Addr,
    path::{Path, PathBuf},
};

/// Сколько котиков пустит сервер, если не сказать.
const ROOM: usize = 8;
/// Сколько секунд реплика ждёт цензора и сколько ждать можно.
const HOLD: f64 = 3.0;
const LONGEST_HOLD: f64 = 8.0;
const TITLE: &str = "Мур-Глитч";
/// Номер этой версии. У сборки из PR и у домашней его нет.
const RELEASE: &str = env!("MUR_RELEASE");

/// Какой это сервер. Собрали сами — номера у него нет.
pub fn version() -> &'static str {
    if RELEASE.is_empty() {
        "без номера"
    } else {
        RELEASE
    }
}

pub const HELP: &str = "\
Сервер «Мур-Глитч»: мир, в который котики приходят играть. Без флагов — новая игра для всех, кто дома: Мурград, а
вокруг него остальные края, куда возит котолёт.

  mur-server --name=Мурград --max=8

  --server=ПОРТ        на каком порту ждать игроков, UDP (24642)
  --name=ИМЯ           как зовут мир. По имени сервер находит и его файл
  --max=N              сколько котиков помещается, от 1 до 40 (8)
  --seed=N             число, по которому построят новый мир (случайное)
  --biome=КРАЙ         край нового мира: meadow, snow, mushroom, city, mountains, hell, forest, bones
  --world=МИР          мир по своему файлу: murgrad, kosmosklon, rubber_forest, clockwork_yard, keeper_glade,
                       star_garden или путь к файлу. Мир уже живёт — он возьмёт из файла соседа, постройки и правила
  --new-world          начать заново: прежний файл останется рядом с хвостом .bak
  --load=ФАЙЛ          взять мир из этого файла, если своего у сервера ещё нет. Подойдёт и сохранение игры на Godot
  --folder=ПАПКА       где лежат миры
  --universe=off       держать один край. Иначе сервер держит их все: котолёт увозит тех, кто в кабине, вместе с
                       рюкзаком, а чат, история и чертежи на все края одни. С --link-id вместе не бывает
  --links=ПАПКА        общая папка нескольких серверов: модератор, жалобы и запреты входа у них одни (своя папка миров),
                       а котолёт летает из мира в мир. С --universe каждый держит свои края, и друг к другу не летают
  --link-id=ИМЯ        как зовут этот мир в общей папке: латиница, цифры и «_» (по названию мира)
  --link-addr=АДРЕСА   где этот мир в интернете: узел:порт, несколько — через «|». По ним сюда прилетают от соседей
  --chat=text          чем говорят: text — фразы и свой текст с фильтром, phrases — только фразы, off — ничем
  --fair, --no-fair    есть ли в новом мире ярмарка с соседями
  --rentals=N          сколько прокатов курорта можно поставить (1)
  --rent-time=МИН      на сколько минут выдают лыжи (10)
  --farm-lapse=ДНЕЙ    сколько дней хозяйство ждёт хозяина, прежде чем станет общим: 0 — всегда, до 3650 (100)
  --server-stats=СЕК   как часто писать строку здоровья: 0 — не писать, до 3600 (60)
  --patterns=off       рисунков из Ателье на котиках нет ни у кого (on)
  --diary=off          не вести дневник: чем каждый котик занимался в мире — строкой в diary/sessions.jsonl (on)
  --mp-bind=АДРЕС      на каком адресе ждать: 127.0.0.1 — только с этого компьютера (на всех)
  --internet           пускать и тех, кто пришёл из интернета, а не только из своей сети. Придут незнакомые, поэтому
                       говорить будут готовыми фразами. С --chat=text нужен модератор
  --moderator=РЕЖИМ    act — по решению службы напомнить, сказать «так не надо» или замурлыкать, advise — только
                       в журнал, off — окна разговора нет (act). Служба: tools/server/moderator.py --links ПАПКА
  --moderator-hold=СЕК сколько свой текст ждёт цензора, прежде чем прозвучать, от 0 до 8 (3)
  --update=off         не ставить себе новую версию. Иначе сервер ставит её сам, пока в мире никого (on)

Проверить свой файл мира, не поднимая сервера: mur-server --pack-check=мой.json --pack-preview=карта.png --seed=31337.
Он скажет об ошибках и расскажет, какой мир вышел. Всё, что можно написать в файле: mur-server --pack-reference.
Проверить, пускает ли мир гостей: mur-server --visit=127.0.0.1:24642. Котик «Проба» зайдёт на двенадцать секунд.
Закрыть игроку вход: его метку из записей жалоб — в moderation/bans.json в папке миров (constellation.py ban).
Остановить с сохранением: Ctrl+C, systemctl stop или свежий файл server_stop в папке миров.";

#[derive(Clone, Debug, PartialEq)]
pub struct Flags {
    pub port: u16,
    pub bind: Ipv4Addr,
    /// Впускать ли из интернета.
    pub internet: bool,
    pub title: String,
    pub room: usize,
    pub seed: Option<i64>,
    /// Край нового мира. `None` — не сказали.
    pub biome: Option<Biome>,
    /// Имя нашего мира или путь к файлу мира.
    pub world: Option<String>,
    pub is_new: bool,
    pub load: Option<PathBuf>,
    pub folder: PathBuf,
    /// Держать все края сразу, а не один. Так живёт любой сервер, у которого нет соседей.
    pub is_universe: bool,
    /// Папка, общая с соседними серверами, и имя этого мира в ней.
    pub links: Option<PathBuf>,
    pub link_id: Option<String>,
    /// Внешние адреса этого мира, «узел:порт».
    pub link_hosts: Vec<String>,
    pub chat: Mode,
    pub fair: Option<FairRule>,
    pub rentals: i32,
    pub rent_minutes: i32,
    /// Через сколько дней без хозяина его хозяйство становится общим. Ноль — никогда.
    pub farm_lapse: i64,
    /// Раз в столько секунд — строка здоровья. Ноль — никогда.
    pub report: u32,
    /// Видно ли в мире, что котики вышили в Ателье.
    pub drawings: bool,
    /// Записывать ли, что котики делали в мире.
    pub diary: bool,
    /// Что делать с решениями службы-модератора.
    pub moderator: moderation::Mode,
    /// Столько секунд реплика ждёт ответа цензора.
    pub hold: f64,
    /// Ставить ли себе новую версию.
    pub renews: bool,
    /// Как зовут эту версию и где спрашивать о новой, если не там, где игра.
    pub version: String,
    pub channel: Option<String>,
}

impl Flags {
    /// `Err` — поднимать нельзя, и почему. `home` — папка миров, если её не назвали.
    pub fn read(args: impl Iterator<Item = String>, home: &Path) -> Result<Self, String> {
        let mut flags = Self {
            port: SERVER,
            bind: Ipv4Addr::UNSPECIFIED,
            internet: false,
            title: TITLE.into(),
            room: ROOM,
            seed: None,
            biome: None,
            world: None,
            is_new: false,
            load: None,
            folder: home.into(),
            is_universe: true,
            links: None,
            link_id: None,
            link_hosts: Vec::new(),
            chat: Mode::Text,
            fair: None,
            rentals: 1,
            rent_minutes: 10,
            farm_lapse: FARM_LAPSE_DAYS.into(),
            report: 60,
            drawings: true,
            diary: true,
            moderator: moderation::Mode::Act,
            hold: HOLD,
            renews: true,
            version: RELEASE.into(),
            channel: None,
        };
        let (mut chat, mut universe) = (None, None);
        for arg in args {
            let (key, value) = arg.split_once('=').unwrap_or((&arg, ""));
            let value = value.trim();
            let wrong = || format!("{key}: не понимаю «{value}»");
            match key {
                "--server" if value.is_empty() => {}
                "--server" => flags.port = value.parse().map_err(|_| wrong())?,
                "--name"
                    if !value.is_empty()
                        && value.chars().count() <= 64
                        && !value.chars().any(char::is_control) =>
                {
                    flags.title = value.into()
                }
                "--max" => {
                    flags.room = value
                        .parse::<usize>()
                        .ok()
                        .filter(|n| (1..=SERVER_SEATS).contains(n))
                        .ok_or_else(wrong)?
                }
                "--seed" => flags.seed = Some(value.parse().map_err(|_| wrong())?),
                "--biome" => {
                    let mut lands = Biome::ALL.into_iter();
                    let land = lands.find(|land| land.id() == value);
                    flags.biome = Some(land.ok_or_else(wrong)?);
                }
                "--new-world" if !arg.contains('=') => flags.is_new = true,
                "--load" if !value.is_empty() => flags.load = Some(value.into()),
                "--folder" if !value.is_empty() => flags.folder = value.into(),
                "--links" if !value.is_empty() => flags.links = Some(value.into()),
                "--link-id" if is_link(value) => flags.link_id = Some(value.into()),
                "--link-addr" => flags.link_hosts = links::hosts(value).ok_or_else(wrong)?,
                "--chat" => {
                    chat = Some(match value {
                        "text" => Mode::Text,
                        "phrases" => Mode::Phrases,
                        "off" => Mode::Off,
                        _ => return Err(wrong()),
                    })
                }
                "--fair" => flags.fair = Some(FairRule::Fair),
                "--no-fair" => flags.fair = Some(FairRule::Off),
                "--rentals" => flags.rentals = value.parse().map_err(|_| wrong())?,
                "--rent-time" => flags.rent_minutes = value.parse().map_err(|_| wrong())?,
                "--farm-lapse" => {
                    flags.farm_lapse = value
                        .parse()
                        .ok()
                        .filter(|days| FARM_TERM.contains(days))
                        .ok_or_else(wrong)?
                }
                "--server-stats" => {
                    flags.report = value
                        .parse::<u32>()
                        .ok()
                        .filter(|n| *n <= 3600)
                        .ok_or_else(wrong)?
                }
                "--patterns" => flags.drawings = switch(value).ok_or_else(wrong)?,
                "--diary" => flags.diary = switch(value).ok_or_else(wrong)?,
                "--moderator" => {
                    flags.moderator = moderation::Mode::read(value).ok_or_else(wrong)?
                }
                "--moderator-hold" => {
                    flags.hold = value
                        .parse::<f64>()
                        .ok()
                        .filter(|seconds| (0.0..=LONGEST_HOLD).contains(seconds))
                        .ok_or_else(wrong)?
                }
                "--update" => flags.renews = switch(value).ok_or_else(wrong)?,
                // Проверить обновление, не дожидаясь выпуска. Сам выпуск этих двух флагов не знает.
                "--version" if RELEASE.is_empty() => flags.version = value.into(),
                "--channel" if RELEASE.is_empty() => flags.channel = Some(value.into()),
                "--mp-bind" if value == "*" => flags.bind = Ipv4Addr::UNSPECIFIED,
                "--mp-bind" => flags.bind = value.parse().map_err(|_| wrong())?,
                "--internet" if !arg.contains('=') => flags.internet = true,
                "--world" if !value.is_empty() => flags.world = Some(value.into()),
                // У сервера на Godot здесь стоит её имя. Мир и там, и тут зовёт --name.
                "--universe" => universe = Some(value != "off"),
                // Окна у него нет, а порт на роутере открывают руками.
                "--" | "--headless" | "--no-upnp" => {}
                _ => return Err(format!("неподдерживаемый флаг или значение: {key}")),
            }
        }
        // С незнакомыми хватит готовых фраз (ADR-014). Скажут иначе — будет иначе.
        if flags.internet {
            flags.chat = Mode::Phrases;
        }
        flags.chat = chat.unwrap_or(flags.chat);
        if flags.world.is_some() && flags.biome.is_some() {
            return Err("край мира называет его файл: уберите --biome или --world".into());
        }
        if universe == Some(true) && flags.link_id.is_some() {
            return Err(
                "из вселенной к соседям не летают: уберите --universe или --link-id".into(),
            );
        }
        // Есть соседи — котолёт летает к ним.
        let is_alone = flags.links.is_none() && flags.link_id.is_none();
        flags.is_universe = universe.unwrap_or(is_alone);
        Ok(flags)
    }
}

fn switch(value: &str) -> Option<bool> {
    match value {
        "on" => Some(true),
        "off" => Some(false),
        _ => None,
    }
}

/// Имя мира в общей папке: по нему называют подпапку.
fn is_link(name: &str) -> bool {
    let is_plain = |letter: char| letter.is_ascii_alphanumeric() || letter == '_';
    (1..=32).contains(&name.len()) && name.chars().all(is_plain)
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
             --seed=31337 --chat=phrases --rentals=3 --rent-time=20 --server-stats=0",
        );
        let flags = flags.unwrap();
        assert_eq!((flags.port, flags.bind), (24652, Ipv4Addr::LOCALHOST));
        assert_eq!((&*flags.title, flags.room), ("Космосклон", 40));
        assert_eq!((flags.seed, flags.chat), (Some(31337), Mode::Phrases));
        assert_eq!(
            (flags.rentals, flags.rent_minutes, flags.report),
            (3, 20, 0)
        );
        // Открыли двойным щелчком — войдут все, кто дома, а незнакомых пускают, только если так сказать.
        let plain = read("").unwrap();
        assert_eq!((plain.bind, plain.room), (Ipv4Addr::UNSPECIFIED, 8));
        assert_eq!((plain.internet, plain.chat), (false, Mode::Text));
        let open = read("--internet").unwrap();
        assert_eq!((open.internet, open.chat), (true, Mode::Phrases));
        let own = read("--mp-bind=127.0.0.1 --chat=text --internet").unwrap();
        assert_eq!((own.bind, own.chat), (Ipv4Addr::LOCALHOST, Mode::Text));
        let lapse = ["", "--farm-lapse=30", "--farm-lapse=0"];
        let lapse = lapse.map(|line| read(line).unwrap().farm_lapse);
        assert_eq!(lapse, [100, 30, 0]);
        assert_eq!(read("").unwrap().moderator, moderation::Mode::Act);
        assert_eq!(
            read("--moderator=advise").unwrap().moderator,
            moderation::Mode::Advise
        );
        assert_eq!(
            read("--moderator=off").unwrap().moderator,
            moderation::Mode::Off
        );
        assert!(read("").unwrap().diary && read("--diary=on").unwrap().diary);
        assert!(!read("--diary=off").unwrap().diary);
        assert!(read("").unwrap().drawings && !read("--patterns=off").unwrap().drawings);
        assert!(read("").unwrap().renews && !read("--update=off").unwrap().renews);
        assert_eq!(read("").unwrap().hold, HOLD);
        assert_eq!(read("--moderator-hold=1.5").unwrap().hold, 1.5);
        for arg in [
            "--internet=no",
            "--diary=maybe",
            "--patterns=",
            "--update=завтра",
            "--moderator=cat",
            "--moderator-hold=9",
            "--moderator-hold=NaN",
            "--moderator-hold=долго",
            "--new-world=false",
            "--max=0",
            "--max=41",
            "--server-stats=3601",
            "--farm-lapse=месяц",
            "--farm-lapse=-1",
            "--farm-lapse=3651",
        ] {
            assert!(read(arg).is_err(), "{arg}");
        }
        assert_eq!(flags.folder, Path::new("миры"));
        assert_eq!(read("--server").unwrap().port, SERVER);
    }

    #[test]
    fn several_servers_share_a_folder_under_their_own_names() {
        let flags = read("--links=/srv/links --link-id=murgrad").unwrap();
        assert_eq!(flags.links.as_deref(), Some(Path::new("/srv/links")));
        assert_eq!(flags.link_id.as_deref(), Some("murgrad"));
        // Имя станет подпапкой.
        for name in ["", "..", "a/b", "мурград", &"a".repeat(33)] {
            assert!(read(&format!("--link-id={name}")).is_err(), "{name}");
        }
        assert!(read("--links=").is_err());
        let flags = read("--link-addr=a.example.org:51164|10.0.0.5:24642").unwrap();
        assert_eq!(flags.link_hosts, ["a.example.org:51164", "10.0.0.5:24642"]);
        assert!(read("--link-addr=example.org").is_err());
    }

    #[test]
    fn a_universe_does_not_fly_to_other_servers() {
        // Поднял взрослый сервер двойным щелчком — и котолёт летает, как в своей игре.
        assert!(read("").unwrap().is_universe);
        assert!(!read("--universe=off").unwrap().is_universe);
        // Есть соседи — он летает к ним.
        for line in ["--links=/srv/links", "--link-id=murgrad"] {
            assert!(!read(line).unwrap().is_universe, "{line}");
        }
        // У сервера на Godot во флаге стояло её имя, а общая папка с модератором бывает и у вселенной.
        let flags = read("--universe=Мурра --links=/srv/links").unwrap();
        assert!(flags.is_universe && flags.links.is_some());
        let why = "из вселенной к соседям не летают: уберите --universe или --link-id";
        assert_eq!(read("--universe --link-id=murra").unwrap_err(), why);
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
        assert_eq!(read("--biome=snow").unwrap().biome, Some(Biome::Snow));
        let world = "res://worlds/murgrad.json";
        let flags = read(&format!("--world={world}")).unwrap();
        assert_eq!(flags.world.as_deref(), Some(world));
        assert!(read("--world=").is_err());
        assert!(read("--world=murgrad --biome=snow").is_err());
    }
}
