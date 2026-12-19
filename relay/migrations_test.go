package main

import (
	"context"
	"os"
	"testing"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
)

func TestMigrationsApplyIdempotentlyAndCreateSchema(t *testing.T) {
	databaseURL := os.Getenv("TEST_DATABASE_URL")
	if databaseURL == "" {
		databaseURL = os.Getenv("DATABASE_URL")
	}
	if databaseURL == "" {
		t.Skip("TEST_DATABASE_URL and DATABASE_URL unset — no database to migrate")
	}

	ctx := context.Background()
	db, err := openDB(ctx, databaseURL)
	require.NoError(t, err)
	defer func() { _ = db.Close() }()

	// First apply builds the schema; second must be a no-op success.
	require.NoError(t, migrate(ctx, db))
	require.NoError(t, migrate(ctx, db))

	var tableCount int
	err = db.QueryRowContext(ctx, `
		SELECT count(*) FROM pg_tables
		WHERE schemaname = 'public' AND tablename IN ('documents', 'ops', 'cursors')`,
	).Scan(&tableCount)
	require.NoError(t, err)
	assert.Equal(t, 3, tableCount)

	var indexCount int
	err = db.QueryRowContext(ctx, `
		SELECT count(*) FROM pg_indexes
		WHERE tablename = 'ops' AND indexname = 'ops_doc_seq_idx'`,
	).Scan(&indexCount)
	require.NoError(t, err)
	assert.Equal(t, 1, indexCount)

	// Row round-trip proves the schema is usable, not just present.
	docID := uuid.New()
	roomCodeHash := "test-" + docID.String()
	_, err = db.ExecContext(ctx, `
		INSERT INTO documents (doc_id, room_code_hash) VALUES ($1, $2)`,
		docID, roomCodeHash,
	)
	require.NoError(t, err)
	defer func() {
		_, _ = db.ExecContext(ctx, `DELETE FROM documents WHERE doc_id = $1`, docID)
	}()

	var storedHash string
	err = db.QueryRowContext(ctx,
		`SELECT room_code_hash FROM documents WHERE doc_id = $1`, docID,
	).Scan(&storedHash)
	require.NoError(t, err)
	assert.Equal(t, roomCodeHash, storedHash)
}
