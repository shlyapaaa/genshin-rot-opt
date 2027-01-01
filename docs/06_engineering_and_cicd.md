# 06. Инженерные стандарты, Чистая архитектура, Линтеры и CI/CD

**Версия документа:** 1.0  
**Назначение:** Правила чистоты кода, границы зависимостей (Hexagonal/Clean Architecture), конфигурация линтеров/форматтеров, GitHub Actions CI/CD и регламент работы с ИИ-агентами.

---

## 1. Правила Чистой архитектуры и Границы крейтов

Чтобы ядро оставалось быстрым, тестируемым и переносимым (Tauri Desktop $\rightarrow$ Web/Cloud), в Rust Workspace вводится **строгая однонаправленная иерархия зависимостей (DAG)**. Циклические зависимости запрещены.

```text
           +------------------+
           |    src-tauri     |  (Composition Root: Tauri IPC, Rayon Pool, Config)
           +--------+---------+
                    |
      +-------------+-------------+--------------+
      |             |             |              |
      v             v             v              v
+-----------+ +-----------+ +-----------+ +-------------+
|sim-storage| |sim-optim. | |  sim-dsl  | |  sim-data   |
+-----+-----+ +-----+-----+ +-----+-----+ +------+------+
      |             |             |              |
      +-------------+-------------+--------------+
                    |
                    v
           +------------------+
           |     sim-core     |  (Чистый домен: DES, EGT, Hitlag, Формулы)
           +------------------+
```

### Неприкосновенные инварианты границ
1. **`sim-core` абсолютно чист:** в нем запрещены любые зависимости на файловую систему (`std::fs`), сеть, БД (`rusqlite`/`sqlx`), `tokio`, `tauri` и время ОС (`std::time::Instant`). Время существует только как логическое `TimeUs`.
2. **Инверсия зависимостей в `sim-storage`:** крейт определяет абстрактный `trait StorageRepository` и DTO-модели. Конкретная реализация `SqliteRepository` изолирована в отдельном модуле, чтобы при переходе на облако (PostgreSQL) или браузер (IndexedDB) бизнес-логика и UI не менялись.
3. **Изоляция `ui/`:** фронтенд никогда не содержит боевых формул, копий скейлов или парсеров ротации — он выступает исключительно как слой отображения (View) и ввода, получая типы автоматически из Rust через `tauri-specta`.

---

## 2. Стандарты кода, Линтеры и Форматтеры

### 2.1 Rust Workspace (единые правила в корневом `Cargo.toml`)
Все крейты наследуют общие правила через `[lints] workspace = true`. Главная цель — **полный запрет тихих паник** в боевом коде (особенно критично при генерации кода ИИ-агентом).

#### Обязательные правила в `[workspace.lints.rust]`
* `unsafe_code = "forbid"` — 100% безопасный Rust без `unsafe`.
* `unreachable_pub = "warn"` — поощряет `pub(crate)` вместо лишнего публичного API.
* `unused_must_use = "deny"` — запрещено игнорировать `Result` и возвращаемые значения.

#### Обязательные правила в `[workspace.lints.clippy]`
* Базовые группы: `all = { level = "deny", priority = -1 }`, `pedantic = { level = "warn", priority = -1 }` (с точечными исключениями для слишком шумных правил вроде `module_name_repetitions` или `cast_precision_loss`, где осознанно кастуются уровни/счетчики).
* **Защита от паник (Restriction Lints):**
  * `unwrap_used = "deny"`
  * `expect_used = "deny"`
  * `panic = "deny"`
  * `todo = "deny"`
  * `unimplemented = "deny"`
  * `indexing_slicing = "warn"` (для массивов переменной длины использовать `.get(...)` вместо `[i]`).
* **Послабление только для тестов (`clippy.toml`):**
  * `allow-unwrap-in-tests = true`
  * `allow-expect-in-tests = true`

#### Дополнительные инструменты Rust
* **Форматирование:** `rustfmt.toml` (`edition = "2024"` / `"2021"`, `max_width = 100`, `imports_granularity = "Crate"`).
* **Аудит зависимостей (`deny.toml` / `cargo-deny`):** проверка отсутствия известных уязвимостей (RustSec), несовместимых лицензий и случайного дублирования крейтов.

### 2.2 Frontend (`ui/` — TypeScript)
* **Строгий TypeScript (`tsconfig.json`):**
  * `"strict": true`
  * `"noUncheckedIndexedAccess": true`
  * `"noImplicitOverride": true`
  * `"exactOptionalPropertyTypes": true`
* **Линтинг и Форматирование:**
  * *При выборе React / SolidJS:* **Biome** (`biome.json`) — единый сверхбыстрый инструмент на Rust для линтинга, форматирования и сортировки импортов (`noExplicitAny: error`, `useConst: error`).
  * *При выборе Svelte 5:* **ESLint 10 (Flat Config `eslint.config.js`)** + `typescript-eslint` + **Prettier** (`eslint-plugin-svelte`), так как поддержка шаблонов Svelte в Biome экспериментальна.
* **Обязательный gate:** `tsc --noEmit` запускается в CI и при проверке агентом, чтобы гарантировать совпадение сгенерированных `tauri-specta` типов.

---

