package catalog

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/ejhay26/watch2gether/backend/internal/model"
)

func TestGetDiscoverCategory_PaginationAndCategories(t *testing.T) {
	var capturedPath string
	var capturedQuery string

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !strings.HasPrefix(r.URL.Path, "/discover/") {
			http.NotFound(w, r)
			return
		}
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
					ID:          101,
					Title:       "Edge of Tomorrow Duplicate",
					PosterPath:  "/edge.jpg",
					ReleaseDate: "2014-06-06",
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
		if !strings.HasPrefix(r.URL.Path, "/discover/") && !strings.HasPrefix(r.URL.Path, "/trending/") {
			http.NotFound(w, r)
			return
		}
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
		if !strings.HasPrefix(r.URL.Path, "/discover/") {
			http.NotFound(w, r)
			return
		}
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

func TestNormalizeAgeRatingAndEnrichment(t *testing.T) {
	cases := map[string]string{
		"16":    "16+",
		"R-16":  "16+",
		"R":     "18+",
		"TV-MA": "18+",
		"NC-17": "18+",
		"PG-13": "13+",
		"TV-14": "14+",
		"PG":    "PG",
		"G":     "ALL",
	}
	for in, want := range cases {
		if got := normalizeAgeRating(in); got != want {
			t.Errorf("normalizeAgeRating(%q) = %q, want %q", in, got, want)
		}
	}

	var releaseHits int
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		switch r.URL.Path {
		case "/trending/all/day":
			_ = json.NewEncoder(w).Encode(tmdbListResponse{
				Results: []tmdbItem{
					{ID: 7001, Title: "Action Cut", MediaType: "movie"},
					{ID: 7002, Name: "Night Series", MediaType: "tv"},
				},
			})
		case "/movie/7001/release_dates":
			releaseHits++
			_, _ = w.Write([]byte(`{"results":[{"iso_3166_1":"DE","release_dates":[{"certification":"16"}]}]}`))
		case "/tv/7002/content_ratings":
			_, _ = w.Write([]byte(`{"results":[{"iso_3166_1":"US","rating":"TV-MA"}]}`))
		default:
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()

	engine := NewCatalogEngine(nil, []string{"test-key"})
	engine.baseURL = srv.URL

	items, err := engine.GetTrending(context.Background())
	if err != nil {
		t.Fatalf("GetTrending error: %v", err)
	}
	if len(items) != 2 {
		t.Fatalf("expected 2 items, got %d", len(items))
	}
	if items[0].AgeRating != "16+" {
		t.Errorf("expected movie age rating 16+, got %q", items[0].AgeRating)
	}
	if items[1].AgeRating != "18+" {
		t.Errorf("expected tv age rating 18+, got %q", items[1].AgeRating)
	}

	// Second call should read cached age rating without hitting /release_dates again.
	items2, err := engine.GetTrending(context.Background())
	if err != nil {
		t.Fatalf("second GetTrending error: %v", err)
	}
	if items2[0].AgeRating != "16+" || releaseHits != 1 {
		t.Errorf("expected cached 16+ with releaseHits=1, got %q hits=%d", items2[0].AgeRating, releaseHits)
	}
}

func TestPreferDisplayTitleAndOriginFields(t *testing.T) {
	if got := preferDisplayTitle("Brothers", "Ang Probinsyano", "tl", []string{"PH"}); got != "Ang Probinsyano" {
		t.Errorf("expected Ang Probinsyano for Tagalog/PH original_title, got %q", got)
	}
	if got := preferDisplayTitle("Crash Landing on You", "사랑의 불시착", "ko", []string{"KR"}); got != "Crash Landing on You" {
		t.Errorf("expected non-Latin Korean original title to keep localized English title, got %q", got)
	}
	if got := preferDisplayTitle("Obsession", "Obsession", "en", []string{"US"}); got != "Obsession" {
		t.Errorf("expected Obsession unchanged, got %q", got)
	}
}

func TestIntimateContentFilteringAndDynamicCategories(t *testing.T) {
	if !IsIntimateContent("Selina's Gold", "", "Steamy Vivamax production", false) {
		t.Errorf("expected Vivamax/Selina's Gold to be flagged as intimate")
	}
	if !IsIntimateContent("Regular Title", "", "Overview", true) {
		t.Errorf("expected adult=true item to be flagged as intimate")
	}
	if IsIntimateContent("Clayface", "Clayface", "A horror thriller transformation story", false) {
		t.Errorf("expected standard 18+ horror Clayface not to be flagged as intimate")
	}
	if IsIntimateContent("MobLand", "MobLand", "Two warring London crime families clash", false) {
		t.Errorf("expected MobLand not to be flagged as intimate")
	}

	filtered := FilterIntimateItems([]model.MediaItem{
		{ID: "tmdb-movie-1", Title: "Clayface", Overview: "Body horror thriller"},
		{ID: "tmdb-movie-2", Title: "Selina's Gold", Overview: "Vivamax erotic drama"},
	}, false)
	if len(filtered) != 1 || filtered[0].Title != "Clayface" {
		t.Fatalf("expected only Clayface when includeIntimate=false, got %+v", filtered)
	}

	phPath, phType := BuildDiscoverPath("philippine_cinema", false)
	if phType != model.MediaTypeMovie ||
		!strings.Contains(phPath, "without_companies="+tmdbExcludedIntimateCompanies) ||
		!strings.Contains(phPath, "without_keywords="+tmdbExcludedIntimateKeywords) {
		t.Fatalf("unexpected filtered PH path: %s", phPath)
	}

	dynPath, dynType := BuildDiscoverPath("dyn_tv_18_KR_2020s_top", false)
	if dynType != model.MediaTypeTV ||
		!strings.Contains(dynPath, "/discover/tv?") ||
		!strings.Contains(dynPath, "with_genres=18") ||
		!strings.Contains(dynPath, "with_origin_country=KR") ||
		!strings.Contains(dynPath, "first_air_date.gte=2020-01-01") ||
		!strings.Contains(dynPath, "sort_by=vote_average.desc") {
		t.Fatalf("unexpected dynamic discover path: %s (type=%s)", dynPath, dynType)
	}
}

func TestSearchNormalizationAndTVClassification(t *testing.T) {
	st, stripped, yr := normalizeSearchQueryParts("the obsession movie 2026")
	if st != "the obsession" || stripped != "obsession" || yr != "2026" {
		t.Fatalf("unexpected normalizeSearchQueryParts result: title=%q stripped=%q year=%q", st, stripped, yr)
	}

	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		q := r.URL.Query().Get("query")
		switch r.URL.Path {
		case "/search/movie":
			if strings.EqualFold(q, "obsession") && r.URL.Query().Get("primary_release_year") == "2026" {
				_ = json.NewEncoder(w).Encode(tmdbListResponse{
					Results: []tmdbItem{
						{
							ID:               1339713,
							Title:            "Obsession",
							OriginalLanguage: "en",
							ReleaseDate:      "2026-05-13",
							Overview:         "Curry Barker horror thriller.",
						},
					},
				})
				return
			}
			_ = json.NewEncoder(w).Encode(tmdbListResponse{})
		case "/search/tv":
			if strings.Contains(strings.ToLower(q), "ang probinsyano") {
				_ = json.NewEncoder(w).Encode(tmdbListResponse{
					Results: []tmdbItem{
						{
							ID:               66515,
							Name:             "Brothers",
							OriginalName:     "Ang Probinsyano",
							OriginalLanguage: "tl",
							OriginCountry:    []string{"PH"},
							FirstAirDate:     "2015-09-28",
						},
					},
				})
				return
			}
			_ = json.NewEncoder(w).Encode(tmdbListResponse{})
		default:
			_ = json.NewEncoder(w).Encode(tmdbListResponse{})
		}
	}))
	defer srv.Close()

	engine := NewCatalogEngine(nil, []string{"test-key"})
	engine.baseURL = srv.URL

	obsItems, err := engine.SearchWithOptions(context.Background(), "the obsession movie 2026", false)
	if err != nil {
		t.Fatalf("SearchWithOptions failed: %v", err)
	}
	if len(obsItems) != 1 || obsItems[0].ID != "tmdb-movie-1339713" || obsItems[0].Title != "Obsession" {
		t.Fatalf("expected Obsession (2026) movie result, got %+v", obsItems)
	}

	apItems, err := engine.SearchWithOptions(context.Background(), "Ang Probinsyano", false)
	if err != nil {
		t.Fatalf("SearchWithOptions TV failed: %v", err)
	}
	if len(apItems) != 1 || apItems[0].ID != "tmdb-tv-66515" || apItems[0].Type != model.MediaTypeTV || apItems[0].Title != "Ang Probinsyano" {
		t.Fatalf("expected Ang Probinsyano classified as TV with PH title, got %+v", apItems)
	}
}

