package scraper

import (
	"context"
	"fmt"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/ejhay26/watch2gether/backend/internal/engine/anime"
	"github.com/ejhay26/watch2gether/backend/internal/engine/audio"
	"github.com/ejhay26/watch2gether/backend/internal/engine/catalog"
	"github.com/ejhay26/watch2gether/backend/internal/engine/subtitle"
	"github.com/ejhay26/watch2gether/backend/internal/engine/video"
	"github.com/ejhay26/watch2gether/backend/internal/model"
)

type Manager struct {
	catalogEngine  *catalog.CatalogEngine
	videoEngine    *video.VideoEngine
	subtitleEngine *subtitle.SubtitleEngine
	audioEngine    *audio.AudioEngine
	animeEngine    *anime.AnimeEngine
	demo           *DemoProvider
	flixhq         *FlixHQScraper
}

func NewManager(flixhqURL string) *Manager {
	keys := []string{
		"844dba0bfd8f3a4f3799f6130ef9e335",
		"e9e9d8da18ae29fc430845952232787c",
		"4113f36a3dce79e4deda2209210e3060",
	}
	ve := video.NewVideoEngine(keys)
	ce := catalog.NewCatalogEngine(ve.GetArchiveProvider(), keys)
	se := subtitle.NewSubtitleEngine()
	ae := audio.NewAudioEngine()
	ane := anime.NewAnimeEngine()

	return &Manager{
		catalogEngine:  ce,
		videoEngine:    ve,
		subtitleEngine: se,
		audioEngine:    ae,
		animeEngine:    ane,
		demo:           NewDemoProvider(),
		flixhq:         NewFlixHQScraper(flixhqURL),
	}
}

func NewManagerWithProviders(flixhq *FlixHQScraper, demo *DemoProvider) *Manager {
	mgr := NewManager("")
	mgr.flixhq = flixhq
	mgr.demo = demo
	return mgr
}

func (m *Manager) GetCatalogEngine() *catalog.CatalogEngine {
	return m.catalogEngine
}

func (m *Manager) GetVideoEngine() *video.VideoEngine {
	return m.videoEngine
}

func (m *Manager) GetSubtitleEngine() *subtitle.SubtitleEngine {
	return m.subtitleEngine
}

func (m *Manager) GetAudioEngine() *audio.AudioEngine {
	return m.audioEngine
}

func (m *Manager) GetAnimeEngine() *anime.AnimeEngine {
	return m.animeEngine
}


var (
	yearRegex          = regexp.MustCompile(`\b(19\d\d|20\d\d)\b`)
	queryNoiseRegex    = regexp.MustCompile(`(?i)\b(?:movies?|films?|series|tv\s+shows?|shows?)\b`)
	leadingArticleExpr = regexp.MustCompile(`(?i)^(?:the|a|an)\s+`)
)

func scoreCandidateTitle(candidateLower, fuzzyCandidate, cleanQuery, strippedQuery, fuzzyQuery, fuzzyStripped string, significantWords []string) (float64, int) {
	if candidateLower == "" {
		return 0, 0
	}
	candStripped := strings.TrimSpace(leadingArticleExpr.ReplaceAllString(candidateLower, ""))
	score := 0.0

	if candidateLower == cleanQuery ||
		(strippedQuery != "" && (candidateLower == strippedQuery || candStripped == strippedQuery)) ||
		(fuzzyQuery != "" && fuzzyCandidate == fuzzyQuery) ||
		(fuzzyStripped != "" && fuzzyCandidate == fuzzyStripped) {
		score += 1000
	} else if strings.HasPrefix(candidateLower, cleanQuery) ||
		(strippedQuery != "" && (strings.HasPrefix(candidateLower, strippedQuery) || strings.HasPrefix(candStripped, strippedQuery))) ||
		(fuzzyQuery != "" && strings.HasPrefix(fuzzyCandidate, fuzzyQuery)) {
		score += 500
	} else if strings.Contains(candidateLower, cleanQuery) ||
		(strippedQuery != "" && strings.Contains(candidateLower, strippedQuery)) ||
		(fuzzyQuery != "" && strings.Contains(fuzzyCandidate, fuzzyQuery)) {
		score += 300
	}

	matchedWords := 0
	for _, w := range significantWords {
		fw := model.CleanForFuzzyMatch(w)
		if strings.Contains(candidateLower, w) || (fw != "" && strings.Contains(fuzzyCandidate, fw)) {
			matchedWords++
			score += 80
		} else {
			score -= 60
		}
	}
	if len(significantWords) > 0 && matchedWords == len(significantWords) {
		score += 200
	}
	return score, matchedWords
}

