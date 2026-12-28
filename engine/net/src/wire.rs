//! Провод: пакеты уходят по адресу и приходят, если дошли.

use crate::{packet::Packet, PORT, PORTS};
use std::{
    io::{self, ErrorKind},
    net::{IpAddr, Ipv4Addr, SocketAddr, UdpSocket},
};

pub trait Wire {
    fn send(&mut self, to: SocketAddr, packet: &[u8]);
    /// Следующий пакет, который уже дошёл.
    fn receive(&mut self) -> Option<(SocketAddr, Vec<u8>)>;
}

/// Настоящая сеть.
pub struct Udp(UdpSocket);

impl Udp {
    /// Для хозяина мира: первый свободный из портов, по которым ищут игру.
    pub fn at_home() -> io::Result<Self> {
        Self::allow()?;
        let mut last = ErrorKind::AddrInUse.into();
        for port in PORT..PORT + PORTS {
            match Self::bind(Ipv4Addr::UNSPECIFIED, port) {
                Ok(wire) => return Ok(wire),
                Err(error) => last = error,
            }
        }
        Err(last)
    }

    /// Для гостя подойдёт любой.
    pub fn anywhere() -> io::Result<Self> {
        Self::allow()?;
        Self::bind(Ipv4Addr::UNSPECIFIED, 0)
    }

    /// С `MUR_NO_NET` сети нет вовсе: проверки, которые жмут всё подряд, чужих портов не трогают.
    fn allow() -> io::Result<()> {
        match std::env::var_os("MUR_NO_NET") {
            Some(_) => Err(ErrorKind::Unsupported.into()),
            None => Ok(()),
        }
    }

    /// На `127.0.0.1` слышно только это устройство, зато и брандмауэр не вмешивается.
    pub fn bind(own: Ipv4Addr, port: u16) -> io::Result<Self> {
        let socket = UdpSocket::bind((own, port))?;
        socket.set_nonblocking(true)?;
        socket.set_broadcast(true)?;
        Ok(Self(socket))
    }

    pub fn port(&self) -> u16 {
        self.0.local_addr().map_or(0, |address| address.port())
    }
}

/// Адрес, каким его называют друзьям: порт игры опускаем.
pub fn spell(at: SocketAddr) -> String {
    match at.port() {
        PORT => at.ip().to_string(),
        _ => at.to_string(),
    }
}

/// Дома ли этот адрес: в своей сети, на этом же устройстве или рядом через виртуальную сеть (Tailscale,
/// Hamachi, Radmin VPN).
pub(crate) fn is_home(ip: IpAddr) -> bool {
    let IpAddr::V4(ip) = ip else {
        return ip.is_loopback();
    };
    let own = ip.is_private() || ip.is_loopback() || ip.is_link_local();
    own || matches!(ip.octets(), [100, 64..128, ..] | [25 | 26, ..])
}

/// Адрес этого устройства в домашней сети. Туда ничего не шлём: система сама скажет, с какого адреса пошёл
/// бы пакет.
pub fn own_address() -> Option<Ipv4Addr> {
    let socket = UdpSocket::bind((Ipv4Addr::UNSPECIFIED, 0)).ok()?;
    socket.connect((Ipv4Addr::new(10, 255, 255, 255), 1)).ok()?;
    match socket.local_addr().ok()?.ip() {
        IpAddr::V4(own) if !own.is_unspecified() && !own.is_loopback() => Some(own),
        _ => None,
    }
}

impl Wire for Udp {
    fn send(&mut self, to: SocketAddr, packet: &[u8]) {
        // Не ушёл — значит, потерялся. Следующий повторит то же самое.
        let _ = self.0.send_to(packet, to);
    }

    fn receive(&mut self) -> Option<(SocketAddr, Vec<u8>)> {
        /// Windows отдаёт сюда и «порт закрыт» от прежних пакетов. Больше стольких подряд не пропускаем.
        const ERRORS: usize = 16;
        let mut buffer = [0; 2048];
        for _ in 0..ERRORS {
            match self.0.recv_from(&mut buffer) {
                Ok((count, from)) => return Some((from, buffer[..count].to_vec())),
                Err(error) if error.kind() == ErrorKind::WouldBlock => return None,
                Err(_) => {}
            }
        }
        None
    }
}

/// Сколько байт ушло и пришло, вместе с заголовками IP и UDP.
#[derive(Clone, Copy, Debug, Default)]
pub struct Traffic {
    pub sent: u64,
    pub received: u64,
}

/// Провод со счётчиком.
pub(crate) struct Post {
    wire: Box<dyn Wire>,
    pub traffic: Traffic,
}

impl Post {
    const HEADERS: u64 = 28;

    pub fn new(wire: Box<dyn Wire>) -> Self {
        Self {
            wire,
            traffic: Traffic::default(),
        }
    }

    pub fn send(&mut self, to: SocketAddr, packet: &Packet) {
        let packet = packet.pack();
        self.traffic.sent += packet.len() as u64 + Self::HEADERS;
        self.wire.send(to, &packet);
    }

    pub fn receive(&mut self) -> Option<(SocketAddr, Vec<u8>)> {
        let (from, packet) = self.wire.receive()?;
        self.traffic.received += packet.len() as u64 + Self::HEADERS;
        Some((from, packet))
    }
}
