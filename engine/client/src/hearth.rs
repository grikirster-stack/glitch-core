//! Открытая дверь: свой мир держит сервер, а сервер — эта же программа без окна, и друзья заходят в него, даже когда игра закрыта
//! (docs/home-server.md). Открывают и закрывают дверь на странице мира (atlas/hearth.rs). Файлами ведает [`Hearth`], программу
//! поднимает система, а дорога внутрь — та же, что к друзьям (title/lobby.rs).
use crate::{title, tr::Lang, worlds::Hearth, App};
use mur_glitch_core::world::save;
use mur_glitch_net::{Answer, Found, Place, Probe, Udp};
use std::{
    net::{Ipv4Addr, SocketAddr},
    path::{Path, PathBuf},
};

/// Букв в имени мира, когда его зовут по сети.
const LETTERS: usize = 48;
/// Столько миллисекунд ждём, пока сервер запишет мир и уйдёт.
const PATIENCE: u32 = 30_000;
/// Ушёл ли он и кто внутри, спрашиваем раз в столько.
const GLANCE: u32 = 250;
const LOOK: u32 = 2_000;

/// Какой сервер поднять: флаги программы и файл, куда ложится всё, что она скажет.
#[derive(Clone, Debug, PartialEq)]
pub struct Raise {
    pub flags: Vec<String>,
    pub journal: PathBuf,
    /// Для значка у часов: что это за программа, «Открыть игру» и «Закрыть дверь».
    pub words: [String; 3],
}

/// Чего ждём от сервера, который попросили уйти.
#[derive(Clone, Copy, Debug, PartialEq)]
enum Leaving {
    /// Дверь закрывают: мир вернётся в игру.
    Home,
    /// Он другой версии: на его место встанет новый.
    Heir,
}

/// Свой сервер, каким его знает игра.
#[derive(Default)]
pub(crate) struct Server {
    /// На каком порту он ждёт друзей. `None` — поднять его тут нельзя: это телефон.
    pub port: Option<u16>,
    /// Открытая дверь.
    hearth: Option<Hearth>,
    /// Просьбы к системе, которые она ещё не забрала: поднять сервер и открывать ли дверь вместе с компьютером.
    raise: Option<Raise>,
    at_boot: Option<bool>,
    leaving: Option<(Leaving, u32)>,
    /// Кого видно за дверью: спрашиваем из главного меню и пока открыта её страница. Внутри `None` — сервер молчит.
    probe: Option<Probe>,
    pub seen: Option<Option<Found>>,
    clock: u32,
    /// Котик сейчас играет за этой дверью.
    pub is_inside: bool,
}

impl Server {
    /// Умеет ли эта программа держать мир без окна.
    pub fn can_raise(&self) -> bool {
        self.port.is_some()
    }

    pub fn hearth(&self) -> Option<&Hearth> {
        self.hearth.as_ref()
    }

    /// Этот ли мир за открытой дверью.
    pub fn keeps(&self, world: &Path) -> bool {
        self.hearth().is_some_and(|hearth| hearth.world == world)
    }

    /// Дверь закрывают, но сервер ещё не ушёл.
    pub fn is_leaving(&self) -> bool {
        self.leaving.is_some()
    }

    fn at(&self) -> Option<SocketAddr> {
        Some((Ipv4Addr::LOCALHOST, self.port?).into())
    }

    /// Где лежит мир, пока его держит сервер: на странице он такой, каким его записали последний раз.
    pub fn latest<'a>(&'a self, world: &'a Path) -> PathBuf {
        let hearth = self.hearth().filter(|hearth| hearth.world == world);
        let kept = hearth.and_then(Hearth::kept);
        kept.unwrap_or_else(|| world.to_owned())
    }

    /// Спросить, кто сейчас внутри. Прошло столько миллисекунд.
    pub fn look(&mut self, ms: u32) {
        let Some(at) = self.at().filter(|_| self.hearth.is_some()) else {
            return;
        };
        self.clock = self.clock.saturating_sub(ms);
        if self.probe.is_none() && self.clock == 0 {
            let wire = Udp::anywhere().ok();
            self.probe = wire.map(|wire| Probe::new(Box::new(wire), Place::At(at)));
            self.clock = LOOK;
        }
        let Some(probe) = &mut self.probe else { return };
        probe.step();
        match probe.answer() {
            Answer::Waiting => return,
            Answer::Here(found) => {
                // Другой сервер на том же порту — не наш, а наш, значит, спит.
                let title = found.about.as_ref().map(|about| &about.title);
                let own = self.hearth.as_ref().map(|hearth| &hearth.title);
                let is_ours = title.is_none() || title == own;
                self.seen = Some(is_ours.then(|| found.clone()));
            }
            _ => self.seen = Some(None),
        }
        self.probe = None;
    }

    /// Сколько котиков сейчас за дверью.
    pub fn players(&self) -> usize {
        let seen = self.seen.iter().flatten();
        let about = seen.filter_map(|found| found.about.as_ref());
        about.map(|about| usize::from(about.players)).sum()
    }

    /// Страницу двери закрыли.
    pub fn look_away(&mut self) {
        (self.probe, self.seen, self.clock) = (None, None, 0);
    }
}

