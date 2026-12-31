#[path = "../client/resources.rs"]
mod resources;

fn main() {
    resources::appearance("Сервер «Мур-Глитч»", "mur-server.exe");
    // По номеру сервер узнаёт, вышла ли версия новее. У сборки из PR и у домашней его нет, и они не обновляются.
    let release = std::env::var("MUR_VERSION").unwrap_or_default();
    println!("cargo:rustc-env=MUR_RELEASE={release}");
}
