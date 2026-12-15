package server

import (
	"errors"
	"net/http"
	"slices"
	"strconv"
	"strings"

	"douyin/internal/hg"
	"douyin/internal/media"
)

type hgSeriesDTO struct {
	ID            string   `json:"id"`
	Title         string   `json:"title"`
	CoverURL      string   `json:"coverUrl"`
	Abstract      string   `json:"abstract"`
	Score         string   `json:"score"`
	Category      string   `json:"category"`
	StatusText    string   `json:"statusText"`
	DisplayStatus string   `json:"displayStatus"`
	EpisodeCount  int      `json:"episodeCount"`
	Finished      bool     `json:"finished"`
	Actors        []string `json:"actors,omitempty"`
	Tags          []string `json:"tags,omitempty"`
}

func mapHgSeries(list []hg.Series) []hgSeriesDTO {
	out := make([]hgSeriesDTO, 0, len(list))
	for _, s := range list {
		out = append(out, hgSeriesDTO{
			ID:            s.ID,
			Title:         s.Title,
			CoverURL:      s.CoverURL,
			Abstract:      s.Abstract,
			Score:         s.Score,
			Category:      s.Category,
			StatusText:    s.StatusText,
			DisplayStatus: s.DisplayStatus(),
			EpisodeCount:  s.EpisodeCount,
			Finished:      s.Finished,
			Actors:        s.Actors,
			Tags:          s.Tags,
		})
	}
	return out
}

func (s *Server) handleHgDiscover(w http.ResponseWriter, r *http.Request) {
	cli, err := s.getHg()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	channel := strings.TrimSpace(r.URL.Query().Get("channel"))
	cursor := strings.TrimSpace(r.URL.Query().Get("cursor"))
	page, err := cli.Discover(r.Context(), channel, cursor)
	if err != nil {
		writeError(w, http.StatusBadGateway, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"items":   mapHgSeries(page.Items),
		"cursor":  page.Cursor,
		"hasMore": page.HasMore,
	})
}

func (s *Server) handleHgRank(w http.ResponseWriter, r *http.Request) {
	cli, err := s.getHg()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	content := strings.TrimSpace(r.URL.Query().Get("content"))
	board := strings.TrimSpace(r.URL.Query().Get("board"))
	cursor := strings.TrimSpace(r.URL.Query().Get("cursor"))
	page, err := cli.ShortRank(r.Context(), content, board, cursor)
	if err != nil {
		writeError(w, http.StatusBadGateway, err)
		return
	}
	items := make([]map[string]any, 0, len(page.Items))
	for _, it := range page.Items {
		items = append(items, map[string]any{
			"position":     it.Position,
			"seriesId":     it.SeriesID,
			"title":        it.Title,
			"coverUrl":     it.CoverURL,
			"score":        it.Score,
			"actor":        it.Actor,
			"intro":        it.Intro,
			"episodeCount": it.EpisodeCount,
		})
	}
	contents := make([]map[string]any, 0, len(page.Contents))
	for _, c := range page.Contents {
		boards := make([]map[string]any, 0, len(c.Boards))
		for _, b := range c.Boards {
			boards = append(boards, map[string]any{
				"id":       b.ID,
				"name":     b.Name,
				"selected": b.Selected,
			})
		}
		contents = append(contents, map[string]any{
			"id":       c.ID,
			"name":     c.Name,
			"selected": c.Selected,
			"boards":   boards,
		})
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"contents": contents,
		"content":  page.Content,
		"board":    page.Board,
		"cursor":   page.Cursor,
		"hasMore":  page.HasMore,
		"items":    items,
	})
}

func (s *Server) handleHgSearch(w http.ResponseWriter, r *http.Request) {
	cli, err := s.getHg()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	q := strings.TrimSpace(r.URL.Query().Get("q"))
	if q == "" {
		writeError(w, http.StatusBadRequest, errors.New("missing q"))
		return
	}
	cursor := strings.TrimSpace(r.URL.Query().Get("cursor"))
	page, err := cli.Search(r.Context(), q, cursor, nil)
	if err != nil {
		writeError(w, http.StatusBadGateway, err)
		return
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"items":   mapHgSeries(page.Items),
		"cursor":  page.Cursor,
		"hasMore": page.HasMore,
	})
}