func rankSearchResults(rawQuery string, items []MediaItem) []MediaItem {
	queryLower := strings.ToLower(strings.TrimSpace(rawQuery))
	if queryLower == "" || len(items) == 0 {
		return items
	}

	yearMatch := yearRegex.FindString(queryLower)
	cleanQuery := queryLower
	if yearMatch != "" {
		cleanQuery = strings.TrimSpace(yearRegex.ReplaceAllString(cleanQuery, ""))
	}
	noNoise := strings.TrimSpace(strings.Join(strings.Fields(queryNoiseRegex.ReplaceAllString(cleanQuery, " ")), " "))
	if noNoise != "" {
		cleanQuery = noNoise
	}
	strippedQuery := strings.TrimSpace(leadingArticleExpr.ReplaceAllString(cleanQuery, ""))

	rawWords := strings.Fields(cleanQuery)
	stopWords := map[string]bool{"a": true, "an": true, "the": true, "of": true, "in": true, "on": true, "and": true, "to": true}
	var significantWords []string
	for _, w := range rawWords {
		if len(rawWords) > 1 && stopWords[w] {
			continue
		}
		significantWords = append(significantWords, w)
	}
	if len(significantWords) == 0 {
		significantWords = rawWords
	}

	isExplicitAnimeQuery := strings.Contains(queryLower, "anime") || strings.Contains(queryLower, "manga")
	fuzzyQuery := model.CleanForFuzzyMatch(cleanQuery)
	fuzzyStripped := model.CleanForFuzzyMatch(strippedQuery)

	targetYearInt, _ := strconv.Atoi(yearMatch)

	type scoredItem struct {
		item  MediaItem
		score float64
	}

	scored := make([]scoredItem, len(items))
	for i, it := range items {
		titleLower := strings.ToLower(strings.TrimSpace(it.Title))
		fuzzyTitle := model.CleanForFuzzyMatch(it.Title)
		origLower := strings.ToLower(strings.TrimSpace(it.OriginalTitle))
		fuzzyOrig := model.CleanForFuzzyMatch(it.OriginalTitle)

		primaryScore, primaryMatched := scoreCandidateTitle(titleLower, fuzzyTitle, cleanQuery, strippedQuery, fuzzyQuery, fuzzyStripped, significantWords)
		score := primaryScore
		matchedWords := primaryMatched

		if origLower != "" && origLower != titleLower {
			origScore, origMatched := scoreCandidateTitle(origLower, fuzzyOrig, cleanQuery, strippedQuery, fuzzyQuery, fuzzyStripped, significantWords)
			if origScore > score {
				score = origScore
				matchedWords = origMatched
			}
		}

		// Year match (with small tolerance for adjacent festival/wide release years)
		if yearMatch != "" {
			if it.Year == yearMatch {
				score += 650
			} else if itemYr, err := strconv.Atoi(it.Year); err == nil && targetYearInt > 0 && (itemYr == targetYearInt-1 || itemYr == targetYearInt+1) {
				score += 120
			} else if it.Year != "" {
				score -= 200
			}
		}

		// Source / Anime tuning
		isAnime := strings.HasPrefix(it.ID, "anime-")
		if !isExplicitAnimeQuery {
			if !isAnime {
				score += 150
			} else if matchedWords < len(significantWords) {
				score -= 300
			}
		}

		// Canonical TMDB & rich metadata bonus
		if strings.HasPrefix(it.ID, "tmdb-") {
			score += 40
		}
		if it.Poster != "" {
			score += 20
		}
		if it.Overview != "" {
			score += 10
		}

		scored[i] = scoredItem{item: it, score: score}
	}

	sort.SliceStable(scored, func(i, j int) bool {
		return scored[i].score > scored[j].score
	})

	result := make([]MediaItem, len(scored))
	for i, s := range scored {
		result[i] = s.item
	}
	return result
}

