package video

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/ejhay26/watch2gether/backend/internal/model"
)

type TMDBFeatureProvider struct {
	apiKeys []string
	client  *http.Client
	cache   sync.Map
}

func NewTMDBFeatureProvider(apiKeys []string) *TMDBFeatureProvider {
	if len(apiKeys) == 0 {
		apiKeys = []string{
			"844dba0bfd8f3a4f3799f6130ef9e335",
			"e9e9d8da18ae29fc430845952232787c",
			"4113f36a3dce79e4deda2209210e3060",
		}
	}
	return &TMDBFeatureProvider{
		apiKeys: apiKeys,
		client: &http.Client{
			Timeout: 10 * time.Second,
		},
	}
}

type tmdbSearchResponse struct {
	Results []struct {
		ID          int    `json:"id"`
		Title       string `json:"title"`
		Name        string `json:"name"`
		ReleaseDate string `json:"release_date"`
		Overview    string `json:"overview"`
	} `json:"results"`
}

type tmdbExternalIDsResponse struct {
	IMDBID string `json:"imdb_id"`
}

type tmdbVideosResponse struct {
	Results []struct {
		Key  string `json:"key"`
		Site string `json:"site"`
		Type string `json:"type"`
	} `json:"results"`
}

func cleanTitleForSearchVariants(raw string) []string {
	reYear := regexp.MustCompile(`\b(19\d\d|20\d\d)\b`)
	withoutYear := strings.TrimSpace(reYear.ReplaceAllString(raw, ""))

	var rawCandidates []string
	if withoutYear != "" && withoutYear != raw {
		rawCandidates = append(rawCandidates, withoutYear)
	}
	rawCandidates = append(rawCandidates, raw)

	// Add shorter lead-in variants for long subtitles/conjunctions (e.g. "Shang-Chi and the...")
	baseForSplit := withoutYear
	if baseForSplit == "" {
		baseForSplit = raw
	}
	if idx := strings.Index(baseForSplit, ":"); idx > 2 {
		rawCandidates = append(rawCandidates, strings.TrimSpace(baseForSplit[:idx]))
	}
	if idx := strings.Index(strings.ToLower(baseForSplit), " and "); idx > 2 {
		rawCandidates = append(rawCandidates, strings.TrimSpace(baseForSplit[:idx]))
	}

	seen := make(map[string]bool)
	var list []string
	add := func(s string) {
		trimmed := strings.TrimSpace(strings.Join(strings.Fields(s), " "))
		key := strings.ToLower(trimmed)
		if trimmed != "" && !seen[key] {
			seen[key] = true
			list = append(list, trimmed)
		}
	}

	for _, cand := range rawCandidates {
		// Preserve hyphens first (critical for titles like "Shang-Chi")
		add(cleanSymbolsKeepHyphen(cand))
		add(cleanSymbolsKeepHyphen(strings.ReplaceAll(cand, "&", "and")))
		add(cleanSymbols(strings.ReplaceAll(cand, "&", "and")))
		add(cleanSymbols(strings.ReplaceAll(cand, "&", " ")))
		add(cleanSymbols(cand))
	}
	return list
}

func extractFlixHQSlug(link string) string {
	re := regexp.MustCompile(`/(?:movie|series)/(.+?)(?:-\d+)?/?$`)
	m := re.FindStringSubmatch(link)
	if len(m) > 1 {
		slug := m[1]
		reID := regexp.MustCompile(`-\d+$`)
		return strings.ToLower(reID.ReplaceAllString(slug, ""))
	}
	return ""
}

func cleanSymbolsKeepHyphen(s string) string {
	symbols := []string{":", "'", "\"", ".", "!", "?", ",", "(", ")", "[", "]"}
	for _, sym := range symbols {
		s = strings.ReplaceAll(s, sym, " ")
	}
	return strings.Join(strings.Fields(s), " ")
}

func cleanSymbols(s string) string {
	symbols := []string{":", "-", "'", "\"", ".", "!", "?", ",", "(", ")", "[", "]"}
	for _, sym := range symbols {
		s = strings.ReplaceAll(s, sym, " ")
	}
	words := strings.Fields(s)
	return strings.Join(words, " ")
}