func (s *Server) handleHgHot(w http.ResponseWriter, r *http.Request) {
	cli, err := s.getHg()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	hot, err := cli.HotSearch(r.Context())
	if err != nil {
		writeError(w, http.StatusBadGateway, err)
		return
	}
	boards := make([]map[string]any, 0, len(hot.Boards))
	for _, b := range hot.Boards {
		items := make([]map[string]any, 0, len(b.Items))
		for _, it := range b.Items {
			items = append(items, map[string]any{
				"word":     it.Word,
				"seriesId": it.SeriesID,
				"score":    it.Score,
			})
		}
		boards = append(boards, map[string]any{"name": b.Name, "items": items})
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"guesses": hot.Guesses,
		"boards":  boards,
	})
}

func (s *Server) handleHgSeries(w http.ResponseWriter, r *http.Request) {
	cli, err := s.getHg()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	id := strings.TrimSpace(r.URL.Query().Get("id"))
	if id == "" {
		writeError(w, http.StatusBadRequest, errors.New("missing id"))
		return
	}
	series, err := cli.GetSeries(r.Context(), id)
	if err != nil {
		writeError(w, http.StatusBadGateway, err)
		return
	}
	eps, err := cli.ListEpisodes(r.Context(), id)
	if err != nil {
		writeError(w, http.StatusBadGateway, err)
		return
	}
	recs, _ := cli.SeriesRecommend(r.Context(), id)

	episodes := make([]map[string]any, 0, len(eps))
	for _, ep := range eps {
		episodes = append(episodes, map[string]any{
			"id":         ep.ID,
			"index":      ep.Index,
			"title":      ep.Title,
			"durationMs": ep.Duration.Milliseconds(),
			"coverUrl":   ep.CoverURL,
		})
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"series":     mapHgSeries([]hg.Series{series})[0],
		"episodes":   episodes,
		"recommends": mapHgSeries(recs),
	})
}

func hgNonEmptyURLs(urls ...string) []string {
	var out []string
	for _, raw := range urls {
		u := strings.TrimSpace(raw)
		if u == "" || slices.Contains(out, u) {
			continue
		}
		out = append(out, u)
	}
	return out
}

func (s *Server) handleHgPlay(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeError(w, http.StatusMethodNotAllowed, errors.New("method not allowed"))
		return
	}
	cli, err := s.getHg()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	var req struct {
		EpisodeID string `json:"episodeId"`
		Quality   string `json:"quality"`
	}
	if err := decodeJSON(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, err)
		return
	}
	req.EpisodeID = strings.TrimSpace(req.EpisodeID)
	if req.EpisodeID == "" {
		writeError(w, http.StatusBadRequest, errors.New("missing episodeId"))
		return
	}
	pb, err := cli.ResolvePlayback(r.Context(), req.EpisodeID)
	if err != nil {
		writeError(w, http.StatusBadGateway, err)
		return
	}

	var key []byte
	if pb.Protected && strings.TrimSpace(pb.KeyHex) != "" {
		k, kerr := hg.DecodeKeyHex(pb.KeyHex)
		if kerr != nil {
			writeError(w, http.StatusBadGateway, kerr)
			return
		}
		key = k
	}

	ordered := hg.OrderedStreams(pb, req.Quality, false)
	qualities := make([]string, 0, len(ordered))
	for _, st := range ordered {
		q := strings.TrimSpace(st.Quality)
		if q == "" {
			q = strings.TrimSpace(st.Definition)
		}
		if q != "" && !slices.Contains(qualities, q) {
			qualities = append(qualities, q)
		}
	}

	var (
		routeID  string
		proxyURL string
		chosenQ  string
		lastErr  error
	)

	audioURLs := hgNonEmptyURLs(pb.AudioURL, pb.AudioBackupURL)
	if len(audioURLs) > 0 {
		for _, st := range ordered {
			videoURLs := hgNonEmptyURLs(st.URL, st.BackupURL)
			if len(videoURLs) == 0 {
				continue
			}
			codecLower := strings.ToLower(st.Codec)
			isAV1 := strings.Contains(codecLower, "av1") || strings.Contains(codecLower, "av01")
			dashSrc := &media.DASHSource{
				Video: media.DASHTrack{
					URLs:       videoURLs,
					InitRange:  st.InitRange,
					IndexRange: st.IndexRange,
					Bandwidth:  int(st.Bitrate),
					Codecs:     st.Codec,
					Width:      st.Width,
					Height:     st.Height,
					DecryptKey: key,
				},
				Audio: &media.DASHTrack{
					URLs:       audioURLs,
					InitRange:  pb.AudioInitRange,
					IndexRange: pb.AudioIndexRange,
					DecryptKey: key,
				},
				Duration:       pb.Duration,
				ForceMuxedFMP4: !isAV1,
			}
			opts := media.StreamOptions{Client: cli.MediaClient(), DASH: dashSrc}
			rid, pu, rerr := s.streams.register(r.Context(), videoURLs[0], opts, true)
			if rerr == nil {
				routeID, proxyURL = rid, pu
				chosenQ = st.Quality
				if chosenQ == "" {
					chosenQ = st.Definition
				}
				break
			}
			lastErr = rerr
		}
	}

	if proxyURL == "" {
		chosen, candidates := hg.SelectStream(pb, req.Quality, false)
		opts := media.StreamOptions{Client: cli.MediaClient(), DecryptKey: key}
		for _, u := range candidates {
			rid, pu, rerr := s.streams.register(r.Context(), u, opts, true)
			if rerr == nil {
				routeID, proxyURL = rid, pu
				chosenQ = chosen.Quality
				if chosenQ == "" {
					chosenQ = chosen.Definition
				}
				break
			}
			lastErr = rerr
		}
	}

	if proxyURL == "" {
		if lastErr == nil {
			lastErr = errors.New("no playable stream found")
		}
		writeError(w, http.StatusBadGateway, lastErr)
		return
	}

	writeJSON(w, http.StatusOK, map[string]any{
		"routeId":    routeID,
		"proxyUrl":   proxyURL,
		"durationMs": pb.Duration.Milliseconds(),
		"quality":    chosenQ,
		"qualities":  qualities,
		"encrypted":  pb.Protected,
	})
}

