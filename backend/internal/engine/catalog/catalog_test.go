package catalog

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/ejhay26/watch2gether/backend/internal/model"
)

func TestGetDiscoverCategory_PaginationAndCategories(t *testing.T) {
	var capturedPath string
	var capturedQuery string

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		capturedPath = r.URL.Path
		capturedQuery = r.URL.RawQuery
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(tmdbListResponse{
			Results: []tmdbItem{
				{
					ID:           101,
					Title:        "Edge of Tomorrow",
					PosterPath:   "/edge.jpg",
					BackdropPath: "/edge_bg.jpg",
					ReleaseDate:  "2014-06-06",
					VoteAverage:  7.9,
					Overview:     "Live. Die. Repeat.",
				},
				{
					ID:           101,
					Title:        "Edge of Tomorrow Duplicate",
					PosterPath:   "/edge.jpg",
					ReleaseDate:  "2014-06-06",
				},
			},
		})
	}))
	defer srv.Close()

	engine := NewCatalogEngine(nil, []string{"test-key"})
	engine.baseURL = srv.URL
	engine.imageBase = "https://image.tmdb.org/t/p/w500"

	items, err := engine.GetDiscoverCategory(context.Background(), "scifi_fantasy", 3)
	if err != nil {
		t.Fatalf("expected no error, got %v", err)
	}
	if capturedPath != "/discover/movie" {
		t.Fatalf("expected /discover/movie, got %s", capturedPath)
	}
	if len(items) != 1 {
		t.Fatalf("expected deduplicated 1 item, got %d", len(items))
	}
	if items[0].ID != "tmdb-movie-101" || items[0].Type != model.MediaTypeMovie {
		t.Fatalf("unexpected item id/type: %+v", items[0])
	}
	if items[0].Banner != "https://image.tmdb.org/t/p/w780/edge_bg.jpg" {
		t.Fatalf("expected w780 banner, got %s", items[0].Banner)
	}
	if !strings.Contains(capturedQuery, "with_genres=878,14") ||
		!strings.Contains(capturedQuery, "vote_count.gte=60") ||
		!strings.Contains(capturedQuery, "sort_by=popularity.desc") ||
		!strings.Contains(capturedQuery, "page=3") {
		t.Fatalf("unexpected query: %s", capturedQuery)
	}
}

func TestGetDiscoverCategory_TVAndFallback(t *testing.T) {
	var paths []string
	var queries []string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		paths = append(paths, r.URL.Path)
		queries = append(queries, r.URL.RawQuery)
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(tmdbListResponse{
			Results: []tmdbItem{
				{
					ID:           202,
					Name:         "Severance",
					FirstAirDate: "2022-02-18",
					VoteAverage:  8.7,
				},
			},
		})
	}))
	defer srv.Close()

	engine := NewCatalogEngine(nil, []string{"test-key"})
	engine.baseURL = srv.URL

	tvItems, err := engine.GetDiscoverCategory(context.Background(), "popular_tv", 0)
	if err != nil {
		t.Fatalf("expected no error, got %v", err)
	}
	if len(tvItems) != 1 || tvItems[0].Type != model.MediaTypeTV || tvItems[0].ID != "tmdb-tv-202" {
		t.Fatalf("unexpected tv item: %+v", tvItems)
	}

	_, err = engine.GetDiscoverCategory(context.Background(), "anime_series", 1)
	if err != nil {
		t.Fatalf("expected anime_series to succeed, got %v", err)
	}
	if !strings.Contains(queries[1], "without_genres=10762") || !strings.Contains(queries[1], "first_air_date.gte=") {
		t.Fatalf("expected recent non-kids anime filter, got %s", queries[1])
	}

	_, err = engine.GetDiscoverCategory(context.Background(), "non_existent_cat", 1)
	if err != nil {
		t.Fatalf("expected fallback to succeed, got %v", err)
	}
	if len(paths) != 3 || paths[0] != "/discover/tv" || paths[1] != "/discover/tv" || paths[2] != "/trending/all/week" {
		t.Fatalf("unexpected request paths: %v", paths)
	}
}

func TestGetDiscoverCategory_AsianCategories(t *testing.T) {
	var paths []string
	var queries []string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		paths = append(paths, r.URL.Path)
		queries = append(queries, r.URL.RawQuery)
		w.Header().Set("Content-Type", "application/json")
		_ = json.NewEncoder(w).Encode(tmdbListResponse{
			Results: []tmdbItem{
				{
					ID:           303,
					Title:        "Asian Feature",
					Name:         "Asian Series",
					ReleaseDate:  "2024-01-01",
					FirstAirDate: "2024-01-01",
					VoteAverage:  8.2,
				},
			},
		})
	}))
	defer srv.Close()

	engine := NewCatalogEngine(nil, []string{"test-key"})
	engine.baseURL = srv.URL

	checks := []struct {
		category string
		wantPath string
		wantType model.MediaType
		wantQ    string
	}{
		{"asian_dramas", "/discover/tv", model.MediaTypeTV, "with_original_language=ko|zh|th|tl|id|ja"},
		{"philippine_cinema", "/discover/movie", model.MediaTypeMovie, "with_origin_country=PH"},
		{"philippine_series", "/discover/tv", model.MediaTypeTV, "with_origin_country=PH"},
		{"korean_dramas", "/discover/tv", model.MediaTypeTV, "with_original_language=ko"},
		{"thai_chinese_asian", "/discover/tv", model.MediaTypeTV, "with_original_language=th|zh|id"},
		{"asian_movies", "/discover/movie", model.MediaTypeMovie, "with_original_language=ko|tl|th|zh|id|ja"},
	}

	for i, c := range checks {
		items, err := engine.GetDiscoverCategory(context.Background(), c.category, 1)
		if err != nil {
			t.Fatalf("%s failed: %v", c.category, err)
		}
		if len(items) == 0 {
			t.Fatalf("%s expected non-empty items", c.category)
		}
		if items[0].Type != c.wantType {
			t.Errorf("%s type = %s, want %s", c.category, items[0].Type, c.wantType)
		}
		if paths[i] != c.wantPath {
			t.Errorf("%s path = %s, want %s", c.category, paths[i], c.wantPath)
		}
		if !strings.Contains(queries[i], c.wantQ) {
			t.Errorf("%s query %q missing %q", c.category, queries[i], c.wantQ)
		}
	}
}
