# Rust 보일러플레이트

새 Rust 프로젝트를 이 폴더를 복사해 시작한다. 규칙은 lint·도구가 최대한 강제하고, 도구가 잡지 못하는 판단 규칙만 `AGENTS.md` 에 둔다.

## 구성

| 파일 | 하는 일 |
|---|---|
| `Cargo.toml` | workspace, 공통 패키지 값, `[workspace.lints]` |
| `crates/domain`, `crates/app` | 예시 라이브러리·바이너리. 자기 코드로 바꾼다 |
| `crates/xtask` | 검증 진입점 `cargo xtask verify` |
| `rust-toolchain.toml`·`rustfmt.toml`·`clippy.toml`·`deny.toml` | 툴체인·포맷·lint·의존성 검사 설정 |
| `.githooks/pre-commit` | 커밋 전에 `cargo xtask verify` |
| `.github/workflows/ci.yml` | CI 에서 `cargo xtask verify` |
| `AGENTS.md` | 에이전트가 따르는 판단 규칙 |

## 시작하기

1. 새 폴더에 내용을 꺼낸다. `target/` 같은 빌드 결과는 따라오지 않는다.
   `git -C <저장소> archive HEAD:rust-boilerplate | tar -x -C <새 폴더>`
2. 새 폴더에서 `git init` 하고, 훅 실행 권한을 기록한다(Windows 에서 꺼내면 빠진다): `git add --chmod=+x .githooks/pre-commit`
3. 이름을 바꾼다: `crates/domain`·`crates/app` 폴더와 각 `Cargo.toml` 의 `name`, `crates/app/Cargo.toml` 의 `domain` 의존성, `crates/app/src/main.rs` 의 `use domain::`.
4. 훅을 켠다: `git config core.hooksPath .githooks`
5. cargo-deny 를 설치한다: `cargo install --locked cargo-deny`. 없으면 `cargo xtask verify` 가 deny 검사를 크게 알리고 건너뛴다. CI 에서는 실패한다.
6. 검증한다: `cargo xtask verify`

## 에이전트 규칙 파일

- Codex 와 Antigravity(`agy`)는 프로젝트의 `AGENTS.md` 를 바로 읽는다.
- Claude Code 는 2.1.277 부터 `CLAUDE.md` 가 없을 때 `AGENTS.md` 를 읽는다. `CLAUDE.md` 를 두게 되면 그 안에 `@AGENTS.md` 한 줄을 넣는다.

## lint 설정에서 고른 것

- `unsafe_code` 는 `deny` 다. `forbid` 면 승인된 예외도 `#[expect]` 로 풀 수 없다.
- `wildcard_enum_match_arm` 은 켜지 않는다. 외부 `#[non_exhaustive]` enum 의 필수 `_` 팔에도 걸린다.
- `must_use_candidate` 는 끈다. 오탐이 많다.
- `clippy.toml` 의 `avoid-breaking-exported-api = false` 로 공개 API 에도 lint 를 건다.
