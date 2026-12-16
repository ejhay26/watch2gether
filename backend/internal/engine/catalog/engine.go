package catalog

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"sync"
	"time"

	"github.com/ejhay26/watch2gether/backend/internal/engine/video"
	"github.com/ejhay26/watch2gether/backend/internal/model"
)

type CatalogEngine struct {
	archiveProvider *video.ArchiveProvider
	apiKeys         []string
	keyIndex        int
	baseURL         string
	imageBase       string
	client          *http.Client
	ageCacheMu      sync.RWMutex
	ageCache        map[string]string
}

func NewCatalogEngine(archiveProvider *video.ArchiveProvider, apiKeys []string) *CatalogEngine {
	if len(apiKeys) == 0 {
		apiKeys = []string{
			"844dba0bfd8f3a4f3799f6130ef9e335",
			"e9e9d8da18ae29fc430845952232787c",
			"4113f36a3dce79e4deda2209210e3060",
		}
	}
	return &CatalogEngine{
		archiveProvider: archiveProvider,
		apiKeys:         apiKeys,
		keyIndex:        0,
		baseURL:         "https://api.themoviedb.org/3",
		imageBase:       "https://image.tmdb.org/t/p/w500",
		client: &http.Client{
			Timeout: 6 * time.Second,
		},
		ageCache: make(map[string]string),
	}
}

func (c *CatalogEngine) getKey() string {
	if len(c.apiKeys) == 0 {
		return "844dba0bfd8f3a4f3799f6130ef9e335"
	}
	return c.apiKeys[c.keyIndex%len(c.apiKeys)]
}

type tmdbItem struct {
	ID               int      `json:"id"`
	Title            string   `json:"title"`
	OriginalTitle    string   `json:"original_title"`
	Name             string   `json:"name"`
	OriginalName     string   `json:"original_name"`
	OriginalLanguage string   `json:"original_language"`
	OriginCountry    []string `json:"origin_country"`
	MediaType        string   `json:"media_type"`
	PosterPath       string   `json:"poster_path"`
	BackdropPath     string   `json:"backdrop_path"`
	ReleaseDate      string   `json:"release_date"`
	FirstAirDate     string   `json:"first_air_date"`
	VoteAverage      float64  `json:"vote_average"`
	Overview         string   `json:"overview"`
	Adult            bool     `json:"adult"`
}

func isReadableLatinTitle(s string) bool {
	letters := 0
	nonLatin := 0
	for _, r := range s {
		if (r >= 'A' && r <= 'Z') || (r >= 'a' && r <= 'z') {
			letters++
		} else if r > 0x024F {
			nonLatin++
		}
	}
	return letters > 0 && nonLatin == 0
}

func preferDisplayTitle(localizedTitle, origTitle, origLang string, originCountries []string) string {
	loc := strings.TrimSpace(localizedTitle)
	orig := strings.TrimSpace(origTitle)
	if orig == "" || !isReadableLatinTitle(orig) {
		return loc
	}
	lang := strings.ToLower(strings.TrimSpace(origLang))
	isPH := lang == "tl" || lang == "fil"
	if !isPH {
		for _, c := range originCountries {
			if strings.EqualFold(strings.TrimSpace(c), "PH") {
				isPH = true
				break
			}
		}
	}
	if isPH {
		return orig
	}
	return loc
}

func normalizeAgeRating(raw string) string {
	s := strings.ToUpper(strings.TrimSpace(raw))
	if s == "" {
		return ""
	}
	switch s {
	case "NC-17", "X", "18", "18+", "R-18", "R18", "TV-MA", "R", "MA15+", "MA 15+", "VM18", "FSK 18", "FSK18", "K-18":
		return "18+"
	case "16", "16+", "R-16", "R16", "M/16", "15", "15+", "FSK 16", "FSK16", "16A", "VM16", "M18":
		return "16+"
	case "14", "14+", "TV-14", "PG-13", "PG13", "13", "13+", "12", "12+", "12A", "FSK 12", "FSK12", "PG-12", "M":
		if s == "14" || s == "14+" || s == "TV-14" {
			return "14+"
		}
		return "13+"
	case "PG", "TV-PG", "7+", "10+", "FSK 6", "6":
		return "PG"
	case "G", "TV-G", "TV-Y", "TV-Y7", "U", "ALL", "FSK 0", "AL":
		return "ALL"
	}
	if len([]rune(s)) <= 6 {
		return s
	}
	return ""
}

