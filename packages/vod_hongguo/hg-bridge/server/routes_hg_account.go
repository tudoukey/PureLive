package server

import (
	"encoding/base64"
	"errors"
	"net/http"
	"strings"

	"douyin/internal/hg"
)

// Account routes expose the official Hongguo QR login and the signed-in
// account data (favorites, cloud history, reservations). Credentials stay inside the
// bridge's session file on this device; only the QR image, an opaque
// attempt id, the public profile and series DTOs leave it. There is no
// algorithmic clip-feed endpoint upstream even when signed in, so the
// app uses favorites/history categories and tags to weight its local
// clip feed instead.

func (s *Server) getHgAccount() (*hg.AccountService, error) {
	cli, err := s.getHg()
	if err != nil {
		return nil, err
	}
	s.hgMu.Lock()
	defer s.hgMu.Unlock()
	if s.hgAccount == nil {
		s.hgAccount = hg.NewAccountService(cli)
	}
	return s.hgAccount, nil
}

func accountDTO(acc hg.Account) map[string]any {
	return map[string]any{
		"userId":    acc.UserID,
		"bizUserId": acc.BizUserID,
		"name":      acc.Name,
		"avatarUrl": acc.AvatarURL,
	}
}

func (s *Server) handleHgAccountStatus(w http.ResponseWriter, r *http.Request) {
	svc, err := s.getHgAccount()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"loggedIn": svc.LoggedIn(),
		"account":  accountDTO(svc.CurrentAccount()),
	})
}

func (s *Server) handleHgAccountQR(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeError(w, http.StatusMethodNotAllowed, errors.New("method not allowed"))
		return
	}
	svc, err := s.getHgAccount()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	qr, err := svc.QRGenerate(r.Context())
	if err != nil {
		writeError(w, http.StatusBadGateway, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"attemptId":   qr.AttemptID,
		"imageBase64": base64.StdEncoding.EncodeToString(qr.ImageBytes),
		"expiresAt":   qr.ExpiresAt.Unix(),
	})
}

func qrStatusName(status hg.QRStatus) string {
	switch status {
	case hg.QRScanned:
		return "scanned"
	case hg.QRRefreshed:
		return "refreshed"
	case hg.QRExpired:
		return "expired"
	case hg.QRCancelled:
		return "cancelled"
	case hg.QRConfirmed:
		return "confirmed"
	default:
		return "waiting"
	}
}

func (s *Server) handleHgAccountQRPoll(w http.ResponseWriter, r *http.Request) {
	svc, err := s.getHgAccount()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	attemptID := strings.TrimSpace(r.URL.Query().Get("attemptId"))
	if attemptID == "" {
		writeError(w, http.StatusBadRequest, errors.New("missing attemptId"))
		return
	}
	res, err := svc.QRPoll(r.Context(), attemptID)
	if err != nil {
		writeError(w, http.StatusBadGateway, err)
		return
	}
	out := map[string]any{"status": qrStatusName(res.Status)}
	if len(res.ImageBytes) > 0 {
		out["imageBase64"] = base64.StdEncoding.EncodeToString(res.ImageBytes)
	}
	writeJSON(w, http.StatusOK, out)
}

func (s *Server) handleHgAccountQRComplete(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeError(w, http.StatusMethodNotAllowed, errors.New("method not allowed"))
		return
	}
	svc, err := s.getHgAccount()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	var req struct {
		AttemptID string `json:"attemptId"`
	}
	if err := decodeJSON(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, err)
		return
	}
	acc, err := svc.QRComplete(r.Context(), strings.TrimSpace(req.AttemptID))
	if err != nil {
		writeError(w, http.StatusBadGateway, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"loggedIn": true,
		"account":  accountDTO(acc),
	})
}

func (s *Server) handleHgAccountLogout(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeError(w, http.StatusMethodNotAllowed, errors.New("method not allowed"))
		return
	}
	svc, err := s.getHgAccount()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	if err := svc.Logout(); err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{"loggedIn": false})
}

// handleHgAccountSignals returns the signed-in account's favorites,
// cloud watch history and reservations （追剧） as series DTOs, for the
// account page lists and local clip-feed weighting. Each section's
// failure is reported in its own error field instead of being silently
// swallowed as an empty list — that silence is why a broken sync used
// to look like "nothing synced".
func (s *Server) handleHgAccountSignals(w http.ResponseWriter, r *http.Request) {
	svc, err := s.getHgAccount()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	out := map[string]any{
		"loggedIn":     svc.LoggedIn(),
		"favorites":    []hgSeriesDTO{},
		"history":      []hgSeriesDTO{},
		"reservations": []hgSeriesDTO{},
	}
	if !svc.LoggedIn() {
		writeJSON(w, http.StatusOK, out)
		return
	}
	ctx := r.Context()
	if favs, ferr := svc.CloudFavorites(ctx); ferr != nil {
		out["favoritesError"] = ferr.Error()
	} else {
		series := []hg.Series{}
		for _, fav := range favs {
			if fav.Series.ID != "" {
				series = append(series, fav.Series)
			}
		}
		out["favorites"] = mapHgSeries(series)
	}
	// History is kept apart per book type: series and single videos
	// （漫剧）. Merge both, newest first by server order, deduped.
	history := []hg.Series{}
	seen := map[string]bool{}
	var historyErr error
	for _, bookType := range []int{hg.BookTypeSeries, hg.BookTypeSingle} {
		page, herr := svc.CloudHistory(ctx, bookType, 0, 50)
		if herr != nil {
			if historyErr == nil {
				historyErr = herr
			}
			continue
		}
		for _, item := range page.Items {
			if item.Series.ID != "" && !seen[item.Series.ID] {
				seen[item.Series.ID] = true
				history = append(history, item.Series)
			}
		}
	}
	if len(history) == 0 && historyErr != nil {
		out["historyError"] = historyErr.Error()
	}
	out["history"] = mapHgSeries(history)
	// Reservations （追剧）: already-online first, then upcoming.
	reservations := []hg.Series{}
	seen = map[string]bool{}
	var reservationsErr error
	for _, online := range []bool{true, false} {
		items, rerr := svc.CloudReservations(ctx, online)
		if rerr != nil {
			if reservationsErr == nil {
				reservationsErr = rerr
			}
			continue
		}
		for _, item := range items {
			if item.Series.ID != "" && !seen[item.Series.ID] {
				seen[item.Series.ID] = true
				reservations = append(reservations, item.Series)
			}
		}
	}
	if len(reservations) == 0 && reservationsErr != nil {
		out["reservationsError"] = reservationsErr.Error()
	}
	out["reservations"] = mapHgSeries(reservations)
	writeJSON(w, http.StatusOK, out)
}
