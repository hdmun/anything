## Rust 코딩 규칙

Rust 코드를 쓰거나 고칠 때 따른다. 기준은 공식 Rust Style Guide·Rust API Guidelines 이고 Google Rust Style Guide 로 보강한다. 저장소에 자체 설정(`rustfmt.toml`·`clippy.toml`·`Cargo.toml` 의 `[lints]`)이나 규칙 문서가 있으면 그것을 먼저 따른다.

### 끝내기 전 검증

아래가 모두 경고 0개로 통과해야 끝이다.

- `cargo fmt --all`
- `CARGO_BUILD_WARNINGS=deny cargo clippy --all-targets --all-features` (Cargo 1.97 미만은 `cargo clippy --all-targets --all-features -- -D warnings`)
- `cargo test --all-features`
- 공개 API 를 바꿨으면 `cargo doc --no-deps`

### 이름

- 변환 메서드는 비용에 맞춰 짓는다: `as_`(공짜, 빌림→빌림), `to_`(비용 있음), `into_`(`self` 소비).
- 게터는 필드 이름 그대로(`name()`, `name_mut()`), 세터는 `set_name()` 으로 짓는다.
- 생성자는 `new`, 변형은 `with_*`, 변환은 `from_*`, 실패할 수 있으면 `try_new` 로 짓는다.
- 이름은 풀어 쓴다. 널리 알려진 약어(`Io`, `Ip`, `Http`)만 줄인다.

### 소유권과 시그니처

- 인자는 가장 넓게 받는 빌림 타입으로 받는다: `&str`, `&[T]`, `&T`, `Option<&T>`. 값을 보관하는 함수만 소유권을 받는다.
- 빌림으로 풀고, `.clone()` 은 깊은 복사가 실제로 필요할 때 쓴다.
- 반복만 하는 인자는 `impl IntoIterator` 로 받는다. 결과는 이터레이터(`impl Iterator`)로 돌려주고, 호출자 대부분이 소유한 벡터를 쓸 때 `Vec` 을 돌려준다.
- 단일 소유권과 빌림으로 설계한다. `Rc`·`Arc` 는 그 설계가 지나치게 복잡해질 때 쓴다.
- 뜻이 드러나는 타입을 쓴다: 플래그 인자는 enum, 단위·ID 는 newtype(`struct UserId(u64)`), 여러 반환값은 이름 있는 필드의 struct.

### 오류 처리

- 복구할 수 있는 실패는 `Result`, 단순한 "없음"은 `Option`, 버그·불변식 위반은 `panic!` 으로 나타낸다.
- 오류는 `?` 로 전파한다.
- 라이브러리는 `std::error::Error + Send + Sync` 를 구현한 구체 오류 타입(예: `thiserror`)을, 애플리케이션은 맥락을 붙인 오류(예: `anyhow` + `.context()`)를 쓴다. 저장소가 이미 쓰는 크레이트가 있으면 그것을 쓴다.
- 오류 메시지(`Display`)는 소문자로 시작하는 짧은 구절로 쓰고 끝 마침표는 생략한다.
- 값 꺼내기는 `if let`·`let ... else`·`match` 로 한다. 패닉이 의도라면 `expect("이유")` 로 이유를 남긴다. 테스트 코드는 `unwrap()` 을 써도 된다.

### 타입과 트레이트

- 공개 타입은 `Debug` 를 구현하고, 의미가 맞는 `Clone`·`PartialEq`·`Eq`·`Hash`·`Default` 를 `#[derive]` 로 붙인다.
- 변환은 `From`·`TryFrom`, 문자열 파싱은 `FromStr` 로 구현한다.
- `new()` 가 있으면 `Default` 를, `len()` 이 있으면 `is_empty()` 를 함께 구현한다.
- 구조체 필드는 비공개로 두고 메서드로 노출한다. 공개 필드는 단순 데이터 묶음에 쓴다.
- 트레이트는 제네릭·`dyn` 다형성이 필요할 때 정의한다. 코드 묶음은 inherent `impl` 로 둔다.
- 기본은 정적 디스패치(제네릭·`impl Trait`)다. 서로 다른 타입을 한 컬렉션에 담거나 코드 크기를 줄일 때 `dyn Trait` 를 쓴다.
- 라이브러리의 공개 enum·struct 중 나중에 늘어날 것은 `#[non_exhaustive]` 를 붙인다.

### 모듈과 import

- 파일 이름은 그 파일의 주된 항목을 따른다(`Parser` → `parser.rs`).
- 항목을 이름으로 가져온다(`use std::io::{Read, Write};`). glob import 는 테스트 모듈의 `use super::*;` 에 쓴다.
- `use` 한 줄에는 모듈 하나만 둔다(`use foo::Foo;`, `use foo::bar::{Bar, Baz};`).
- 타입은 가져와서 이름만 쓰고(`HashMap`), 함수는 모듈 경로로 한정해 부른다(`mem::swap`).

### unsafe

- 안전한 코드로 구현한다. `unsafe` 가 꼭 필요하면 가장 작은 블록으로 만들고 안전한 API 로 감싼다.
- `unsafe` 블록·impl 바로 위에는 `// SAFETY:` 로 성립 근거를, `unsafe fn` 문서에는 `# Safety` 절을 적는다.

### 문서와 주석

- 공개 항목마다 `///` 문서를 단다: 한 줄 요약 → 설명. 크레이트의 주요 기능은 `# Examples` 로 보여 주고, 예제는 `?` 로 오류를 다룬다.
- 실패하는 함수는 `# Errors`, 패닉할 수 있는 함수는 `# Panics` 절을 둔다.
- 크레이트·모듈 문서는 `//!` 로 쓴다.
- 구현 주석(`//`)은 코드만으로 알 수 없는 "왜"를 적는다.

### 테스트

- 단위 테스트는 같은 파일의 `#[cfg(test)] mod tests`, 공개 API 통합 테스트는 `tests/` 에 둔다.
- 테스트 이름은 검증하는 동작을 문장처럼 쓴다(`parses_empty_input_as_none`).
- `assert!`·`assert_eq!` 에는 실패 맥락을 담은 메시지를 붙인다.

### 구현

- 코드만으로 타입이 드러나지 않으면 변수 선언에 타입을 적는다. `.into()`·`.parse()`·`.collect()` 결과는 꼭 적고, turbofish 보다 변수 타입 표기를 쓴다.
- 이터레이터 결합자 체인은 짧게 쓰고, 길어지면 `for` 루프로 푼다. `for` 에 넘길 체인은 먼저 변수에 담고, `for_each` 대신 `for` 를 쓴다.
- 문자열을 셋 이상 이을 때는 `format!("{a}{b}{c}")` 로 만든다.

### 그 밖

- stable 기능만 쓴다. 새 크레이트는 최신 edition 으로 만든다.
- 함수·제네릭·트레이트로 해결하고, 반복을 그것으로 줄일 수 없을 때 `macro_rules!` 를 쓴다.
- 반환값을 버리면 버그인 함수에는 `#[must_use]` 를 붙인다.
