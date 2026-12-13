//! 보일러플레이트 예시 라이브러리.
//!
//! 오류 타입, 상태를 담은 enum, 경계에서 검증하는 newtype 을 짧게 보여 준다.
//! 새 프로젝트에서는 이 내용을 지우고 자기 코드로 바꾼다.

/// 포트 번호를 검증할 때 나는 오류.
#[derive(Debug, Clone, Copy, PartialEq, Eq, thiserror::Error)]
pub enum PortError {
    /// 0 번 포트는 쓸 수 없다.
    #[error("port is zero")]
    Zero,
}

/// 검증을 마친 포트 번호. 0 이 아님을 보장한다.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub struct Port(u16);

impl Port {
    /// 포트 번호를 돌려준다.
    #[must_use]
    pub fn get(self) -> u16 {
        self.0
    }
}

impl TryFrom<u16> for Port {
    type Error = PortError;

    fn try_from(value: u16) -> Result<Self, Self::Error> {
        if value == 0 {
            return Err(PortError::Zero);
        }
        Ok(Self(value))
    }
}

/// 연결 상태. 열린 연결만 포트를 가진다.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Connection {
    /// 아직 열지 않았다.
    Idle,
    /// 이 포트로 열려 있다.
    Open(Port),
}

impl Connection {
    /// 열린 연결이면 포트를 돌려준다.
    #[must_use]
    pub fn port(self) -> Option<Port> {
        match self {
            Self::Idle => None,
            Self::Open(port) => Some(port),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_zero_port() {
        assert_eq!(Port::try_from(0), Err(PortError::Zero));
    }

    #[test]
    fn open_connection_reports_its_port() {
        let port = Port::try_from(8080).unwrap();
        assert_eq!(Connection::Open(port).port(), Some(port));
        assert_eq!(Connection::Idle.port(), None);
    }
}