func (c *CatalogEngine) getCachedAgeRating(id string) (string, bool) {
	c.ageCacheMu.RLock()
	defer c.ageCacheMu.RUnlock()
	if c.ageCache == nil {
		return "", false
	}
	v, ok := c.ageCache[id]
	return v, ok
}

func (c *CatalogEngine) setCachedAgeRating(id, rating string) {
	c.ageCacheMu.Lock()
	defer c.ageCacheMu.Unlock()
	if c.ageCache == nil {
		c.ageCache = make(map[string]string)
	}
	c.ageCache[id] = rating
}

func pickRegionalCert(entries []struct {
	ISO3166_1 string
	Certs     []string
}) string {
	preferred := []string{"US", "GB", "DE", "PH", "KR", "AU", "CA", "BR"}
	for _, cc := range preferred {
		for _, e := range entries {
			if e.ISO3166_1 == cc {
				for _, cert := range e.Certs {
					if norm := normalizeAgeRating(cert); norm != "" {
						return norm
					}
				}
			}
		}
	}
	for _, e := range entries {
		for _, cert := range e.Certs {
			if norm := normalizeAgeRating(cert); norm != "" {
				return norm
			}
		}
	}
	return ""
}

func (c *CatalogEngine) fetchAgeRating(ctx context.Context, mType, tmdbID string) string {
	id := fmt.Sprintf("tmdb-%s-%s", mType, tmdbID)
	if cached, ok := c.getCachedAgeRating(id); ok {
		return cached
	}

	var endpoint string
	if mType == "tv" {
		endpoint = fmt.Sprintf("%s/tv/%s/content_ratings?api_key=%s", c.baseURL, tmdbID, c.getKey())
	} else {
		endpoint = fmt.Sprintf("%s/movie/%s/release_dates?api_key=%s", c.baseURL, tmdbID, c.getKey())
	}

	req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
	if err != nil {
		return ""
	}
	resp, err := c.client.Do(req)
	if err != nil {
		return ""
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return ""
	}

	var cert string
	if mType == "tv" {
		var raw struct {
			Results []struct {
				ISO3166_1 string `json:"iso_3166_1"`
				Rating    string `json:"rating"`
			} `json:"results"`
		}
		if err := json.NewDecoder(resp.Body).Decode(&raw); err == nil {
			entries := make([]struct {
				ISO3166_1 string
				Certs     []string
			}, 0, len(raw.Results))
			for _, r := range raw.Results {
				entries = append(entries, struct {
					ISO3166_1 string
					Certs     []string
				}{ISO3166_1: r.ISO3166_1, Certs: []string{r.Rating}})
			}
			cert = pickRegionalCert(entries)
		}
	} else {
		var raw struct {
			Results []struct {
				ISO3166_1    string `json:"iso_3166_1"`
				ReleaseDates []struct {
					Certification string `json:"certification"`
				} `json:"release_dates"`
			} `json:"results"`
		}
		if err := json.NewDecoder(resp.Body).Decode(&raw); err == nil {
			entries := make([]struct {
				ISO3166_1 string
				Certs     []string
			}, 0, len(raw.Results))
			for _, r := range raw.Results {
				certs := make([]string, 0, len(r.ReleaseDates))
				for _, rd := range r.ReleaseDates {
					certs = append(certs, rd.Certification)
				}
				entries = append(entries, struct {
					ISO3166_1 string
					Certs     []string
				}{ISO3166_1: r.ISO3166_1, Certs: certs})
			}
			cert = pickRegionalCert(entries)
		}
	}

	c.setCachedAgeRating(id, cert)
	return cert
}

