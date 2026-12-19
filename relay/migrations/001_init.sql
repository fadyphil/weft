-- +goose Up
CREATE TABLE documents (
  doc_id         UUID PRIMARY KEY,
  room_code_hash TEXT UNIQUE NOT NULL,
  created_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE TABLE ops (
  doc_id      UUID NOT NULL REFERENCES documents(doc_id) ON DELETE CASCADE,
  seq         BIGINT NOT NULL,
  op_id       TEXT NOT NULL UNIQUE,
  payload     JSONB NOT NULL,
  received_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (doc_id, seq)
);
CREATE TABLE cursors (
  doc_id     UUID NOT NULL REFERENCES documents(doc_id) ON DELETE CASCADE,
  device_id  TEXT NOT NULL,
  last_seq   BIGINT NOT NULL DEFAULT 0,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (doc_id, device_id)
);
CREATE INDEX ops_doc_seq_idx ON ops(doc_id, seq);

-- +goose Down
DROP INDEX IF EXISTS ops_doc_seq_idx;
DROP TABLE IF EXISTS cursors;
DROP TABLE IF EXISTS ops;
DROP TABLE IF EXISTS documents;
