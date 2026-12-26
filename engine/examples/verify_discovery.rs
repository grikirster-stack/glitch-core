//! Покадровая сверка плашки «Новый цвет!» с tools/discovery_reference.gd.
use mur_glitch_core::{
    discovery::{Discovery, Mode},
    godot::Variant,
};

fn main() {
    let path = std::env::args_os()
        .nth(1)
        .expect("Укажите файл discovery.bin");
    let bytes = std::fs::read(path).expect("Не удалось прочитать эталон");
    let data = Variant::decode(&bytes).expect("Не удалось разобрать эталон");
    let runs = data.as_array().unwrap();
    let (mut visible, mut hidden, mut events) = (0, 0, 0);
    assert_eq!(runs.len(), 6);
    for (n, run) in runs.iter().enumerate() {
        let seed = run.get("seed").unwrap().as_int().unwrap();
        let seen = u8::try_from(run.get("seen").unwrap().as_int().unwrap()).unwrap();
        let mut hud = Discovery::new(seen);
        let frames = run.get("frames").unwrap().as_array().unwrap();
        assert_eq!(seed, [31337, 4242, 12345][n / 2]);
        assert_eq!(hud.count(), if n % 2 == 0 { 0 } else { 2 });
        assert_eq!(frames.len(), 63);
        for (i, frame) in frames.iter().enumerate() {
            let int = |key| frame.get(key).unwrap().as_int().unwrap();
            let float = |key| frame.get(key).unwrap().as_float().unwrap();
            let mode = match int("mode") {
                -1 => Mode::Workshop,
                0 => Mode::Game,
                chapter => Mode::Flight(i32::try_from(chapter).unwrap()),
            };
            let strong = frame.get("strong").unwrap().as_bytes().unwrap();
            let event = hud.step(float("dt"), mode, strong.iter().copied());
            let at = format!("Сид {seed}, маска {seen}, кадр {i}");
            let color = int("event");
            assert_eq!(event.map(i64::from), (color > 0).then_some(color), "{at}");
            assert_eq!(i64::from(hud.seen), int("seen"), "{at} — маска");
            assert_eq!(i64::from(hud.color), int("color"), "{at} — цвет");
            assert_eq!(i64::from(hud.count()), int("count"), "{at} — счётчик");
            assert_eq!(hud.left, float("left"), "{at} — таймер");
            assert_eq!(hud.opacity(), float("opacity"), "{at} — непрозрачность");
            events += i32::from(event.is_some());
            if hud.opacity() > 0. {
                visible += 1;
            } else {
                hidden += 1;
            }
        }
        assert_eq!(hud.count(), 7, "Сид {seed}, маска {seen} — не все цвета");
    }
    assert_eq!(events, 36);
    assert!(visible > 0 && hidden > 0, "Нет смены плашек");
    println!("Новые цвета совпали. Открытий {events}, видимых кадров {visible}, скрытых {hidden}");
}
