package subtitle

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/ejhay26/watch2gether/backend/internal/model"
)

type SubtitleEngine struct {
	client      *http.Client
	tmdbKeys    []string
	tmdbBase    string
	stremioBase string
	wyzieBase   string
	keyIndex    int
	keyMutex    sync.Mutex
	cache       sync.Map
}

func NewSubtitleEngine(tmdbKeys ...[]string) *SubtitleEngine {
	var keys []string
	if len(tmdbKeys) > 0 && len(tmdbKeys[0]) > 0 {
		keys = tmdbKeys[0]
	} else {
		keys = []string{
			"844dba0bfd8f3a4f3799f6130ef9e335",
			"e9e9d8da18ae29fc430845952232787c",
			"4113f36a3dce79e4deda2209210e3060",
		}
	}

	return &SubtitleEngine{
		client: &http.Client{
			Timeout: 10 * time.Second,
		},
		tmdbKeys:    keys,
		tmdbBase:    "https://api.themoviedb.org/3",
		stremioBase: "",
		wyzieBase:   "",
	}
}

func (e *SubtitleEngine) effectiveStremioBase() string {
	if e.stremioBase != "" {
		return strings.TrimRight(e.stremioBase, "/")
	}
	return strings.TrimRight(model.GetProviderURL("opensubtitles_stremio", "https://opensubtitles-v3.strem.io"), "/")
}

func (e *SubtitleEngine) effectiveWyzieBase() string {
	if e.wyzieBase != "" {
		return strings.TrimRight(e.wyzieBase, "/")
	}
	return strings.TrimRight(model.GetProviderURL("wyzie_subtitles", "https://sub.wyzie.ru"), "/")
}

func (e *SubtitleEngine) effectiveTMDBBase() string {
	if e.tmdbBase != "" {
		return strings.TrimRight(e.tmdbBase, "/")
	}
	return "https://api.themoviedb.org/3"
}

func (e *SubtitleEngine) getKey() string {
	e.keyMutex.Lock()
	defer e.keyMutex.Unlock()
	if len(e.tmdbKeys) == 0 {
		return "844dba0bfd8f3a4f3799f6130ef9e335"
	}
	k := e.tmdbKeys[e.keyIndex%len(e.tmdbKeys)]
	e.keyIndex++
	return k
}

var (
	reSeasonEpisode = regexp.MustCompile(`(?i)[-_]s(\d+)[-_]e(\d+)`)
	reEpisodeOnly   = regexp.MustCompile(`(?i)[-_]ep(\d+)`)
	reSRTCueTime    = regexp.MustCompile(`(\d{1,2}):(\d{2}):(\d{2})[,.](\d{3})`)
)

func parseEpisodeCoordinates(mediaID string) (isTV bool, season int, episode int) {
	lower := strings.ToLower(mediaID)
	isTV = strings.Contains(lower, "-tv-") || strings.Contains(lower, "anime-")
	season = 1
	episode = 1
	if m := reSeasonEpisode.FindStringSubmatch(mediaID); len(m) == 3 {
		isTV = true
		if s, err := strconv.Atoi(m[1]); err == nil && s > 0 {
			season = s
		}
		if ep, err := strconv.Atoi(m[2]); err == nil && ep > 0 {
			episode = ep
		}
		return isTV, season, episode
	}
	if m := reEpisodeOnly.FindStringSubmatch(mediaID); len(m) == 2 {
		if ep, err := strconv.Atoi(m[1]); err == nil && ep > 0 {
			episode = ep
		}
	}
	return isTV, season, episode
}

// ConvertSubtitleToVTT validates raw upstream SRT/VTT payloads, rejects HTML/empty
// error pages, strips UTF-8 BOM, and normalizes SRT timestamps (including single-digit
// hours) into clean WebVTT.
func ConvertSubtitleToVTT(raw string) (string, error) {
	cleaned := strings.TrimPrefix(raw, "\uFEFF")
	cleaned = strings.ReplaceAll(cleaned, "\r\n", "\n")
	cleaned = strings.ReplaceAll(cleaned, "\r", "\n")
	trimmed := strings.TrimSpace(cleaned)
	if trimmed == "" {
		return "", errors.New("subtitle payload is empty")
	}

	sample := strings.ToLower(trimmed)
	if len(sample) > 600 {
		sample = sample[:600]
	}
	if strings.HasPrefix(sample, "<!doctype") ||
		strings.HasPrefix(sample, "<html") ||
		strings.Contains(sample, "<head>") ||
		strings.Contains(sample, "<body>") ||
		strings.Contains(sample, "just a moment...") {
		return "", errors.New("upstream returned HTML error page instead of subtitle text")
	}

	if !strings.Contains(trimmed, "-->") {
		return "", errors.New("subtitle payload contains no valid timing cues")
	}

	normalized := reSRTCueTime.ReplaceAllStringFunc(cleaned, func(match string) string {
		parts := reSRTCueTime.FindStringSubmatch(match)
		if len(parts) != 5 {
			return match
		}
		h := parts[1]
		if len(h) == 1 {
			h = "0" + h
		}
		return fmt.Sprintf("%s:%s:%s.%s", h, parts[2], parts[3], parts[4])
	})

	if strings.HasPrefix(strings.TrimSpace(normalized), "WEBVTT") {
		return normalized, nil
	}
	return "WEBVTT\n\n" + strings.TrimLeft(normalized, "\n"), nil
}

