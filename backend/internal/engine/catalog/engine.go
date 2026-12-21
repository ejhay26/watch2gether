package catalog

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/ejhay26/watch2gether/backend/internal/engine/video"
	"github.com/ejhay26/watch2gether/backend/internal/model"
)

const (
	// Vivamax & Vivamax Original Series TMDB production company IDs
	tmdbExcludedIntimateCompanies = "149142|173083"
	// TMDB keyword IDs: softcore, erotica, vintage erotica, softcore psychosexual
	tmdbExcludedIntimateKeywords = "155477|325693|219371|390308"
)

type CatalogEngine struct {
	archiveProvider   *video.ArchiveProvider
	apiKeys           []string
	keyIndex          int
	baseURL           string
	imageBase         string
	client            *http.Client
	ageCacheMu        sync.RWMutex
	ageCache          map[string]string
	episodeGroupCache sync.Map
}

type tmdbGroupedEpisode struct {
	OrigSeason  int
	OrigEpisode int
	Name        string
	Overview    string
}

type tmdbVirtualSeason struct {
	SeasonNumber int
	Name         string
	Episodes     []tmdbGroupedEpisode
}

type tmdbEpisodeGroupSummary struct {
	ID           string `json:"id"`
	Name         string `json:"name"`
	Type         int    `json:"type"`
	GroupCount   int    `json:"group_count"`
	EpisodeCount int    `json:"episode_count"`
}

func (c *CatalogEngine) pickBestEpisodeGroup(results []tmdbEpisodeGroupSummary, expectedEps int) string {
	minEps := expectedEps * 6 / 10
	if minEps < 12 {
		minEps = 12
	}
	for _, wantType := range []int{6, 7, 1} {
		bestID := ""
		bestEps := 0
		for _, g := range results {
			if g.Type != wantType || g.GroupCount < 2 || g.ID == "" {
				continue
			}
			if g.EpisodeCount >= minEps && g.EpisodeCount > bestEps {
				bestID = g.ID
				bestEps = g.EpisodeCount
			}
		}
		if bestID != "" {
			return bestID
		}
	}
	return ""
}

func (c *CatalogEngine) fetchVirtualSeasonsForGroup(ctx context.Context, cacheID, groupID string) []tmdbVirtualSeason {
	endpoint := fmt.Sprintf("%s/tv/episode_group/%s?api_key=%s", c.baseURL, url.PathEscape(groupID), c.getKey())
	req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
	if err != nil {
		return nil
	}
	resp, err := c.client.Do(req)
	if err != nil {
		return nil
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil
	}
	var payload struct {
		Groups []struct {
			Order    int    `json:"order"`
			Name     string `json:"name"`
			Episodes []struct {
				SeasonNumber  int    `json:"season_number"`
				EpisodeNumber int    `json:"episode_number"`
				Name          string `json:"name"`
				Overview      string `json:"overview"`
			} `json:"episodes"`
		} `json:"groups"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&payload); err != nil {
		return nil
	}
	sort.SliceStable(payload.Groups, func(i, j int) bool {
		return payload.Groups[i].Order < payload.Groups[j].Order
	})
	var seasons []tmdbVirtualSeason
	for _, g := range payload.Groups {
		if g.Order <= 0 || strings.Contains(strings.ToLower(strings.TrimSpace(g.Name)), "special") {
			continue
		}
		var eps []tmdbGroupedEpisode
		hasRegular := false
		for _, e := range g.Episodes {
			if e.SeasonNumber > 0 {
				hasRegular = true
			}
			eps = append(eps, tmdbGroupedEpisode{
				OrigSeason:  e.SeasonNumber,
				OrigEpisode: e.EpisodeNumber,
				Name:        strings.TrimSpace(e.Name),
				Overview:    strings.TrimSpace(e.Overview),
			})
		}
		if !hasRegular || len(eps) == 0 {
			continue
		}
		seasons = append(seasons, tmdbVirtualSeason{
			SeasonNumber: len(seasons) + 1,
			Name:         strings.TrimSpace(g.Name),
			Episodes:     eps,
		})
	}
	if len(seasons) >= 2 {
		c.episodeGroupCache.Store(cacheID, seasons)
		return seasons
	}
	return nil
}

type tmdbAirDateEpisode struct {
	EpisodeNumber int    `json:"episode_number"`
	Name          string `json:"name"`
	Overview      string `json:"overview"`
	AirDate       string `json:"air_date"`
}

func splitEpisodesByAirDateGap(eps []tmdbAirDateEpisode, minGapDays int) []tmdbVirtualSeason {
	valid := make([]tmdbAirDateEpisode, 0, len(eps))
	for _, ep := range eps {
		if ep.EpisodeNumber > 0 {
			valid = append(valid, ep)
		}
	}
	if len(valid) < 2 {
		return nil
	}
	sort.SliceStable(valid, func(i, j int) bool {
		return valid[i].EpisodeNumber < valid[j].EpisodeNumber
	})
	if minGapDays <= 0 {
		minGapDays = 90
	}
	gapThreshold := time.Duration(minGapDays) * 24 * time.Hour

	var chunks [][]tmdbAirDateEpisode
	var cur []tmdbAirDateEpisode
	var lastDate time.Time
	hasLastDate := false

	for _, ep := range valid {
		dateStr := strings.TrimSpace(ep.AirDate)
		if d, err := time.Parse("2006-01-02", dateStr); err == nil {
			if hasLastDate && len(cur) > 0 && d.Sub(lastDate) >= gapThreshold {
				chunks = append(chunks, cur)
				cur = nil
			}
			lastDate = d
			hasLastDate = true
		}
		cur = append(cur, ep)
	}
	if len(cur) > 0 {
		chunks = append(chunks, cur)
	}
	if len(chunks) >= 2 && len(chunks[len(chunks)-1]) < 4 {
		chunks[len(chunks)-2] = append(chunks[len(chunks)-2], chunks[len(chunks)-1]...)
		chunks = chunks[:len(chunks)-1]
	}
	if len(chunks) < 2 {
		return nil
	}

	seasons := make([]tmdbVirtualSeason, 0, len(chunks))
	for i, ch := range chunks {
		grouped := make([]tmdbGroupedEpisode, 0, len(ch))
		for _, ep := range ch {
			grouped = append(grouped, tmdbGroupedEpisode{
				OrigSeason:  1,
				OrigEpisode: ep.EpisodeNumber,
				Name:        strings.TrimSpace(ep.Name),
				Overview:    strings.TrimSpace(ep.Overview),
			})
		}
		seasons = append(seasons, tmdbVirtualSeason{
			SeasonNumber: i + 1,
			Name:         fmt.Sprintf("Season %d", i+1),
			Episodes:     grouped,
		})
	}
	return seasons
}

func (c *CatalogEngine) fetchVirtualSeasonsByAirDateGap(ctx context.Context, cacheID, tmdbID string) []tmdbVirtualSeason {
	endpoint := fmt.Sprintf("%s/tv/%s/season/1?api_key=%s", c.baseURL, url.PathEscape(tmdbID), c.getKey())
	req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
	if err != nil {
		return nil
	}
	resp, err := c.client.Do(req)
	if err != nil {
		return nil
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil
	}
	var payload struct {
		Episodes []tmdbAirDateEpisode `json:"episodes"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&payload); err != nil {
		return nil
	}
	seasons := splitEpisodesByAirDateGap(payload.Episodes, 90)
	if len(seasons) >= 2 {
		c.episodeGroupCache.Store(cacheID, seasons)
		return seasons
	}
	return nil
}

