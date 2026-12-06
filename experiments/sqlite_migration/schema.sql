-- Shadow-only store. Never represents the active workout repository.
CREATE TABLE IF NOT EXISTS migration_base (
  singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
  fingerprint TEXT NOT NULL CHECK (length(fingerprint) = 64),
  source_version INTEGER NOT NULL CHECK (source_version IN (1, 2))
);
CREATE TABLE IF NOT EXISTS migration_value (
  source_key TEXT PRIMARY KEY NOT NULL CHECK (source_key IN (
    'flexoes_pro_training_state_v2', 'flexoes_pro_history_v1',
    'flexoes_pro_natal_v1', 'flexoes_pro_gamification_v1',
    'flexoes_pro_workout_draft_v1'
  )),
  original BLOB NOT NULL CHECK (typeof(original) = 'blob')
);
