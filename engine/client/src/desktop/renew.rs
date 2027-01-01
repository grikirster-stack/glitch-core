//! Новая версия на место старой: скачать её в своём потоке, пока игра идёт. Поменяет их местами [`Place`].
use mur_episode::Package;
pub use mur_renew::Place;
use std::{
    sync::mpsc::{channel, Receiver},
    thread,
};

/// Что слышно о загрузке.
pub enum News {
    Arrived(usize),
    Ready(bool),
}

/// Скачать пакет, проверить его и положить программу рядом. Всё — в своём потоке, игра не ждёт.
pub fn fetch(package: Package, place: Place) -> Receiver<News> {
    let (news, wait) = channel();
    let failed = news.clone();
    let work = move || {
        let done = place.bring(&package, |got| {
            let _ = news.send(News::Arrived(got));
        });
        let _ = news.send(News::Ready(done.is_some()));
    };
    if thread::Builder::new().spawn(work).is_err() {
        let _ = failed.send(News::Ready(false));
    }
    wait
}
