//! Кнопка «Мир дня» в главном меню: какой мир она открывает, где он лежит и что бывает в полночь.
use mur_episode::{App, Device, HEIGHT, WIDTH};
use mur_glitch_core::daily::Date;
use std::{
    fs,
    path::{Path, PathBuf},
    time::{SystemTime, UNIX_EPOCH},
};

const RELEASE: &[u8] = include_bytes!("../../../tools/fixtures/saves/v0.93.4.sav");
const DAY: i64 = 86_400;

/// Своя папка на каждый тест.
struct Home(PathBuf);

impl Home {
    fn new(name: &str) -> Self {
        let dir = std::env::temp_dir().join(format!("mur-daily-{}-{name}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        Self(dir)
    }

    /// Главное меню телефона в полдень этого дня.
    fn menu(&self, number: i64) -> App {
        let app = App::game(&self.0).unwrap();
        let app = app.with_saves(self.0.join("app_userdata"));
        let mut app = app.with_device(Device::Touch).at_menu();
        turn_clock(&mut app, number);
        app
    }

    fn files(&self) -> Vec<String> {
        let files = fs::read_dir(self.0.join("worlds")).into_iter().flatten();
        let names = files.map(|file| file.unwrap().file_name().into_string().unwrap());
        let mut worlds: Vec<_> = names.filter(|name| name.ends_with(".mgw")).collect();
        worlds.sort();
        worlds
    }
}

impl Drop for Home {
    fn drop(&mut self) {
        let _ = fs::remove_dir_all(&self.0);
    }
}

/// На часах игрока полдень этого дня.
fn turn_clock(app: &mut App, number: i64) {
    let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap();
    let mut noons = (0..).map(|day| day * DAY + DAY / 2);
    let noon = noons.find(|&noon| Date::of_clock(noon).number() == number);
    app.set_zone(noon.unwrap() - now.as_secs() as i64);
    app.advance(0);
}

fn tap(app: &mut App, x: i32, y: i32) {
    app.pointer(0, x, y, true);
    app.pointer(0, x, y, false);
}

/// Нажать «Мир дня».
fn enter(app: &mut App) -> String {
    tap(app, 430, 193);
    app.summary()
}

/// Записать мир и выйти в меню через паузу.
fn leave(app: &mut App) {
    app.quick_save();
    assert!(app.back());
    tap(app, 476, 292);
    assert!(app.summary().starts_with("menu=1"), "{}", app.summary());
}

fn picture(app: &App) -> Vec<u32> {
    let mut pixels = vec![0; WIDTH * HEIGHT];
    app.render(&mut pixels);
    pixels
}

#[test]
fn today_is_one_press_away_and_goes_on_until_midnight() {
    let home = Home::new("today");
    let mut app = home.menu(20261228);
    let world = enter(&mut app);
    assert!(world.starts_with("world=20261228 biome=0 "), "{world}");
    assert!(home.files().is_empty(), "только погуляли");
    leave(&mut app);
    let today = "s_Мир_дня_28_12_2026.mgw";
    assert_eq!(home.files(), [today]);

    // Мир уже начат: та же кнопка открывает его же, и второго файла нет.
    assert!(enter(&mut app).starts_with("world=20261228 "));
    leave(&mut app);
    assert_eq!(home.files(), [today]);
    let mut app = home.menu(20261228);
    assert!(enter(&mut app).starts_with("world=20261228 "));
    leave(&mut app);
    assert_eq!(home.files(), [today]);

    // Меню стояло открытым, пока не наступило завтра.
    let before = picture(&app);
    turn_clock(&mut app, 20261229);
    assert!(picture(&app) != before, "на кнопке новая дата");
    assert!(enter(&mut app).starts_with("world=20261229 "));
    leave(&mut app);
    assert_eq!(home.files(), [today, "s_Мир_дня_29_12_2026.mgw"]);
}

#[test]
fn on_saturday_the_world_is_in_another_land() {
    let home = Home::new("saturday");
    let mut app = home.menu(20270102);
    let world = enter(&mut app);
    // Город котиков. Сид у края свой, а номер мира — всё та же дата.
    assert!(world.contains(" biome=3 "), "{world}");
    assert!(!world.starts_with("world=20270102 "), "{world}");
    leave(&mut app);
    assert_eq!(home.files(), ["s_Мир_дня_02_01_2027.mgw"]);
    assert_eq!(enter(&mut app).split(' ').next(), world.split(' ').next());
}

/// Под этим названием может лежать и другая игра. Её не трогаем.
#[test]
fn another_world_with_this_name_is_left_alone() {
    let home = Home::new("other");
    let godot = home.0.join("app_userdata").join("Мур-Глитч");
    fs::create_dir_all(&godot).unwrap();
    let file: &Path = &godot.join("save_s_Мир_дня_28_12_2026.sav");
    fs::write(file, RELEASE).unwrap();
    let mut app = home.menu(20261228);
    assert!(enter(&mut app).starts_with("world=20261228 biome=0 "));
    leave(&mut app);
    assert_eq!(home.files(), ["s_Мир_дня_28_12_2026.mgw"]);
    assert!(fs::read(file).unwrap() == RELEASE);
    assert!(app.summary().starts_with("menu=1 worlds=2"));
}
