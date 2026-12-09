PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;
PRAGMA busy_timeout = 5000;

CREATE TABLE IF NOT EXISTS curators (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    email TEXT NOT NULL UNIQUE COLLATE NOCASE,
    password_hash TEXT NOT NULL,
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS sessions (
    token_hash TEXT PRIMARY KEY,
    curator_id INTEGER NOT NULL,
    created_at TEXT NOT NULL,
    expires_at TEXT NOT NULL,
    FOREIGN KEY (curator_id) REFERENCES curators(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS artworks (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    code TEXT NOT NULL UNIQUE,
    title TEXT NOT NULL,
    artist TEXT NOT NULL,
    period TEXT NOT NULL,
    floor INTEGER NOT NULL DEFAULT 0,          -- 0 = Piano Terra, 1 = Primo Piano
    floor_label TEXT NOT NULL DEFAULT 'Piano Terra',
    room TEXT NOT NULL,
    room_order INTEGER NOT NULL DEFAULT 1,
    map_x REAL NOT NULL DEFAULT 0.5,           -- 0.0..1.0 coordinata X planimetria
    map_y REAL NOT NULL DEFAULT 0.5,           -- 0.0..1.0 coordinata Y planimetria
    status TEXT NOT NULL DEFAULT 'exhibited' CHECK (status IN ('exhibited', 'on_loan', 'restoration')),
    status_note TEXT NOT NULL DEFAULT '',
    summary TEXT NOT NULL,
    description TEXT NOT NULL,
    image_url TEXT NOT NULL DEFAULT '',
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS visitor_questions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    artwork_id INTEGER NOT NULL,
    question TEXT NOT NULL,
    answer TEXT NOT NULL,
    language TEXT NOT NULL DEFAULT 'it',
    tone TEXT NOT NULL DEFAULT 'standard',
    llm_provider TEXT NOT NULL DEFAULT 'groq',
    llm_model TEXT NOT NULL DEFAULT '',
    latency_ms INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL,
    FOREIGN KEY (artwork_id) REFERENCES artworks(id) ON DELETE CASCADE
);

CREATE TABLE IF NOT EXISTS llm_metrics (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    task_type TEXT NOT NULL,                   -- ask_guide | curator_draft | doubts_summary
    provider TEXT NOT NULL,
    model TEXT NOT NULL,
    latency_ms INTEGER NOT NULL,
    prompt_tokens INTEGER NOT NULL DEFAULT 0,
    completion_tokens INTEGER NOT NULL DEFAULT 0,
    created_at TEXT NOT NULL
);