func (m *Manager) Search(query string) ([]MediaItem, error) {
	return m.SearchWithOptions(query, false)
}

func (m *Manager) SearchWithOptions(query string, includeIntimate bool) ([]MediaItem, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 6*time.Second)
	defer cancel()

	var wg sync.WaitGroup
	var mu sync.Mutex

	seen := make(map[string]bool)
	var combined []MediaItem

	addItem := func(it MediaItem) {
		mu.Lock()
		defer mu.Unlock()
		if !seen[it.ID] {
			seen[it.ID] = true
			combined = append(combined, it)
		}
	}

	// 1. Search TMDB / Catalog
	wg.Add(1)
	go func() {
		defer wg.Done()
		results, err := m.catalogEngine.SearchWithOptions(ctx, query, includeIntimate)
		if err == nil {
			for _, it := range results {
				addItem(it)
			}
		}
	}()

	// 2. Search HiAnime / Ani-Cli (Anime, Cartoons, Series)
	if m.animeEngine != nil {
		wg.Add(1)
		go func() {
			defer wg.Done()
			results, err := m.animeEngine.Search(ctx, query)
			if err == nil {
				for _, it := range results {
					addItem(it)
				}
			}
		}()
	}

	// 3. Search Demo
	if m.demo != nil {
		wg.Add(1)
		go func() {
			defer wg.Done()
			demoRes, err := m.demo.Search(query)
			if err == nil {
				for _, it := range demoRes {
					addItem(it)
				}
			}
		}()
	}

	// 4. Search FlixHQ if configured
	if m.flixhq != nil {
		wg.Add(1)
		go func() {
			defer wg.Done()
			flixRes, err := m.flixhq.Search(query)
			if err == nil {
				for _, it := range flixRes {
					addItem(it)
				}
			}
		}()
	}

	doneCh := make(chan struct{})
	go func() {
		wg.Wait()
		close(doneCh)
	}()

	select {
	case <-doneCh:
	case <-time.After(5 * time.Second):
	}

	filtered := catalog.FilterIntimateItems(combined, includeIntimate)
	return rankSearchResults(query, filtered), nil
}

func (m *Manager) GetTrending() ([]MediaItem, error) {
	return m.GetTrendingWithOptions(false)
}