impl App {
    /// Программа умеет держать мир и без окна: `mur-glitch --server` ждёт друзей на этом порту.
    pub fn with_server(mut self, port: u16) -> Self {
        self.server.port = Some(port);
        self
    }

    /// Сервер, который игра просит поднять. Вышло ли, скажет [`App::server_raised`].
    pub fn asks_server(&mut self) -> Option<Raise> {
        self.server.raise.take()
    }

    /// Открывать ли дверь вместе с компьютером: система запустит эту же программу с ключом `--door`. Вышло ли, скажет
    /// [`App::at_boot_set`].
    pub fn asks_at_boot(&mut self) -> Option<bool> {
        self.server.at_boot.take()
    }

    /// Не вышло выключить — не беда: программа проснётся, увидит, что открывать нечего, и попросит об этом ещё раз.
    pub fn at_boot_set(&mut self, done: bool) {
        let hearth = self.server.hearth.as_mut();
        if let Some(hearth) = hearth.filter(|hearth| !done && hearth.is_at_boot) {
            let _ = hearth.set_at_boot(false);
            if self.door.is_some() {
                self.tell_hearth("Не вышло. Попробуй ещё раз");
            }
        }
    }

    /// Компьютер включили, и окна у игры нет: пусть попросит поднять сервер за открытой дверью. Открывать нечего — пусть её
    /// больше не будят.
    pub fn wake(&mut self) {
        self.find_worlds();
        if self.server.hearth().is_some_and(|hearth| hearth.is_at_boot) {
            self.raise_server();
        } else {
            self.server.at_boot = Some(false);
        }
    }

    pub fn server_raised(&mut self, done: bool) {
        if !done {
            self.tell_road("Сервер не поднялся. Попробуй ещё раз");
        }
    }

    /// Открыта ли дверь: другое окно игры могло и закрыть её. Закрыли значком у часов — мир возвращается сейчас.
    pub(crate) fn find_hearth(&mut self) {
        let own = self.server.port.map(|_| &self.worlds);
        let mut hearth = own.and_then(|own| Hearth::find(own));
        if let Some(over) = hearth.take_if(|hearth| hearth.is_closed() && !hearth.is_lit()) {
            let is_at_boot = over.is_at_boot;
            match over.put_out(&self.worlds) {
                Ok(()) if is_at_boot => self.server.at_boot = Some(false),
                Ok(()) => {}
                Err(_) => hearth = Hearth::find(&self.worlds),
            }
        }
        self.server.hearth = hearth;
    }

    /// Поднять сервер, если он не работает.
    fn raise_server(&mut self) {
        let Some((hearth, port)) = self.server.hearth.as_ref().zip(self.server.port) else {
            return;
        };
        if !hearth.is_lit() {
            hearth.reopen();
            let lang = Lang::from_code(&self.profile.language);
            let title = title::shown_title(&hearth.title, lang);
            let tip = lang.fill("Мур-Глитч: дверь в «{title}» открыта", &[("title", &title)]);
            self.server.raise = Some(Raise {
                flags: hearth.flags(port, self.profile.chat),
                journal: hearth.journal(),
                words: [&*tip, lang.text("Открыть игру"), lang.text("Закрыть дверь")]
                    .map(String::from),
            });
        }
    }