## 3. Git Workflow, Коммиты и Pre-commit Хуки

### 3.1 GitHub Flow и защита веток
* Ветка `main` защищена (Branch Protection Rules на GitHub):
  * Прямые коммиты/пуши в `main` запрещены (даже для владельца, после первичной инициализации).
  * Слияние только через Pull Request при **зеленом статусе всех проверок CI**.
* Именование рабочих веток:
  * `feat/<crate>-<task>` (напр. `feat/sim-core-egt-quicken`)
  * `fix/<crate>-<issue>` (напр. `fix/sim-dsl-walk-cancel`)
  * `docs/<topic>`, `ci/<topic>`, `refactor/<topic>`

### 3.2 Conventional Commits
Все сообщения коммитов строго следуют формату `<type>(<scope>): <description>`:
* `feat(sim-core): implement lunar-charged multi-contributor weights`
* `fix(sim-core): prevent infinite hitlag stacking on overlapping hits`
* `test(oracle): add gcsim comparison test for rational team`
* `chore(ci): configure multi-platform tauri release matrix`

### 3.3 Локальные Git-хуки (`lefthook.yml`)
Чтобы не ждать ответа от GitHub CI из-за забытой запятой или пробела, ставится быстрый менеджер хуков **Lefthook**:
* **`pre-commit` (выполняется за `< 1.5 сек`):**
  1. `cargo fmt --all -- --check`
  2. Проверка измененных файлов в `ui/` через Biome (`npx biome check --staged`) / ESLint + Prettier.
* **`commit-msg`:** проверка соответствия Conventional Commits.
* **`pre-push`:** запуск `cargo clippy --workspace --all-targets -- -D warnings` и `cargo test --workspace`.

---

## 4. CI/CD Пайплайн на GitHub Actions

В папке `.github/workflows/` создаются два независимых воркфлоу:

### 4.1 `ci.yml` (Проверка каждого Push в PR и `main`)
Выполняется параллельно в 3 джобах для максимальной скорости:

1. **Job `rust-check` (`ubuntu-latest` + `Swatinem/rust-cache`):**
   * `cargo fmt --all -- --check`
   * `cargo clippy --workspace --all-targets -- -D warnings`
   * `cargo test --workspace --locked` (все Unit-тесты и Oracle-тесты)
   * `cargo deny check` (безопасность и лицензии зависимостей)
2. **Job `frontend-check` (`ubuntu-latest` + Node LTS):**
   * Установка зависимостей (`npm ci` / `pnpm install --frozen-lockfile`)
   * `biome ci .` (или `eslint .` + `prettier --check .`)
   * `tsc --noEmit` (проверка типов)
   * `npm run test` (Vitest)
   * `npm run build` (сборка Vite production bundle)
3. **Job `tauri-compile-check` (`ubuntu-latest`, опционально `windows-latest`):**
   * Установка системных библиотек Linux (`libwebkit2gtk-4.1-dev`, `libappindicator3-dev`, `librsvg2-dev`, `patchelf`).
   * `cargo check --manifest-path src-tauri/Cargo.toml` / пробная сборка Tauri, чтобы гарантировать целостность IPC-команд и бинарника.

### 4.2 `release.yml` (Сборка и публикация релиза по тегу `v*`)
* Триггер: `push: tags: ['v*']` (например, `v0.1.0`, `v1.0.0`).
* Кросс-платформенная матрица:
  * `windows-latest` $\rightarrow$ `.exe` / `.msi`
  * `ubuntu-22.04` $\rightarrow$ `.AppImage` / `.deb`
  * `macos-latest` (`aarch64-apple-darwin` и `x86_64-apple-darwin`) $\rightarrow$ `.dmg`
* Сборка и публикация черновика GitHub Release автоматически выполняется через официальный action `tauri-apps/tauri-action@v1`.

---

## 5. Регламент разработки с ИИ-агентом (`AGENTS.md`)

Так как проект создается в паре с ИИ-агентом, в корень репозитория помещается файл инструкций **`AGENTS.md`** (симлинк на `CLAUDE.md` / `.cursorrules`), задающий жесткий протокол работы:

1. **Source of Truth:** Перед началом любой новой задачи агент обязан свериться с соответствующим файлом в `docs/01..06` и не выдумывать упрощенные игровые формулы «из головы».
2. **Атомарность задач:** За один проход реализуется ровно один логический модуль или одна механика + обязательные unit-тесты на нее.
3. **Запрет заглушек и обхода линтеров:**
   * Запрещено добавлять `#[allow(clippy::...)]`, `// @ts-ignore`, `as any` или `.unwrap()` без явного согласования.
   * Если тест падает — запрещено менять эталонные ожидания в тесте «чтобы позеленело» без проверки математической формулы.
4. **Обязательный Verification Gate перед завершением ответа агента:**
   * При изменении Rust: `cargo fmt --all -- --check && cargo clippy --workspace --all-targets -- -D warnings && cargo test --workspace`.
   * При изменении `ui/`: `npx biome check . && npx tsc --noEmit && npm run build`.
5. **Фиксация решений (ADR):** Любое осознанное изменение архитектуры относительно изначального ТЗ документируется в коротком файле `docs/adr/000X-decision-name.md`.