func (m *Manager) GetTrendingWithOptions(includeIntimate bool) ([]MediaItem, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 6*time.Second)
	defer cancel()

	var wg sync.WaitGroup
	var mu sync.Mutex

	seen := make(map[string]bool)
	var tmdbItems []MediaItem
	var animeItems []MediaItem
	var demoItems []MediaItem

	// 1. TMDB Trending (Mainstream Movies & Series)
	wg.Add(1)
	go func() {
		defer wg.Done()
		results, err := m.catalogEngine.GetTrendingWithOptions(ctx, includeIntimate)
		if err == nil {
			mu.Lock()
			for _, it := range results {
				if !seen[it.ID] {
					seen[it.ID] = true
					tmdbItems = append(tmdbItems, it)
				}
			}
			mu.Unlock()
		}
	}()

	// 2. HiAnime Trending (Anime & Animation)
	if m.animeEngine != nil {
		wg.Add(1)
		go func() {
			defer wg.Done()
			results, err := m.animeEngine.GetTrending(ctx)
			if err == nil {
				mu.Lock()
				for _, it := range results {
					if !seen[it.ID] {
						seen[it.ID] = true
						animeItems = append(animeItems, it)
					}
				}
				mu.Unlock()
			}
		}()
	}

	// 3. Demo trending
	if m.demo != nil {
		wg.Add(1)
		go func() {
			defer wg.Done()
			demoRes, err := m.demo.GetTrending()
			if err == nil {
				mu.Lock()
				for _, it := range demoRes {
					if !seen[it.ID] {
						seen[it.ID] = true
						demoItems = append(demoItems, it)
					}
				}
				mu.Unlock()
			}
		}()
	}

	// 4. FlixHQ trending if configured
	if m.flixhq != nil {
		wg.Add(1)
		go func() {
			defer wg.Done()
			flixRes, err := m.flixhq.GetTrending()
			if err == nil {
				mu.Lock()
				for _, it := range flixRes {
					if !seen[it.ID] {
						seen[it.ID] = true
						tmdbItems = append(tmdbItems, it)
					}
				}
				mu.Unlock()
			}
		}()
	}

		// 4. FlixHQ trending if configured
	if m.flixhq != nil {
		wg.Add(1)
		go func() {
			defer wg.Done()
			flixRes, err := m.flixhq.GetTrending()
			if err == nil {
				mu.Lock()
				for _, it := range flixRes {
					if !seen[it.ID] {
						seen[it.ID] = true
						tmdbItems = append(tmdbItems, it)
					}
				}
				mu.Unlock()
			}
		}()
	}

	doneCh := make(chan struct{})
	go func() {
		wg.Wait()
		close(doneCh)
	}()

	select {
	case <-doneCh:
	case <-time.After(5 * time.Second):
	}

	// Interleave or order: Show top TMDB catalog items first, followed by anime and demo
	var combined []MediaItem
	combined = append(combined, tmdbItems...)
	combined = append(combined, animeItems...)
	combined = append(combined, demoItems...)

	return catalog.FilterIntimateItems(combined, includeIntimate), nil
}

func (m *Manager) GetDetails(id string) (*MediaDetails, error) {
	if strings.HasPrefix(id, "anime-") {
		ctx, cancel := context.WithTimeout(context.Background(), 6*time.Second)
		defer cancel()
		return m.animeEngine.GetDetails(ctx, id)
	}
	if strings.HasPrefix(id, "demo-") {
		return m.demo.GetDetails(id)
	}
	if strings.HasPrefix(id, "tmdb-") {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		return m.catalogEngine.GetDetails(ctx, id)
	}
	return m.flixhq.GetDetails(id)
}

func (m *Manager) GetEpisodes(id string, season int) ([]Episode, error) {
	if strings.HasPrefix(id, "anime-") {
		ctx, cancel := context.WithTimeout(context.Background(), 6*time.Second)
		defer cancel()
		return m.animeEngine.GetEpisodes(ctx, id)
	}
	if strings.HasPrefix(id, "demo-") {
		return m.demo.GetEpisodes(id, season)
	}
	if strings.HasPrefix(id, "tmdb-") {
		ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		return m.catalogEngine.GetEpisodes(ctx, id, season)
	}
	return m.flixhq.GetEpisodes(id, season)
}

func (m *Manager) GetRecommendations(id string) ([]MediaItem, error) {
	return m.GetRecommendationsWithOptions(id, false)
}

func (m *Manager) GetRecommendationsWithOptions(id string, includeIntimate bool) ([]MediaItem, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 6*time.Second)
	defer cancel()

	var items []MediaItem
	var err error
	if strings.HasPrefix(id, "anime-") {
		items, err = m.animeEngine.GetTrending(ctx)
	} else {
		items, err = m.catalogEngine.GetRecommendations(ctx, id)
	}
	if err != nil {
		return nil, err
	}
	return catalog.FilterIntimateItems(items, includeIntimate), nil
}

func (m *Manager) GetDiscoverCategory(category string, page int) ([]MediaItem, error) {
	return m.GetDiscoverCategoryWithOptions(category, page, false)
}