type tmdbFeatureMeta struct {
	expectedYear     int
	isMovie          bool
	altTitles        []string
	runtimeMinutes   int
	originalLanguage string
	originalTitle    string
}

func (p *TMDBFeatureProvider) resolveTMDBMeta(ctx context.Context, mediaID string) (int, bool, []string) {
	meta := p.resolveTMDBMetaFull(ctx, mediaID)
	return meta.expectedYear, meta.isMovie, meta.altTitles
}

func (p *TMDBFeatureProvider) resolveTMDBMetaFull(ctx context.Context, mediaID string) tmdbFeatureMeta {
	idLower := strings.ToLower(strings.TrimSpace(mediaID))
	isMovie := !strings.Contains(idLower, "-tv-") && !strings.HasPrefix(idLower, "anime-")
	if !strings.HasPrefix(idLower, "tmdb-") || len(p.apiKeys) == 0 {
		return tmdbFeatureMeta{isMovie: isMovie}
	}
	parts := strings.Split(strings.TrimSpace(mediaID), "-")
	if len(parts) < 3 {
		return tmdbFeatureMeta{isMovie: isMovie}
	}
	mType := parts[1]
	tmdbID := parts[2]
	cacheKey := "tmdbmeta:" + mType + ":" + tmdbID
	if cached, ok := p.cache.Load(cacheKey); ok {
		if m, valid := cached.(tmdbFeatureMeta); valid {
			return m
		}
	}

	hCtx, cancel := context.WithTimeout(ctx, 3*time.Second)
	defer cancel()
	endpoint := fmt.Sprintf("https://api.themoviedb.org/3/%s/%s?api_key=%s", mType, tmdbID, p.apiKeys[0])
	req, err := http.NewRequestWithContext(hCtx, "GET", endpoint, nil)
	if err != nil {
		return tmdbFeatureMeta{isMovie: isMovie}
	}
	resp, err := p.client.Do(req)
	if err != nil || resp.StatusCode != http.StatusOK {
		if resp != nil {
			resp.Body.Close()
		}
		return tmdbFeatureMeta{isMovie: isMovie}
	}
	defer resp.Body.Close()

	var raw struct {
		Title            string `json:"title"`
		Name             string `json:"name"`
		OriginalTitle    string `json:"original_title"`
		OriginalName     string `json:"original_name"`
		OriginalLanguage string `json:"original_language"`
		ReleaseDate      string `json:"release_date"`
		FirstAirDate     string `json:"first_air_date"`
		Runtime          int    `json:"runtime"`
		EpisodeRunTime   []int  `json:"episode_run_time"`
	}
	if json.NewDecoder(resp.Body).Decode(&raw) != nil {
		return tmdbFeatureMeta{isMovie: isMovie}
	}
	rtMin := raw.Runtime
	if rtMin <= 0 && len(raw.EpisodeRunTime) > 0 {
		rtMin = raw.EpisodeRunTime[0]
	}
	dateStr := raw.ReleaseDate
	if dateStr == "" {
		dateStr = raw.FirstAirDate
	}
	yr := 0
	if len(dateStr) >= 4 {
		yr, _ = strconv.Atoi(dateStr[:4])
	}

	origLang := strings.ToLower(strings.TrimSpace(raw.OriginalLanguage))
	orig := strings.TrimSpace(raw.OriginalTitle)
	if orig == "" {
		orig = strings.TrimSpace(raw.OriginalName)
	}
	loc := strings.TrimSpace(raw.Title)
	if loc == "" {
		loc = strings.TrimSpace(raw.Name)
	}

	// Build safe alternative titles: put original title first and block generic single-word
	// localized English fallback names (e.g. "Brothers" for "Ang Probinsyano") when originalLanguage != "en".
	var alts []string
	seenAlt := make(map[string]bool)
	addAlt := func(s string) {
		s = strings.TrimSpace(s)
		key := strings.ToLower(s)
		if s != "" && !seenAlt[key] {
			seenAlt[key] = true
			alts = append(alts, s)
		}
	}
	addAlt(orig)
	if origLang == "" || origLang == "en" || orig == "" || strings.EqualFold(loc, orig) {
		addAlt(loc)
	} else if len(strings.Fields(loc)) > 1 {
		addAlt(loc)
	}

	meta := tmdbFeatureMeta{
		expectedYear:     yr,
		isMovie:          mType == "movie",
		altTitles:        alts,
		runtimeMinutes:   rtMin,
		originalLanguage: origLang,
		originalTitle:    orig,
	}
	p.cache.Store(cacheKey, meta)
	return meta
}