    /// Открыть дверь в этот мир и войти в неё первым: рюкзак и двор достаются тому, кто вошёл первым.
    pub(crate) fn light_hearth(&mut self, world: &Path, title: &str) -> Result<(), &'static str> {
        let lit = Hearth::light(&self.worlds, world, title);
        self.server.hearth = Some(lit.map_err(|_| "Дверь не открылась. Проверь, есть ли место")?);
        self.enter_hearth();
        Ok(())
    }

    /// Войти в мир за открытой дверью. Сервер мог и уснуть вместе с компьютером — тогда сперва поднимем его.
    pub(crate) fn enter_hearth(&mut self) {
        let title = self.server.hearth().map(|hearth| hearth.title.clone());
        let Some((at, title)) = self.server.at().zip(title) else {
            return;
        };
        self.raise_server();
        // Игру могли перенести в другую папку, а система помнит прежнюю.
        if self.server.hearth().is_some_and(|hearth| hearth.is_at_boot) {
            self.server.at_boot = Some(true);
        }
        self.change_screen();
        self.page = None;
        self.refusal = None;
        self.open_lobby(None);
        self.go_home(at, &title);
    }

    /// Сервер отстал от игры: пусть уступит место новому. Обновилась игра, и программа на диске уже новая.
    pub(crate) fn replace_server(&mut self) {
        let stopped = self.server.hearth().map(Hearth::stop);
        if stopped.is_some_and(|done| done.is_ok()) {
            self.server.leaving = Some((Leaving::Heir, 0));
        }
    }

    /// Открывать дверь вместе с компьютером или только когда войдёт хозяин.
    pub(crate) fn turn_at_boot(&mut self) -> Result<bool, &'static str> {
        let Some(hearth) = &mut self.server.hearth else {
            return Ok(false);
        };
        let on = !hearth.is_at_boot;
        let written = hearth.set_at_boot(on);
        written.map_err(|_| "Не вышло. Попробуй ещё раз")?;
        self.server.at_boot = Some(on);
        Ok(on)
    }

    /// Закрыть дверь. Сервер запишет мир и уйдёт, а мир вернётся в игру.
    pub(crate) fn put_out_hearth(&mut self) {
        let Some(hearth) = self.server.hearth() else {
            return;
        };
        if hearth.is_lit() && hearth.stop().is_err() {
            return self.tell_hearth("Не вышло. Попробуй ещё раз");
        }
        self.server.leaving = Some((Leaving::Home, 0));
    }

    /// Прошло столько миллисекунд: не ушёл ли сервер, которого просили.
    pub(crate) fn mind_hearth(&mut self, ms: u32) {
        let Some((why, waited)) = self.server.leaving else {
            return;
        };
        let now = waited.saturating_add(ms);
        self.server.leaving = Some((why, now));
        // Первый взгляд — сразу: сервер мог давно спать.
        if waited != 0 && waited / GLANCE == now / GLANCE {
            return;
        }
        if self.server.hearth().is_some_and(Hearth::is_lit) {
            if now > PATIENCE {
                self.server.leaving = None;
                self.tell_hearth("Сервер не отвечает. Попробуй ещё раз");
            }
            return;
        }
        self.server.leaving = None;
        match why {
            Leaving::Heir => self.raise_server(),
            Leaving::Home => self.come_home(),
        }
    }

    /// Сервер ушёл, и мир снова в игре.
    fn come_home(&mut self) {
        let Some(hearth) = self.server.hearth.take() else {
            return;
        };
        let (world, is_at_boot) = (hearth.world.clone(), hearth.is_at_boot);
        self.server.look_away();
        if hearth.put_out(&self.worlds).is_err() {
            self.find_hearth();
            return self.tell_hearth("Мир не вернулся. Попробуй ещё раз");
        }
        if is_at_boot {
            self.server.at_boot = Some(false);
        }
        self.find_worlds();
        self.door = None;
        let number = self.own.iter().position(|path| *path == world);
        self.page = number.map(|number| self.own_page(number));
    }

    /// Играют ли за своей дверью. Чужие миры туда не относятся.
    pub(crate) fn step_outside(&mut self) -> bool {
        std::mem::take(&mut self.server.is_inside)
    }
}

/// Как назвать мир из этого файла в «Играть вместе»: без своего названия он зовётся по котику (`Scene::invite`). `None` — держать
/// его сервером нельзя: в мастерскую, мир дня и игру с одной жизнью друзей не зовут.
pub(crate) fn title(file: &[u8], nick: &str) -> Option<String> {
    let save = save::decode(file).ok()?;
    let game = save.data.get("game");
    let has_one_life = game.is_some_and(|game| !game.text("one_life", "").is_empty());
    let info = save.summary();
    let is_usual = !info.creative && !info.offline_friend_map && info.daily_key.is_empty();
    // Длиннее и с переводом строки сервер имя не возьмёт (engine/server/src/flags.rs).
    let letters = info.title.chars().filter(|letter| !letter.is_control());
    let title: String = letters.take(LETTERS).collect();
    (is_usual && !has_one_life).then(|| match title.trim() {
        "" => format!("Мир котика {nick}"),
        title => title.into(),
    })
}