func (c *CatalogEngine) ensureVirtualSeasons(ctx context.Context, id, tmdbID string) []tmdbVirtualSeason {
	if cached, ok := c.episodeGroupCache.Load(id); ok {
		if list, valid := cached.([]tmdbVirtualSeason); valid {
			return list
		}
	}
	endpoint := fmt.Sprintf("%s/tv/%s?api_key=%s&append_to_response=episode_groups", c.baseURL, tmdbID, c.getKey())
	req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
	if err != nil {
		return nil
	}
	resp, err := c.client.Do(req)
	if err != nil {
		return nil
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil
	}
	var raw struct {
		NumberOfSeasons  int `json:"number_of_seasons"`
		NumberOfEpisodes int `json:"number_of_episodes"`
		EpisodeGroups    struct {
			Results []tmdbEpisodeGroupSummary `json:"results"`
		} `json:"episode_groups"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&raw); err != nil {
		return nil
	}
	if raw.NumberOfSeasons > 1 || raw.NumberOfEpisodes < 16 {
		c.episodeGroupCache.Store(id, []tmdbVirtualSeason{})
		return nil
	}
	var seasons []tmdbVirtualSeason
	if groupID := c.pickBestEpisodeGroup(raw.EpisodeGroups.Results, raw.NumberOfEpisodes); groupID != "" {
		seasons = c.fetchVirtualSeasonsForGroup(ctx, id, groupID)
	}
	if len(seasons) < 2 {
		seasons = c.fetchVirtualSeasonsByAirDateGap(ctx, id, tmdbID)
	}
	if len(seasons) >= 2 {
		return seasons
	}
	c.episodeGroupCache.Store(id, []tmdbVirtualSeason{})
	return nil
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
	Popularity       float64  `json:"popularity"`
	VoteCount        int      `json:"vote_count"`
	Overview         string   `json:"overview"`
	Adult            bool     `json:"adult"`
}

var intimatePhraseMarkers = []string{
	"vivamax",
	"softcore",
	"soft-core",
	"erotica",
	"erotic thriller",
	"erotic drama",
	"sexploitation",
	"pornograph",
	"steamy affair",
	"sensual affair",
	"sexual awakening",
	"selina's gold",
	"vmx ",
}

// IsIntimateContent flags sexually explicit / softcore / Vivamax productions so they
// can be hidden by default without hiding standard 18+ horror, action, or thrillers.
func IsIntimateContent(title, originalTitle, overview string, adult bool) bool {
	if adult {
		return true
	}
	combined := strings.ToLower(strings.TrimSpace(title + " " + originalTitle + " " + overview))
	if combined == "" {
		return false
	}
	for _, marker := range intimatePhraseMarkers {
		if strings.Contains(combined, marker) {
			return true
		}
	}
	return false
}

// FilterIntimateItems removes flagged softcore/intimate titles unless includeIntimate is true.
func FilterIntimateItems(items []model.MediaItem, includeIntimate bool) []model.MediaItem {
	if includeIntimate || len(items) == 0 {
		return items
	}
	out := make([]model.MediaItem, 0, len(items))
	for _, it := range items {
		if IsIntimateContent(it.Title, it.OriginalTitle, it.Overview, false) {
			continue
		}
		out = append(out, it)
	}
	return out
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
	return c.mapTMDBItemsFiltered(results, fallbackType, seen, true)
}

func (c *CatalogEngine) mapTMDBItemsFiltered(results []tmdbItem, fallbackType model.MediaType, seen map[string]bool, includeIntimate bool) []model.MediaItem {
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
		if !includeIntimate && IsIntimateContent(title, origTitle, item.Overview, item.Adult) {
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
	return c.GetTrendingWithOptions(ctx, false)
}

func (c *CatalogEngine) GetTrendingWithOptions(ctx context.Context, includeIntimate bool) ([]model.MediaItem, error) {
	var items []model.MediaItem
	seen := make(map[string]bool)

	// Fetch TMDB trending first so users see what is actually popular right now
	endpoint := fmt.Sprintf("%s/trending/all/day?api_key=%s", c.baseURL, c.getKey())
	req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
	if err == nil {
		resp, err := c.client.Do(req)
		if err == nil && resp.StatusCode == http.StatusOK {
			defer resp.Body.Close()
			var res tmdbListResponse
			if err := json.NewDecoder(resp.Body).Decode(&res); err == nil {
				items = append(items, c.mapTMDBItemsFiltered(res.Results, model.MediaTypeMovie, seen, includeIntimate)...)
			}
		} else if resp != nil {
			resp.Body.Close()
		}
	}

	c.enrichAgeRatings(ctx, items)
	return items, nil
}

// BuildDiscoverPath builds the TMDB discover/trending endpoint path and fallback MediaType for a category.
// Procedural categories use the prefix "dyn_<movie|tv>_<genreId|any>_<region|any>_<decade|any>_<pop|top>".
func BuildDiscoverPath(category string, includeIntimate bool) (string, model.MediaType) {
	now := time.Now().UTC()
	today := now.Format("2006-01-02")
	recentMovieCutoff := now.AddDate(-1, -6, 0).Format("2006-01-02")
	recentTVCutoff := now.AddDate(-4, 0, 0).Format("2006-01-02")
	recentAnimeCutoff := now.AddDate(-3, 0, 0).Format("2006-01-02")
	recentAirCutoff := now.AddDate(0, -8, 0).Format("2006-01-02")

	cat := strings.ToLower(strings.TrimSpace(category))
	path := ""
	fallbackType := model.MediaTypeMovie

	if strings.HasPrefix(cat, "dyn_") {
		parts := strings.Split(cat, "_")
		// Expected: dyn_<movie|tv>_<genre|any>_<region|any>_<decade|any>_<pop|top>
		isTV := len(parts) > 1 && parts[1] == "tv"
		genre := "any"
		if len(parts) > 2 && parts[2] != "" {
			genre = parts[2]
		}
		region := "any"
		if len(parts) > 3 && parts[3] != "" {
			region = strings.ToUpper(parts[3])
		}
		decade := "any"
		if len(parts) > 4 && parts[4] != "" {
			decade = parts[4]
		}
		sortMode := "pop"
		if len(parts) > 5 && parts[5] == "top" {
			sortMode = "top"
		}

		params := make([]string, 0, 6)
		if isTV {
			fallbackType = model.MediaTypeTV
			params = append(params, "without_genres=10762,10763,10764,10767")
		} else {
			fallbackType = model.MediaTypeMovie
		}
		if genre != "any" && genre != "0" {
			params = append(params, "with_genres="+genre)
		}
		if region != "ANY" && len(region) == 2 {
			params = append(params, "with_origin_country="+region)
		}
		dateKey := "primary_release_date"
		if isTV {
			dateKey = "first_air_date"
		}
		switch decade {
		case "2020s":
			params = append(params, dateKey+".gte=2020-01-01", dateKey+".lte="+today)
		case "2010s":
			params = append(params, dateKey+".gte=2010-01-01", dateKey+".lte=2019-12-31")
		case "2000s":
			params = append(params, dateKey+".gte=2000-01-01", dateKey+".lte=2009-12-31")
		case "1990s":
			params = append(params, dateKey+".gte=1990-01-01", dateKey+".lte=1999-12-31")
		default:
			params = append(params, dateKey+".lte="+today)
		}
		if sortMode == "top" {
			params = append(params, "vote_count.gte=120", "sort_by=vote_average.desc")
		} else {
			params = append(params, "vote_count.gte=25", "sort_by=popularity.desc")
		}
		if isTV {
			path = "/discover/tv?" + strings.Join(params, "&")
		} else {
			path = "/discover/movie?" + strings.Join(params, "&")
		}
	} else {
		switch cat {
		case "now_playing_theaters":
			path = "/movie/now_playing?language=en-US"
		case "trending_week_movies":
			path = "/trending/movie/week"
		case "trending_week_tv":
			path = "/trending/tv/week"
			fallbackType = model.MediaTypeTV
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
		case "crime_mystery":
			path = fmt.Sprintf("/discover/movie?with_genres=80,9648&primary_release_date.gte=%s&primary_release_date.lte=%s&vote_count.gte=70&sort_by=popularity.desc", recentTVCutoff, today)
		case "romance_picks":
			path = fmt.Sprintf("/discover/movie?with_genres=10749&primary_release_date.lte=%s&vote_count.gte=120&sort_by=popularity.desc", today)
		case "adventure_epics":
			path = fmt.Sprintf("/discover/movie?with_genres=12,14&primary_release_date.lte=%s&vote_count.gte=120&sort_by=popularity.desc", today)
		case "war_history":
			path = fmt.Sprintf("/discover/movie?with_genres=10752,36&primary_release_date.lte=%s&vote_count.gte=120&sort_by=vote_average.desc", today)
		case "animation_picks":
			path = fmt.Sprintf("/discover/movie?with_genres=16&primary_release_date.gte=%s&primary_release_date.lte=%s&vote_count.gte=60&sort_by=popularity.desc", recentTVCutoff, today)
		case "anime_movies":
			path = fmt.Sprintf("/discover/movie?with_genres=16&with_original_language=ja&primary_release_date.lte=%s&vote_count.gte=50&sort_by=popularity.desc", today)
		case "family_favorites":
			path = fmt.Sprintf("/discover/movie?with_genres=10751&primary_release_date.gte=%s&primary_release_date.lte=%s&vote_count.gte=50&sort_by=popularity.desc", recentTVCutoff, today)
		case "documentaries":
			path = fmt.Sprintf("/discover/movie?with_genres=99&primary_release_date.gte=%s&primary_release_date.lte=%s&vote_count.gte=30&sort_by=popularity.desc", recentTVCutoff, today)
		case "classic_2000s":
			path = "/discover/movie?primary_release_date.gte=2000-01-01&primary_release_date.lte=2009-12-31&vote_count.gte=500&sort_by=popularity.desc"
		case "classic_90s":
			path = "/discover/movie?primary_release_date.gte=1990-01-01&primary_release_date.lte=1999-12-31&vote_count.gte=500&sort_by=vote_average.desc"
		case "indie_gems":
			path = fmt.Sprintf("/discover/movie?primary_release_date.lte=%s&vote_count.gte=150&vote_count.lte=1200&vote_average.gte=7.3&sort_by=vote_average.desc", today)
		case "popular_tv":
			path = fmt.Sprintf("/discover/tv?air_date.gte=%s&first_air_date.gte=%s&without_genres=10762,10763,10764,10767&vote_count.gte=50&sort_by=popularity.desc", recentAirCutoff, recentTVCutoff)
			fallbackType = model.MediaTypeTV
		case "top_rated_tv":
			path = fmt.Sprintf("/discover/tv?first_air_date.lte=%s&without_genres=10762,10763,10764,10767&vote_count.gte=300&sort_by=vote_average.desc", today)
			fallbackType = model.MediaTypeTV
		case "drama_series":
			path = fmt.Sprintf("/discover/tv?with_genres=18&first_air_date.gte=%s&air_date.gte=%s&without_genres=10762,10763,10764,10766,10767&vote_count.gte=50&sort_by=popularity.desc", recentTVCutoff, recentAirCutoff)
			fallbackType = model.MediaTypeTV
		case "binge_thrillers_tv":
			path = fmt.Sprintf("/discover/tv?with_genres=9648,80&first_air_date.gte=2018-01-01&without_genres=16,10762,10763,10764,10767&vote_count.gte=60&sort_by=popularity.desc")
			fallbackType = model.MediaTypeTV
		case "scifi_series_tv":
			path = fmt.Sprintf("/discover/tv?with_genres=10765&first_air_date.gte=2016-01-01&without_genres=16,10762,10763,10764,10767&vote_count.gte=60&sort_by=popularity.desc")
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
		case "korean_movies":
			path = "/discover/movie?with_original_language=ko&include_adult=false&without_genres=16&vote_count.gte=80&sort_by=popularity.desc"
			fallbackType = model.MediaTypeMovie
		case "japanese_dramas":
			path = "/discover/tv?with_original_language=ja&include_adult=false&without_genres=16,10762,10763,10764,10767&first_air_date.gte=2018-01-01&vote_count.gte=20&sort_by=popularity.desc"
			fallbackType = model.MediaTypeTV
		case "thai_chinese_asian":
			path = "/discover/tv?with_original_language=th|zh|id&include_adult=false&without_genres=16,10762,10763,10764,10767&first_air_date.gte=2018-01-01&vote_count.gte=20&sort_by=popularity.desc"
			fallbackType = model.MediaTypeTV
		case "asian_movies":
			path = "/discover/movie?with_original_language=ko|tl|th|zh|id|ja&include_adult=false&without_genres=16&primary_release_date.gte=2016-01-01&vote_count.gte=80&sort_by=popularity.desc"
			fallbackType = model.MediaTypeMovie
		case "zombie_survival":
			path = fmt.Sprintf("/discover/movie?with_keywords=12377&primary_release_date.lte=%s&vote_count.gte=30&sort_by=popularity.desc", today)
		case "zombie_series":
			path = fmt.Sprintf("/discover/tv?with_keywords=12377&first_air_date.lte=%s&vote_count.gte=15&sort_by=popularity.desc", today)
			fallbackType = model.MediaTypeTV
		case "cyberpunk_dystopia":
			path = fmt.Sprintf("/discover/movie?with_genres=878&with_keywords=12190|4565&primary_release_date.lte=%s&vote_count.gte=40&sort_by=popularity.desc", today)
		case "heist_crime":
			path = fmt.Sprintf("/discover/movie?with_genres=80,53&with_keywords=10051|642&primary_release_date.lte=%s&vote_count.gte=60&sort_by=popularity.desc", today)
		case "psychological_thrillers":
			path = fmt.Sprintf("/discover/movie?with_genres=53,9648&with_keywords=12565|9715&primary_release_date.lte=%s&vote_count.gte=60&sort_by=popularity.desc", today)
		case "monster_kaiju":
			path = fmt.Sprintf("/discover/movie?with_genres=28,878&with_keywords=11100|1299&primary_release_date.lte=%s&vote_count.gte=40&sort_by=popularity.desc", today)
		case "martial_arts_action":
			path = fmt.Sprintf("/discover/movie?with_genres=28&with_keywords=779&primary_release_date.lte=%s&vote_count.gte=40&sort_by=popularity.desc", today)
		case "space_odysseys":
			path = fmt.Sprintf("/discover/movie?with_genres=878,12&with_keywords=9882&primary_release_date.lte=%s&vote_count.gte=80&sort_by=popularity.desc", today)
		case "true_crime_docs":
			path = fmt.Sprintf("/discover/tv?with_genres=99,80&first_air_date.lte=%s&vote_count.gte=20&sort_by=popularity.desc", today)
			fallbackType = model.MediaTypeTV
		case "mind_bending_scifi":
			path = fmt.Sprintf("/discover/movie?with_genres=878,9648&primary_release_date.lte=%s&vote_count.gte=200&vote_average.gte=7.2&sort_by=vote_average.desc", today)
		case "survival_thrillers":
			path = fmt.Sprintf("/discover/movie?with_genres=53,12&with_keywords=10349&primary_release_date.lte=%s&vote_count.gte=50&sort_by=popularity.desc", today)
		case "dark_fantasy":
			path = fmt.Sprintf("/discover/movie?with_genres=14,27&primary_release_date.lte=%s&vote_count.gte=60&sort_by=popularity.desc", today)
		case "high_stakes_mystery":
			path = fmt.Sprintf("/discover/tv?with_genres=9648&first_air_date.lte=%s&without_genres=10762,10763,10764,10767&vote_count.gte=50&sort_by=vote_average.desc", today)
			fallbackType = model.MediaTypeTV
		case "period_epics":
			path = fmt.Sprintf("/discover/movie?with_genres=36,18&primary_release_date.lte=%s&vote_count.gte=120&sort_by=popularity.desc", today)
		default:
			path = "/trending/all/week"
		}
	}

	if !includeIntimate && strings.HasPrefix(path, "/discover/") {
		if !strings.Contains(path, "include_adult=") {
			path += "&include_adult=false"
		}
		if !strings.Contains(path, "without_companies=") {
			path += "&without_companies=" + tmdbExcludedIntimateCompanies
		}
		if !strings.Contains(path, "without_keywords=") {
			path += "&without_keywords=" + tmdbExcludedIntimateKeywords
		}
	}
	return path, fallbackType
}

// GetDiscoverCategory fetches a paginated discover category for lazy infinite home scrolling.
func (c *CatalogEngine) GetDiscoverCategory(ctx context.Context, category string, page int) ([]model.MediaItem, error) {
	return c.GetDiscoverCategoryWithOptions(ctx, category, page, false)
}

func (c *CatalogEngine) GetDiscoverCategoryWithOptions(ctx context.Context, category string, page int, includeIntimate bool) ([]model.MediaItem, error) {
	if page < 1 {
		page = 1
	}

	path, fallbackType := BuildDiscoverPath(category, includeIntimate)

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
	items := c.mapTMDBItemsFiltered(res.Results, fallbackType, nil, includeIntimate)
	c.enrichAgeRatings(ctx, items)
	return items, nil
}

func tmdbGenreIDForSlug(slug string, isTV bool) (genreID string, keywordID string) {
	switch strings.ToLower(strings.TrimSpace(slug)) {
	case "", "all":
		return "", ""
	case "zombie", "zombies":
		return "", "12377"
	case "survival":
		return "", "10349|12377"
	case "action":
		if isTV {
			return "10759", ""
		}
		return "28", ""
	case "adventure":
		if isTV {
			return "10759", ""
		}
		return "12", ""
	case "animation", "anime":
		return "16", ""
	case "comedy":
		return "35", ""
	case "crime":
		return "80", ""
	case "documentary":
		return "99", ""
	case "drama":
		return "18", ""
	case "family":
		return "10751", ""
	case "fantasy":
		if isTV {
			return "10765", ""
		}
		return "14", ""
	case "history":
		return "36", ""
	case "horror":
		if isTV {
			return "9648,10765", ""
		}
		return "27", ""
	case "mystery":
		return "9648", ""
	case "romance":
		return "10749", ""
	case "sci-fi", "scifi", "sci_fi":
		if isTV {
			return "10765", ""
		}
		return "878", ""
	case "thriller":
		if isTV {
			return "80,9648", ""
		}
		return "53", ""
	case "war":
		if isTV {
			return "10768", ""
		}
		return "10752", ""
	default:
		return "", ""
	}
}

func appendYearFilterParams(params []string, yearFilter, dateKey, today string) []string {
	yf := strings.ToLower(strings.TrimSpace(yearFilter))
	if yf == "" || yf == "all" || yf == "all years" {
		return append(params, dateKey+".lte="+today)
	}
	if len(yf) == 4 {
		if yInt, err := strconv.Atoi(yf); err == nil && yInt >= 1900 && yInt <= 2100 {
			end := yf + "-12-31"
			if yf == today[:4] {
				end = today
			}
			return append(params, dateKey+".gte="+yf+"-01-01", dateKey+".lte="+end)
		}
	}
	switch yf {
	case "2020-2022":
		return append(params, dateKey+".gte=2020-01-01", dateKey+".lte=2022-12-31")
	case "2020s":
		return append(params, dateKey+".gte=2020-01-01", dateKey+".lte="+today)
	case "2010s":
		return append(params, dateKey+".gte=2010-01-01", dateKey+".lte=2019-12-31")
	case "2000s":
		return append(params, dateKey+".gte=2000-01-01", dateKey+".lte=2009-12-31")
	case "1990s":
		return append(params, dateKey+".gte=1990-01-01", dateKey+".lte=1999-12-31")
	default:
		return append(params, dateKey+".lte="+today)
	}
}

// DiscoverWithFilters queries TMDB /discover with combined type, genre (including zombie/survival), year, and sort filters.
func (c *CatalogEngine) DiscoverWithFilters(
	ctx context.Context,
	mediaType string,
	genre string,
	year string,
	sortBy string,
	page int,
	includeIntimate bool,
) ([]model.MediaItem, error) {
	if page < 1 {
		page = 1
	}
	mt := strings.ToLower(strings.TrimSpace(mediaType))
	sb := strings.ToLower(strings.TrimSpace(sortBy))
	today := time.Now().UTC().Format("2006-01-02")

	fetchOne := func(isTV bool) ([]model.MediaItem, error) {
		var params []string
		dateKey := "primary_release_date"
		fallback := model.MediaTypeMovie
		baseEndpoint := "/discover/movie"
		if isTV {
			dateKey = "first_air_date"
			fallback = model.MediaTypeTV
			baseEndpoint = "/discover/tv"
			params = append(params, "without_genres=10762,10763,10764,10767")
		}
		if gID, kwID := tmdbGenreIDForSlug(genre, isTV); gID != "" {
			params = append(params, "with_genres="+gID)
		} else if kwID != "" {
			params = append(params, "with_keywords="+kwID)
		}
		if mt == "anime" {
			if !strings.Contains(strings.Join(params, "&"), "with_genres=") {
				params = append(params, "with_genres=16")
			}
			params = append(params, "with_original_language=ja")
		} else if mt == "asian" {
			params = append(params, "with_original_language=ko|tl|th|zh|id|ja")
		}

		params = appendYearFilterParams(params, year, dateKey, today)

		switch sb {
		case "top_rated", "top":
			params = append(params, "vote_count.gte=120", "sort_by=vote_average.desc")
		case "newest", "latest":
			params = append(params, "vote_count.gte=8", "sort_by="+dateKey+".desc")
		default:
			params = append(params, "vote_count.gte=15", "sort_by=popularity.desc")
		}

		if !includeIntimate {
			params = append(params, "include_adult=false", "without_companies="+tmdbExcludedIntimateCompanies)
			if !strings.Contains(strings.Join(params, "&"), "without_keywords=") {
				params = append(params, "without_keywords="+tmdbExcludedIntimateKeywords)
			}
		}

		endpoint := fmt.Sprintf("%s%s?%s&api_key=%s&page=%d", c.baseURL, baseEndpoint, strings.Join(params, "&"), c.getKey(), page)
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
			return nil, fmt.Errorf("tmdb filtered discover HTTP %d", resp.StatusCode)
		}
		var res tmdbListResponse
		if err := json.NewDecoder(resp.Body).Decode(&res); err != nil {
			return nil, err
		}
		return c.mapTMDBItemsFiltered(res.Results, fallback, nil, includeIntimate), nil
	}

	if mt == "tv" || mt == "tv_shows" || mt == "series" {
		items, err := fetchOne(true)
		if err == nil {
			c.enrichAgeRatings(ctx, items)
		}
		return items, err
	}
	if mt == "movie" || mt == "movies" {
		items, err := fetchOne(false)
		if err == nil {
			c.enrichAgeRatings(ctx, items)
		}
		return items, err
	}

	// Combined movies + series (for "all", "anime", "asian")
	var movies, shows []model.MediaItem
	var mErr, tErr error
	var wg sync.WaitGroup
	wg.Add(2)
	go func() {
		defer wg.Done()
		movies, mErr = fetchOne(false)
	}()
	go func() {
		defer wg.Done()
		shows, tErr = fetchOne(true)
	}()
	wg.Wait()

	if mErr != nil && tErr != nil {
		return nil, mErr
	}
	var merged []model.MediaItem
	seen := make(map[string]bool)
	maxLen := len(movies)
	if len(shows) > maxLen {
		maxLen = len(shows)
	}
	for i := 0; i < maxLen; i++ {
		if i < len(movies) && !seen[movies[i].ID] {
			seen[movies[i].ID] = true
			merged = append(merged, movies[i])
		}
		if i < len(shows) && !seen[shows[i].ID] {
			seen[shows[i].ID] = true
			merged = append(merged, shows[i])
		}
	}
	c.enrichAgeRatings(ctx, merged)
	return merged, nil
}

var (
	reSearchYearTail  = regexp.MustCompile(`^(.*?)\s+(19\d\d|20\d\d)$`)
	reSearchTypeNoise = regexp.MustCompile(`(?i)\b(?:movies?|films?|series|tv\s+shows?|shows?)\b`)
	reLeadingArticle  = regexp.MustCompile(`(?i)^(?:the|a|an)\s+`)
)

func normalizeSearchQueryParts(cleanQ string) (searchTitle string, strippedTitle string, searchYear string) {
	work := strings.TrimSpace(cleanQ)
	if m := reSearchYearTail.FindStringSubmatch(work); len(m) == 3 {
		work = strings.TrimSpace(m[1])
		searchYear = strings.TrimSpace(m[2])
	}
	noNoise := strings.TrimSpace(strings.Join(strings.Fields(reSearchTypeNoise.ReplaceAllString(work, " ")), " "))
	if noNoise != "" {
		work = noNoise
	}
	searchTitle = work
	stripped := strings.TrimSpace(reLeadingArticle.ReplaceAllString(searchTitle, ""))
	if stripped != "" && !strings.EqualFold(stripped, searchTitle) {
		strippedTitle = stripped
	}
	return searchTitle, strippedTitle, searchYear
}

func (c *CatalogEngine) Search(ctx context.Context, query string) ([]model.MediaItem, error) {
	return c.SearchWithOptions(ctx, query, false)
}

func (c *CatalogEngine) SearchWithOptions(ctx context.Context, query string, includeIntimate bool) ([]model.MediaItem, error) {
	var items []model.MediaItem
	seen := make(map[string]bool)

	cleanQ := strings.TrimSpace(query)
	lowerQ := strings.ToLower(cleanQ)
	fuzzyQ := model.CleanForFuzzyMatch(cleanQ)

	// 1. Search verified archive films (only valid entries with poster)
	if c.archiveProvider != nil {
		for _, vf := range c.archiveProvider.GetAllFilms() {
			if vf.Poster == "" {
				continue
			}
			if !includeIntimate && IsIntimateContent(vf.Title, "", vf.Overview, false) {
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
	}

	// 2. Parse year & noise words cleanly (e.g. "the obsession 2026" or "the obsession movie 2026")
	searchTitle, strippedTitle, searchYear := normalizeSearchQueryParts(cleanQ)
	type searchEndpoint struct {
		url          string
		fallbackType model.MediaType
	}
	var endpoints []searchEndpoint
	adultParam := "false"
	if includeIntimate {
		adultParam = "true"
	}

	if searchYear != "" {
		endpoints = append(endpoints,
			searchEndpoint{
				url:          fmt.Sprintf("%s/search/movie?api_key=%s&query=%s&primary_release_year=%s&include_adult=%s", c.baseURL, c.getKey(), url.QueryEscape(searchTitle), searchYear, adultParam),
				fallbackType: model.MediaTypeMovie,
			},
			searchEndpoint{
				url:          fmt.Sprintf("%s/search/tv?api_key=%s&query=%s&first_air_date_year=%s&include_adult=%s", c.baseURL, c.getKey(), url.QueryEscape(searchTitle), searchYear, adultParam),
				fallbackType: model.MediaTypeTV,
			},
			searchEndpoint{
				url:          fmt.Sprintf("%s/search/multi?api_key=%s&query=%s&include_adult=%s", c.baseURL, c.getKey(), url.QueryEscape(searchTitle), adultParam),
				fallbackType: model.MediaTypeMovie,
			},
		)
		if strippedTitle != "" {
			prevYear := ""
			if yInt, err := strconv.Atoi(searchYear); err == nil && yInt > 1900 {
				prevYear = strconv.Itoa(yInt - 1)
			}
			endpoints = append(endpoints,
				searchEndpoint{
					url:          fmt.Sprintf("%s/search/movie?api_key=%s&query=%s&primary_release_year=%s&include_adult=%s", c.baseURL, c.getKey(), url.QueryEscape(strippedTitle), searchYear, adultParam),
					fallbackType: model.MediaTypeMovie,
				},
				searchEndpoint{
					url:          fmt.Sprintf("%s/search/multi?api_key=%s&query=%s&include_adult=%s", c.baseURL, c.getKey(), url.QueryEscape(strippedTitle), adultParam),
					fallbackType: model.MediaTypeMovie,
				},
			)
			if prevYear != "" {
				endpoints = append(endpoints, searchEndpoint{
					url:          fmt.Sprintf("%s/search/movie?api_key=%s&query=%s&primary_release_year=%s&include_adult=%s", c.baseURL, c.getKey(), url.QueryEscape(strippedTitle), prevYear, adultParam),
					fallbackType: model.MediaTypeMovie,
				})
			}
		}
		endpoints = append(endpoints, searchEndpoint{
			url:          fmt.Sprintf("%s/search/multi?api_key=%s&query=%s&include_adult=%s", c.baseURL, c.getKey(), url.QueryEscape(cleanQ), adultParam),
			fallbackType: model.MediaTypeMovie,
		})
	} else {
		variants := model.GenerateSearchQueryVariants(searchTitle)
		if len(variants) == 0 && cleanQ != "" {
			variants = []string{cleanQ}
		}
		if strippedTitle != "" {
			foundStripped := false
			for _, v := range variants {
				if strings.EqualFold(v, strippedTitle) {
					foundStripped = true
					break
				}
			}
			if !foundStripped {
				variants = append(variants, strippedTitle)
			}
		}
		for _, v := range variants {
			endpoints = append(endpoints, searchEndpoint{
				url:          fmt.Sprintf("%s/search/multi?api_key=%s&query=%s&include_adult=%s", c.baseURL, c.getKey(), url.QueryEscape(v), adultParam),
				fallbackType: model.MediaTypeMovie,
			})
		}
		// Dedicated /search/movie for core title & article-stripped title ensures new movies like
		// "Obsession" (2026) are never pushed past page 1 when searching "The Obsession".
		if searchTitle != "" {
			endpoints = append(endpoints, searchEndpoint{
				url:          fmt.Sprintf("%s/search/movie?api_key=%s&query=%s&include_adult=%s", c.baseURL, c.getKey(), url.QueryEscape(searchTitle), adultParam),
				fallbackType: model.MediaTypeMovie,
			})
		}
		if strippedTitle != "" {
			endpoints = append(endpoints, searchEndpoint{
				url:          fmt.Sprintf("%s/search/movie?api_key=%s&query=%s&include_adult=%s", c.baseURL, c.getKey(), url.QueryEscape(strippedTitle), adultParam),
				fallbackType: model.MediaTypeMovie,
			})
		}
		// Dedicated /search/tv ensures TV series like "Ang Probinsyano" (localized "Brothers") are surfaced accurately
		tvQ := searchTitle
		if tvQ == "" {
			tvQ = cleanQ
		}
		endpoints = append(endpoints, searchEndpoint{
			url:          fmt.Sprintf("%s/search/tv?api_key=%s&query=%s&include_adult=%s", c.baseURL, c.getKey(), url.QueryEscape(tvQ), adultParam),
			fallbackType: model.MediaTypeTV,
		})
	}

	for _, ep := range endpoints {
		req, err := http.NewRequestWithContext(ctx, "GET", ep.url, nil)
		if err != nil {
			continue
		}
		resp, err := c.client.Do(req)
		if err != nil {
			continue
		}
		if resp.StatusCode == http.StatusOK {
			var res tmdbListResponse
			if err := json.NewDecoder(resp.Body).Decode(&res); err == nil {
				items = append(items, c.mapTMDBItemsFiltered(res.Results, ep.fallbackType, seen, includeIntimate)...)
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

	endpoint := fmt.Sprintf("%s/%s/%s?api_key=%s&append_to_response=credits,episode_groups", c.baseURL, mType, tmdbID, c.getKey())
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
		Tagline          string   `json:"tagline"`
		Status           string   `json:"status"`
		Overview         string   `json:"overview"`
		PosterPath       string   `json:"poster_path"`
		BackdropPath     string   `json:"backdrop_path"`
		ReleaseDate      string   `json:"release_date"`
		FirstAirDate     string   `json:"first_air_date"`
		VoteAverage      float64  `json:"vote_average"`
		VoteCount        int      `json:"vote_count"`
		Runtime          int      `json:"runtime"`
		EpisodeRunTime   []int    `json:"episode_run_time"`
		NumberOfSeasons  int      `json:"number_of_seasons"`
		NumberOfEpisodes int      `json:"number_of_episodes"`
		Genres           []struct {
			Name string `json:"name"`
		} `json:"genres"`
		ProductionCompanies []struct {
			Name string `json:"name"`
		} `json:"production_companies"`
		Networks []struct {
			Name string `json:"name"`
		} `json:"networks"`
		ProductionCountries []struct {
			Name string `json:"name"`
		} `json:"production_countries"`
		SpokenLanguages []struct {
			EnglishName string `json:"english_name"`
			Name        string `json:"name"`
		} `json:"spoken_languages"`
		CreatedBy []struct {
			Name string `json:"name"`
		} `json:"created_by"`
		EpisodeGroups struct {
			Results []tmdbEpisodeGroupSummary `json:"results"`
		} `json:"episode_groups"`
		Credits struct {
			Cast []struct {
				Name        string `json:"name"`
				Character   string `json:"character"`
				ProfilePath string `json:"profile_path"`
			} `json:"cast"`
			Crew []struct {
				Name string `json:"name"`
				Job  string `json:"job"`
			} `json:"crew"`
		} `json:"credits"`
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

	fullReleaseDate := detailsRaw.ReleaseDate
	if fullReleaseDate == "" {
		fullReleaseDate = detailsRaw.FirstAirDate
	}
	year := fullReleaseDate
	if len(year) >= 4 {
		year = year[:4]
	}

	var seasons []int
	numSeasons := detailsRaw.NumberOfSeasons
	if mType == "tv" {
		if numSeasons <= 1 && detailsRaw.NumberOfEpisodes >= 16 {
			var vSeasons []tmdbVirtualSeason
			if gID := c.pickBestEpisodeGroup(detailsRaw.EpisodeGroups.Results, detailsRaw.NumberOfEpisodes); gID != "" {
				vSeasons = c.fetchVirtualSeasonsForGroup(ctx, id, gID)
			}
			if len(vSeasons) < 2 {
				vSeasons = c.fetchVirtualSeasonsByAirDateGap(ctx, id, tmdbID)
			}
			if len(vSeasons) >= 2 {
				numSeasons = len(vSeasons)
			} else {
				c.episodeGroupCache.Store(id, []tmdbVirtualSeason{})
			}
		}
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
	} else if len(detailsRaw.EpisodeRunTime) > 0 && detailsRaw.EpisodeRunTime[0] > 0 {
		duration = fmt.Sprintf("%dm / ep", detailsRaw.EpisodeRunTime[0])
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

	var castNames []string
	var castMembers []model.CastMember
	profileBase := strings.Replace(c.imageBase, "/w500", "/w185", 1)
	for i, cm := range detailsRaw.Credits.Cast {
		if i >= 12 {
			break
		}
		name := strings.TrimSpace(cm.Name)
		if name == "" {
			continue
		}
		if len(castNames) < 10 {
			castNames = append(castNames, name)
		}
		profileURL := ""
		if cm.ProfilePath != "" {
			profileURL = profileBase + cm.ProfilePath
		}
		castMembers = append(castMembers, model.CastMember{
			Name:      name,
			Character: strings.TrimSpace(cm.Character),
			Profile:   profileURL,
		})
	}

	var directors []string
	seenDir := make(map[string]bool)
	if mType == "tv" {
		for _, cb := range detailsRaw.CreatedBy {
			n := strings.TrimSpace(cb.Name)
			if n != "" && !seenDir[n] {
				seenDir[n] = true
				directors = append(directors, n)
			}
		}
	}
	if len(directors) == 0 {
		for _, cr := range detailsRaw.Credits.Crew {
			if strings.EqualFold(cr.Job, "Director") {
				n := strings.TrimSpace(cr.Name)
				if n != "" && !seenDir[n] {
					seenDir[n] = true
					directors = append(directors, n)
					if len(directors) >= 2 {
						break
					}
				}
			}
		}
	}

	studio := ""
	if mType == "tv" && len(detailsRaw.Networks) > 0 {
		studio = strings.TrimSpace(detailsRaw.Networks[0].Name)
	}
	if studio == "" && len(detailsRaw.ProductionCompanies) > 0 {
		studio = strings.TrimSpace(detailsRaw.ProductionCompanies[0].Name)
	}

	var countries []string
	for _, pc := range detailsRaw.ProductionCountries {
		if n := strings.TrimSpace(pc.Name); n != "" {
			countries = append(countries, n)
		}
	}
	if len(countries) == 0 {
		countries = append(countries, detailsRaw.OriginCountry...)
	}

	var spokenLangs []string
	for _, sl := range detailsRaw.SpokenLanguages {
		lbl := strings.TrimSpace(sl.EnglishName)
		if lbl == "" {
			lbl = strings.TrimSpace(sl.Name)
		}
		if lbl != "" {
			spokenLangs = append(spokenLangs, lbl)
		}
	}

	return &model.MediaDetails{
		MediaItem: model.MediaItem{
			ID:               id,
			Title:            title,
			OriginalTitle:    origTitle,
			OriginalLanguage: origLang,
			Type:             model.MediaType(mType),
			Poster:           poster,
			Banner:           banner,
			Year:             year,
			Rating:           rating,
			RatingSource:     "TMDB",
			Quality:          "1080p HD",
			AgeRating:        ageRating,
			Duration:         duration,
			Overview:         detailsRaw.Overview,
		},
		Genres:          genres,
		Cast:            castNames,
		CastMembers:     castMembers,
		Tagline:         strings.TrimSpace(detailsRaw.Tagline),
		Director:        strings.Join(directors, ", "),
		Status:          strings.TrimSpace(detailsRaw.Status),
		ReleaseDate:     fullReleaseDate,
		Studio:          studio,
		Countries:       countries,
		SpokenLanguages: spokenLangs,
		VoteCount:       detailsRaw.VoteCount,
		Seasons:         seasons,
		TotalEpisodes:   detailsRaw.NumberOfEpisodes,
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

	if vSeasons := c.ensureVirtualSeasons(ctx, id, tmdbID); len(vSeasons) >= 2 && season >= 1 && season <= len(vSeasons) {
		vs := vSeasons[season-1]
		var grouped []model.Episode
		for i, ep := range vs.Episodes {
			epNum := i + 1
			name := ep.Name
			if name == "" {
				name = fmt.Sprintf("Episode %d", epNum)
			}
			overview := ep.Overview
			if overview == "" {
				overview = fmt.Sprintf("Episode %d of Season %d.", epNum, season)
			}
			grouped = append(grouped, model.Episode{
				ID:       fmt.Sprintf("%s-s%d-e%d-gs%d-ge%d", id, ep.OrigSeason, ep.OrigEpisode, season, epNum),
				Number:   epNum,
				Season:   season,
				Title:    name,
				Overview: overview,
			})
		}
		if len(grouped) > 0 {
			return grouped, nil
		}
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
