package main

import (
	"github.com/prometheus/client_golang/prometheus"
)

// metrics holds the relay counters. No label carries a payload, document,
// or device identifier: labels would copy metadata into a higher-cardinality
// system for no operational gain at v1 scale.
type metrics struct {
	connectedDevices prometheus.Gauge
	opsIn            prometheus.Counter
	opsOut           prometheus.Counter
	dedupHits        prometheus.Counter
	forwardLatency   prometheus.Histogram
}

func newMetrics(reg *prometheus.Registry) *metrics {
	m := &metrics{
		connectedDevices: prometheus.NewGauge(prometheus.GaugeOpts{
			Name: "weft_connected_devices",
			Help: "Devices with a live WebSocket connection.",
		}),
		opsIn: prometheus.NewCounter(prometheus.CounterOpts{
			Name: "weft_ops_in_total",
			Help: "Operations received from devices (including duplicates).",
		}),
		opsOut: prometheus.NewCounter(prometheus.CounterOpts{
			Name: "weft_ops_out_total",
			Help: "Operations delivered to devices (live forwards and backlog).",
		}),
		dedupHits: prometheus.NewCounter(prometheus.CounterOpts{
			Name: "weft_dedup_hits_total",
			Help: "Operations dropped as duplicates of an already-stored op_id.",
		}),
		forwardLatency: prometheus.NewHistogram(prometheus.HistogramOpts{
			Name:    "weft_forward_latency_seconds",
			Help:    "Time from storing a batch to forwarding it to peers.",
			Buckets: prometheus.DefBuckets,
		}),
	}
	reg.MustRegister(
		m.connectedDevices, m.opsIn, m.opsOut, m.dedupHits, m.forwardLatency,
	)
	return m
}
