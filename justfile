# Кросс-платформенная настройка оболочки: PowerShell на Windows, Bash на Linux/macOS
[windows]
set shell := ["powershell.exe", "-NoLogo", "-Command"]

[unix]
set shell := ["bash", "-euo", "pipefail", "-c"]

# Команда по умолчанию (`just` без аргументов) выводит красивое меню
[private]
default:
    @just --list

# ========================
# Установка и окружение
# ========================

# Первичная настройка проекта: компоненты Rust, JS-зависимости и Git-хуки
[group: 'setup']
setup:
    rustup component add clippy rustfmt
    pnpm install
    pnpm exec lefthook install

# (Только Ubuntu/Debian) Показать команду установки системных библиотек для Tauri v2
[group: 'setup']
[unix]
setup-linux-deps:
    sudo apt-get update && sudo apt-get install -y libwebkit2gtk-4.1-dev libappindicator3-dev librsvg2-dev patchelf xdg-utils

# Установить опциональные утилиты (cargo-deny для аудита зависимостей)
[group: 'setup']
install-tools:
    cargo install cargo-deny --locked

# Проверить версии всех инструментов окружения
[group: 'setup']
doctor:
    rustc --version
    cargo --version
    cargo clippy --version
    node -v
    pnpm -v
    just --version

# ========================
# Разработка и сборка
# ========================

# Запустить десктопное приложение (Tauri v2 + Vite HMR)
[group: 'dev']
dev:
    pnpm dev

# Запустить только UI в браузере (для быстрой верстки без пересборки Rust)
[group: 'dev']
ui:
    pnpm --filter ui dev

# Собрать production-версию UI и десктопный инсталлятор Tauri
[group: 'dev']
build:
    pnpm build

# ========================
# Проверки качества (CI Gate)
# ========================

# Полная проверка всего проекта (то же самое, что крутится в GitHub CI)
[group: 'quality']
check: fmt-check lint test build-ui

# Автоматически отформатировать Rust и исправить стиль UI (Biome)
[group: 'quality']
fmt:
    cargo fmt --all
    pnpm --filter ui lint:fix

# Проверить форматирование без изменения файлов
[group: 'quality']
fmt-check:
    cargo fmt --all -- --check

# Прогнать все линтеры (Clippy + Biome + TypeScript strict)
[group: 'quality']
lint:
    cargo clippy --workspace --all-targets -- -D warnings
    pnpm --filter ui lint
    pnpm --filter ui typecheck

# Собрать только production-бандл фронтенда
[group: 'quality']
build-ui:
    pnpm --filter ui build

# Аудит лицензий и уязвимостей (требует cargo-deny)
[group: 'quality']
audit:
    cargo deny check

# ========================
# Тесты и очистка
# ========================

# Запустить все тесты (Rust workspace + UI)
[group: 'test']
test:
    cargo test --workspace
    pnpm --filter ui test

# Быстрый прогон тестов только боевого ядра (sim-core)
[group: 'test']
test-core:
    cargo test -p sim-core

# Быстрый прогон тестов оптимизатора (sim-optimizer)
[group: 'test']
test-opt:
    cargo test -p sim-optimizer

# Очистить артефакты сборки
[group: 'clean']
clean:
    cargo clean