func (c *CatalogEngine) enrichAgeRatings(ctx context.Context, items []model.MediaItem) {
	if len(items) == 0 {
		return
	}
	enrichCtx, cancel := context.WithTimeout(ctx, 1800*time.Millisecond)
	defer cancel()

	limit := len(items)
	if limit > 24 {
		limit = 24
	}

	sem := make(chan struct{}, 8)
	var wg sync.WaitGroup
	for i := 0; i < limit; i++ {
		if items[i].AgeRating != "" {
			continue
		}
		parts := strings.Split(items[i].ID, "-")
		if len(parts) < 3 || parts[0] != "tmdb" {
			continue
		}
		mType := parts[1]
		tmdbID := parts[2]
		if cached, ok := c.getCachedAgeRating(items[i].ID); ok {
			items[i].AgeRating = cached
			continue
		}
		idx := i
		wg.Add(1)
		go func() {
			defer wg.Done()
			select {
			case sem <- struct{}{}:
			case <-enrichCtx.Done():
				return
			}
			defer func() { <-sem }()
			if cert := c.fetchAgeRating(enrichCtx, mType, tmdbID); cert != "" {
				items[idx].AgeRating = cert
			}
		}()
	}
	wg.Wait()
}

type tmdbListResponse struct {
	Results []tmdbItem `json:"results"`
}

func (c *CatalogEngine) mapTMDBItems(results []tmdbItem, fallbackType model.MediaType, seen map[string]bool) []model.MediaItem {
	var items []model.MediaItem
	bannerBase := strings.Replace(c.imageBase, "/w500", "/w780", 1)
	if seen == nil {
		seen = make(map[string]bool)
	}
	for _, item := range results {
		if item.MediaType != "" && item.MediaType != "movie" && item.MediaType != "tv" {
			continue
		}
		rawTitle := item.Title
		if rawTitle == "" {
			rawTitle = item.Name
		}
		origTitle := item.OriginalTitle
		if origTitle == "" {
			origTitle = item.OriginalName
		}
		origLang := strings.ToLower(strings.TrimSpace(item.OriginalLanguage))
		title := preferDisplayTitle(rawTitle, origTitle, origLang, item.OriginCountry)
		if title == "" {
			continue
		}

		mType := fallbackType
		if item.MediaType == "tv" {
			mType = model.MediaTypeTV
		} else if item.MediaType == "movie" {
			mType = model.MediaTypeMovie
		} else if item.FirstAirDate != "" && item.ReleaseDate == "" {
			mType = model.MediaTypeTV
		}

		id := fmt.Sprintf("tmdb-%s-%d", mType, item.ID)
		if seen[id] {
			continue
		}
		seen[id] = true

		poster := "https://images.unsplash.com/photo-1489599849927-2ee91cede3ba?w=500&q=80"
		if item.PosterPath != "" {
			poster = c.imageBase + item.PosterPath
		}

		banner := poster
		if item.BackdropPath != "" {
			banner = bannerBase + item.BackdropPath
		}

		year := item.ReleaseDate
		if year == "" {
			year = item.FirstAirDate
		}
		if len(year) >= 4 {
			year = year[:4]
		}

		rating := "7.5"
		if item.VoteAverage > 0 {
			rating = fmt.Sprintf("%.1f", item.VoteAverage)
		}

		overview := item.Overview
		if overview == "" {
			overview = fmt.Sprintf("Stream %s on JakiFlix.", title)
		}

		ageRating := ""
		if item.Adult {
			ageRating = "18+"
		}

		items = append(items, model.MediaItem{
			ID:               id,
			Title:            title,
			OriginalTitle:    origTitle,
			OriginalLanguage: origLang,
			Type:             mType,
			Poster:           poster,
			Banner:           banner,
			Year:             year,
			Rating:           rating,
			RatingSource:     "TMDB",
			Quality:          "1080p HD",
			AgeRating:        ageRating,
			Overview:         overview,
		})
	}
	return items
}

func (c *CatalogEngine) GetTrending(ctx context.Context) ([]model.MediaItem, error) {
	var items []model.MediaItem
	seen := make(map[string]bool)

	// 1. Fetch TMDB trending first so users see what is actually popular right now
	endpoint := fmt.Sprintf("%s/trending/all/day?api_key=%s", c.baseURL, c.getKey())
	req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
	if err == nil {
		resp, err := c.client.Do(req)
		if err == nil && resp.StatusCode == http.StatusOK {
			defer resp.Body.Close()
			var res tmdbListResponse
			if err := json.NewDecoder(resp.Body).Decode(&res); err == nil {
				items = append(items, c.mapTMDBItems(res.Results, model.MediaTypeMovie, seen)...)
			}
		}
	}

	c.enrichAgeRatings(ctx, items)
	return items, nil
}

