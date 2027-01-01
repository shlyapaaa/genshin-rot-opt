# AGENTS.md — Правила разработки проекта

## 1. Источник истины (Документация)
Перед реализацией любой новой функции, формулы, структуры данных или UI-компонента **обязательно** изучи соответствующую спецификацию в `docs/`:
- `docs/01_product_and_architecture.md` — цели, границы v1.0, режимы боя, хранение, DSL ротаций.
- `docs/02_combat_engine_spec.md` — время (`TimeUs`), пинг (`90ms + ping`), FPS, Hitlag, стамина, актуальные формулы урона (включая Lunar / Stellar Glimmer реакции и Lv.95–100), EGT/ICD, снэпшоты и ресурсы ульт.
- `docs/03_rust_data_model.md` — Data-Oriented Design (`CombatState` vs `SimContext`), хуки и IPC-контракты.
- `docs/04_optimizer_and_validation.md` — `Legal Action Masking`, фитнес-функции, MCTS с Receding Horizon, локальный дожим, Монте-Карло стресс-тест.
- `docs/05_ui_testing_roadmap.md` — экраны, DAW-таймлайн, QA-пирамида и спринты.
- `docs/06_engineering_and_cicd.md` — стандарты архитектуры, линтеры и CI/CD.

## 2. Неприкосновенные границы архитектуры
1. `sim-core` не имеет права зависеть от файловой системы, сети, БД, `tokio`, `tauri` или системных часов ОС.
2. Внутри горячего `CombatState` запрещены `HashMap`, `BTreeMap`, `String`, `Rc`, `Arc`, `Box<dyn Trait>` — использовать плоские массивы, индексы и `SmallVec`.
3. `ui/` не содержит боевых формул или парсеров — только отображение и взаимодействие через Tauri IPC.
4. Переносы строк — строго **LF** (Unix) во всех исходниках и конфигах.

## 3. Запреты в коде
- **Rust:** Запрещены `unsafe`, `.unwrap()`, `.expect()`, `panic!()`, `todo!()`, `unimplemented!()` в продакшн-коде (разрешено только в `#[cfg(test)]`). Запрещено обходить правила через `#[allow(clippy::...)]` без явной причины.
- **TypeScript:** Запрещены `any`, `@ts-ignore`, `@ts-expect-error` и небезопасные `!` (non-null assertion).
- **Тесты:** Никогда не подгоняй эталонные ожидания тестов под сломанный код; всегда проверяй формулу.

## 4. Обязательный Verification Gate перед завершением любой задачи
Задача считается завершенной **только** после успешного локального прогона:
- Rust: `cargo fmt --all -- --check && cargo clippy --workspace --all-targets -- -D warnings && cargo test --workspace`
- Frontend: `pnpm --filter ui lint && pnpm --filter ui typecheck && pnpm --filter ui test && pnpm --filter ui build`

## 5. Git и Коммиты
- Работать в ветках `feat/...`, `fix/...`, `docs/...`, `refactor/...`.
- Использовать **Conventional Commits** (`feat(sim-core): ...`, `fix(sim-dsl): ...`).