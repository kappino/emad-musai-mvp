PRAGMA journal_mode = WAL;
PRAGMA foreign_keys = ON;
PRAGMA busy_timeout = 5000;

CREATE TABLE IF NOT EXISTS curators (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    email TEXT NOT NULL UNIQUE COLLATE NOCASE,
    museum_id TEXT NOT NULL DEFAULT 'mann',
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
    museum_id TEXT NOT NULL DEFAULT 'mann',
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
    is_gap INTEGER NOT NULL DEFAULT 0,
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

CREATE TABLE IF NOT EXISTS curated_tours (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    museum_id TEXT NOT NULL DEFAULT 'mann',
    title TEXT NOT NULL,
    category TEXT NOT NULL DEFAULT 'Collezione', -- Collezione | Piano | Tema
    description TEXT NOT NULL DEFAULT '',
    estimated_minutes INTEGER NOT NULL DEFAULT 25,
    artwork_ids_json TEXT NOT NULL DEFAULT '[]',
    created_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS map_nodes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    museum_id TEXT NOT NULL DEFAULT 'mann',
    floor INTEGER NOT NULL DEFAULT 0,
    node_key TEXT NOT NULL,
    label TEXT NOT NULL,
    node_type TEXT NOT NULL DEFAULT 'room'
        CHECK (node_type IN ('room', 'entrance', 'stairs', 'elevator')),
    x REAL NOT NULL,
    y REAL NOT NULL,
    radius REAL NOT NULL DEFAULT 0.05,
    created_at TEXT NOT NULL,
    UNIQUE (museum_id, node_key)
);

CREATE TABLE IF NOT EXISTS map_edges (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    museum_id TEXT NOT NULL DEFAULT 'mann',
    from_node_id INTEGER NOT NULL,
    to_node_id INTEGER NOT NULL,
    weight REAL NOT NULL DEFAULT 10.0,
    requires_stairs INTEGER NOT NULL DEFAULT 0,
    FOREIGN KEY (from_node_id) REFERENCES map_nodes(id) ON DELETE CASCADE,
    FOREIGN KEY (to_node_id) REFERENCES map_nodes(id) ON DELETE CASCADE,
    UNIQUE (museum_id, from_node_id, to_node_id)
);


-- Versioni dei seed applicati: evita di riapplicare UPDATE editoriali a ogni startup.
CREATE TABLE IF NOT EXISTS seed_migrations (
    name TEXT PRIMARY KEY,
    applied_at TEXT NOT NULL
);


-- Fonte editoriale ufficiale: playlist MANN E.LIS.A. e relative tappe ordinate.
CREATE TABLE IF NOT EXISTS official_tours (
    id TEXT PRIMARY KEY,
    museum_id TEXT NOT NULL,
    title TEXT NOT NULL,
    source_type TEXT NOT NULL,
    source_url TEXT NOT NULL,
    source_language TEXT NOT NULL DEFAULT 'en',
    transcript_file TEXT NOT NULL,
    map_reference TEXT NOT NULL DEFAULT '',
    stop_count INTEGER NOT NULL CHECK (stop_count > 0),
    listed_video_duration_seconds INTEGER,
    created_at TEXT NOT NULL,
    updated_at TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS official_tour_stops (
    tour_id TEXT NOT NULL,
    sequence INTEGER NOT NULL CHECK (sequence > 0),
    artwork_id INTEGER NOT NULL,
    video_title TEXT NOT NULL,
    duration_seconds INTEGER CHECK (duration_seconds IS NULL OR duration_seconds > 0),
    transcript_key TEXT NOT NULL,
    transcript TEXT NOT NULL,
    source_video_url TEXT,
    map_marker_page INTEGER,
    map_marker_number INTEGER,
    map_mapping TEXT NOT NULL DEFAULT '',
    PRIMARY KEY (tour_id, sequence),
    UNIQUE (tour_id, artwork_id),
    FOREIGN KEY (tour_id) REFERENCES official_tours(id) ON DELETE CASCADE,
    FOREIGN KEY (artwork_id) REFERENCES artworks(id) ON DELETE RESTRICT
);

CREATE INDEX IF NOT EXISTS idx_official_tour_stops_artwork
    ON official_tour_stops (artwork_id);