// GetDiscoverCategory fetches a paginated discover category for lazy infinite home scrolling.
func (c *CatalogEngine) GetDiscoverCategory(ctx context.Context, category string, page int) ([]model.MediaItem, error) {
	if page < 1 {
		page = 1
	}

	now := time.Now().UTC()
	today := now.Format("2006-01-02")
	recentMovieCutoff := now.AddDate(-1, -6, 0).Format("2006-01-02")
	recentTVCutoff := now.AddDate(-4, 0, 0).Format("2006-01-02")
	recentAnimeCutoff := now.AddDate(-3, 0, 0).Format("2006-01-02")
	recentAirCutoff := now.AddDate(0, -8, 0).Format("2006-01-02")

	path := ""
	fallbackType := model.MediaTypeMovie
	switch strings.ToLower(strings.TrimSpace(category)) {
	case "popular_movies":
		path = fmt.Sprintf("/discover/movie?primary_release_date.gte=%s&primary_release_date.lte=%s&vote_count.gte=60&sort_by=popularity.desc", recentMovieCutoff, today)
	case "top_rated_movies":
		path = fmt.Sprintf("/discover/movie?primary_release_date.lte=%s&vote_count.gte=500&sort_by=vote_average.desc", today)
	case "action_thrillers":
		path = fmt.Sprintf("/discover/movie?with_genres=28,53&primary_release_date.gte=%s&primary_release_date.lte=%s&vote_count.gte=60&sort_by=popularity.desc", recentTVCutoff, today)
	case "scifi_fantasy":
		path = fmt.Sprintf("/discover/movie?with_genres=878,14&primary_release_date.gte=%s&primary_release_date.lte=%s&vote_count.gte=60&sort_by=popularity.desc", recentTVCutoff, today)
	case "comedy_hits":
		path = fmt.Sprintf("/discover/movie?with_genres=35&primary_release_date.gte=%s&primary_release_date.lte=%s&vote_count.gte=60&sort_by=popularity.desc", recentTVCutoff, today)
	case "horror_nights":
		path = fmt.Sprintf("/discover/movie?with_genres=27&primary_release_date.gte=%s&primary_release_date.lte=%s&vote_count.gte=50&sort_by=popularity.desc", recentTVCutoff, today)
	case "animation_picks":
		path = fmt.Sprintf("/discover/movie?with_genres=16&primary_release_date.gte=%s&primary_release_date.lte=%s&vote_count.gte=60&sort_by=popularity.desc", recentTVCutoff, today)
	case "family_favorites":
		path = fmt.Sprintf("/discover/movie?with_genres=10751&primary_release_date.gte=%s&primary_release_date.lte=%s&vote_count.gte=50&sort_by=popularity.desc", recentTVCutoff, today)
	case "documentaries":
		path = fmt.Sprintf("/discover/movie?with_genres=99&primary_release_date.gte=%s&primary_release_date.lte=%s&vote_count.gte=30&sort_by=popularity.desc", recentTVCutoff, today)
	case "popular_tv":
		path = fmt.Sprintf("/discover/tv?air_date.gte=%s&first_air_date.gte=%s&without_genres=10762,10763,10764,10767&vote_count.gte=50&sort_by=popularity.desc", recentAirCutoff, recentTVCutoff)
		fallbackType = model.MediaTypeTV
	case "top_rated_tv":
		path = fmt.Sprintf("/discover/tv?first_air_date.lte=%s&without_genres=10762,10763,10764,10767&vote_count.gte=300&sort_by=vote_average.desc", today)
		fallbackType = model.MediaTypeTV
	case "drama_series":
		path = fmt.Sprintf("/discover/tv?with_genres=18&first_air_date.gte=%s&air_date.gte=%s&without_genres=10762,10763,10764,10766,10767&vote_count.gte=50&sort_by=popularity.desc", recentTVCutoff, recentAirCutoff)
		fallbackType = model.MediaTypeTV
	case "anime_series":
		path = fmt.Sprintf("/discover/tv?with_genres=16&with_original_language=ja&without_genres=10762&first_air_date.gte=%s&air_date.lte=%s&vote_count.gte=40&sort_by=popularity.desc", recentAnimeCutoff, today)
		fallbackType = model.MediaTypeTV
	case "asian_dramas":
		path = "/discover/tv?with_original_language=ko|zh|th|tl|id|ja&include_adult=false&without_genres=16,10762,10763,10764,10767&first_air_date.gte=2018-01-01&vote_count.gte=40&sort_by=popularity.desc"
		fallbackType = model.MediaTypeTV
	case "philippine_cinema":
		path = "/discover/movie?with_origin_country=PH&include_adult=false&vote_count.gte=25&vote_average.gte=6.0&sort_by=popularity.desc"
		fallbackType = model.MediaTypeMovie
	case "philippine_series":
		path = "/discover/tv?with_origin_country=PH&include_adult=false&without_genres=10763,10764,10767&vote_count.gte=5&sort_by=popularity.desc"
		fallbackType = model.MediaTypeTV
	case "korean_dramas":
		path = "/discover/tv?with_original_language=ko&include_adult=false&without_genres=16,10762,10763,10764,10767&first_air_date.gte=2018-01-01&vote_count.gte=40&sort_by=popularity.desc"
		fallbackType = model.MediaTypeTV
	case "thai_chinese_asian":
		path = "/discover/tv?with_original_language=th|zh|id&include_adult=false&without_genres=16,10762,10763,10764,10767&first_air_date.gte=2018-01-01&vote_count.gte=20&sort_by=popularity.desc"
		fallbackType = model.MediaTypeTV
	case "asian_movies":
		path = "/discover/movie?with_original_language=ko|tl|th|zh|id|ja&include_adult=false&without_genres=16&primary_release_date.gte=2016-01-01&vote_count.gte=80&sort_by=popularity.desc"
		fallbackType = model.MediaTypeMovie
	default:
		path = "/trending/all/week"
	}

	sep := "?"
	if strings.Contains(path, "?") {
		sep = "&"
	}
	endpoint := fmt.Sprintf("%s%s%sapi_key=%s&page=%d", c.baseURL, path, sep, c.getKey(), page)

	req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
	if err != nil {
		return nil, err
	}
	resp, err := c.client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("tmdb discover returned status %d", resp.StatusCode)
	}

	var res tmdbListResponse
	if err := json.NewDecoder(resp.Body).Decode(&res); err != nil {
		return nil, err
	}
	items := c.mapTMDBItems(res.Results, fallbackType, nil)
	c.enrichAgeRatings(ctx, items)
	return items, nil
}

