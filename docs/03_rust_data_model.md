# 03. Спецификация структур данных Rust, Схема контента и IPC-контракты

**Версия документа:** 1.0  
**Модули:** `sim-core`, `sim-data`, `sim-dsl`, `src-tauri` (IPC)

---

## 1. Архитектурные принципы модели данных (Data-Oriented Rust)

Так как оптимизатор (MCTS + Локальный поиск) обязан клонировать состояние боя сотни тысяч раз в секунду, ядро строится вокруг жесткого разделения данных на два слоя:

1. **Холодный контекст (`SimContext` — Read-Only, не клонируется):**
   Хранит все справочники (фреймдату персонажей, скейлы талантов, конфиг билдов, настройки пинга/FPS, параметры врага). Передается в симулятор по неизменяемой ссылке `&SimContext`. Не выделяет память во время поиска.
2. **Горячее состояние (`CombatState` — Mutable, клонируется мгновенно):**
   Хранит только изменяемые в бою данные (время, очередь ближайших событий, ауры, баффы, энергию, КД, счетчики).
   * **Запрещено внутри `CombatState`:** `HashMap`, `BTreeMap`, `String`, `Rc`, `Arc`, `Box<dyn Trait>`, сложные времена жизни `'a`.
   * **Вместо этого используются:** фиксированные массивы `[T; 4]`, стековые векторы (`ArrayVec` или `SmallVec`), числовые индексы (`CharIdx = u8`, `BuffId = u16`, `SnapId = u16`) и `enum`.

---

## 2. Горячее состояние боя (`CombatState`)

```rust
pub type TimeUs = u64;
pub type CharIdx = u8;   // 0..3
pub type EnemyIdx = u8;  // 0 (в v1.0), расширяемо до N целей
pub type SnapId = u16;

#[derive(Clone)]
pub struct CombatState {
    /// Текущее глобальное время симуляции (микросекунды)
    pub time_us: TimeUs,
    /// Индекс активного персонажа на поле (0..3)
    pub active_char: CharIdx,
    /// Время последней успешной смены персонажа (для 1.0s Swap CD)
    pub last_swap_us: TimeUs,
    /// Момент, когда текущий персонаж сможет начать следующее действие (анимация/свап)
    pub action_ready_us: TimeUs,
    /// Окна ранних кэнселов для текущей запущенной анимации (если есть)
    pub current_cancels: Option<CancelWindowsState>,

    /// Состояние 4 персонажей отряда
    pub team: [CharacterState; 4],
    /// Партийные состояния (Moonsign, Stellar Radiance, Hexerei, Резонансы)
    pub party_state: PartySynergyState,
    /// Стамина и история дэшей (для 0.8s КД двойного дэша)
    pub stamina: StaminaState,

    /// Цели (в v1.0 используется enemies[0])
    pub enemies: [EnemyState; 1],

    /// Очередь событий DES (обычно содержит 5..35 активных будущих событий)
    pub events: EventQueue,
    /// Активные баффы и дебаффы
    pub buffs: ActiveBuffList,
    /// Активные призывные объекты (Оз, Пиронадо, Polestar Field, Stellar Vortex, Void Rifts)
    pub deployables: DeployableList,
    /// Замороженные слепки статов (для Snapshotting)
    pub snapshots: SnapshotPool,
    /// Трекер ICD по парам (персонаж, группа, враг)
    pub icd: IcdTracker,

    /// Агрегированные метрики урона (обновляются инкрементально)
    pub metrics: CombatMetrics,
    /// Буфер детального лога (Some(...) только при финальной отрисовке в UI, None при поиске!)
    pub trace: Option<Vec<TraceEvent>>,
}
```

> **Инженерный трюк с `EventQueue` и Hitlag:**  
> В типичный момент боя в очереди DES лежит от `5` до `35` будущих событий. При таком маленьком размере плоский `SmallVec<[ScheduledEvent; 32]>` (или отсортированный `Vec` с бинарным поиском) работает **быстрее** `BinaryHeap` за счет кэша процессора L1 — а главное, позволяет при `Hitlag` элементарно сдвинуть `time_us += delta` у нужных событий за один проход цикла без «ленивого удаления»!

---

## 3. Ключевые доменные структуры `sim-core`

### 3.1 Состояние персонажа и кастомные ресурсы

```rust
#[derive(Clone)]
pub struct CharacterState {
    /// Ресурс для взрыва стихий (стандартная энергия или уникальная шкала)
    pub burst_resource: BurstResource,
    /// Время, когда откатится следующий заряд E (поддержка 2+ зарядов)
    pub skill_cd_ready_us: [TimeUs; 2],
    pub skill_charges: u8,
    /// Время отката Q
    pub burst_cd_ready_us: TimeUs,

    /// Текущий индекс в цепочке обычных атак (0 = нет, 1 = N1, 2 = N2...)
    pub combo_step: u8,
    pub combo_reset_at_us: TimeUs,

    /// Время, до которого персонаж находится в Hitlag
    pub hitlag_until_us: TimeUs,

    /// Слоты для локальных стаков/таймеров способностей персонажа (напр. стаки инфузии, Войд-рифты)
    pub custom_counters: [f32; 4],
    pub custom_timers_us: [TimeUs; 4],

    /// Временная метка последнего наложения элемента (для 5-сек окна вклада Lunar / Stellar)
    pub last_elem_apply_us: TimeUs,
}

#[derive(Clone, Copy, Debug)]
pub enum BurstResource {
    StandardEnergy { current: f32, max: f32 },
    FightingSpirit { current: f32 },        // Мавуика (0..200, min 100)
    SerpentSubtlety { current: f32 },       // Скирк (0..100, min 50)
}
```

