package catalog

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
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
	if capturedQuery != "with_genres=878,14&sort_by=popularity.desc&api_key=test-key&page=3" {
		t.Fatalf("unexpected query: %s", capturedQuery)
	}
}

func TestGetDiscoverCategory_TVAndFallback(t *testing.T) {
	var paths []string
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		paths = append(paths, r.URL.Path)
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

	_, err = engine.GetDiscoverCategory(context.Background(), "non_existent_cat", 1)
	if err != nil {
		t.Fatalf("expected fallback to succeed, got %v", err)
	}
	if len(paths) != 2 || paths[0] != "/discover/tv" || paths[1] != "/trending/all/week" {
		t.Fatalf("unexpected request paths: %v", paths)
	}
}
