## Rust 코딩 규칙

Rust 코드를 쓰거나 고칠 때 따른다. 기준은 공식 Rust Style Guide·Rust API Guidelines·Clippy 문서·The rustdoc book 이고 Google Rust Style Guide 로 보강한다. 저장소에 자체 설정(`rustfmt.toml`·`clippy.toml`·`Cargo.toml` 의 `[lints]`)이나 규칙 문서가 있으면 그것을 먼저 따른다.

### 끝내기 전 검증

경고를 오류로 바꾸는 환경 변수를 한 번 설정하고(bash `export CARGO_BUILD_WARNINGS=deny`, PowerShell `$env:CARGO_BUILD_WARNINGS='deny'`) 아래 명령을 모두 통과시킨다. Cargo 1.97 미만은 clippy 끝에 `-- -D warnings` 를 붙인다.

- `cargo fmt --all`
- `cargo clippy --workspace --all-targets --all-features`
- `cargo test --workspace --all-features`
- 공개 API 를 바꿨으면 `cargo doc --no-deps`

clippy 경고는 코드를 고쳐 없앤다. 억제가 꼭 필요하면 가장 좁은 범위에 `#[expect(lint, reason = "...")]` 를 쓴다.

### 이름

- 변환 메서드는 비용에 맞춰 짓는다: `as_`(공짜, 빌림→빌림), `to_`(비용 있음), `into_`(`self` 소비).
- 게터는 필드 이름 그대로(`name()`, `name_mut()`), 세터는 `set_name()` 으로 짓는다.
- 생성자는 `new`, 인자가 다른 보조 생성자는 `with_*`(예: `with_capacity`), 변환 생성자는 `from_*` 로 짓고 `From` 구현을 함께 둔다. `Result` 를 돌려주면 `try_new` 로 짓는다.
- 이름은 풀어 쓴다. 널리 알려진 약어(`Io`, `Ip`, `Http`)만 줄인다.

### 소유권과 시그니처

- 빌림 인자는 `&String` 대신 `&str`, `&Vec<T>` 대신 `&[T]`, `&Box<T>` 대신 `&T`, `&Option<T>` 대신 `Option<&T>` 로 받는다. 값을 보관하는 함수만 소유권을 받는다.
- 빌림으로 풀고, `.clone()` 은 깊은 복사가 실제로 필요할 때 쓴다.
- 반복만 하는 인자는 `impl IntoIterator` 로 받는다. 라이브러리는 결과를 이터레이터(`impl Iterator`)로 돌려주고, 애플리케이션이거나 호출자 대부분이 벡터를 쓰면 `Vec` 을 돌려준다.
- 단일 소유권과 빌림으로 설계한다. `Rc`·`Arc` 는 그 설계가 지나치게 복잡해질 때 쓴다.
- 정리가 필요한 자원은 `Drop` 을 구현한 타입으로 감싼다. 정리가 실패할 수 있으면 `Result` 를 돌려주는 `close()` 를 따로 둔다.
- 뜻이 드러나는 타입을 쓴다: 플래그 인자는 enum, 단위·ID 는 newtype(`struct UserId(u64)`), 여러 반환값은 이름 있는 필드의 struct.

### 오류 처리

- 복구할 수 있는 실패는 `Result`, 단순한 "없음"은 `Option`, 버그·불변식 위반은 `panic!` 으로 나타낸다.
- 라이브러리는 `std::error::Error` 를 구현하고 `Send + Sync + 'static` 인 구체 오류 타입(예: `thiserror`)을, 애플리케이션은 맥락을 붙인 오류(예: `anyhow` + `.context()`)를 쓴다. 저장소가 이미 쓰는 크레이트가 있으면 그것을 쓴다.
- 오류 메시지(`Display`)는 소문자로 시작해 마침표 없이 끝나는 짧은 구절로 쓴다.
- `Option`·`Result` 를 검사하며 꺼낼 때는 `if let`·`let ... else` 를 쓴다. 불변식상 패닉이 의도면 `expect("이유")` 를 쓴다. 테스트 코드는 `unwrap()` 을 써도 된다.

### 타입과 트레이트