func (c *CatalogEngine) Search(ctx context.Context, query string) ([]model.MediaItem, error) {
	var items []model.MediaItem
	seen := make(map[string]bool)

	cleanQ := strings.TrimSpace(query)
	lowerQ := strings.ToLower(cleanQ)
	fuzzyQ := model.CleanForFuzzyMatch(cleanQ)

	// 1. Search verified archive films (only valid entries with poster)
	for _, vf := range c.archiveProvider.GetAllFilms() {
		if vf.Poster == "" {
			continue
		}
		titleLower := strings.ToLower(vf.Title)
		titleFuzzy := model.CleanForFuzzyMatch(vf.Title)
		if strings.Contains(titleLower, lowerQ) || (fuzzyQ != "" && (titleFuzzy == fuzzyQ || strings.Contains(titleFuzzy, fuzzyQ))) {
			id := fmt.Sprintf("tmdb-movie-%s", vf.TMDBID)
			seen[id] = true
			yr := vf.Year
			if yr == "<nil>" || yr == "nil" {
				yr = ""
			}
			items = append(items, model.MediaItem{
				ID:           id,
				Title:        vf.Title,
				Type:         model.MediaTypeMovie,
				Poster:       vf.Poster,
				Banner:       vf.Banner,
				Year:         yr,
				Rating:       vf.Rating,
				RatingSource: "TMDB",
				Quality:      "1080p HD",
				Duration:     vf.Duration,
				Overview:     vf.Overview,
			})
		}
	}

	// 2. Parse year queries like "Camp 2025" or "Rush Hour 1998"
	reYear := regexp.MustCompile(`^(.*?)\s+(19\d\d|20\d\d)$`)
	yearMatches := reYear.FindStringSubmatch(cleanQ)
	var searchTitle string
	var searchYear string
	if len(yearMatches) == 3 {
		searchTitle = strings.TrimSpace(yearMatches[1])
		searchYear = strings.TrimSpace(yearMatches[2])
	}

	// 3. Generate query variants to handle dot-separated words (e.g. t.i.t.l.e.), symbols, acronyms
	variants := model.GenerateSearchQueryVariants(cleanQ)
	var endpoints []string

	if searchYear != "" {
		endpoints = append(endpoints,
			fmt.Sprintf("%s/search/movie?api_key=%s&query=%s&primary_release_year=%s", c.baseURL, c.getKey(), url.QueryEscape(searchTitle), searchYear),
			fmt.Sprintf("%s/search/tv?api_key=%s&query=%s&first_air_date_year=%s", c.baseURL, c.getKey(), url.QueryEscape(searchTitle), searchYear),
			fmt.Sprintf("%s/search/multi?api_key=%s&query=%s", c.baseURL, c.getKey(), url.QueryEscape(cleanQ)),
			fmt.Sprintf("%s/search/multi?api_key=%s&query=%s", c.baseURL, c.getKey(), url.QueryEscape(searchTitle)),
		)
	} else {
		for _, v := range variants {
			endpoints = append(endpoints, fmt.Sprintf("%s/search/multi?api_key=%s&query=%s", c.baseURL, c.getKey(), url.QueryEscape(v)))
		}
	}

	for _, endpoint := range endpoints {
		req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
		if err != nil {
			continue
		}
		resp, err := c.client.Do(req)
		if err != nil || resp.StatusCode != http.StatusOK {
			continue
		}

		var res tmdbListResponse
		if err := json.NewDecoder(resp.Body).Decode(&res); err == nil {
			for _, item := range res.Results {
				if item.MediaType != "" && item.MediaType != "movie" && item.MediaType != "tv" {
					continue
				}
				rawTitle := item.Title
				if rawTitle == "" {
					rawTitle = item.Name
				}
				origTitle := item.OriginalTitle
				if origTitle == "" {
					origTitle = item.OriginalName
				}
				origLang := strings.ToLower(strings.TrimSpace(item.OriginalLanguage))
				title := preferDisplayTitle(rawTitle, origTitle, origLang, item.OriginCountry)
				if title == "" {
					continue
				}

				mType := model.MediaTypeMovie
				if item.MediaType == "tv" {
					mType = model.MediaTypeTV
				}

				id := fmt.Sprintf("tmdb-%s-%d", mType, item.ID)
				if seen[id] {
					continue
				}
				seen[id] = true

				poster := ""
				if item.PosterPath != "" {
					poster = c.imageBase + item.PosterPath
				} else {
					poster = "https://images.unsplash.com/photo-1489599849927-2ee91cede3ba?w=500&q=80"
				}

				banner := poster
				if item.BackdropPath != "" {
					banner = c.imageBase + item.BackdropPath
				}

				year := item.ReleaseDate
				if year == "" {
					year = item.FirstAirDate
				}
				if len(year) >= 4 {
					year = year[:4]
				}

				rating := "7.5"
				if item.VoteAverage > 0 {
					rating = fmt.Sprintf("%.1f", item.VoteAverage)
				}

				items = append(items, model.MediaItem{
					ID:               id,
					Title:            title,
					OriginalTitle:    origTitle,
					OriginalLanguage: origLang,
					Type:             mType,
					Poster:           poster,
					Banner:           banner,
					Year:             year,
					Rating:           rating,
					RatingSource:     "TMDB",
					Quality:          "1080p HD",
					Overview:         item.Overview,
				})
			}
		}
		resp.Body.Close()
	}

	c.enrichAgeRatings(ctx, items)
	return items, nil
}