// ScrapeFlixHQ searches flixhq.ws and extracts multi-server streams (Vidmoly, VidSrc, etc.) and subtitles
func (p *TMDBFeatureProvider) ScrapeFlixHQ(ctx context.Context, cleanTitle string) *model.StreamResult {
	return p.ScrapeFlixHQWithHint(ctx, cleanTitle, 0, true)
}

// ScrapeFlixHQWithHint searches flixhq.ws while filtering by media type (movie vs series) and expected release year.
func (p *TMDBFeatureProvider) ScrapeFlixHQWithHint(ctx context.Context, cleanTitle string, expectedYear int, isMovie bool) *model.StreamResult {
	return p.ScrapeFlixHQWithMeta(ctx, cleanTitle, expectedYear, isMovie, 0)
}

// ScrapeFlixHQWithMeta searches flixhq.ws while enforcing release year, colon subtitles, and stream duration.
func (p *TMDBFeatureProvider) ScrapeFlixHQWithMeta(ctx context.Context, cleanTitle string, expectedYear int, isMovie bool, runtimeMinutes int) *model.StreamResult {
	cacheKey := fmt.Sprintf("%s|%d|%v|%d", strings.ToLower(strings.TrimSpace(cleanTitle)), expectedYear, isMovie, runtimeMinutes)
	if cached, ok := p.cache.Load(cacheKey); ok {
		if res, valid := cached.(*model.StreamResult); valid && res != nil {
			return res
		}
	}
	variants := cleanTitleForSearchVariants(cleanTitle)
	if len(variants) == 0 {
		variants = []string{cleanTitle}
	}

	reYear := regexp.MustCompile(`\b(19\d\d|20\d\d)\b`)
	rawQueryWords := strings.Fields(strings.ToLower(cleanSymbols(cleanTitle)))
	var queryWords []string
	for _, w := range rawQueryWords {
		if len(w) == 4 && (strings.HasPrefix(w, "19") || strings.HasPrefix(w, "20")) {
			continue
		}
		queryWords = append(queryWords, w)
	}
	if len(queryWords) == 0 {
		queryWords = rawQueryWords
	}

	var candidateLinks []string
	seenLinks := make(map[string]bool)

	for _, v := range variants {
		encodedQ := strings.ReplaceAll(v, " ", "%20")
		primaryDomain := strings.TrimRight(model.GetProviderURL("flixhq_domain", "https://flixhq.ws"), "/")
		searchURLs := []string{
			fmt.Sprintf("%s/search/%s", primaryDomain, encodedQ),
			fmt.Sprintf("%s/search/%s/", primaryDomain, encodedQ),
		}

		for _, searchURL := range searchURLs {
			req, err := http.NewRequestWithContext(ctx, "GET", searchURL, nil)
			if err != nil {
				continue
			}
			req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")

			resp, err := p.client.Do(req)
			if err != nil || resp.StatusCode != http.StatusOK {
				if resp != nil {
					resp.Body.Close()
				}
				continue
			}

			body, err := io.ReadAll(resp.Body)
			resp.Body.Close()
			if err != nil {
				continue
			}
			html := string(body)

			reLink := regexp.MustCompile(`href=["']((?:https?://[^"']+)?/(?:movie|series)/[^"']+)["']`)
			matches := reLink.FindAllStringSubmatch(html, -1)
			for _, m := range matches {
				link := m[1]
				if strings.HasPrefix(link, "/") {
					link = primaryDomain + link
				}
				if !strings.HasSuffix(link, "/") {
					link += "/"
				}
				if !seenLinks[link] {
					seenLinks[link] = true
					candidateLinks = append(candidateLinks, link)
				}
			}
			if len(candidateLinks) > 0 {
				break
			}
		}
		if len(candidateLinks) > 0 {
			break
		}
	}

	if len(candidateLinks) == 0 {
		return nil
	}

	regNorm := regexp.MustCompile(`[^a-zA-Z0-9]+`)
	qNorm := strings.Trim(regNorm.ReplaceAllString(strings.ToLower(cleanTitle), "-"), "-")
	cleanWithoutYear := strings.TrimSpace(reYear.ReplaceAllString(cleanTitle, ""))
	qNormWithoutYear := strings.Trim(regNorm.ReplaceAllString(strings.ToLower(cleanWithoutYear), "-"), "-")

	junkKeywords := []string{
		"making-of", "the-making-of", "behind-the-scenes", "featurette",
		"trailer", "teaser", "review", "reaction", "interview", "bonus", "promotional",
	}

	type scoredLink struct {
		url   string
		score int
	}
	var scored []scoredLink
	for _, link := range candidateLinks {
		linkLower := strings.ToLower(link)
		if isMovie && strings.Contains(linkLower, "/series/") {
			continue
		}
		if !isMovie && strings.Contains(linkLower, "/movie/") {
			continue
		}
		slug := extractFlixHQSlug(link)
		if slug == "" {
			continue
		}

		// Reject junk / behind the scenes / trailers
		isJunk := false
		for _, j := range junkKeywords {
			if strings.Contains(slug, j) {
				isJunk = true
				break
			}
		}
		if isJunk {
			continue
		}

		slugWords := strings.Split(slug, "-")

		// Exact slug match is top winner
		if slug == qNorm || (qNormWithoutYear != "" && slug == qNormWithoutYear) {
			scored = append(scored, scoredLink{url: link, score: 3000})
			continue
		}

		// Reject if primary query words (len >= 3) or colon-subtitle tokens are missing
		var subtitleWords []string
		if colonIdx := strings.Index(cleanTitle, ":"); colonIdx >= 0 {
			for _, sw := range strings.Fields(strings.ToLower(cleanSymbols(cleanTitle[colonIdx+1:]))) {
				if sw != "the" && sw != "a" && sw != "an" && sw != "of" && sw != "in" && sw != "and" {
					subtitleWords = append(subtitleWords, sw)
				}
			}
		}
		missingWord := false
		for _, swSub := range subtitleWords {
			foundSub := false
			for _, sw := range slugWords {
				if sw == swSub {
					foundSub = true
					break
				}
			}
			if !foundSub {
				missingWord = true
				break
			}
		}
		for _, qw := range queryWords {
			if len(qw) >= 3 {
				foundWord := false
				for _, sw := range slugWords {
					if sw == qw {
						foundWord = true
						break
					}
				}
				if !foundWord {
					missingWord = true
					break
				}
			}
		}
		if missingWord {
			continue
		}

		score := 100
		for _, qw := range queryWords {
			for _, sw := range slugWords {
				if sw == qw {
					score += 100
				}
			}
		}

		// Penalize if slug starts with an unrelated prefix word (e.g. "intimate-obsession" vs "obsession")
		if len(slugWords) > len(queryWords) && len(queryWords) > 0 && slugWords[0] != queryWords[0] {
			score -= 1000
		}

		// Penalize extra words not in query
		extraCount := 0
		for _, sw := range slugWords {
			isQW := false
			for _, qw := range queryWords {
				if sw == qw {
					isQW = true
					break
				}
			}
			if !isQW {
				extraCount++
			}
		}
		score -= extraCount * 150

		if score > 0 {
			scored = append(scored, scoredLink{url: link, score: score})
		}
	}

	// Sort highest score first
	for i := 0; i < len(scored); i++ {
		for j := i + 1; j < len(scored); j++ {
			if scored[j].score > scored[i].score {
				scored[i], scored[j] = scored[j], scored[i]
			}
		}
	}

	// Try each candidate link until one produces streams
	for _, sl := range scored {
		pageURL := sl.url

		reqPage, err := http.NewRequestWithContext(ctx, "GET", pageURL, nil)
		if err != nil {
			continue
		}
		reqPage.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64)")
		reqPage.Header.Set("Referer", "https://flixhq.ws/")

		respPage, err := p.client.Do(reqPage)
		if err != nil || respPage.StatusCode != http.StatusOK {
			if respPage != nil {
				respPage.Body.Close()
			}
			continue
		}

		bodyPage, _ := io.ReadAll(respPage.Body)
		respPage.Body.Close()
		pageHTML := string(bodyPage)

		if expectedYear > 0 {
			reTitleYr := regexp.MustCompile(`<title>[^<]*\((\d{4})\)`)
			reRelYr := regexp.MustCompile(`(?i)released?[^0-9]{0,40}((?:19|20)\d\d)`)
			pageYr := 0
			if mYr := reTitleYr.FindStringSubmatch(pageHTML); len(mYr) >= 2 {
				pageYr, _ = strconv.Atoi(mYr[1])
			} else if mRel := reRelYr.FindStringSubmatch(pageHTML); len(mRel) >= 2 {
				pageYr, _ = strconv.Atoi(mRel[1])
			}
			if pageYr > 0 {
				diff := pageYr - expectedYear
				if diff < 0 {
					diff = -diff
				}
				if isMovie && diff >= 2 {
					continue
				}
			}
		}

		reAjax := regexp.MustCompile(`/ajax/ajax\.php\?(?:vds|vdkz)=([a-zA-Z0-9+/=]+)`)
		ajaxMatches := reAjax.FindStringSubmatch(pageHTML)
		if len(ajaxMatches) < 2 {
			continue
		}

		ajaxParam := ajaxMatches[0]
		primaryDomain := strings.TrimRight(model.GetProviderURL("flixhq_domain", "https://flixhq.ws"), "/")
		ajaxURL := fmt.Sprintf("%s%s", primaryDomain, ajaxParam)
		reqHeaders := map[string]string{
			"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36",
			"Referer":    primaryDomain + "/",
		}

		reqAjax, err := http.NewRequestWithContext(ctx, "GET", ajaxURL, nil)
		if err != nil {
			continue
		}
		reqAjax.Header.Set("User-Agent", reqHeaders["User-Agent"])
		reqAjax.Header.Set("X-Requested-With", "XMLHttpRequest")
		reqAjax.Header.Set("Referer", pageURL)

		respAjax, err := p.client.Do(reqAjax)
		if err != nil || respAjax.StatusCode != http.StatusOK {
			if respAjax != nil {
				respAjax.Body.Close()
			}
			continue
		}

		bodyAjax, _ := io.ReadAll(respAjax.Body)
		respAjax.Body.Close()
		ajaxHTML := string(bodyAjax)

		reSrv := regexp.MustCompile(`data-srv=["']([^"']+)["']\s*data-id=["']([^"']+)["']`)
		srvMatches := reSrv.FindAllStringSubmatch(ajaxHTML, -1)
		if len(srvMatches) == 0 {
			continue
		}

		var sources []model.Source
		var subtitles []model.Subtitle

		for _, srv := range srvMatches {
			srvName := srv[1]
			srvLink := srv[2]

			if strings.Contains(srvLink, "subdrc.xyz") {
				reqSub, err := http.NewRequestWithContext(ctx, "GET", srvLink, nil)
				if err == nil {
					reqSub.Header.Set("User-Agent", reqHeaders["User-Agent"])
					reqSub.Header.Set("Referer", reqHeaders["Referer"])
					respSub, err := p.client.Do(reqSub)
					if err == nil {
						bodySub, _ := io.ReadAll(respSub.Body)
						respSub.Body.Close()
						subHTML := string(bodySub)

						reM3U8 := regexp.MustCompile(`https?://[^\s"'<>]+\.m3u8[^\s"'<>]*`)
						m3u8Matches := reM3U8.FindAllString(subHTML, -1)
						if len(m3u8Matches) > 0 {
							if err := verifyPlayableStream(ctx, m3u8Matches[0], reqHeaders, true); err == nil {
								durOK := true
								if runtimeMinutes > 0 {
									if durSec, dErr := ProbeStreamDurationSeconds(ctx, m3u8Matches[0], reqHeaders, true); dErr == nil && durSec > 0 {
										if !DurationMatchesExpected(durSec, runtimeMinutes, isMovie) {
											durOK = false
										}
									}
								}
								if durOK {
									sources = append(sources, model.Source{
										URL:     m3u8Matches[0],
										Quality: fmt.Sprintf("1080p HD (FlixHQ • %s)", srvName),
										IsM3U8:  true,
									})
								}
							}
						}

						reVTT := regexp.MustCompile(`https?://[^\s"'<>]+\.vtt[^\s"'<>]*`)
						vttMatches := reVTT.FindAllString(subHTML, -1)
						for _, vtt := range vttMatches {
							lang := "English [CC]"
							vttLower := strings.ToLower(vtt)
							if strings.Contains(vttLower, "romanian") {
								lang = "Romanian"
							} else if strings.Contains(vttLower, "spanish") {
								lang = "Spanish"
							} else if strings.Contains(vttLower, "french") {
								lang = "French"
							} else if strings.Contains(vttLower, "german") {
								lang = "German"
							}
							subtitles = append(subtitles, model.Subtitle{
								URL:  vtt,
								Lang: lang,
							})
						}
					}
				}
			}
		}

		if len(sources) > 0 {
			if len(subtitles) == 0 {
				subtitles = append(subtitles, model.Subtitle{URL: "", Lang: "English (Auto)"})
			}
			res := &model.StreamResult{
				Sources:   sources,
				Subtitles: subtitles,
				Headers: map[string]string{
					"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36",
					"Referer":    strings.TrimRight(model.GetProviderURL("flixhq_domain", "https://flixhq.ws"), "/") + "/",
				},
			}
			p.cache.Store(cacheKey, res)
			return res
		}
	}

	return nil
}

