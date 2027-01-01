# Genshin Rotation Optimizer

![CI](https://github.com/shlyapaaa/genshin-rot-opt/actions/workflows/ci.yml/badge.svg)
![Rust](https://img.shields.io/badge/Rust-1.95%2B-orange?logo=rust)
![Tauri](https://img.shields.io/badge/Tauri-v2-24C8DB?logo=tauri)
![License](https://img.shields.io/badge/License-MIT-blue)

Десктопное приложение для **точного моделирования боя** и **автоматического поиска оптимальных ротаций** в *Genshin Impact* с учетом скрытых внутриигровых механик, сетевого пинга, FPS, энергетики и устойчивости к ошибкам исполнения.

---

## Ключевые возможности

* **Дискретно-событийный движок (`sim-core`):** целочисленная точность времени до микросекунд (`TimeUs`), квантование кадров под выбранный FPS (`30 / 60 / 120 / 240 / 360+`), задержка смены персонажа (`90ms + ping`), две оси времени для **Hitlag**, стамина, `0.8s` КД двойного дэша и все отмены анимаций (`Dash`, `Jump`, `Walk`).
* **Актуальная боевая математика (v5.2–7.3+):**
  * Полная **Elemental Gauge Theory (EGT)**, таблицы ICD, снэпшоты и динамические модификаторы.
  * Поддержка уровней **95 / 100**, обновленных коэффициентов трансформативных реакций, **Лунных реакций** (*Lunar-Charged, Lunar-Bloom, Lunar-Crystallize*, `Elevation`, `Moonsign`) и **Звездных реакций** (*Stellar-Conduct / Polestar Field*, *Stellar Swirl*).
  * Кастомные ресурсы ульты (`StandardEnergy`, `FightingSpirit`, `SerpentSubtlety`).
* **Умный поиск ротаций (`sim-optimizer`):** гибрид **MCTS с Receding Horizon** + локальной шлифовки кэнселов/таймингов и **Монте-Карло стресс-теста** на устойчивость к джиттеру пинга и рук.
* **Режимы боя:** бесконечный устойчивый цикл (*Бездна*) и бой на время с `0` стартовой энергии (*Мрачный натиск*).
* **Аналитика и DSL:** двусторонняя нотация ротаций (`2N2D N3W`), DAW-таймлайн с полосками баффов и аур, инспектор формул каждого тика, KQMS-генератор и импорт `GOOD`.

---

## Архитектура проекта

```text
genshin-rot-opt/
├── crates/
│   ├── sim-core/        # Чистое боевое ядро (DES, EGT, Hitlag, формулы; без IO/БД)
│   ├── sim-data/        # Справочники контента, генератор KQMS, парсер GOOD
│   ├── sim-dsl/         # Парсер и компрессор строковых ротаций (AST <-> DSL)
│   ├── sim-optimizer/   # MCTS (Receding Horizon), Local Refine, Stress Test
│   └── sim-storage/     # Абстракция хранения (StorageRepository) + SQLite
├── src-tauri/           # Tauri v2 хост (IPC-команды, потоки, стриминг прогресса)
├── ui/                  # Frontend (React + TypeScript + Tailwind CSS v4 + Biome)
├── docs/                # Полная техническая спецификация проекта
├── justfile             # Единые кросс-платформенные команды запуска и проверок
└── AGENTS.md            # Регламент и инварианты для разработки с ИИ-агентами
```

---

## Требования и Быстрый старт

### 1. Предварительные требования
* **Rust** `1.95+` (через `rustup`, с компонентами `clippy` и `rustfmt`)
* **Node.js** `24+` и **pnpm** `12+`
* **just** (опционально, для удобного запуска команд):
  * Windows: `winget install --id Casey.Just --exact`
  * macOS: `brew install just`
  * Linux: `cargo install just` (или через пакетный менеджер)
* **Системные зависимости Tauri v2:**
  * *Windows:* Visual Studio C++ Build Tools (компонент *Desktop development with C++*) и WebView2 (встроен в Windows 10/11).
  * *Ubuntu / Debian:*
    ```bash
    sudo apt-get update
    sudo apt-get install -y libwebkit2gtk-4.1-dev libappindicator3-dev librsvg2-dev patchelf xdg-utils
    ```
  * *macOS:* Xcode Command Line Tools (`xcode-select --install`).

### 2. Установка и запуск

```bash
# 1. Клонировать репозиторий
git clone https://github.com/shlyapaaa/genshin-rot-opt.git
cd genshin-rot-opt

# 2. Настроить окружение, JS-зависимости и Git-хуки (Lefthook)
just setup

# 3. Запустить приложение в режиме разработки
just dev
```

---

## Основные команды (`just --list`)

| Команда | Описание |
| :--- | :--- |
| `just dev` | Запуск десктопного окна Tauri + Vite HMR |
| `just ui` | Запуск только фронтенда в браузере |
| `just check` | Полная проверка: `fmt`, `clippy`, `biome`, `tsc`, тесты и сборка UI |
| `just fmt` | Автоформатирование кода (Rust + TypeScript) |
| `just test` | Запуск всех тестов (Rust workspace + UI) |
| `just build` | Production-сборка инсталлятора Tauri |

*(Без `just` все команды доступны напрямую через `pnpm dev`, `cargo test --workspace` и т.д.).*

---

## Документация

Вся архитектура, математика и процессы описаны в папке [`docs/`](docs/):
1. [`01_product_and_architecture.md`](docs/01_product_and_architecture.md) — цели, режимы, workspace-архитектура, хранилище и DSL.
2. [`02_combat_engine_spec.md`](docs/02_combat_engine_spec.md) — модель времени, пинг/FPS, Hitlag, формулы урона (v5.2–7.3+), EGT, энергия и KQMS.
3. [`03_rust_data_model.md`](docs/03_rust_data_model.md) — Data-Oriented структуры Rust, хуки и IPC-контракты.
4. [`04_optimizer_and_validation.md`](docs/04_optimizer_and_validation.md) — `Legal Action Masking`, MCTS с Receding Horizon, дожим и стресс-тест.
5. [`05_ui_testing_roadmap.md`](docs/05_ui_testing_roadmap.md) — интерфейс, DAW-таймлайн, верификация с `gcsim` и спринты.
6. [`06_engineering_and_cicd.md`](docs/06_engineering_and_cicd.md) — стандарты чистого кода, линтеры, CI/CD и работа с ИИ-агентами.