// GetSubtitles retrieves multi-language real subtitles concurrently from Stremio OpenSubtitles v3 and Wyzie.
func (e *SubtitleEngine) GetSubtitles(ctx context.Context, mediaID string, title string) ([]model.Subtitle, error) {
	isTV, season, episode := parseEpisodeCoordinates(mediaID)
	cacheKey := fmt.Sprintf("%s_%s_%v_%d_%d", mediaID, title, isTV, season, episode)
	if val, ok := e.cache.Load(cacheKey); ok {
		if cachedSubs, ok := val.([]model.Subtitle); ok && len(cachedSubs) > 0 {
			return cachedSubs, nil
		}
	}

	imdbID := e.resolveImdbID(ctx, mediaID, title)
	result := []model.Subtitle{{URL: "", Lang: "Off"}}

	if imdbID != "" {
		fetched := e.fetchMergedSubtitles(ctx, imdbID, title, "", isTV, season, episode)
		if len(fetched) > 0 {
			result = append(result, fetched...)
			e.cache.Store(cacheKey, result)
			return result, nil
		}
	}

	return result, nil
}

func (e *SubtitleEngine) resolveImdbID(ctx context.Context, mediaID string, title string) string {
	reIMDb := regexp.MustCompile(`tt\d{6,10}`)
	if m := reIMDb.FindString(mediaID); m != "" {
		return m
	}

	cleanID := mediaID
	isTV := strings.Contains(cleanID, "-tv")
	tmdbID := ""
	tmdbBase := e.effectiveTMDBBase()

	reTMDB := regexp.MustCompile(`tmdb-(?:movie|tv)-(\d+)`)
	if match := reTMDB.FindStringSubmatch(cleanID); len(match) > 1 {
		tmdbID = match[1]
	}

	if tmdbID != "" {
		endpoint := fmt.Sprintf("%s/movie/%s/external_ids?api_key=%s", tmdbBase, tmdbID, e.getKey())
		if isTV {
			endpoint = fmt.Sprintf("%s/tv/%s/external_ids?api_key=%s", tmdbBase, tmdbID, e.getKey())
		}
		req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
		if err == nil {
			resp, err := e.client.Do(req)
			if err == nil && resp.StatusCode == http.StatusOK {
				defer resp.Body.Close()
				var ext struct {
					ImdbID string `json:"imdb_id"`
				}
				if json.NewDecoder(resp.Body).Decode(&ext) == nil && ext.ImdbID != "" {
					return ext.ImdbID
				}
			} else if resp != nil {
				resp.Body.Close()
			}
		}
	}

	if title != "" {
		q := url.QueryEscape(title)
		searchType := "movie"
		if isTV {
			searchType = "tv"
		}
		endpoint := fmt.Sprintf("%s/search/%s?api_key=%s&query=%s", tmdbBase, searchType, e.getKey(), q)
		req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
		if err == nil {
			resp, err := e.client.Do(req)
			if err == nil && resp.StatusCode == http.StatusOK {
				defer resp.Body.Close()
				var searchRes struct {
					Results []struct {
						ID int `json:"id"`
					} `json:"results"`
				}
				if json.NewDecoder(resp.Body).Decode(&searchRes) == nil && len(searchRes.Results) > 0 {
					firstID := searchRes.Results[0].ID
					extURL := fmt.Sprintf("%s/%s/%d/external_ids?api_key=%s", tmdbBase, searchType, firstID, e.getKey())
					reqExt, err := http.NewRequestWithContext(ctx, "GET", extURL, nil)
					if err == nil {
						respExt, err := e.client.Do(reqExt)
						if err == nil && respExt.StatusCode == http.StatusOK {
							defer respExt.Body.Close()
							var ext struct {
								ImdbID string `json:"imdb_id"`
							}
							if json.NewDecoder(respExt.Body).Decode(&ext) == nil && ext.ImdbID != "" {
								return ext.ImdbID
							}
						} else if respExt != nil {
							respExt.Body.Close()
						}
					}
				}
			} else if resp != nil {
				resp.Body.Close()
			}
		}
	}

	return ""
}

