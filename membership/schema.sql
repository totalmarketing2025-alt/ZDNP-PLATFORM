-- Run only in a dedicated membership database, not e-Podnesoci.
CREATE TABLE IF NOT EXISTS membership_registrations (
  id TEXT PRIMARY KEY,
  first_name TEXT NOT NULL,
  last_name TEXT NOT NULL,
  city TEXT NOT NULL,
  region TEXT NOT NULL CHECK(region IN ('north','east','west','south')),
  age INTEGER NOT NULL CHECK(age BETWEEN 19 AND 120),
  referral TEXT NOT NULL CHECK(referral IN ('social','website','friend','media','event','other')),
  consent_version TEXT NOT NULL,
  created_at TEXT NOT NULL DEFAULT (strftime('%Y-%m-%dT%H:%M:%fZ','now')),
  status TEXT NOT NULL DEFAULT 'active' CHECK(status IN ('active','revoked'))
);
CREATE INDEX IF NOT EXISTS membership_status_region ON membership_registrations(status,region);
