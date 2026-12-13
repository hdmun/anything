//! 검증 진입점. `cargo xtask verify` 로 부른다.
//!
//! fmt·clippy·test·doc·deny 를 차례로 돌리고 하나라도 실패하면 실패 코드로 끝난다.
//! 경고는 `CARGO_BUILD_WARNINGS=deny` 와 `RUSTDOCFLAGS=-D warnings` 로 오류가 된다.
//! pre-commit 훅, CI, `AGENTS.md` 가 모두 이 명령 하나를 부른다.

use std::env;
use std::process::{Command, ExitCode};

const STEPS: &[&[&str]] = &[
    &["fmt", "--all", "--", "--check"],
    &["clippy", "--workspace", "--all-targets", "--all-features"],
    &["test", "--workspace", "--all-features"],
    &["doc", "--workspace", "--no-deps", "--all-features"],
];

const DENY_INSTALL_HINT: &str = "cargo install --locked cargo-deny";

fn main() -> ExitCode {
    let task = env::args().nth(1);
    if task.as_deref() == Some("verify") {
        verify()
    } else {
        eprintln!("사용법: cargo xtask verify");
        ExitCode::FAILURE
    }
}

fn verify() -> ExitCode {
    for args in STEPS {
        if !run_cargo(args) {
            return ExitCode::FAILURE;
        }
    }
    if cargo_deny_installed() {
        if !run_cargo(&["deny", "check"]) {
            return ExitCode::FAILURE;
        }
    } else if env::var_os("CI").is_some() {
        eprintln!("실패: CI 에 cargo-deny 가 없다 ({DENY_INSTALL_HINT})");
        return ExitCode::FAILURE;
    } else {
        eprintln!(
            "!!! 건너뜀: cargo-deny 가 없어 cargo deny check 를 돌리지 않았다 ({DENY_INSTALL_HINT})"
        );
    }
    eprintln!("통과: cargo xtask verify");
    ExitCode::SUCCESS
}

fn run_cargo(args: &[&str]) -> bool {
    eprintln!("> cargo {}", args.join(" "));
    Command::new("cargo")
        .args(args)
        .env("CARGO_BUILD_WARNINGS", "deny")
        .env("RUSTDOCFLAGS", "-D warnings")
        .status()
        .is_ok_and(|status| status.success())
}

fn cargo_deny_installed() -> bool {
    Command::new("cargo")
        .args(["deny", "--version"])
        .output()
        .is_ok_and(|output| output.status.success())
}
