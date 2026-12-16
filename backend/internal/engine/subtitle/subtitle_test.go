package subtitle

import (
	"context"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestSubtitleEngine_MergedRealProvidersNoDummyFallback(t *testing.T) {
	var hitSeriesPath string
	stremioSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		if strings.HasPrefix(r.URL.Path, "/subtitles/series/") {
			hitSeriesPath = r.URL.Path
		}
		_, _ = w.Write([]byte(`{"subtitles":[
			{"id":"sub-1","url":"https://subs.example/en-1.srt","lang":"eng"},
			{"id":"sub-2-sdh","url":"https://subs.example/en-sdh.srt","lang":"eng"},
			{"id":"sub-3","url":"https://subs.example/en-3.srt","lang":"eng"},
			{"id":"sub-4","url":"https://subs.example/tl-1.srt","lang":"tl"}
		]}`))
	}))
	defer stremioSrv.Close()

	wyzieSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`[
			{"url":"https://wyzie.example/en.srt","display":"English","lang":"en"},
			{"url":"https://wyzie.example/es.srt","display":"Spanish","lang":"es"}
		]`))
	}))
	defer wyzieSrv.Close()

	tmdbSrv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`{"imdb_id":"tt1375666"}`))
	}))
	defer tmdbSrv.Close()

	se := NewSubtitleEngine([]string{"test-key"})
	se.stremioBase = stremioSrv.URL
	se.wyzieBase = wyzieSrv.URL
	se.tmdbBase = tmdbSrv.URL

	subs, err := se.GetSubtitles(context.Background(), "tmdb-tv-66515-s2-e4-srv-flixhq", "Ang Probinsyano")
	if err != nil {
		t.Fatalf("GetSubtitles failed: %v", err)
	}
	if hitSeriesPath != "/subtitles/series/tt1375666:2:4.json" {
		t.Fatalf("expected series endpoint with s2:e4, got %q", hitSeriesPath)
	}

	engCount := 0
	hasFilipino := false
	for _, s := range subs {
		if strings.Contains(s.URL, "/api/v1/subtitles/vtt") {
			t.Fatalf("must not return synthetic 12s dummy subtitle url: %+v", s)
		}
		if strings.Contains(strings.ToLower(s.Lang), "english") {
			engCount++
		}
		if strings.Contains(strings.ToLower(s.Lang), "filipino") {
			hasFilipino = true
		}
	}
	if engCount < 3 {
		t.Fatalf("expected multiple English fallback tracks (Stremio + Wyzie), got %d (%+v)", engCount, subs)
	}
	if !hasFilipino {
		t.Fatalf("expected Filipino subtitle track, got %+v", subs)
	}

	// SearchSubtitles should merge both providers cleanly
	searchSubs, err := se.SearchSubtitles(context.Background(), "Ang Probinsyano", "tt1375666", "")
	if err != nil {
		t.Fatalf("SearchSubtitles failed: %v", err)
	}
	if len(searchSubs) < 5 {
		t.Fatalf("expected merged search results across Stremio & Wyzie, got %d", len(searchSubs))
	}
}

func TestConvertSubtitleToVTT_ValidationAndNormalization(t *testing.T) {
	// Reject HTML error pages
	if _, err := ConvertSubtitleToVTT("<!DOCTYPE html><html><body>Just a moment...</body></html>"); err == nil {
		t.Fatalf("expected HTML page to be rejected")
	}
	// Reject empty / non-cue payloads
	if _, err := ConvertSubtitleToVTT("hello world without timestamps"); err == nil {
		t.Fatalf("expected non-cue body to be rejected")
	}

	// Normalize BOM, CRLF, and single-digit SRT hour timestamps
	rawSRT := "\uFEFF1\r\n0:01:02,345 --> 0:01:05,678\r\nHello world!\r\n"
	vtt, err := ConvertSubtitleToVTT(rawSRT)
	if err != nil {
		t.Fatalf("unexpected ConvertSubtitleToVTT error: %v", err)
	}
	if !strings.HasPrefix(vtt, "WEBVTT\n\n") {
		t.Fatalf("expected WEBVTT header, got %q", vtt)
	}
	if !strings.Contains(vtt, "00:01:02.345 --> 00:01:05.678") {
		t.Fatalf("expected normalized 2-digit hour VTT cue, got %q", vtt)
	}
}
