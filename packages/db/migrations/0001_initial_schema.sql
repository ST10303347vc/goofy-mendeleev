CREATE TABLE IF NOT EXISTS users (
  id UUID PRIMARY KEY,
  email TEXT UNIQUE NOT NULL,
  password_hash TEXT NOT NULL,
  display_name TEXT NOT NULL,
  timezone TEXT NOT NULL DEFAULT 'UTC',
  role TEXT NOT NULL DEFAULT 'user',
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS sessions (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  token_hash TEXT UNIQUE NOT NULL,
  expires_at TIMESTAMPTZ NOT NULL,
  revoked_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_sessions_user ON sessions(user_id);

CREATE TABLE IF NOT EXISTS user_balances (
  user_id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  task_points NUMERIC(78, 0) NOT NULL DEFAULT 0,
  weekly_workouts INTEGER NOT NULL DEFAULT 0,
  yearly_workouts INTEGER NOT NULL DEFAULT 0,
  daily_refresh_date TEXT,
  daily_workout_date TEXT,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS point_ledger (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  delta NUMERIC(78, 0) NOT NULL,
  source_kind TEXT NOT NULL,
  source_ref TEXT NOT NULL,
  idempotency_key TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_point_ledger_user ON point_ledger(user_id, id DESC);
CREATE UNIQUE INDEX IF NOT EXISTS idx_point_ledger_idem ON point_ledger(user_id, idempotency_key) WHERE idempotency_key IS NOT NULL;

CREATE TABLE IF NOT EXISTS user_settings (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  key TEXT NOT NULL,
  value TEXT NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, key)
);

CREATE TABLE IF NOT EXISTS tasks (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  legacy_id BIGINT,
  title TEXT NOT NULL,
  description TEXT,
  parent_id BIGINT REFERENCES tasks(id) ON DELETE CASCADE,
  completed BOOLEAN NOT NULL DEFAULT FALSE,
  progress REAL NOT NULL DEFAULT 0,
  repeat_interval TEXT,
  last_completed_at TEXT,
  is_priority BOOLEAN NOT NULL DEFAULT FALSE,
  completion_points INTEGER,
  goal TEXT,
  planned_day TEXT,
  deadline TEXT,
  source_url TEXT,
  duration_minutes INTEGER,
  race_points INTEGER NOT NULL DEFAULT 0,
  schedule_days TEXT,
  weekly_quota INTEGER,
  schedule_paused BOOLEAN NOT NULL DEFAULT FALSE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_tasks_user_parent ON tasks(user_id, parent_id);
CREATE INDEX IF NOT EXISTS idx_tasks_user_id ON tasks(user_id, id);

CREATE TABLE IF NOT EXISTS task_occurrences (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  task_id BIGINT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  occurrence_key TEXT NOT NULL,
  planned_day TEXT,
  status TEXT NOT NULL,
  completed_at TEXT,
  title TEXT NOT NULL,
  moved BOOLEAN NOT NULL DEFAULT FALSE,
  PRIMARY KEY (user_id, task_id, occurrence_key)
);
CREATE INDEX IF NOT EXISTS idx_task_occ_user_completed ON task_occurrences(user_id, completed_at);

CREATE TABLE IF NOT EXISTS task_step_drafts (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  task_id BIGINT NOT NULL REFERENCES tasks(id) ON DELETE CASCADE,
  request_id TEXT NOT NULL,
  fingerprint TEXT NOT NULL,
  added INTEGER NOT NULL,
  existing INTEGER NOT NULL,
  PRIMARY KEY (user_id, task_id, request_id)
);

CREATE TABLE IF NOT EXISTS habits (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  title TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('build', 'quit')),
  streak INTEGER NOT NULL DEFAULT 0,
  last_completed_at TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_habits_user ON habits(user_id, id);

CREATE TABLE IF NOT EXISTS habit_check_ins (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  habit_id BIGINT NOT NULL REFERENCES habits(id) ON DELETE CASCADE,
  date TEXT NOT NULL,
  PRIMARY KEY (user_id, habit_id, date)
);
CREATE INDEX IF NOT EXISTS idx_habit_checkins_user_date ON habit_check_ins(user_id, date);

CREATE TABLE IF NOT EXISTS water_logs (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  date TEXT NOT NULL,
  count INTEGER NOT NULL DEFAULT 0,
  partial_ml INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (user_id, date)
);

CREATE TABLE IF NOT EXISTS races (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  week_start TEXT NOT NULL,
  target INTEGER NOT NULL CHECK (target BETWEEN 1 AND 1000),
  starts_at TEXT NOT NULL,
  ends_at TEXT NOT NULL,
  paused_at TEXT,
  include_health BOOLEAN NOT NULL DEFAULT FALSE,
  PRIMARY KEY (user_id, week_start)
);

CREATE TABLE IF NOT EXISTS race_contributions (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  week_start TEXT NOT NULL,
  occurrence TEXT NOT NULL,
  kind TEXT NOT NULL,
  title TEXT NOT NULL,
  goal TEXT NOT NULL DEFAULT '',
  day TEXT NOT NULL,
  occurred_at TEXT NOT NULL,
  amount INTEGER NOT NULL,
  rule_version INTEGER NOT NULL DEFAULT 1,
  FOREIGN KEY (user_id, week_start) REFERENCES races(user_id, week_start) ON DELETE CASCADE
);
CREATE INDEX IF NOT EXISTS idx_race_contrib_occ ON race_contributions(user_id, occurrence, id DESC);
CREATE INDEX IF NOT EXISTS idx_race_contrib_week ON race_contributions(user_id, week_start, id);

CREATE TABLE IF NOT EXISTS training_completions (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  day TEXT NOT NULL,
  slot TEXT NOT NULL,
  title TEXT NOT NULL,
  kind TEXT NOT NULL,
  completed_at TEXT NOT NULL,
  plan_version INTEGER NOT NULL DEFAULT 5,
  planned_details JSONB NOT NULL DEFAULT '{}'::jsonb,
  status TEXT NOT NULL DEFAULT 'completed' CHECK (status IN ('completed', 'skipped')),
  PRIMARY KEY (user_id, day, slot)
);
CREATE INDEX IF NOT EXISTS idx_training_user_day ON training_completions(user_id, day DESC);

CREATE TABLE IF NOT EXISTS guided_lift_drafts (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  day TEXT NOT NULL,
  slot TEXT NOT NULL,
  revision BIGINT NOT NULL,
  previous_revision BIGINT NOT NULL DEFAULT 0,
  block JSONB NOT NULL,
  draft JSONB NOT NULL,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (user_id, day, slot)
);

CREATE TABLE IF NOT EXISTS bodyweight_logs (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  day TEXT NOT NULL,
  kg NUMERIC(6, 2) NOT NULL CHECK (kg >= 0.01 AND kg <= 1000),
  condition TEXT CHECK (condition IS NULL OR condition IN ('morning', 'other', 'unknown')),
  measured_time TEXT,
  PRIMARY KEY (user_id, day)
);

CREATE TABLE IF NOT EXISTS recovery_checkins (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  day TEXT NOT NULL,
  record JSONB NOT NULL DEFAULT '{}'::jsonb,
  PRIMARY KEY (user_id, day)
);

CREATE TABLE IF NOT EXISTS friday_freshness (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  day TEXT NOT NULL,
  score INTEGER NOT NULL CHECK (score BETWEEN 1 AND 5),
  PRIMARY KEY (user_id, day)
);

CREATE TABLE IF NOT EXISTS daily_reflections (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  date TEXT NOT NULL,
  note TEXT NOT NULL,
  PRIMARY KEY (user_id, date)
);

CREATE TABLE IF NOT EXISTS weekly_reviews (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  week_start TEXT NOT NULL,
  note TEXT NOT NULL,
  PRIMARY KEY (user_id, week_start)
);

CREATE TABLE IF NOT EXISTS shopping_items (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  level INTEGER NOT NULL CHECK (level BETWEEN 1 AND 10),
  points_required INTEGER NOT NULL,
  progress INTEGER NOT NULL DEFAULT 0,
  completed BOOLEAN NOT NULL DEFAULT FALSE
);
CREATE INDEX IF NOT EXISTS idx_shopping_user ON shopping_items(user_id, id);

CREATE TABLE IF NOT EXISTS todo_workouts (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  exercise_name TEXT NOT NULL,
  date_added TEXT NOT NULL,
  completed BOOLEAN NOT NULL DEFAULT FALSE
);
CREATE INDEX IF NOT EXISTS idx_todo_workouts_user ON todo_workouts(user_id, id);

CREATE TABLE IF NOT EXISTS imported_completions (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  external_id TEXT NOT NULL,
  completed_at TEXT NOT NULL,
  task_id BIGINT NOT NULL,
  occurrence TEXT NOT NULL,
  PRIMARY KEY (user_id, external_id, completed_at),
  UNIQUE (user_id, task_id, occurrence)
);

CREATE TABLE IF NOT EXISTS forgotten_imports (
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  fingerprint TEXT NOT NULL,
  PRIMARY KEY (user_id, fingerprint)
);

CREATE TABLE IF NOT EXISTS integrations (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  provider TEXT NOT NULL,
  nango_connection_id TEXT,
  encrypted_credentials TEXT,
  status TEXT NOT NULL DEFAULT 'disconnected',
  metadata JSONB NOT NULL DEFAULT '{}'::jsonb,
  last_sync_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE (user_id, provider)
);

CREATE TABLE IF NOT EXISTS agent_threads (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  channel TEXT NOT NULL DEFAULT 'web',
  external_thread_id TEXT,
  title TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_agent_threads_user ON agent_threads(user_id, updated_at DESC);

CREATE TABLE IF NOT EXISTS agent_messages (
  id UUID PRIMARY KEY,
  thread_id UUID NOT NULL REFERENCES agent_threads(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  role TEXT NOT NULL CHECK (role IN ('user', 'assistant', 'tool')),
  content TEXT NOT NULL,
  tool_calls JSONB,
  token_usage JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_agent_messages_thread ON agent_messages(thread_id, created_at ASC);

CREATE TABLE IF NOT EXISTS agent_action_drafts (
  id UUID PRIMARY KEY,
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  thread_id UUID REFERENCES agent_threads(id) ON DELETE SET NULL,
  action_type TEXT NOT NULL,
  payload JSONB NOT NULL,
  status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'applied', 'rejected', 'expired')),
  idempotency_key TEXT,
  result_message TEXT,
  expires_at TIMESTAMPTZ NOT NULL,
  applied_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_agent_drafts_user ON agent_action_drafts(user_id, status, created_at DESC);
CREATE UNIQUE INDEX IF NOT EXISTS idx_agent_drafts_idem ON agent_action_drafts(user_id, idempotency_key) WHERE idempotency_key IS NOT NULL;

CREATE TABLE IF NOT EXISTS jobs (
  id BIGSERIAL PRIMARY KEY,
  user_id UUID REFERENCES users(id) ON DELETE CASCADE,
  queue TEXT NOT NULL,
  payload JSONB NOT NULL DEFAULT '{}'::jsonb,
  status TEXT NOT NULL DEFAULT 'queued' CHECK (status IN ('queued', 'running', 'completed', 'failed')),
  attempts INTEGER NOT NULL DEFAULT 0,
  max_attempts INTEGER NOT NULL DEFAULT 5,
  run_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  locked_at TIMESTAMPTZ,
  last_error TEXT,
  idempotency_key TEXT UNIQUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX IF NOT EXISTS idx_jobs_claim ON jobs(queue, status, run_at);
