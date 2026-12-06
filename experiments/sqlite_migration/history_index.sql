-- Disposable, verified projection of the staged backup. Not an active store.
CREATE TABLE IF NOT EXISTS shadow_history_meta (
  singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
  source_fingerprint TEXT NOT NULL CHECK (length(source_fingerprint) = 64),
  projection_version INTEGER NOT NULL CHECK (projection_version = 1),
  row_count INTEGER NOT NULL CHECK (row_count >= 0)
);
CREATE TABLE IF NOT EXISTS shadow_history_row (
  -- Negated source ordinal keeps both cursor columns descending. Workout IDs
  -- are intentionally not unique: older versions could repeat them.
  source_order INTEGER PRIMARY KEY CHECK (source_order <= 0),
  local_day TEXT NOT NULL CHECK (length(local_day) = 10),
  workout_id TEXT NOT NULL CHECK (length(workout_id) > 0),
  total_reps INTEGER NOT NULL CHECK (total_reps > 0)
);
CREATE INDEX IF NOT EXISTS shadow_history_by_day
  ON shadow_history_row(local_day DESC, source_order DESC);