func (m *Manager) GetDiscoverCategoryWithOptions(category string, page int, includeIntimate bool) ([]MediaItem, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	return m.catalogEngine.GetDiscoverCategoryWithOptions(ctx, category, page, includeIntimate)
}

func (m *Manager) GetServers(episodeId string) ([]Server, error) {
	return m.GetServersWithTitle(episodeId, "")
}


func cleanAnimeSearchTitle(t string) string {
	reSeasonEp := regexp.MustCompile(`(?i)S\d+\s*:\s*E\d+\s*[-:]?\s*`)
	t = reSeasonEp.ReplaceAllString(t, "")
	reYear := regexp.MustCompile(`\(\d{4}\)`)
	t = reYear.ReplaceAllString(t, "")
	reSeason := regexp.MustCompile(`(?i)Season\s*\d+`)
	t = reSeason.ReplaceAllString(t, "")
	if idx := strings.Index(t, " - "); idx != -1 {
		partBefore := strings.TrimSpace(t[:idx])
		if len(partBefore) > 3 {
			t = partBefore
		}
	}
	return strings.TrimSpace(t)
}

func extractBaseMediaID(id string) string {
	base := strings.TrimSpace(id)
	if idx := strings.Index(base, "-srv-"); idx != -1 {
		base = base[:idx]
	}
	if idx := strings.Index(base, "-ep"); idx != -1 {
		base = base[:idx]
	} else if idx := strings.Index(base, "-s"); idx != -1 {
		base = base[:idx]
	}
	return base
}

func (m *Manager) isLikelyAnime(id, title string) bool {
	baseID := extractBaseMediaID(id)
	if strings.HasPrefix(baseID, "anime-") {
		return true
	}

	if m.catalogEngine != nil && (strings.HasPrefix(baseID, "tmdb-movie-") || strings.HasPrefix(baseID, "tmdb-tv-")) {
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		details, err := m.catalogEngine.GetDetails(ctx, baseID)
		cancel()
		if err == nil && details != nil && len(details.Genres) > 0 {
			if strings.EqualFold(string(details.Type), "anime") {
				return true
			}
			for _, g := range details.Genres {
				if strings.Contains(strings.ToLower(g), "anim") {
					return true
				}
			}
			return false
		}
	}

	if strings.HasPrefix(baseID, "tmdb-movie-") || strings.HasPrefix(baseID, "movie-") {
		return strings.Contains(strings.ToLower(title), "anime")
	}
	return strings.Contains(strings.ToLower(title), "anime")
}

