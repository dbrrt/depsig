pub const statements = [_][]const u8{
    \\CREATE TABLE IF NOT EXISTS project_version (
    \\  id INTEGER PRIMARY KEY,
    \\  name TEXT NOT NULL,
    \\  version TEXT NOT NULL,
    \\  description TEXT,
    \\  is_current INTEGER NOT NULL,
    \\  has_sbom INTEGER NOT NULL DEFAULT 0,
    \\  created_at INTEGER NOT NULL,
    \\  UNIQUE(name, version)
    \\)
    ,
    \\CREATE UNIQUE INDEX IF NOT EXISTS one_current
    \\  ON project_version(name) WHERE is_current = 1
    ,
    \\CREATE TABLE IF NOT EXISTS component (
    \\  id INTEGER PRIMARY KEY,
    \\  project_version_id INTEGER NOT NULL REFERENCES project_version(id) ON DELETE CASCADE,
    \\  identity TEXT NOT NULL,
    \\  grp TEXT,
    \\  name TEXT NOT NULL,
    \\  version TEXT NOT NULL,
    \\  purl TEXT,
    \\  package_purl TEXT,
    \\  match_version TEXT NOT NULL,
    \\  cpe TEXT,
    \\  internal INTEGER NOT NULL,
    \\  UNIQUE(project_version_id, identity)
    \\)
    ,
    \\CREATE TABLE IF NOT EXISTS vulnerability (
    \\  id TEXT PRIMARY KEY,
    \\  aliases_json TEXT NOT NULL,
    \\  severity TEXT NOT NULL,
    \\  affected_json TEXT NOT NULL,
    \\  cpes_json TEXT NOT NULL
    \\)
    ,
    \\CREATE TABLE IF NOT EXISTS finding (
    \\  id INTEGER PRIMARY KEY,
    \\  project_version_id INTEGER NOT NULL REFERENCES project_version(id) ON DELETE CASCADE,
    \\  component_identity TEXT NOT NULL,
    \\  vulnerability_id TEXT NOT NULL,
    \\  severity TEXT NOT NULL,
    \\  aliases_json TEXT NOT NULL,
    \\  state TEXT NOT NULL,
    \\  justification TEXT,
    \\  note TEXT,
    \\  UNIQUE(project_version_id, component_identity, vulnerability_id)
    \\)
    ,
    \\CREATE TABLE IF NOT EXISTS triage_history (
    \\  id INTEGER PRIMARY KEY,
    \\  finding_id INTEGER NOT NULL REFERENCES finding(id) ON DELETE CASCADE,
    \\  actor_credential_id INTEGER NOT NULL,
    \\  at INTEGER NOT NULL,
    \\  from_state TEXT NOT NULL,
    \\  to_state TEXT NOT NULL,
    \\  justification TEXT,
    \\  note TEXT
    \\)
    ,
    \\CREATE TABLE IF NOT EXISTS credential (
    \\  id INTEGER PRIMARY KEY,
    \\  role TEXT NOT NULL,
    \\  token_hash TEXT NOT NULL UNIQUE,
    \\  revoked INTEGER NOT NULL DEFAULT 0
    \\)
    ,
    \\CREATE INDEX IF NOT EXISTS idx_component_project ON component(project_version_id)
    ,
    \\CREATE INDEX IF NOT EXISTS idx_finding_project ON finding(project_version_id)
    ,
    \\CREATE INDEX IF NOT EXISTS idx_history_finding ON triage_history(finding_id)
    ,
};
