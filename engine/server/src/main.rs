//! `mur-server`: выделенный сервер своей программой (docs/home-server.md). Вся работа — в [`mur_server::serve`]: так же его
//! поднимает и игра.

use mur_server::{
    renew::{hand_over, Shell},
    serve, End,
};
use std::process::ExitCode;

fn main() -> ExitCode {
    match serve(std::env::args().skip(1).collect(), Shell::Own) {
        End::Over(code) => code,
        End::Renewed(place) => hand_over(&place),
    }
}