// GetRecommendations fetches contextual recommendations based on the currently watched media
func (c *CatalogEngine) GetRecommendations(ctx context.Context, id string) ([]model.MediaItem, error) {
	parts := strings.Split(id, "-")
	if len(parts) >= 3 && parts[0] == "tmdb" {
		mType := parts[1] // "movie" or "tv"
		tmdbID := parts[2]
		endpoint := fmt.Sprintf("%s/%s/%s/recommendations?api_key=%s", c.baseURL, mType, tmdbID, c.getKey())
		req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
		if err == nil {
			resp, err := c.client.Do(req)
			if err == nil && resp.StatusCode == http.StatusOK {
				defer resp.Body.Close()
				var res tmdbListResponse
				if err := json.NewDecoder(resp.Body).Decode(&res); err == nil && len(res.Results) > 0 {
					var items []model.MediaItem
					for _, item := range res.Results {
						rawTitle := item.Title
						if rawTitle == "" {
							rawTitle = item.Name
						}
						origTitle := item.OriginalTitle
						if origTitle == "" {
							origTitle = item.OriginalName
						}
						origLang := strings.ToLower(strings.TrimSpace(item.OriginalLanguage))
						title := preferDisplayTitle(rawTitle, origTitle, origLang, item.OriginCountry)
						if title == "" {
							continue
						}

						mTypeItem := model.MediaTypeMovie
						if item.MediaType == "tv" || mType == "tv" {
							mTypeItem = model.MediaTypeTV
						}

						poster := ""
						if item.PosterPath != "" {
							poster = c.imageBase + item.PosterPath
						}
						banner := poster
						if item.BackdropPath != "" {
							banner = c.imageBase + item.BackdropPath
						}

						year := item.ReleaseDate
						if year == "" {
							year = item.FirstAirDate
						}
						if len(year) >= 4 {
							year = year[:4]
						}

						rating := "7.5"
						if item.VoteAverage > 0 {
							rating = fmt.Sprintf("%.1f", item.VoteAverage)
						}

						items = append(items, model.MediaItem{
							ID:               fmt.Sprintf("tmdb-%s-%d", mTypeItem, item.ID),
							Title:            title,
							OriginalTitle:    origTitle,
							OriginalLanguage: origLang,
							Type:             mTypeItem,
							Poster:           poster,
							Banner:           banner,
							Year:             year,
							Rating:           rating,
							RatingSource:     "TMDB",
							Quality:          "1080p HD",
							Overview:         item.Overview,
						})
					}
					if len(items) > 0 {
						return items, nil
					}
				}
			}
		}
	}

	// Fallback to trending
	return c.GetTrending(ctx)
}