### 3.2 Стамина, Окна кэнселов и Сетевой пинг

```rust
#[derive(Clone, Copy)]
pub struct StaminaState {
    pub current: f32,             // 0.0 .. 240.0
    pub regen_resume_us: TimeUs,  // time_spent + 1_200_000
    pub last_update_us: TimeUs,
    /// Метки двух последних дэшей для проверки 0.8s Double Dash CD
    pub last_dashes_us: [TimeUs; 2],
}

#[derive(Clone, Copy)]
pub struct CancelWindowsState {
    pub owner: CharIdx,
    pub action: ActionKind,
    pub started_us: TimeUs,
    pub cancel_dash_us: TimeUs,
    pub cancel_jump_us: TimeUs,
    pub cancel_walk_us: TimeUs,
    pub cancel_skill_us: TimeUs,
    pub chain_next_us: Option<TimeUs>,
    pub full_end_us: TimeUs,
}
```

### 3.3 Враг и Слои элементальных аур

```rust
#[derive(Clone)]
pub struct EnemyState {
    pub level: u8,
    pub base_res: [f32; 8], // По стихиям: Pyro, Hydro, Electro, Cryo, Dendro, Anemo, Geo, Phys
    pub is_freezable: bool,
    pub hitlag_until_us: TimeUs,
    /// Активные слои аур (поддержка EC, Quicken, Freeze одновременно)
    pub auras: smallvec::SmallVec<[AuraLayer; 6]>,
}

#[derive(Clone, Copy)]
pub struct AuraLayer {
    pub element: Element,
    pub gauge: f32,              // Текущее количество единиц (с учетом 0.8x tax)
    pub decay_rate_per_s: f32,   // Скорость спада в единицах/сек
    pub last_decay_us: TimeUs,   // Момент последнего пересчета затухания
    pub is_frozen_layer: bool,   // Специальный слой Freeze
    pub is_quicken_layer: bool,  // Специальный слой Quicken
}
```

### 3.4 Баффы, Часы (Clocks) и События DES

```rust
#[derive(Clone, Copy, PartialEq, Eq)]
pub enum ClockType {
    Global,
    ActorHitlag(CharIdx),
    TargetHitlag(EnemyIdx),
}

#[derive(Clone)]
pub struct BuffInstance {
    pub key: BuffKey,            // Уникальный ключ для Refresh / Stacking
    pub source_char: CharIdx,
    pub target: BuffTarget,      // Character(idx) | Party | Enemy(idx)
    pub clock: ClockType,
    pub expires_us: TimeUs,      // Сдвигается при Hitlag, если не Global!
    pub modifier_class: ModifierClass, // StaticStat | DynamicDirect
    pub stat: StatType,
    pub value: f32,
    pub stacks: u8,
    pub max_stacks: u8,
}

#[derive(Clone)]
pub struct ScheduledEvent {
    pub id: u64,
    pub time_us: TimeUs,
    pub clock: ClockType,
    pub kind: EventKind,
}

#[derive(Clone)]
pub enum EventKind {
    ActionHit {
        char_idx: CharIdx,
        hit_spec_id: u16,
        snap_id: Option<SnapId>,
    },
    ServerConfirmedTrigger {
        char_idx: CharIdx,
        trigger_id: u16,
    },
    ActionFinished { char_idx: CharIdx },
    SwapCompleted { to_char: CharIdx },
    DeployableTick { deploy_id: u16 },
    ParticleArrived {
        element: Option<Element>, // None = бесцветная
        amount: f32,
        is_orb: bool,
    },
    ElectroChargedTick { enemy_idx: EnemyIdx },
    LunarCloudTick { enemy_idx: EnemyIdx },
    StellarVortexExplode { deploy_id: u16 },
}
```

---

## 4. Слой данных и гибридное описание персонажей (`sim-data`)

Чтобы не писать дублирующий код на каждого из 100+ персонажей и при этом без костылей поддерживать сложнейшие механики, применяется **гибридный подход (Декларативный JSON + Типизированные Хуки)**:

1. **Декларативный уровень (JSON/TOML-профиль персонажа):**
   * Базовые статы роста (1..100 уровни), энергия ульты, КД навыков.
   * Таблицы фреймдаты всех действий (`N1..N5`, `CA`, `E`, `hE`, `Q`, `Plunge`): сдвиги ударов, значения `hitlag_us`, `gauge_units`, `icd_group`, окна кэнселов `Dash/Jump/Walk/Skill`.
   * Простые баффы и модификаторы (например, `OnBurstCast -> ApplyPartyBuff(ATK +20%, 12s, Global)`).
