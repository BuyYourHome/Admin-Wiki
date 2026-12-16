CREATE TABLE source(kind TEXT CHECK(kind IN ('records','spool')),id TEXT,raw BLOB,digest TEXT,method TEXT,PRIMARY KEY(kind,id));
CREATE TABLE message(id TEXT COLLATE NOCASE PRIMARY KEY,dispatch TEXT COLLATE NOCASE NOT NULL UNIQUE,
 digest TEXT,task TEXT COLLATE NOCASE,created TEXT,state TEXT,budget INTEGER,used INTEGER,parent TEXT);
CREATE TABLE history(attempt TEXT PRIMARY KEY,id TEXT REFERENCES message,ordinal INTEGER,outcome TEXT,body TEXT,UNIQUE(id,ordinal));
CREATE TABLE evidence(id TEXT REFERENCES message,kind TEXT,body TEXT,PRIMARY KEY(id,kind));
CREATE TABLE permanent(task TEXT COLLATE NOCASE PRIMARY KEY,id TEXT UNIQUE REFERENCES message,body TEXT);
CREATE TABLE spool(id TEXT PRIMARY KEY,disposition TEXT);
CREATE TABLE seal(digest TEXT PRIMARY KEY);
CREATE VIEW candidate AS
 SELECT m.* FROM message m
 WHERE m.state='Queued' AND m.used<m.budget
 AND NOT EXISTS(SELECT 1 FROM permanent h WHERE h.task=m.task)
 AND NOT EXISTS(SELECT 1 FROM message other WHERE other.task=m.task AND other.state IN ('Delivery Attempted','Delivery Ambiguous'))
 AND NOT EXISTS(SELECT 1 FROM history a WHERE a.id=m.id AND a.outcome<>'NotDelivered')
 AND (m.used=0 OR julianday('now') >= (
   SELECT julianday(json_extract(a.body,'$.completed_at_utc')) +
    CASE WHEN m.used=1 THEN 300.0 ELSE 900.0 END/86400
   FROM history a WHERE a.id=m.id ORDER BY ordinal DESC LIMIT 1));