// ResolveTMDBExternalStream finds TMDB ID & IMDB ID to provide multi-source movie/TV fallback streams
func (p *TMDBFeatureProvider) ResolveTMDBExternalStream(ctx context.Context, mediaID string, title string) *model.StreamResult {
	// Raw HTML webpage embeds (vidsrc, multiembed, 2embed) must NEVER be returned as video streams
	// because media players (mpv / media_kit) attempt to decode them as video containers, causing
	// Android Native SurfaceTexture to crash/freeze into a transparent-white unclickable overlay.
	return nil
}

// CheckUnreleasedOrTrailer checks if a title is unreleased or has an official trailer preview
func (p *TMDBFeatureProvider) CheckUnreleasedOrTrailer(ctx context.Context, cleanTitle string) *model.StreamResult {
	apiKey := p.apiKeys[0]
	searchURL := fmt.Sprintf("https://api.themoviedb.org/3/search/movie?query=%s&api_key=%s", url.QueryEscape(cleanTitle), apiKey)

	req, err := http.NewRequestWithContext(ctx, "GET", searchURL, nil)
	if err != nil {
		return nil
	}

	resp, err := p.client.Do(req)
	if err != nil || resp.StatusCode != http.StatusOK {
		return nil
	}
	defer resp.Body.Close()

	var searchRes tmdbSearchResponse
	if err := json.NewDecoder(resp.Body).Decode(&searchRes); err != nil || len(searchRes.Results) == 0 {
		return nil
	}

	movie := searchRes.Results[0]
	isFuture := false
	if movie.ReleaseDate != "" {
		if t, err := time.Parse("2006-01-02", movie.ReleaseDate); err == nil {
			if t.After(time.Now()) {
				isFuture = true
			}
		}
	}

	videosURL := fmt.Sprintf("https://api.themoviedb.org/3/movie/%d/videos?api_key=%s", movie.ID, apiKey)
	reqV, err := http.NewRequestWithContext(ctx, "GET", videosURL, nil)
	if err != nil {
		return nil
	}
	respV, err := p.client.Do(reqV)
	if err != nil || respV.StatusCode != http.StatusOK {
		return nil
	}
	defer respV.Body.Close()

	var vidsRes tmdbVideosResponse
	if err := json.NewDecoder(respV.Body).Decode(&vidsRes); err == nil && len(vidsRes.Results) > 0 {
		for _, v := range vidsRes.Results {
			if v.Site == "YouTube" && v.Key != "" {
				label := "Official Teaser Preview (1080p)"
				if !isFuture {
					label = "Official Feature Trailer (1080p)"
				}
				return &model.StreamResult{
					Sources: []model.Source{
						{
							URL:     fmt.Sprintf("https://www.youtube.com/watch?v=%s", v.Key),
							Quality: label,
							IsM3U8:  false,
						},
					},
					Subtitles: []model.Subtitle{
						{URL: "", Lang: "English"},
					},
				}
			}
		}
	}

	return nil
}