2. **Уникальная логика талантов/созвездий (`KitHookId` enum):**
   * Вместо медленных виртуальных вызовов `Box<dyn CharacterKit>` в горячем цикле, `CharacterDef` содержит перечисление `hooks: SmallVec<[KitHookId; 8]>`, а `sim-core` обрабатывает их через быстрый `match`:
     * `BennettBurstField` (лечение/конвертация в ATK бафф только при HP > 70% и тиках поля);
     * `FurinaFanfare` (подсчет изменений % HP и динамический бафф DMG%);
     * `MavuikaFightingSpirit` (конвертация трат Nightsoul и NA в Боевой дух);
     * `SkirkVoidRifts` (спавн разрывов раз в 2.5с от Крио-реакций, поглощение при hE/Q);
     * `PolestarFieldController` (логика стаков SSC и механика *Polestar Dragging* в окне 2.5с);
     * `ArtifactVV4pc`, `ArtifactNoblesse4pc`, `WeaponFavonius` и т.д.

### Схема входного конфига симуляции (`SimContext`)

```rust
pub struct SimConfig {
    pub mode: CombatMode,
    pub ping_ms: u32,
    pub target_fps: u32,
    pub distance_m: f32,
    pub particle_rng: ParticleMode, // ConservativeMin | ExpectedMean | MonteCarlo
    pub enemy: EnemyTemplate,
}

pub enum CombatMode {
    InfiniteLoop {
        warmup_cycles: u8, // 1..2
        max_cycle_sec: f32,
    },
    FixedDuration {
        duration_sec: f32,     // напр. 120.0 для Натиска
        start_zero_energy: bool,
        target_hp: Option<f64>, // для режима Time-To-Kill
    },
}
```

---

## 5. Контракты IPC: Rust $\leftrightarrow$ TypeScript (`src-tauri`)

Для исключения рассинхронизации типов между бэкендом и фронтендом все структуры на границе IPC помечаются макросом автоматической генерации TypeScript-интерфейсов (`specta` / `tauri-specta`).

### 5.1 Синхронные/быстрые команды (Invoke)
* `get_catalog() -> CatalogDto` — список доступных персонажей, оружий, сетов артефактов для UI.
* `generate_kqms_build(req: KqmsBuildRequestDto) -> CharacterBuildDto` — расчет статов с учетом целевого `ER%` и правил KQMS.
* `import_good_json(raw_json: String) -> Vec<CharacterBuildDto>` — импорт персонажей/артефактов из формата GOOD.
* `parse_dsl(team: [String; 4], dsl: String) -> Result<Vec<ActionStepDto>, DslParseErrorDto>` — валидация текстовой ротации в песочнице.
* `simulate_rotation(preset: TeamPresetDto, steps: Vec<ActionStepDto>) -> SimulationResultDto` — одиночный прогон с полным `TraceLog` (время выполнения ~0.2–1.0 мс!).
* `storage_*` — CRUD операции с пресетами и историей запусков через `StorageRepository`.

### 5.2 Долгий поиск и стриминг прогресса (Background Job + Channel)
* `start_optimization(req: OptJobRequestDto, on_progress: Channel<OptProgressDto>) -> JobId`
* `cancel_optimization(job_id: JobId)`

```typescript
// Генерируемый TypeScript контракт прогресса (tauri-specta)
export interface OptProgressDto {
  jobId: string;
  phase: 'MCTS' | 'LocalRefine' | 'StressTest' | 'Completed';
  iterationsDone: number;
  elapsedMs: number;
  bestExpectedDps: number;
  bestStabilityScore: number; // 0..100%
  convergenceHistory: Array<{ elapsedMs: number; dps: number }>;
  topCandidates: Array<RotationSummaryDto>;
}
```

### 5.3 Структура `SimulationResultDto` для DAW-Таймлайна
При нажатии на любую найденную ротацию (или редактировании в песочнице) UI получает подробный срез для отрисовки:
* `dslString: string` — автоматически сжатая строка (напр. `Skirk hE 2N2D N3W`).
* `totalDamage: number`, `dps: number`, `durationSec: number`.
* `damageBreakdown`: разбивка по персонажам, источникам (NA/E/Q/Reaction) и типам реакций (Classic/Lunar/Stellar).
* `timelineBlocks`: массив блоков `[charIdx, action, startMs, hitMs, endMs, hitlagMs, swapPingMs]` для 4 дорожек.
* `buffSpans`: полоски активности баффов `[buffName, ownerIdx, startMs, endMs, isSnapshotted]`.
* `auraSamples`: временные точки/интервалы статусов на боссе `[element, startMs, endMs, peakGauge]`.
* `energySeries`: точки ресурсов `[timeMs, char0..char3]` для графика энергии / Fighting Spirit / Serpent's Subtlety.
* `fragilityWarnings`: предупреждения от стресс-теста (`[timeMs, severity, message]`, напр. *«Окно Вейпа 35 мс — срывается при пинге +20 мс»*).