func (m *Manager) GetServersWithTitle(episodeId string, title string) ([]Server, error) {
	if strings.HasPrefix(episodeId, "anime-") {
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		defer cancel()
		return m.animeEngine.GetServers(ctx, episodeId)
	}
	if strings.HasPrefix(episodeId, "demo-") {
		return m.demo.GetServers(episodeId)
	}

	includeAnime := m.isLikelyAnime(episodeId, title)
	isMovie := strings.HasPrefix(episodeId, "tmdb-movie-") || strings.HasPrefix(episodeId, "movie-") || strings.HasPrefix(episodeId, "archive-")

	// If it is explicitly a movie, only include anime server when TMDB metadata indicates animation/anime.
	if isMovie {
		srvs, err := m.videoEngine.GetServersForContent(episodeId, title, includeAnime)
		if err == nil && len(srvs) > 0 {
			return srvs, nil
		}
		srvs, err = m.flixhq.GetServers(episodeId)
		if err == nil && len(srvs) > 0 {
			return srvs, nil
		}
		return m.videoEngine.GetServersForContent(episodeId, title, includeAnime)
	}

	// For TV series / general media:
	var combined []Server
	srvs, err := m.videoEngine.GetServersForContent(episodeId, title, includeAnime)
	if err == nil && len(srvs) > 0 {
		combined = append(combined, srvs...)
	}

	// Only query anime engine if this is a verified anime TV series
	if includeAnime && m.animeEngine != nil && title != "" {
		cleanTitle := cleanAnimeSearchTitle(title)
		ctx, cancel := context.WithTimeout(context.Background(), 4*time.Second)
		animeItems, aErr := m.animeEngine.Search(ctx, cleanTitle)
		cancel()
		if aErr == nil && len(animeItems) > 0 {
			if bestAnime := anime.PickBestMatch(animeItems, cleanTitle); bestAnime != nil {
				ctxEp, cancelEp := context.WithTimeout(context.Background(), 4*time.Second)
				eps, epErr := m.animeEngine.GetEpisodes(ctxEp, bestAnime.ID)
				cancelEp()
				if epErr == nil && len(eps) > 0 {
					targetEpIdx := 0
					reEpNum := regexp.MustCompile(`(?i)[eE][pP]?[-_]?(\d+)`)
					if matches := reEpNum.FindStringSubmatch(episodeId); len(matches) > 1 {
						if n, err := strconv.Atoi(matches[1]); err == nil && n >= 1 && n <= len(eps) {
							targetEpIdx = n - 1
						}
					}
					targetEp := eps[targetEpIdx]
					ctxSrv, cancelSrv := context.WithTimeout(context.Background(), 4*time.Second)
					animeSrvs, sErr := m.animeEngine.GetServers(ctxSrv, targetEp.ID)
					cancelSrv()
					if sErr == nil && len(animeSrvs) > 0 {
						if len(combined) == 0 {
							combined = animeSrvs
						} else {
							combined = append(combined, animeSrvs...)
						}
					}
				}
			}
		}
	}

	if len(combined) > 0 {
		return combined, nil
	}
	srvs, err = m.flixhq.GetServers(episodeId)
	if err == nil && len(srvs) > 0 {
		return srvs, nil
	}
	return m.videoEngine.GetServersForContent(episodeId, title, includeAnime)
}

func (m *Manager) GetStream(serverId string) (*StreamResult, error) {
	return m.GetStreamWithTitle(serverId, "")
}

func (m *Manager) enrichSubtitles(ctx context.Context, stream *StreamResult, serverId, title string) {
	if stream == nil || m.subtitleEngine == nil {
		return
	}
	if len(stream.Subtitles) <= 1 {
		subs, _ := m.subtitleEngine.GetSubtitles(ctx, serverId, title)
		if len(subs) == 0 {
			return
		}
		// Replace synthetic placeholder entry if real subtitles were found
		var merged []model.Subtitle
		seenLangs := make(map[string]bool)
		for _, s := range stream.Subtitles {
			if strings.TrimSpace(s.URL) == "" {
				continue
			}
			key := strings.ToLower(strings.TrimSpace(s.Lang))
			if !seenLangs[key] {
				seenLangs[key] = true
				merged = append(merged, s)
			}
		}
		for _, s := range subs {
			key := strings.ToLower(strings.TrimSpace(s.Lang))
			if !seenLangs[key] {
				seenLangs[key] = true
				merged = append(merged, s)
			}
		}
		if len(merged) > 0 {
			stream.Subtitles = merged
		}
	}
}

