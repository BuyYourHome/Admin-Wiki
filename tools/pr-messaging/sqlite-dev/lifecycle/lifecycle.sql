CREATE TABLE processing(
 msg TEXT PRIMARY KEY REFERENCES messages(id),
 attempt TEXT NOT NULL UNIQUE REFERENCES attempts(id),
 actor TEXT NOT NULL, principal TEXT NOT NULL, started INTEGER NOT NULL,
 receipt_hash TEXT NOT NULL
);
CREATE TABLE outcomes(
 parent TEXT PRIMARY KEY REFERENCES processing(msg),
 reply TEXT NOT NULL UNIQUE REFERENCES messages(id),
 outcome TEXT NOT NULL CHECK(outcome IN ('Completed','Failed')),
 summary TEXT NOT NULL, evidence TEXT NOT NULL, blocker TEXT NOT NULL,
 actor TEXT NOT NULL, principal TEXT NOT NULL, finished INTEGER NOT NULL
);
CREATE INDEX work_by_recipient ON messages(dest,state,created,id);
