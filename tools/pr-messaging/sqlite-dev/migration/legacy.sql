-- Physical source keys preserve competing claims to the same logical identity.
CREATE TABLE inventory(revision TEXT PRIMARY KEY, digest TEXT NOT NULL, policy TEXT NOT NULL) STRICT;
CREATE TABLE artifacts(
  slot TEXT PRIMARY KEY, kind TEXT NOT NULL, host TEXT NOT NULL,
  raw BLOB NOT NULL, sha256 TEXT NOT NULL, disposition TEXT NOT NULL
  CHECK(disposition IN ('REVIEW','QUARANTINE','DUPLICATE','SPOOL','HISTORY','RETIRED','HELD','EVIDENCE')),
  reasons TEXT NOT NULL
) STRICT;
CREATE TABLE legacy(
  slot TEXT PRIMARY KEY REFERENCES artifacts, message TEXT, dispatch TEXT, parent TEXT,
  task TEXT, machine TEXT, state TEXT, payload_hash TEXT, method TEXT,
  receipt TEXT, result TEXT, closure TEXT, budget INTEGER, used INTEGER
) STRICT;
CREATE INDEX message_lookup ON legacy(message COLLATE NOCASE);
CREATE INDEX dispatch_lookup ON legacy(dispatch COLLATE NOCASE);
CREATE TABLE evidence(
  slot TEXT REFERENCES artifacts, ordinal INTEGER, message TEXT, attempt TEXT,
  phase TEXT NOT NULL, body TEXT NOT NULL, PRIMARY KEY(slot,ordinal)
) STRICT;
CREATE INDEX exact_pair ON evidence(message,attempt);
CREATE TABLE veto(
  host TEXT, task TEXT COLLATE NOCASE, message TEXT, attempt TEXT,
  reason TEXT NOT NULL, PRIMARY KEY(host,task,message,attempt,reason)
) STRICT;
