package anime

import (
	"context"
	"strings"
	"testing"

	"github.com/ejhay26/watch2gether/backend/internal/model"
)

func TestAnimeSearchAndStream(t *testing.T) {
	ane := NewAnimeEngine()
	ctx := context.Background()

	items, err := ane.Search(ctx, "Frieren")
	if err != nil {
		t.Fatalf("Search failed: %v", err)
	}
	t.Logf("Found %d items for Frieren", len(items))
	if len(items) == 0 {
		return
	}
	t.Logf("First item: ID=%s, Title=%s", items[0].ID, items[0].Title)

	eps, err := ane.GetEpisodes(ctx, items[0].ID)
	if err != nil {
		t.Fatalf("GetEpisodes failed: %v", err)
	}
	t.Logf("Found %d episodes", len(eps))
	if len(eps) == 0 {
		return
	}

	servers, err := ane.GetServers(ctx, eps[0].ID)
	if err != nil {
		t.Fatalf("GetServers failed: %v", err)
	}
	t.Logf("Found %d servers", len(servers))
	for _, s := range servers {
		t.Logf("Testing server: ID=%s, Name=%s", s.ID, s.Name)
		stream, err := ane.GetStream(ctx, s.ID)
		if err != nil {
			t.Errorf("GetStream failed for %s: %v", s.Name, err)
		} else {
			t.Logf("GetStream SUCCESS for %s! Quality=%s, URL=%s, Subs=%d", s.Name, stream.Sources[0].Quality, stream.Sources[0].URL[:35], len(stream.Subtitles))
		}
	}
}

func TestSeriesIDToServers(t *testing.T) {
	ane := NewAnimeEngine()
	ctx := context.Background()

	// Pass series ID directly instead of episode ID
	servers, err := ane.GetServers(ctx, "anime-frieren-beyond-journeys-end-481")
	if err != nil {
		t.Fatalf("GetServers failed for series ID: %v", err)
	}
	if len(servers) == 0 {
		t.Fatalf("Expected servers for series ID, got 0")
	}
	t.Logf("Got %d servers for series ID: %s", len(servers), servers[0].Name)
	if !strings.Contains(servers[0].ID, "9227") {
		t.Fatalf("Expected episode 9227 (Frieren Ep 1), got: %s", servers[0].ID)
	}
}

func TestParseHiAnimeCardsMovieVsTV(t *testing.T) {
	sample := `
<div class="flw-item">
  <div class="film-poster"><img data-src="https://img/movie.jpg" /></div>
  <h3 class="film-name"><a href="https://hianime.fm/demon-slayer-mugen-train-745" title="Demon Slayer Movie: Mugen Train">Mugen Train</a></h3>
  <div class="fd-infor"><span class="fdi-item">MOVIE</span><span class="dot"></span><span class="fdi-item fdi-duration">117m</span></div>
</div>
<div class="flw-item">
  <div class="film-poster"><img src="https://img/tv.jpg" /></div>
  <h3 class="film-name"><a href="https://hianime.fm/frieren-481" title="Frieren">Frieren</a></h3>
  <div class="fd-infor"><span class="fdi-item">TV</span><span class="dot"></span><span class="fdi-item fdi-duration">24m</span></div>
</div>`
	items := parseHiAnimeCards(sample, "8.8", "HiAnime", "Anime", "", 0)
	if len(items) != 2 {
		t.Fatalf("expected 2 items, got %d", len(items))
	}
	if items[0].Type != model.MediaTypeMovie || items[0].Duration != "117m" {
		t.Fatalf("expected movie with 117m duration, got %+v", items[0])
	}
	if items[1].Type != model.MediaTypeTV || items[1].Duration != "24m" {
		t.Fatalf("expected tv with 24m duration, got %+v", items[1])
	}
	if !detectHiAnimeDetailMovie(`<div class="film-stats"><span class="item">MOVIE</span><span class="item">117m</span></div>`) {
		t.Fatalf("expected detectHiAnimeDetailMovie=true for MOVIE badge")
	}
	if detectHiAnimeDetailMovie(`<div class="film-stats"><span class="item">TV</span><span class="item">24m</span></div>`) {
		t.Fatalf("expected detectHiAnimeDetailMovie=false for TV badge")
	}
}
