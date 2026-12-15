package server

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"sync"
	"sync/atomic"

	"douyin/internal/media"
)

type streamEntry struct {
	id      string
	release func()
}

type streamRegistry struct {
	mu      sync.Mutex
	max     int
	seq     atomic.Uint64
	entries []streamEntry
}

func newStreamRegistry(max int) *streamRegistry {
	if max <= 0 {
		max = 12
	}
	return &streamRegistry{max: max}
}

func (r *streamRegistry) register(ctx context.Context, source string, opts media.StreamOptions, vod bool) (routeID, proxyURL string, err error) {
	_ = ctx
	u, rel, err := media.RegisterStream(context.Background(), source, opts, vod)
	if err != nil {
		return "", "", err
	}
	id := fmt.Sprintf("hg-%d", r.seq.Add(1))

	r.mu.Lock()
	var evicted []func()
	for len(r.entries) >= r.max {
		evicted = append(evicted, r.entries[0].release)
		r.entries = r.entries[1:]
	}
	r.entries = append(r.entries, streamEntry{id: id, release: rel})
	r.mu.Unlock()

	for _, fn := range evicted {
		if fn != nil {
			fn()
		}
	}
	return id, u, nil
}

func (r *streamRegistry) release(id string) bool {
	if id == "" {
		return false
	}
	r.mu.Lock()
	var rel func()
	for i, e := range r.entries {
		if e.id == id {
			rel = e.release
			r.entries = append(r.entries[:i], r.entries[i+1:]...)
			break
		}
	}
	r.mu.Unlock()
	if rel != nil {
		rel()
		return true
	}
	return false
}

func (r *streamRegistry) releaseAll() {
	r.mu.Lock()
	all := r.entries
	r.entries = nil
	r.mu.Unlock()
	for _, e := range all {
		if e.release != nil {
			e.release()
		}
	}
}

func (s *Server) handleStreamRelease(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeError(w, http.StatusMethodNotAllowed, errors.New("method not allowed"))
		return
	}
	var req struct {
		RouteID string `json:"routeId"`
	}
	if err := decodeJSON(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"released": s.streams.release(req.RouteID)})
}