func TestSplitEpisodesByAirDateGapMultiSeasonAnime(t *testing.T) {
	// 1. 25-episode Noragami-style split (12 + 13 across a >90 day hiatus)
	var nora []tmdbAirDateEpisode
	s1Start := time.Date(2014, 1, 5, 0, 0, 0, 0, time.UTC)
	for i := 1; i <= 12; i++ {
		nora = append(nora, tmdbAirDateEpisode{
			EpisodeNumber: i,
			Name:          fmt.Sprintf("Ep %d", i),
			AirDate:       s1Start.AddDate(0, 0, (i-1)*7).Format("2006-01-02"),
		})
	}
	s2Start := time.Date(2015, 10, 3, 0, 0, 0, 0, time.UTC)
	for i := 13; i <= 25; i++ {
		nora = append(nora, tmdbAirDateEpisode{
			EpisodeNumber: i,
			Name:          fmt.Sprintf("Ep %d", i),
			AirDate:       s2Start.AddDate(0, 0, (i-13)*7).Format("2006-01-02"),
		})
	}
	gotNora := splitEpisodesByAirDateGap(nora, 90)
	if len(gotNora) != 2 || len(gotNora[0].Episodes) != 12 || len(gotNora[1].Episodes) != 13 {
		t.Fatalf("expected 2 seasons (12 + 13), got %d seasons: %+v", len(gotNora), gotNora)
	}

	// 2. 48-episode Apothecary-style split (24 + 24 across a >90 day hiatus)
	var apoth []tmdbAirDateEpisode
	a1Start := time.Date(2023, 10, 22, 0, 0, 0, 0, time.UTC)
	for i := 1; i <= 24; i++ {
		apoth = append(apoth, tmdbAirDateEpisode{
			EpisodeNumber: i,
			Name:          fmt.Sprintf("Apoth %d", i),
			AirDate:       a1Start.AddDate(0, 0, (i-1)*7).Format("2006-01-02"),
		})
	}
	a2Start := time.Date(2025, 1, 10, 0, 0, 0, 0, time.UTC)
	for i := 25; i <= 48; i++ {
		apoth = append(apoth, tmdbAirDateEpisode{
			EpisodeNumber: i,
			Name:          fmt.Sprintf("Apoth %d", i),
			AirDate:       a2Start.AddDate(0, 0, (i-25)*7).Format("2006-01-02"),
		})
	}
	gotApoth := splitEpisodesByAirDateGap(apoth, 90)
	if len(gotApoth) != 2 || len(gotApoth[0].Episodes) != 24 || len(gotApoth[1].Episodes) != 24 {
		t.Fatalf("expected 2 seasons (24 + 24), got %+v", gotApoth)
	}

	// 3. Trailing <4 episode stub merges back into previous season
	var withStub []tmdbAirDateEpisode
	withStub = append(withStub, nora...)
	s3Stub := time.Date(2016, 6, 1, 0, 0, 0, 0, time.UTC)
	for i := 26; i <= 27; i++ {
		withStub = append(withStub, tmdbAirDateEpisode{
			EpisodeNumber: i,
			Name:          fmt.Sprintf("OVA %d", i),
			AirDate:       s3Stub.AddDate(0, 0, (i-26)*7).Format("2006-01-02"),
		})
	}
	gotStub := splitEpisodesByAirDateGap(withStub, 90)
	if len(gotStub) != 2 || len(gotStub[1].Episodes) != 15 {
		t.Fatalf("expected trailing 2-ep stub merged into season 2 (15 eps), got %+v", gotStub)
	}

	// 4. Continuous weekly run with no >=90 day gap returns nil
	var continuous []tmdbAirDateEpisode
	for i := 1; i <= 24; i++ {
		continuous = append(continuous, tmdbAirDateEpisode{
			EpisodeNumber: i,
			Name:          fmt.Sprintf("Cont %d", i),
			AirDate:       a1Start.AddDate(0, 0, (i-1)*7).Format("2006-01-02"),
		})
	}
	if gotCont := splitEpisodesByAirDateGap(continuous, 90); gotCont != nil {
		t.Fatalf("expected nil for continuous weekly run, got %+v", gotCont)
	}
}