var stremioLangNames = map[string]string{
	"eng": "English",
	"en":  "English",
	"tgl": "Filipino",
	"fil": "Filipino",
	"tl":  "Filipino",
	"spa": "Spanish",
	"es":  "Spanish",
	"fre": "French",
	"fra": "French",
	"fr":  "French",
	"ger": "German",
	"deu": "German",
	"de":  "German",
	"ita": "Italian",
	"it":  "Italian",
	"por": "Portuguese",
	"pt":  "Portuguese",
	"zho": "Chinese",
	"chi": "Chinese",
	"zh":  "Chinese",
	"jpn": "Japanese",
	"ja":  "Japanese",
	"kor": "Korean",
	"ko":  "Korean",
	"rus": "Russian",
	"ru":  "Russian",
	"ara": "Arabic",
	"ar":  "Arabic",
	"hin": "Hindi",
	"hi":  "Hindi",
	"vie": "Vietnamese",
	"vi":  "Vietnamese",
	"ind": "Indonesian",
	"id":  "Indonesian",
	"msa": "Malay",
	"may": "Malay",
	"ms":  "Malay",
	"tha": "Thai",
	"th":  "Thai",
	"pol": "Polish",
	"nld": "Dutch",
	"tur": "Turkish",
	"swe": "Swedish",
	"nor": "Norwegian",
	"dan": "Danish",
	"fin": "Finnish",
	"ell": "Greek",
	"heb": "Hebrew",
	"ces": "Czech",
	"cze": "Czech",
	"hun": "Hungarian",
	"ron": "Romanian",
	"rum": "Romanian",
}