func (m *Manager) resolveAnimeFallback(ctx context.Context, serverId, title string) (*StreamResult, error) {
	if m.animeEngine == nil || strings.TrimSpace(title) == "" {
		return nil, fmt.Errorf("anime engine unavailable")
	}
	cleanTitle := cleanAnimeSearchTitle(title)
	animeItems, aErr := m.animeEngine.Search(ctx, cleanTitle)
	if aErr != nil {
		return nil, aErr
	}
	bestAnime := anime.PickBestMatch(animeItems, cleanTitle)
	if bestAnime == nil {
		return nil, fmt.Errorf("hianime: no matching title for %q", cleanTitle)
	}
	eps, epErr := m.animeEngine.GetEpisodes(ctx, bestAnime.ID)
	if epErr != nil || len(eps) == 0 {
		if epErr != nil {
			return nil, epErr
		}
		return nil, fmt.Errorf("hianime: 0 episodes for %s", bestAnime.ID)
	}

	targetEpIdx := 0
	reEpNum := regexp.MustCompile(`(?i)(?:[eE][pP]?|[-_]e)(\d+)`)
	if matches := reEpNum.FindStringSubmatch(serverId); len(matches) > 1 {
		if n, err := strconv.Atoi(matches[1]); err == nil && n >= 1 && n <= len(eps) {
			targetEpIdx = n - 1
		}
	}
	targetEp := eps[targetEpIdx]
	servers, sErr := m.animeEngine.GetServers(ctx, targetEp.ID)
	if sErr != nil || len(servers) == 0 {
		if sErr != nil {
			return nil, sErr
		}
		return nil, fmt.Errorf("hianime: 0 servers for %s", targetEp.ID)
	}

	pickServer := servers[0]
	isDub := strings.Contains(strings.ToLower(serverId), "dub") || strings.Contains(strings.ToLower(title), "dub")
	for _, s := range servers {
		if isDub && strings.Contains(strings.ToUpper(s.Name), "[DUB]") {
			pickServer = s
			break
		} else if !isDub && strings.Contains(strings.ToUpper(s.Name), "[SUB]") {
			pickServer = s
			break
		}
	}
	return m.animeEngine.GetStream(ctx, pickServer.ID)
}

func (m *Manager) GetStreamWithTitle(serverId string, title string) (*StreamResult, error) {
	if strings.HasPrefix(serverId, "anime-") {
		ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
		defer cancel()
		return m.animeEngine.GetStream(ctx, serverId)
	}
	if strings.HasPrefix(serverId, "demo-") {
		return m.demo.GetStream(serverId)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	var errs []string

	// Dedicated HiAnime server selected by user (restricted to anime/animated titles)
	if strings.HasSuffix(serverId, "-srv-hianime") {
		if m.isLikelyAnime(serverId, title) {
			if animeStream, aErr := m.resolveAnimeFallback(ctx, serverId, title); aErr == nil && animeStream != nil && len(animeStream.Sources) > 0 {
				m.enrichSubtitles(ctx, animeStream, serverId, title)
				return animeStream, nil
			} else if aErr != nil {
				errs = append(errs, aErr.Error())
			}
		} else {
			errs = append(errs, "hianime skipped for non-anime title")
		}
	}

	// Primary VideoEngine pipeline (Pinned, Archive, Castle, VixSrc, FlixHQ, DahmerMovies, Dynamic Archive)
	stream, vErr := m.videoEngine.GetStream(ctx, serverId, title)
	if vErr == nil && stream != nil && len(stream.Sources) > 0 {
		m.enrichSubtitles(ctx, stream, serverId, title)
		return stream, nil
	}
	if vErr != nil {
		errs = append(errs, vErr.Error())
	}

	// Fallback to HiAnime ONLY for anime/animated films and series when VideoEngine providers fail
	if !strings.HasSuffix(serverId, "-srv-hianime") && m.isLikelyAnime(serverId, title) {
		if animeStream, aErr := m.resolveAnimeFallback(ctx, serverId, title); aErr == nil && animeStream != nil && len(animeStream.Sources) > 0 {
			m.enrichSubtitles(ctx, animeStream, serverId, title)
			return animeStream, nil
		} else if aErr != nil {
			errs = append(errs, aErr.Error())
		}
	}

	if stream, fErr := m.flixhq.GetStream(serverId); fErr == nil && stream != nil && len(stream.Sources) > 0 {
		m.enrichSubtitles(ctx, stream, serverId, title)
		return stream, nil
	} else if fErr != nil {
		errs = append(errs, fErr.Error())
	}

	if len(errs) > 0 {
		return nil, fmt.Errorf("%s", strings.Join(errs, " | "))
	}
	return nil, fmt.Errorf("no stream found for %q across any provider", title)
}
