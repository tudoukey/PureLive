package server

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"douyin/internal/hg"
)

type Server struct {
	filesDir string
	cacheDir string
	token    string
	port     int
	ln       net.Listener
	httpSrv  *http.Server

	hgMu      sync.Mutex
	hgCli     *hg.Client
	hgAccount *hg.AccountService
	streams   *streamRegistry
}

var (
	globalMu  sync.Mutex
	globalSrv *Server
)

func Start(filesDir, cacheDir string) (int, string, error) {
	globalMu.Lock()
	defer globalMu.Unlock()

	if globalSrv != nil {
		return globalSrv.port, globalSrv.token, nil
	}

	if filesDir == "" {
		return 0, "", errors.New("filesDir is required")
	}
	if cacheDir == "" {
		cacheDir = filepath.Join(filesDir, "cache")
	}
	for _, dir := range []string{filesDir, cacheDir, filepath.Join(filesDir, "hg")} {
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return 0, "", err
		}
	}
	_ = os.Setenv("HOME", filesDir)
	_ = os.Setenv("TMPDIR", cacheDir)

	var tokBytes [24]byte
	if _, err := rand.Read(tokBytes[:]); err != nil {
		return 0, "", err
	}
	tok := hex.EncodeToString(tokBytes[:])

	ln, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return 0, "", fmt.Errorf("hg-bridge listen: %w", err)
	}
	tcpAddr, ok := ln.Addr().(*net.TCPAddr)
	if !ok {
		_ = ln.Close()
		return 0, "", errors.New("unexpected listener address")
	}

	s := &Server{
		filesDir: filesDir,
		cacheDir: cacheDir,
		token:    tok,
		port:     tcpAddr.Port,
		ln:       ln,
		streams:  newStreamRegistry(12),
	}

	mux := http.NewServeMux()
	mux.HandleFunc("/api/health", s.handleHealth)
	mux.HandleFunc("/api/image", s.handleImage)
	mux.HandleFunc("/api/stream/release", s.handleStreamRelease)
	mux.HandleFunc("/api/hg/discover", s.handleHgDiscover)
	mux.HandleFunc("/api/hg/rank", s.handleHgRank)
	mux.HandleFunc("/api/hg/search", s.handleHgSearch)
	mux.HandleFunc("/api/hg/hot", s.handleHgHot)
	mux.HandleFunc("/api/hg/series", s.handleHgSeries)
	mux.HandleFunc("/api/hg/play", s.handleHgPlay)
	mux.HandleFunc("/api/hg/comments", s.handleHgComments)
	mux.HandleFunc("/api/hg/danmaku", s.handleHgDanmaku)
	mux.HandleFunc("/api/hg/account/status", s.handleHgAccountStatus)
	mux.HandleFunc("/api/hg/account/qr", s.handleHgAccountQR)
	mux.HandleFunc("/api/hg/account/qr/poll", s.handleHgAccountQRPoll)
	mux.HandleFunc("/api/hg/account/qr/complete", s.handleHgAccountQRComplete)
	mux.HandleFunc("/api/hg/account/logout", s.handleHgAccountLogout)
	mux.HandleFunc("/api/hg/account/signals", s.handleHgAccountSignals)
	// Unknown routes answer JSON too: a plain-text 404 once reached the app
	// as an unreadable "gateway returned non-JSON" when a stale prebuilt
	// bridge lacked the account routes.
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		writeError(w, http.StatusNotFound, errors.New("红果服务版本过旧，请更新应用后重试"))
	})

	s.httpSrv = &http.Server{
		Handler:           s.authMiddleware(mux),
		ReadHeaderTimeout: 15 * time.Second,
	}
	go func() {
		_ = s.httpSrv.Serve(ln)
	}()

	globalSrv = s
	return s.port, s.token, nil
}

func Stop() {
	globalMu.Lock()
	s := globalSrv
	globalSrv = nil
	globalMu.Unlock()
	if s == nil {
		return
	}
	if s.streams != nil {
		s.streams.releaseAll()
	}
	if s.httpSrv != nil {
		_ = s.httpSrv.Close()
	}
}

func (s *Server) authMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasPrefix(r.URL.Path, "/api/") {
			if r.Header.Get("X-Core-Token") != s.token {
				writeError(w, http.StatusUnauthorized, errors.New("unauthorized"))
				return
			}
		}
		next.ServeHTTP(w, r)
	})
}

func (s *Server) getHg() (*hg.Client, error) {
	s.hgMu.Lock()
	defer s.hgMu.Unlock()
	if s.hgCli != nil {
		return s.hgCli, nil
	}
	c, err := hg.New(hg.Config{
		ProfileDir: filepath.Join(s.filesDir, "hg"),
		Direct:     true,
	})
	if err != nil {
		return nil, err
	}
	s.hgCli = c
	return c, nil
}

func (s *Server) handleHealth(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, http.StatusOK, map[string]any{"ok": true, "port": s.port})
}

func (s *Server) handleImage(w http.ResponseWriter, r *http.Request) {
	rawURL := strings.TrimSpace(r.URL.Query().Get("url"))
	if rawURL == "" {
		writeError(w, http.StatusBadRequest, errors.New("missing url"))
		return
	}
	cli, err := s.getHg()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	data, err := cli.Image(r.Context(), rawURL)
	if err != nil {
		writeError(w, http.StatusBadGateway, err)
		return
	}
	w.Header().Set("Content-Type", http.DetectContentType(data))
	w.WriteHeader(http.StatusOK)
	_, _ = w.Write(data)
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	enc := json.NewEncoder(w)
	enc.SetEscapeHTML(false)
	_ = enc.Encode(v)
}

func writeError(w http.ResponseWriter, status int, err error) {
	if err == nil {
		err = errors.New("unknown error")
	}
	writeJSON(w, status, map[string]any{"error": err.Error()})
}

func decodeJSON(r *http.Request, dst any) error {
	defer r.Body.Close()
	return json.NewDecoder(http.MaxBytesReader(nil, r.Body, 4<<20)).Decode(dst)
}