func (e *SubtitleEngine) fetchStremioSubtitles(ctx context.Context, imdbID, title string, isTV bool, season, episode int) []model.Subtitle {
	stremioBase := e.effectiveStremioBase()
	var urlEndpoint string
	if isTV && season > 0 && episode > 0 {
		urlEndpoint = fmt.Sprintf("%s/subtitles/series/%s:%d:%d.json", stremioBase, imdbID, season, episode)
	} else if isTV {
		urlEndpoint = fmt.Sprintf("%s/subtitles/series/%s:1:1.json", stremioBase, imdbID)
	} else {
		urlEndpoint = fmt.Sprintf("%s/subtitles/movie/%s.json", stremioBase, imdbID)
	}

	req, err := http.NewRequestWithContext(ctx, "GET", urlEndpoint, nil)
	if err != nil {
		return nil
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36")

	resp, err := e.client.Do(req)
	if err != nil || resp.StatusCode != http.StatusOK {
		if resp != nil {
			resp.Body.Close()
		}
		return nil
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil
	}

	var res struct {
		Subtitles []struct {
			ID   string `json:"id"`
			URL  string `json:"url"`
			Lang string `json:"lang"`
		} `json:"subtitles"`
	}

	if err := json.Unmarshal(body, &res); err != nil || len(res.Subtitles) == 0 {
		return nil
	}

	var result []model.Subtitle
	seenURLs := make(map[string]bool)
	langCounts := make(map[string]int)
	encTitle := url.QueryEscape(title)

	for _, s := range res.Subtitles {
		rawURL := strings.TrimSpace(s.URL)
		if rawURL == "" || seenURLs[rawURL] {
			continue
		}
		cleanCode := strings.ToLower(strings.TrimSpace(s.Lang))
		baseLang, found := stremioLangNames[cleanCode]
		if !found {
			baseLang = strings.ToUpper(cleanCode)
		}
		maxForLang := 2
		if baseLang == "English" {
			maxForLang = 4
		}
		count := langCounts[baseLang]
		if count >= maxForLang {
			continue
		}
		seenURLs[rawURL] = true
		count++
		langCounts[baseLang] = count

		displayLang := baseLang
		lowerMeta := strings.ToLower(s.ID + " " + rawURL)
		if count == 1 {
			if baseLang == "English" && (strings.Contains(lowerMeta, "sdh") || strings.Contains(lowerMeta, "hearing")) {
				displayLang = "English (SDH)"
			}
		} else {
			if baseLang == "English" && (strings.Contains(lowerMeta, "sdh") || strings.Contains(lowerMeta, "cc")) {
				displayLang = fmt.Sprintf("English #%d (SDH)", count)
			} else {
				displayLang = fmt.Sprintf("%s #%d", baseLang, count)
			}
		}

		proxyURL := fmt.Sprintf("/api/v1/subtitles/proxy?url=%s&title=%s&lang=%s",
			url.QueryEscape(rawURL),
			encTitle,
			url.QueryEscape(displayLang),
		)
		result = append(result, model.Subtitle{
			URL:  proxyURL,
			Lang: displayLang,
		})
	}

	return result
}

func (e *SubtitleEngine) fetchWyzieSubtitles(ctx context.Context, imdbID, title string, isTV bool, season, episode int) []model.Subtitle {
	wyzieBase := e.effectiveWyzieBase()
	wyzieURL := fmt.Sprintf("%s/search?id=%s", wyzieBase, url.QueryEscape(imdbID))
	if isTV && season > 0 && episode > 0 {
		wyzieURL = fmt.Sprintf("%s/search?id=%s&season=%d&episode=%d", wyzieBase, url.QueryEscape(imdbID), season, episode)
	}
	req, err := http.NewRequestWithContext(ctx, "GET", wyzieURL, nil)
	if err != nil {
		return nil
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64)")
	resp, err := e.client.Do(req)
	if err != nil || resp.StatusCode != http.StatusOK {
		if resp != nil {
			resp.Body.Close()
		}
		return nil
	}
	defer resp.Body.Close()

	var wyzieRes []struct {
		URL     string `json:"url"`
		Display string `json:"display"`
		Lang    string `json:"lang"`
	}
	if json.NewDecoder(resp.Body).Decode(&wyzieRes) != nil {
		return nil
	}

	var result []model.Subtitle
	langCounts := make(map[string]int)
	seenURLs := make(map[string]bool)
	encTitle := url.QueryEscape(title)

	for _, item := range wyzieRes {
		rawURL := strings.TrimSpace(item.URL)
		if rawURL == "" || seenURLs[rawURL] {
			continue
		}
		display := strings.TrimSpace(item.Display)
		if display == "" {
			if mapped, ok := stremioLangNames[strings.ToLower(strings.TrimSpace(item.Lang))]; ok {
				display = mapped
			} else {
				display = strings.TrimSpace(item.Lang)
			}
		}
		if display == "" {
			display = "Subtitle"
		}
		count := langCounts[display]
		maxForLang := 2
		if strings.HasPrefix(strings.ToLower(display), "english") {
			maxForLang = 3
		}
		if count >= maxForLang {
			continue
		}
		seenURLs[rawURL] = true
		count++
		langCounts[display] = count

		label := fmt.Sprintf("%s (Wyzie)", display)
		if count > 1 {
			label = fmt.Sprintf("%s #%d (Wyzie)", display, count)
		}
		result = append(result, model.Subtitle{
			URL:  fmt.Sprintf("/api/v1/subtitles/proxy?url=%s&title=%s&lang=%s", url.QueryEscape(rawURL), encTitle, url.QueryEscape(label)),
			Lang: label,
		})
	}
	return result
}

func (e *SubtitleEngine) fetchMergedSubtitles(ctx context.Context, imdbID, title, langFilter string, isTV bool, season, episode int) []model.Subtitle {
	var wg sync.WaitGroup
	var stremioSubs []model.Subtitle
	var wyzieSubs []model.Subtitle

	wg.Add(2)
	go func() {
		defer wg.Done()
		stremioSubs = e.fetchStremioSubtitles(ctx, imdbID, title, isTV, season, episode)
	}()
	go func() {
		defer wg.Done()
		wyzieSubs = e.fetchWyzieSubtitles(ctx, imdbID, title, isTV, season, episode)
	}()
	wg.Wait()

	var merged []model.Subtitle
	seenURLs := make(map[string]bool)
	seenLabels := make(map[string]bool)

	add := func(s model.Subtitle) {
		u := strings.TrimSpace(s.URL)
		l := strings.TrimSpace(s.Lang)
		if u == "" || l == "" || l == "Off" || seenURLs[u] || seenLabels[l] {
			return
		}
		if langFilter != "" && !strings.Contains(strings.ToLower(l), strings.ToLower(langFilter)) {
			return
		}
		seenURLs[u] = true
		seenLabels[l] = true
		merged = append(merged, s)
	}

	for _, s := range stremioSubs {
		add(s)
	}
	for _, s := range wyzieSubs {
		add(s)
	}
	return merged
}

// SearchSubtitles queries Stremio OpenSubtitles v3 and Wyzie concurrently with zero dummy fallback.
func (e *SubtitleEngine) SearchSubtitles(ctx context.Context, query string, imdbID string, langFilter string) ([]model.Subtitle, error) {
	if imdbID == "" && query != "" {
		imdbID = e.resolveImdbID(ctx, "", query)
	}
	if imdbID == "" {
		return []model.Subtitle{}, nil
	}
	isTV, season, episode := parseEpisodeCoordinates(query)
	return e.fetchMergedSubtitles(ctx, imdbID, query, langFilter, isTV, season, episode), nil
}
