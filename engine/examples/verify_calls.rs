//! Сверка зова закрытой игры со свежей выгрузкой tools/calls_reference.gd: час, дела, номер текста и память о том, о чём уже
//! звали.
use mur_glitch_core::{
    calls::{hour, Deed, Event, Memory, SECTION},
    godot::{ConfigFile, Variant},
};

fn memory(memo: &Variant) -> Memory {
    let mut config = ConfigFile::default();
    for key in ["on", "told", "last"] {
        config.set(SECTION, key, memo.get(key).unwrap().clone());
    }
    Memory::read(&config)
}

fn deed(saved: &Variant) -> Deed {
    let kind = saved.text("kind", "");
    Deed {
        event: Event::ALL
            .into_iter()
            .find(|event| event.key() == kind)
            .unwrap(),
        key: saved.text("key", "").into(),
        who: "Буся",
        trips: saved.int("n", 0),
    }
}

fn main() {
    let path = std::env::args_os().nth(1).expect("Укажите файл calls.bin");
    let bytes = std::fs::read(path).expect("Не удалось прочитать эталон");
    let data = Variant::decode(&bytes).expect("Не удалось разобрать эталон");
    let cases = data.as_array().unwrap();
    let (mut rang, mut silent, mut together) = (0, 0, 0);
    for (i, case) in cases.iter().enumerate() {
        let int = |key| case.int(key, i64::MIN);
        let deeds: Vec<_> = case.list("deeds").iter().map(deed).collect();
        let at = hour(int("start"), int("close"), 60 * int("bias"));
        let mut memory_now = memory(case.get("memo").unwrap());
        let ours = memory_now.plan(at, &deeds);
        let ours = ours.map(|(call, _)| {
            let keys = call.keys.iter().map(String::as_str).collect::<Vec<_>>();
            (call.at, call.event.key(), call.text as i64, keys)
        });
        let theirs = match case.list("calls") {
            [] => None,
            [call] => {
                let keys = call.list("keys").iter().map(|key| key.as_str().unwrap());
                let (at, pick) = (call.int("at", 0), call.int("pick", -1));
                Some((at, call.text("kind", ""), pick, keys.collect()))
            }
            more => panic!(
                "случай {i}: за один уход уведомление одно, а не {}",
                more.len()
            ),
        };
        assert_eq!(ours, theirs, "случай {i}: {case:?}");
        match &theirs {
            None => silent += 1,
            Some((.., keys)) => {
                rang += i32::from(int("opened") >= at);
                together += i32::from(keys.len() > 1);
            }
        }
        memory_now.settle(int("opened"));
        let settled = memory(case.get("settled").unwrap());
        assert_eq!(memory_now, settled, "случай {i}: память");
    }
    assert!(
        rang > 500 && silent > 500 && together > 500,
        "Случаи однообразны"
    );
    println!(
        "Зов совпал. Случаев {}: прозвучало {rang}, тишина {silent}, о нескольких делах {together}",
        cases.len()
    );
}