func (c *CatalogEngine) GetDetails(ctx context.Context, id string) (*model.MediaDetails, error) {
	// Check if in archive provider
	if vf, found := c.archiveProvider.Match(id, ""); found {
		return &model.MediaDetails{
			MediaItem: model.MediaItem{
				ID:           fmt.Sprintf("tmdb-movie-%s", vf.TMDBID),
				Title:        vf.Title,
				Type:         model.MediaTypeMovie,
				Poster:       vf.Poster,
				Banner:       vf.Banner,
				Year:         vf.Year,
				Rating:       vf.Rating,
				RatingSource: "TMDB",
				Quality:      "1080p HD",
				Duration:     vf.Duration,
				Overview:     vf.Overview,
			},
			Genres:  []string{"Classic", "Drama", "Featured"},
			Seasons: []int{},
		}, nil
	}

	parts := strings.Split(id, "-")
	if len(parts) < 3 {
		return nil, fmt.Errorf("invalid tmdb id format: %s", id)
	}

	mType := parts[1]
	tmdbID := parts[2]

	endpoint := fmt.Sprintf("%s/%s/%s?api_key=%s", c.baseURL, mType, tmdbID, c.getKey())
	req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
	if err != nil {
		return nil, err
	}

	resp, err := c.client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()

	var detailsRaw struct {
		Title            string   `json:"title"`
		OriginalTitle    string   `json:"original_title"`
		Name             string   `json:"name"`
		OriginalName     string   `json:"original_name"`
		OriginalLanguage string   `json:"original_language"`
		OriginCountry    []string `json:"origin_country"`
		Overview         string   `json:"overview"`
		PosterPath       string   `json:"poster_path"`
		BackdropPath     string   `json:"backdrop_path"`
		ReleaseDate      string   `json:"release_date"`
		FirstAirDate     string   `json:"first_air_date"`
		VoteAverage      float64  `json:"vote_average"`
		Runtime          int      `json:"runtime"`
		NumberOfSeasons  int      `json:"number_of_seasons"`
		Genres           []struct {
			Name string `json:"name"`
		} `json:"genres"`
	}

	if err := json.NewDecoder(resp.Body).Decode(&detailsRaw); err != nil {
		return nil, err
	}

	rawTitle := detailsRaw.Title
	if rawTitle == "" {
		rawTitle = detailsRaw.Name
	}
	origTitle := detailsRaw.OriginalTitle
	if origTitle == "" {
		origTitle = detailsRaw.OriginalName
	}
	origLang := strings.ToLower(strings.TrimSpace(detailsRaw.OriginalLanguage))
	title := preferDisplayTitle(rawTitle, origTitle, origLang, detailsRaw.OriginCountry)

	var genres []string
	for _, g := range detailsRaw.Genres {
		genres = append(genres, g.Name)
	}

	year := detailsRaw.ReleaseDate
	if year == "" {
		year = detailsRaw.FirstAirDate
	}
	if len(year) >= 4 {
		year = year[:4]
	}

	var seasons []int
	numSeasons := detailsRaw.NumberOfSeasons
	if mType == "tv" {
		if numSeasons < 1 {
			numSeasons = 1
		}
		for i := 1; i <= numSeasons; i++ {
			seasons = append(seasons, i)
		}
	}

	duration := ""
	if mType == "movie" {
		if detailsRaw.Runtime > 0 {
			duration = fmt.Sprintf("%dh %dm", detailsRaw.Runtime/60, detailsRaw.Runtime%60)
		} else {
			duration = "1h 45m"
		}
	}

	poster := ""
	if detailsRaw.PosterPath != "" {
		poster = c.imageBase + detailsRaw.PosterPath
	} else {
		poster = "https://images.unsplash.com/photo-1489599849927-2ee91cede3ba?w=500&q=80"
	}

	banner := poster
	if detailsRaw.BackdropPath != "" {
		banner = c.imageBase + detailsRaw.BackdropPath
	}

	rating := "7.5"
	if detailsRaw.VoteAverage > 0 {
		rating = fmt.Sprintf("%.1f", detailsRaw.VoteAverage)
	}

	ageRating := c.fetchAgeRating(ctx, mType, tmdbID)

	return &model.MediaDetails{
		MediaItem: model.MediaItem{
			ID:               id,
			Title:            title,
			OriginalTitle:    origTitle,
			OriginalLanguage: origLang,
			Type:             model.MediaType(mType),
			Poster:       poster,
			Banner:       banner,
			Year:         year,
			Rating:       rating,
			RatingSource: "TMDB",
			Quality:      "1080p HD",
			AgeRating:    ageRating,
			Duration:     duration,
			Overview:     detailsRaw.Overview,
		},
		Genres:  genres,
		Seasons: seasons,
	}, nil
}