func (p *TMDBFeatureProvider) ResolveFeatureStream(ctx context.Context, mediaID string, title string) (*model.StreamResult, error) {
	displayTitle := title
	if displayTitle == "" {
		displayTitle = "Feature"
	}

	meta := p.resolveTMDBMetaFull(ctx, mediaID)
	expectedYear, isMovie, altTitles := meta.expectedYear, meta.isMovie, meta.altTitles

	// 1. Try FlixHQ Real Multi-Source Scraper (Vidmoly Master HLS)
	// For non-English foreign series/films with unrelated localized English names (e.g. "Ang Probinsyano" -> "Brothers"),
	// try original title BEFORE localized generic titles.
	searchOrder := []string{displayTitle}
	if meta.originalLanguage != "" && meta.originalLanguage != "en" && len(altTitles) > 0 {
		searchOrder = append(altTitles, displayTitle)
	}

	seenAttempt := make(map[string]bool)
	reYear := regexp.MustCompile(`\b(19\d\d|20\d\d)\b`)
	for _, candTitle := range searchOrder {
		candTitle = strings.TrimSpace(candTitle)
		if candTitle == "" {
			continue
		}
		key := strings.ToLower(candTitle)
		if seenAttempt[key] {
			continue
		}
		seenAttempt[key] = true

		if res := p.ScrapeFlixHQWithMeta(ctx, candTitle, expectedYear, isMovie, meta.runtimeMinutes); res != nil && len(res.Sources) > 0 {
			return res, nil
		}
		noYear := strings.TrimSpace(reYear.ReplaceAllString(candTitle, ""))
		if noYear != "" && noYear != candTitle {
			if res := p.ScrapeFlixHQWithMeta(ctx, noYear, expectedYear, isMovie, meta.runtimeMinutes); res != nil && len(res.Sources) > 0 {
				return res, nil
			}
		}
	}

	// 1c. Retry any remaining alternative TMDB titles
	if len(altTitles) > 0 {
		log.Printf("[TMDB-RESOLVE] AltTitles=%v Year=%d Movie=%v Runtime=%dm", altTitles, expectedYear, isMovie, meta.runtimeMinutes)
		for _, alt := range altTitles {
			alt = strings.TrimSpace(alt)
			if alt == "" || seenAttempt[strings.ToLower(alt)] {
				continue
			}
			seenAttempt[strings.ToLower(alt)] = true
			if res := p.ScrapeFlixHQWithMeta(ctx, alt, expectedYear, isMovie, meta.runtimeMinutes); res != nil && len(res.Sources) > 0 {
				return res, nil
			}
		}
	}

	// 2. Fallback to direct external verified video stream
	extRes := p.ResolveTMDBExternalStream(ctx, mediaID, displayTitle)
	if extRes != nil && len(extRes.Sources) > 0 {
		return extRes, nil
	}

	// Note: Never return raw YouTube webpage watch URLs as media streams.
	// Media players cannot play HTML watch pages, which causes players to buffer eternally.
	return nil, fmt.Errorf("no feature stream found for %s", displayTitle)
}
