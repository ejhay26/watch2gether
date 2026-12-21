package scraper

import (
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestDemoProviderDirect(t *testing.T) {
	demo := NewDemoProvider()

	// Test Trending
	trending, err := demo.GetTrending()
	if err != nil || len(trending) == 0 {
		t.Fatalf("Expected demo trending items, got %v, err: %v", trending, err)
	}

	// Test Search
	searchRes, err := demo.Search("sintel")
	if err != nil || len(searchRes) == 0 {
		t.Fatalf("Expected search results for sintel")
	}

	// Test Details
	details, err := demo.GetDetails("demo-sintel")
	if err != nil || details.Title == "" {
		t.Fatalf("Expected details for demo-sintel, err: %v", err)
	}

	// Test Episodes
	episodes, err := demo.GetEpisodes("demo-sintel", 1)
	if err != nil || len(episodes) == 0 {
		t.Fatalf("Expected episodes, err: %v", err)
	}

	// Test Servers
	servers, err := demo.GetServers(episodes[0].ID)
	if err != nil || len(servers) == 0 {
		t.Fatalf("Expected servers, err: %v", err)
	}

	// Test Stream
	stream, err := demo.GetStream(servers[0].ID)
	if err != nil || len(stream.Sources) == 0 {
		t.Fatalf("Expected stream sources, err: %v", err)
	}
	if !stream.Sources[0].IsM3U8 {
		t.Errorf("Expected M3U8 stream format")
	}
}

func TestManagerWithMockServer(t *testing.T) {
	// Setup mock FlixHQ server
	mockServer := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/html")
		switch r.URL.Path {
		case "/home":
			fmt.Fprintln(w, `
				<div id="trending-movies">
					<div class="flw-item">
						<div class="film-poster">
							<a href="/movie-mock-123"><img data-src="https://img.mock/1.jpg"/></a>
						</div>
						<div class="film-detail">
							<h3 class="film-name"><a href="/movie-mock-123">Mock Movie 2026</a></h3>
						</div>
					</div>
				</div>
			`)
		case "/search/mock":
			fmt.Fprintln(w, `
				<div class="flw-item">
					<div class="film-poster">
						<a href="/movie-mock-123"><img data-src="https://img.mock/1.jpg"/></a>
					</div>
					<div class="film-detail">
						<h3 class="film-name"><a href="/movie-mock-123">Mock Movie 2026</a></h3>
						<div class="fd-infor"><span class="fdi-item">2026</span></div>
					</div>
				</div>
			`)
		default:
			http.NotFound(w, r)
		}
	}))
	defer mockServer.Close()

	scraper := NewFlixHQScraper(mockServer.URL)
	demo := NewDemoProvider()
	mgr := NewManagerWithProviders(scraper, demo)

	// Test trending with mock
	trending, err := mgr.GetTrending()
	if err != nil {
		t.Fatalf("GetTrending failed: %v", err)
	}
	if len(trending) < 2 {
		t.Fatalf("Expected combined trending results, got %d", len(trending))
	}

	// Test search with mock
	searchRes, err := mgr.Search("mock")
	if err != nil {
		t.Fatalf("Search failed: %v", err)
	}
	if len(searchRes) == 0 {
		t.Fatalf("Expected mock search result")
	}
	found := false
	for _, it := range searchRes {
		if it.ID == "movie-mock-123" {
			found = true
			break
		}
	}
	if !found {
		t.Errorf("Expected movie-mock-123 in search results")
	}
}

