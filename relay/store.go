package main

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/hex"
	"encoding/json"
	"errors"

	"github.com/google/uuid"
)

var (
	errBadCode   = errors.New("bad_code")
	errBadSchema = errors.New("bad_schema")
)

type store struct {
	db *sql.DB
}

type storedOp struct {
	seq     int64
	opID    string
	payload json.RawMessage
}

type opResult struct {
	opID    string
	seq     int64
	stored  bool // false when the op_id already existed (dedup)
	payload json.RawMessage
}

func roomCodeHash(roomCode string) string {
	sum := sha256.Sum256([]byte(roomCode))
	return hex.EncodeToString(sum[:])
}

// ensureDocument creates the document row on first hello and verifies the
// room-code hash on every hello.
func (s *store) ensureDocument(ctx context.Context, docID uuid.UUID, roomCode string) error {
	if roomCode == "" {
		return errBadCode
	}
	hash := roomCodeHash(roomCode)

	var storedHash string
	err := s.db.QueryRowContext(ctx,
		`SELECT room_code_hash FROM documents WHERE doc_id = $1`, docID,
	).Scan(&storedHash)
	if errors.Is(err, sql.ErrNoRows) {
		_, insertErr := s.db.ExecContext(ctx, `
			INSERT INTO documents (doc_id, room_code_hash) VALUES ($1, $2)
			ON CONFLICT (doc_id) DO NOTHING`,
			docID, hash,
		)
		if insertErr != nil {
			return insertErr
		}
		// A concurrent hello may have created the row with another code.
		err = s.db.QueryRowContext(ctx,
			`SELECT room_code_hash FROM documents WHERE doc_id = $1`, docID,
		).Scan(&storedHash)
		if err != nil {
			return err
		}
	} else if err != nil {
		return err
	}
	if storedHash != hash {
		return errBadCode
	}
	return nil
}

func (s *store) documentByRoomCode(ctx context.Context, roomCode string) (uuid.UUID, bool, error) {
	var docID uuid.UUID
	err := s.db.QueryRowContext(ctx,
		`SELECT doc_id FROM documents WHERE room_code_hash = $1`, roomCodeHash(roomCode),
	).Scan(&docID)
	if errors.Is(err, sql.ErrNoRows) {
		return uuid.Nil, false, nil
	}
	return docID, err == nil, err
}

// insertOps assigns sequences under the document row lock in one
// transaction. Duplicate op_ids return their original seq and are not
// re-stored or re-forwarded.
func (s *store) insertOps(
	ctx context.Context, docID uuid.UUID, payloads []json.RawMessage,
) ([]opResult, error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return nil, err
	}
	defer func() { _ = tx.Rollback() }()

	var lockedID uuid.UUID
	err = tx.QueryRowContext(ctx,
		`SELECT doc_id FROM documents WHERE doc_id = $1 FOR UPDATE`, docID,
	).Scan(&lockedID)
	if err != nil {
		return nil, err
	}

	var maxSeq int64
	err = tx.QueryRowContext(ctx,
		`SELECT COALESCE(MAX(seq), 0) FROM ops WHERE doc_id = $1`, docID,
	).Scan(&maxSeq)
	if err != nil {
		return nil, err
	}

	results := make([]opResult, 0, len(payloads))
	for _, payload := range payloads {
		opID, err := extractOpID(payload)
		if err != nil {
			return nil, err
		}
		maxSeq++
		var seq int64
		err = tx.QueryRowContext(ctx, `
			INSERT INTO ops (doc_id, seq, op_id, payload)
			VALUES ($1, $2, $3, $4)
			ON CONFLICT (op_id) DO NOTHING
			RETURNING seq`,
			docID, maxSeq, opID, payload,
		).Scan(&seq)
		if errors.Is(err, sql.ErrNoRows) {
			maxSeq-- // the tentative seq was not consumed
			var existingDoc uuid.UUID
			err = tx.QueryRowContext(ctx,
				`SELECT doc_id, seq FROM ops WHERE op_id = $1`, opID,
			).Scan(&existingDoc, &seq)
			if err != nil {
				return nil, err
			}
			if existingDoc != docID {
				return nil, errBadSchema
			}
			results = append(results, opResult{opID: opID, seq: seq, stored: false})
			continue
		}
		if err != nil {
			return nil, err
		}
		results = append(results, opResult{opID: opID, seq: seq, stored: true, payload: payload})
	}

	if err := tx.Commit(); err != nil {
		return nil, err
	}
	return results, nil
}

func (s *store) backlog(ctx context.Context, docID uuid.UUID, afterSeq int64) ([]storedOp, error) {
	rows, err := s.db.QueryContext(ctx, `
		SELECT seq, op_id, payload FROM ops
		WHERE doc_id = $1 AND seq > $2 ORDER BY seq ASC`,
		docID, afterSeq,
	)
	if err != nil {
		return nil, err
	}
	defer func() { _ = rows.Close() }()

	var ops []storedOp
	for rows.Next() {
		var op storedOp
		if err := rows.Scan(&op.seq, &op.opID, &op.payload); err != nil {
			return nil, err
		}
		ops = append(ops, op)
	}
	return ops, rows.Err()
}

func (s *store) upsertCursor(ctx context.Context, docID uuid.UUID, deviceID string, lastSeq int64) error {
	_, err := s.db.ExecContext(ctx, `
		INSERT INTO cursors (doc_id, device_id, last_seq) VALUES ($1, $2, $3)
		ON CONFLICT (doc_id, device_id)
		DO UPDATE SET last_seq = EXCLUDED.last_seq, updated_at = now()`,
		docID, deviceID, lastSeq,
	)
	return err
}

func extractOpID(payload json.RawMessage) (string, error) {
	var envelope struct {
		OpID string `json:"opId"`
	}
	if err := json.Unmarshal(payload, &envelope); err != nil {
		return "", errBadSchema
	}
	if envelope.OpID == "" {
		return "", errBadSchema
	}
	return envelope.OpID, nil
}