- 공개 타입은 `Debug` 를 구현한다. 라이브러리 공개 타입은 의미가 맞는 `Clone`·`PartialEq`·`Eq`·`Hash`·`Default` 를 `#[derive]` 로 붙이고, 애플리케이션은 필요할 때 더한다.
- 변환은 `From`·`TryFrom`, 문자열 파싱은 `FromStr` 로 구현한다.
- 잘못된 상태는 타입으로 만들 수 없게 한다: 상태는 bool·`Option` 필드 조합 대신 데이터를 담은 enum 으로 나타낸다(`enum Conn { Idle, Open(Socket) }`).
- 외부 입력은 들어오는 경계에서 `TryFrom`·`FromStr` 으로 검증된 타입(newtype 등)으로 바꾸고, 안쪽 코드는 그 타입을 믿는다.
- 구조체 필드는 비공개로 두고 메서드로 노출한다. 공개 필드는 단순 데이터 묶음에 쓴다.
- 트레이트는 제네릭·`dyn` 다형성이 필요할 때 정의한다. 다형성이 필요 없는 메서드는 inherent `impl` 에 둔다.
- 기본은 정적 디스패치(제네릭·`impl Trait`)다. 서로 다른 타입을 한 컬렉션에 담거나 코드 크기를 줄일 때 `dyn Trait` 를 쓴다.
- 라이브러리의 공개 enum·struct 중 나중에 늘어날 것은 `#[non_exhaustive]` 를 붙인다.

### 모듈과 import

- 파일 이름은 그 파일의 주된 항목을 따른다(`Parser` → `parser.rs`).
- 항목을 이름으로 가져온다(`use std::io::{Read, Write};`). glob import 는 `use super::*;`(테스트·인라인 모듈)와 크레이트가 권하는 prelude 에 쓴다.
- `use` 한 줄에는 모듈 하나만 둔다(`use foo::Foo;`, `use foo::bar::{Bar, Baz};`).
- 타입은 가져와서 이름만 쓰고(`HashMap`), 함수는 모듈 경로로 한정해 부른다(`mem::swap`).

### unsafe

- 안전한 코드로만 구현한다. 새 크레이트는 `Cargo.toml` 에 `[lints.rust] unsafe_code = "forbid"` 를 둔다.
- `unsafe` 가 필요해 보이면(FFI 등) 작업을 멈추고 사람에게 이유와 대안을 알려 승인을 받는다.
- 승인을 받으면 가장 작은 블록으로 만들어 안전한 API 로 감싸고, 바로 위에 `// SAFETY:` 로 성립 근거를 적는다.

### 문서와 주석

- 공개 항목마다 `///` 문서를 단다: 한 줄 요약 → 설명. 크레이트의 주요 기능은 `# Examples` 로 보여 주고, 예제는 `?` 로 오류를 다룬다.
- 실패하는 함수는 `# Errors`, 패닉할 수 있는 함수는 `# Panics` 절을 둔다.
- 구현 주석(`//`)은 코드만으로 알 수 없는 "왜"를 적는다.

### 테스트

- 테스트 이름은 검증하는 동작을 문장처럼 쓴다(`parses_empty_input_as_none`).
- 값만으로 실패 원인이 드러나지 않는 assert 에 맥락 메시지를 붙인다.

### 구현

- 코드만으로 타입이 드러나지 않으면 변수 선언에 타입을 적는다. `.into()`·`.parse()`·`.collect()` 결과는 꼭 적고, turbofish 보다 변수 타입 표기를 쓴다.
- 이터레이터 결합자 체인은 짧게 쓰고, 길어지면 `for` 루프로 푼다. `for` 에 넘길 체인은 먼저 변수에 담고, `for_each` 대신 `for` 를 쓴다.
- 자기 크레이트의 enum 은 변형을 모두 나열해 `match` 한다. 새 변형이 생기면 컴파일러가 고칠 곳을 알려 준다.
- 숫자 변환은 `From`·`TryFrom`(`u32::try_from(x)?`)으로 하고, 잘림이 의도일 때 `as` 를 쓴다.
- 문자열을 셋 이상 이을 때는 `format!("{a}{b}{c}")` 로 만든다.

### 동시성

- 스레드 사이 데이터는 채널이나 `std::thread::scope` 로 넘긴다. 잠금은 가장 짧은 범위로 잡고 `.await` 전에 푼다.
- async 코드 안의 블로킹 작업은 런타임의 블로킹 전용 API(tokio 는 `spawn_blocking`)로 옮긴다. 런타임은 저장소가 이미 쓰는 것을 쓴다.

### 그 밖

- stable 기능만 쓴다.
- 새 의존성은 표준 라이브러리와 기존 `Cargo.toml` 크레이트로 안 될 때 `cargo add` 로 더한다.
- 함수·제네릭·트레이트로 해결하고, 반복을 그것으로 줄일 수 없을 때 `macro_rules!` 를 쓴다.
- 반환값을 버리면 버그인 함수에는 `#[must_use]` 를 붙인다.