func (c *CatalogEngine) GetEpisodes(ctx context.Context, id string, season int) ([]model.Episode, error) {
	parts := strings.Split(id, "-")
	if len(parts) < 3 {
		return []model.Episode{}, nil
	}

	mType := parts[1]
	tmdbID := parts[2]

	if mType == "movie" {
		// Movies do not have episodic breakdown
		return []model.Episode{}, nil
	}

	// TV Show episodes
	endpoint := fmt.Sprintf("%s/tv/%s/season/%d?api_key=%s", c.baseURL, tmdbID, season, c.getKey())
	req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
	if err != nil {
		return nil, err
	}

	resp, err := c.client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()

	var seasonData struct {
		Episodes []struct {
			ID            int    `json:"id"`
			EpisodeNumber int    `json:"episode_number"`
			Name          string `json:"name"`
			Overview      string `json:"overview"`
		} `json:"episodes"`
	}

	if err := json.NewDecoder(resp.Body).Decode(&seasonData); err != nil {
		return nil, err
	}

	var episodes []model.Episode
	for _, ep := range seasonData.Episodes {
		name := ep.Name
		if name == "" {
			name = fmt.Sprintf("Episode %d", ep.EpisodeNumber)
		}
		overview := ep.Overview
		if overview == "" {
			overview = fmt.Sprintf("Episode %d of Season %d.", ep.EpisodeNumber, season)
		}
		episodes = append(episodes, model.Episode{
			ID:       fmt.Sprintf("%s-s%d-e%d", id, season, ep.EpisodeNumber),
			Number:   ep.EpisodeNumber,
			Season:   season,
			Title:    name,
			Overview: overview,
		})
	}

	if len(episodes) == 0 {
		episodes = append(episodes, model.Episode{
			ID:       fmt.Sprintf("%s-s%d-e1", id, season),
			Number:   1,
			Season:   season,
			Title:    "Episode 1",
			Overview: "Premiere episode.",
		})
	}

	return episodes, nil
}