func TestLiveActionNeverFallsBackToHiAnime(t *testing.T) {
	mgr := NewManager("")
	srvs, err := mgr.GetServersWithTitle("tmdb-movie-1368337-ep1", "The Odyssey")
	if err != nil {
		t.Fatalf("GetServersWithTitle failed: %v", err)
	}
	for _, s := range srvs {
		if s.ID == "tmdb-movie-1368337-ep1-srv-hianime" {
			t.Fatalf("expected HiAnime server to be excluded for live-action film The Odyssey")
		}
	}
	if mgr.isLikelyAnime("tmdb-movie-1368337-ep1", "The Odyssey") {
		t.Fatalf("expected isLikelyAnime=false for The Odyssey")
	}
	if !mgr.isLikelyAnime("tmdb-movie-428707-ep1", "Kuroko's Basketball the Movie: Last Game") {
		t.Fatalf("expected isLikelyAnime=true for Kuroko's Basketball animated movie")
	}
}

func TestRankSearchResults_Obsession2026AndAngProbinsyano(t *testing.T) {
	obsRanked := rankSearchResults("the obsession movie 2026", []MediaItem{
		{ID: "tmdb-movie-1", Title: "Obsession", Year: "2019", Poster: "p"},
		{ID: "tmdb-movie-2", Title: "The Obsession", Year: "2020", Poster: "p"},
		{ID: "tmdb-movie-1339713", Title: "Obsession", Year: "2026", Poster: "p"},
	})
	if len(obsRanked) != 3 || obsRanked[0].ID != "tmdb-movie-1339713" {
		t.Fatalf("expected Obsession 2026 first, got %+v", obsRanked)
	}

	apRanked := rankSearchResults("Ang Probinsyano", []MediaItem{
		{ID: "movie-other-1", Title: "Brothers", OriginalTitle: "Brothers", Year: "2009", Poster: "p"},
		{ID: "tmdb-tv-66515", Title: "Brothers", OriginalTitle: "Ang Probinsyano", Year: "2015", Type: "tv", Poster: "p"},
	})
	if len(apRanked) != 2 || apRanked[0].ID != "tmdb-tv-66515" {
		t.Fatalf("expected Ang Probinsyano (tmdb-tv-66515) ranked #1 via OriginalTitle, got %+v", apRanked)
	}

	// Without typing year: searching "The Obsession" should surface Obsession (2026, 8.1) at top via rating+recency
	noYearObs := rankSearchResults("The Obsession", []MediaItem{
		{ID: "tmdb-tv-1", Title: "The Obsession", Year: "2015", Rating: "5.2", Poster: "p"},
		{ID: "tmdb-tv-2", Title: "The Obsession", Year: "2022", Rating: "6.4", Poster: "p"},
		{ID: "tmdb-movie-1339713", Title: "Obsession", Year: "2026", Rating: "8.1", Poster: "p"},
	})
	if len(noYearObs) != 3 || noYearObs[0].ID != "tmdb-movie-1339713" {
		t.Fatalf("expected Obsession (2026) top for 'The Obsession', got %+v", noYearObs)
	}
}

func TestSuggestSearchCorrectionAndFallback(t *testing.T) {
	noraItems := []MediaItem{{ID: "tmdb-tv-64710", Title: "Noragami"}}
	if got := SuggestSearchCorrection("noragmi", noraItems); got != "Noragami" {
		t.Fatalf("expected 'Noragami' for 'noragmi', got %q", got)
	}
	if got := SuggestSearchCorrection("Noragami", noraItems); got != "" {
		t.Fatalf("expected empty did_you_mean on exact match, got %q", got)
	}

	apothItems := []MediaItem{{ID: "tmdb-tv-220542", Title: "The Apothecary Diaries"}}
	if got := SuggestSearchCorrection("apothecary dairy", apothItems); got != "The Apothecary Diaries" {
		t.Fatalf("expected 'The Apothecary Diaries' for 'apothecary dairy', got %q", got)
	}
	if got := SuggestSearchCorrection("The Apothecary", apothItems); got != "" {
		t.Fatalf("expected empty did_you_mean on clean prefix, got %q", got)
	}

	if fb := FuzzyFallbackQueries("noragmi"); len(fb) == 0 {
		t.Fatalf("expected fallback queries for typo 'noragmi'")
	}
}
