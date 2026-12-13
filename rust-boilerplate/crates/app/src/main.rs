//! 보일러플레이트 예시 바이너리.
//!
//! 첫 인자를 포트 번호로 읽어 연결 상태를 출력한다. 새 프로젝트에서는 자기 코드로 바꾼다.

use anyhow::Context;
use domain::{Connection, Port};

fn main() -> anyhow::Result<()> {
    let raw = std::env::args().nth(1).unwrap_or_else(|| "8080".to_owned());
    let number: u16 = raw.parse().context("port argument is not a number")?;
    let port = Port::try_from(number).context("invalid port")?;
    let connection = Connection::Open(port);
    println!("{connection:?}");
    Ok(())
}