func (s *Server) handleHgComments(w http.ResponseWriter, r *http.Request) {
	cli, err := s.getHg()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	seriesID := strings.TrimSpace(r.URL.Query().Get("seriesId"))
	episodeID := strings.TrimSpace(r.URL.Query().Get("episodeId"))
	cursor := strings.TrimSpace(r.URL.Query().Get("cursor"))
	if seriesID == "" {
		writeError(w, http.StatusBadRequest, errors.New("missing seriesId"))
		return
	}
	var page hg.CommentPage
	if episodeID != "" {
		page, err = cli.ListEpisodeComments(r.Context(), seriesID, episodeID, cursor)
	} else {
		page, err = cli.ListSeriesComments(r.Context(), seriesID, cursor)
	}
	if err != nil {
		writeError(w, http.StatusBadGateway, err)
		return
	}
	items := make([]map[string]any, 0, len(page.Items))
	for _, c := range page.Items {
		items = append(items, map[string]any{
			"id":        c.ID,
			"author":    c.Author,
			"avatar":    c.AvatarURL,
			"text":      c.Text,
			"likes":     c.Likes,
			"replies":   c.ReplyCount,
			"score":     c.Score,
			"replyTo":   c.ReplyTo,
			"createdAt": c.CreatedAt.UnixMilli(),
		})
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"items":   items,
		"total":   page.Total,
		"cursor":  page.Cursor,
		"hasMore": page.HasMore,
	})
}

func (s *Server) handleHgDanmaku(w http.ResponseWriter, r *http.Request) {
	cli, err := s.getHg()
	if err != nil {
		writeError(w, http.StatusInternalServerError, err)
		return
	}
	seriesID := strings.TrimSpace(r.URL.Query().Get("seriesId"))
	episodeID := strings.TrimSpace(r.URL.Query().Get("episodeId"))
	startMs, _ := strconv.ParseInt(r.URL.Query().Get("startMs"), 10, 64)
	cursor := strings.TrimSpace(r.URL.Query().Get("cursor"))
	if seriesID == "" || episodeID == "" {
		writeError(w, http.StatusBadRequest, errors.New("missing seriesId or episodeId"))
		return
	}
	page, err := cli.ListDanmaku(r.Context(), seriesID, episodeID, startMs, cursor)
	if err != nil {
		writeError(w, http.StatusBadGateway, err)
		return
	}
	items := make([]map[string]any, 0, len(page.Items))
	for _, d := range page.Items {
		items = append(items, map[string]any{
			"id":   d.ID,
			"atMs": d.At.Milliseconds(),
			"text": d.Text,
			"mode": 1,
		})
	}
	writeJSON(w, http.StatusOK, map[string]any{
		"items":   items,
		"cursor":  page.Cursor,
		"hasMore": page.HasMore,
		"total":   page.Total,
	})
}
