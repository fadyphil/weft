package main

import (
	"fmt"
	"os"
	"strconv"
)

// backlogBatchBytes caps one backlog/live ops message payload size (PRD §10).
const backlogBatchBytes = 256 * 1024

type config struct {
	port            string
	databaseURL     string
	logLevel        string
	maxBatchOps     int
	maxFrameBytes   int64
	batchRatePerSec float64
	batchBurst      int
}

func configFromEnv() (config, error) {
	cfg := config{
		port:            envOr("PORT", "8080"),
		logLevel:        envOr("LOG_LEVEL", "info"),
		databaseURL:     envOr("DATABASE_URL", "postgres://postgres:postgres@localhost:5433/weft_staging?sslmode=disable"),
		maxBatchOps:     256,
		maxFrameBytes:   1048576,
		batchRatePerSec: 20,
		batchBurst:      40,
	}
	if value := os.Getenv("MAX_BATCH_OPS"); value != "" {
		parsed, err := strconv.Atoi(value)
		if err != nil || parsed <= 0 {
			return cfg, fmt.Errorf("invalid MAX_BATCH_OPS %q", value)
		}
		cfg.maxBatchOps = parsed
	}
	if value := os.Getenv("MAX_FRAME_BYTES"); value != "" {
		parsed, err := strconv.ParseInt(value, 10, 64)
		if err != nil || parsed <= 0 {
			return cfg, fmt.Errorf("invalid MAX_FRAME_BYTES %q", value)
		}
		cfg.maxFrameBytes = parsed
	}
	return cfg, nil
}

func defaultConfig() config {
	cfg, _ := configFromEnv()
	return cfg
}
