package video

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/ejhay26/watch2gether/backend/internal/model"
)

// DailymotionShortProvider fetches AI-generated short film series & viral micro-dramas
// from Dailymotion's unauthenticated public video API and player metadata endpoint.
type DailymotionShortProvider struct {
	client     *http.Client
	itemCache  sync.Map
	queryCache sync.Map
}

func NewDailymotionShortProvider() *DailymotionShortProvider {
	return &DailymotionShortProvider{
		client: &http.Client{
			Timeout: 10 * time.Second,
		},
	}
}

type dmVideoRow struct {
	ID          string          `json:"id"`
	Title       string          `json:"title"`
	Description string          `json:"description"`
	Thumbnail   string          `json:"thumbnail_720_url"`
	Duration    int             `json:"duration"`
	CreatedTime int64           `json:"created_time"`
	OwnerName   string          `json:"owner.screenname"`
	Channel     string          `json:"channel"`
	AllowEmbed  bool            `json:"allow_embed"`
	AccessError json.RawMessage `json:"access_error"`
}

func hasDMAccessError(raw json.RawMessage) bool {
	s := strings.TrimSpace(string(raw))
	return len(s) > 0 && s != "null" && s != "false" && s != "{}"
}

var aiShortQueries = []string{
	"AI drama reborn",
	"Short AI Drama",
	"AI animation story",
	"AI generated story",
	"AI short film 3D",
	"AI drama superhero",
	"AI drama billionaire",
	"AI animal story full",
	"AI cat story drama",
	"AI fruit story",
	"AI cartoon drama",
	"AI drama werewolf",
}

var blockedDMChannels = map[string]bool{
	"news":       true,
	"tech":       true,
	"sport":      true,
	"auto":       true,
	"travel":     true,
	"videogames": true,
	"music":      true,
	"school":     true,
	"webcam":     true,
}

var blockedDMKeywords = []string{
	"stock market",
	"hackers",
	"doj",
	"g20",
	"breaking news",
	"trump",
	"biden",
	"election",
	"crypto",
	"podcast",
	"interview",
	"tutorial",
	"trailer",
	"teaser",
	"hospital",
	"press conference",
	"ads academy",
	"coursesbetter",
	"online course",
	"prompt engineering",
}

var (
	reDMHashTag      = regexp.MustCompile(`#\w+`)
	reDMHtmlBreak    = regexp.MustCompile(`(?i)<br\s*/?>`)
	reDMHtmlTag      = regexp.MustCompile(`<[^>]+>`)
	reDMWordAI       = regexp.MustCompile(`(?i)\b(?:ai|a\.i\.)\b`)
	reDMDupFullTag   = regexp.MustCompile(`(?i)\[\s*(?:full\s*movie|full\s*drama|full\s*ep(?:isode)?s?|english\s*sub|eng\s*sub)\s*\]`)
	reDMDupParensTag = regexp.MustCompile(`(?i)\(\s*(?:full\s*movie|full\s*drama|english\s*sub|eng\s*sub|reelshort|dramabox|shortmax)\s*\)`)
	reDMSpaces       = regexp.MustCompile(`\s+`)
	reDMNonAlnum     = regexp.MustCompile(`[^a-z0-9]+`)
)

func cleanDramaDescription(raw, owner string) string {
	d := strings.TrimSpace(raw)
	if d != "" {
		d = reDMHtmlBreak.ReplaceAllString(d, " ")
		d = reDMHtmlTag.ReplaceAllString(d, " ")
		d = reDMHashTag.ReplaceAllString(d, " ")
		var b strings.Builder
		for _, r := range d {
			if r >= 0x1F000 || (r >= 0x2600 && r <= 0x27BF) {
				continue
			}
			b.WriteRune(r)
		}
		d = strings.TrimSpace(reDMSpaces.ReplaceAllString(b.String(), " "))
		d = strings.Trim(d, "|-–—:•, ")
	}
	if d == "" {
		if strings.TrimSpace(owner) != "" {
			return "AI-generated micro-drama by " + strings.TrimSpace(owner)
		}
		return "AI-generated micro-drama series."
	}
	if len([]rune(d)) > 260 {
		runes := []rune(d)
		d = string(runes[:257]) + "..."
	}
	return d
}

func cleanDramaTitle(raw string) string {
	t := strings.TrimSpace(raw)
	t = reDMHashTag.ReplaceAllString(t, " ")
	t = reDMDupFullTag.ReplaceAllString(t, " ")
	t = reDMDupParensTag.ReplaceAllString(t, " ")
	// Strip symbols & emoji runes while preserving printable punctuation
	var b strings.Builder
	for _, r := range t {
		if r >= 0x1F000 || (r >= 0x2600 && r <= 0x27BF) {
			continue
		}
		b.WriteRune(r)
	}
	cleaned := strings.TrimSpace(reDMSpaces.ReplaceAllString(b.String(), " "))
	cleaned = strings.Trim(cleaned, "|-–—:• ")
	return cleaned
}

func normalizeDramaTitleKey(title string) string {
	return strings.TrimSpace(reDMNonAlnum.ReplaceAllString(strings.ToLower(title), " "))
}

func isValidDramaRow(r dmVideoRow, minDurSec, maxDurSec int, requireAI bool) bool {
	if strings.TrimSpace(r.ID) == "" || strings.TrimSpace(r.Title) == "" {
		return false
	}
	if !r.AllowEmbed || hasDMAccessError(r.AccessError) {
		return false
	}
	if r.Duration < minDurSec || r.Duration > maxDurSec {
		return false
	}
	ch := strings.ToLower(strings.TrimSpace(r.Channel))
	if ch != "" && blockedDMChannels[ch] {
		return false
	}
	tLow := strings.ToLower(r.Title)
	for _, kw := range blockedDMKeywords {
		if strings.Contains(tLow, kw) {
			return false
		}
	}
	// Require explicit AI indicator in title or description when discovering/searching AI dramas.
	if requireAI && !reDMWordAI.MatchString(r.Title) && !reDMWordAI.MatchString(r.Description) {
		return false
	}
	return cleanDramaTitle(r.Title) != ""
}

func filterAndDedupeDramaRows(rows []dmVideoRow, minDurSec, maxDurSec int) []dmVideoRow {
	return filterAndDedupeDramaRowsWithOptions(rows, minDurSec, maxDurSec, true)
}

func filterAndDedupeDramaRowsWithOptions(rows []dmVideoRow, minDurSec, maxDurSec int, requireAI bool) []dmVideoRow {
	seen := make(map[string]bool, len(rows))
	out := make([]dmVideoRow, 0, len(rows))
	for _, r := range rows {
		if !isValidDramaRow(r, minDurSec, maxDurSec, requireAI) {
			continue
		}
		cleaned := cleanDramaTitle(r.Title)
		key := normalizeDramaTitleKey(cleaned)
		if key == "" || seen[key] {
			continue
		}
		seen[key] = true
		r.Title = cleaned
		out = append(out, r)
	}
	return out
}

func formatDMDuration(sec int) string {
	if sec <= 0 {
		return "2m"
	}
	m := sec / 60
	s := sec % 60
	if m == 0 {
		return fmt.Sprintf("%ds", s)
	}
	if s == 0 {
		return fmt.Sprintf("%dm", m)
	}
	return fmt.Sprintf("%dm %ds", m, s)
}

func yearFromUnix(ts int64) string {
	if ts <= 0 {
		return "2026"
	}
	return strconv.Itoa(time.Unix(ts, 0).UTC().Year())
}

func (p *DailymotionShortProvider) rowToMediaItem(r dmVideoRow) model.MediaItem {
	id := "dm-" + strings.TrimSpace(r.ID)
	yr := yearFromUnix(r.CreatedTime)
	cleanedTitle := cleanDramaTitle(r.Title)
	if cleanedTitle == "" {
		cleanedTitle = strings.TrimSpace(r.Title)
	}
	desc := cleanDramaDescription(r.Description, r.OwnerName)
	item := model.MediaItem{
		ID:           id,
		Title:        cleanedTitle,
		Type:         model.MediaTypeMovie,
		Poster:       strings.TrimSpace(r.Thumbnail),
		Banner:       strings.TrimSpace(r.Thumbnail),
		Year:         yr,
		Rating:       "Drama",
		RatingSource: "Vertical",
		AgeRating:    "13+",
		Quality:      "AI Drama • HD",
		Duration:     formatDMDuration(r.Duration),
		Overview:     desc,
	}
	p.itemCache.Store(id, r)
	return item
}

// Search searches public Dailymotion AI vertical dramas & full micro-drama compilations.
func (p *DailymotionShortProvider) Search(ctx context.Context, query string, limit int) ([]model.MediaItem, error) {
	return p.searchInternal(ctx, query, limit, true)
}

func (p *DailymotionShortProvider) searchInternal(ctx context.Context, query string, limit int, requireAI bool) ([]model.MediaItem, error) {
	if limit <= 0 {
		limit = 16
	}
	qTrim := strings.TrimSpace(query)
	if qTrim == "" {
		qTrim = "dramabox full english"
	}
	fetchLimit := limit * 3
	if fetchLimit > 60 {
		fetchLimit = 60
	}
	endpoint := fmt.Sprintf(
		"https://api.dailymotion.com/videos?search=%s&fields=id,title,description,thumbnail_720_url,duration,created_time,owner.screenname,channel,allow_embed,access_error&flags=no_live&limit=%d&sort=relevance",
		url.QueryEscape(qTrim),
		fetchLimit,
	)
	req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64)")

	resp, err := p.client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("dailymotion search HTTP %d", resp.StatusCode)
	}

	var payload struct {
		List []dmVideoRow `json:"list"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&payload); err != nil {
		return nil, err
	}

	valid := filterAndDedupeDramaRowsWithOptions(payload.List, 60, 10800, requireAI)
	out := make([]model.MediaItem, 0, len(valid))
	for _, r := range valid {
		out = append(out, p.rowToMediaItem(r))
		if len(out) >= limit {
			break
		}
	}
	return out, nil
}

// GetDiscoverShorts returns paginated AI/vertical drama series & full compilations.
func (p *DailymotionShortProvider) GetDiscoverShorts(ctx context.Context, page int) ([]model.MediaItem, error) {
	if page < 1 {
		page = 1
	}
	cacheKey := fmt.Sprintf("dm_disc_%d", page)
	if cached, ok := p.queryCache.Load(cacheKey); ok {
		if list, valid := cached.([]model.MediaItem); valid && len(list) > 0 {
			return list, nil
		}
	}

	q := aiShortQueries[(page-1)%len(aiShortQueries)]
	apiPage := ((page - 1) / len(aiShortQueries)) + 1
	endpoint := fmt.Sprintf(
		"https://api.dailymotion.com/videos?search=%s&fields=id,title,description,thumbnail_720_url,duration,created_time,owner.screenname,channel,allow_embed,access_error&flags=no_live&limit=45&page=%d&sort=relevance",
		url.QueryEscape(q),
		apiPage,
	)
	req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64)")

	resp, err := p.client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("dailymotion discover HTTP %d", resp.StatusCode)
	}

	var payload struct {
		List []dmVideoRow `json:"list"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&payload); err != nil {
		return nil, err
	}

	valid := filterAndDedupeDramaRowsWithOptions(payload.List, 60, 10800, true)
	out := make([]model.MediaItem, 0, len(valid))
	for _, r := range valid {
		out = append(out, p.rowToMediaItem(r))
		if len(out) >= 18 {
			break
		}
	}
	if len(out) > 0 {
		p.queryCache.Store(cacheKey, out)
	}
	return out, nil
}

func extractDailymotionVideoID(rawID string) string {
	id := strings.TrimSpace(rawID)
	if idx := strings.Index(id, "-srv-"); idx != -1 {
		id = id[:idx]
	}
	return strings.TrimPrefix(id, "dm-")
}

// GetDetails returns rich preview details for a Dailymotion AI short film (`dm-<id>`).
func (p *DailymotionShortProvider) GetDetails(ctx context.Context, rawID string) (*model.MediaDetails, error) {
	vid := extractDailymotionVideoID(rawID)
	if vid == "" {
		return nil, fmt.Errorf("invalid dailymotion id: %s", rawID)
	}

	var row dmVideoRow
	if cached, ok := p.itemCache.Load("dm-" + vid); ok {
		if r, valid := cached.(dmVideoRow); valid && r.Title != "" {
			row = r
		}
	}
	if row.ID == "" {
		endpoint := fmt.Sprintf(
			"https://api.dailymotion.com/video/%s?fields=id,title,description,thumbnail_720_url,duration,created_time,owner.screenname,channel,allow_embed,access_error",
			url.PathEscape(vid),
		)
		req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
		if err != nil {
			return nil, err
		}
		resp, err := p.client.Do(req)
		if err != nil {
			return nil, err
		}
		defer resp.Body.Close()
		if resp.StatusCode != http.StatusOK {
			return nil, fmt.Errorf("dailymotion details HTTP %d", resp.StatusCode)
		}
		if err := json.NewDecoder(resp.Body).Decode(&row); err != nil {
			return nil, err
		}
	}

	base := p.rowToMediaItem(row)
	yr := yearFromUnix(row.CreatedTime)
	relDate := time.Unix(row.CreatedTime, 0).UTC().Format("2006-01-02")
	creator := strings.TrimSpace(row.OwnerName)
	if creator == "" {
		creator = "AI Studio Creator"
	}

	return &model.MediaDetails{
		MediaItem: base,
		Genres:    []string{"AI Drama", "Vertical Drama"},
		Director:  creator,
		Studio:    "Dailymotion Dramas",
		Status:    "Released",
		ReleaseDate: func() string {
			if row.CreatedTime > 0 {
				return relDate
			}
			return yr
		}(),
		SpokenLanguages: []string{"English"},
	}, nil
}

// GetServers returns the direct Dailymotion adaptive HLS server for `dm-` items.
func (p *DailymotionShortProvider) GetServers(episodeID string) []model.Server {
	return []model.Server{
		{
			ID:    fmt.Sprintf("%s-srv-dailymotion", episodeID),
			Name:  "Dailymotion HD",
			Flag:  "AI",
			Audio: "Direct Adaptive HLS",
			Badge: "Primary",
		},
	}
}

// GetStream fetches live player metadata for `dm-<id>` and resolves adaptive `.m3u8` + captions.
// Retries once on HTTP 5xx and falls back to an alternate Dailymotion upload matching the cached title.
func (p *DailymotionShortProvider) fetchMetadataStream(ctx context.Context, vid string) (*model.StreamResult, int, error) {
	endpoints := []string{
		fmt.Sprintf("https://www.dailymotion.com/player/metadata/video/%s", url.PathEscape(vid)),
		fmt.Sprintf("https://www.dailymotion.com/player/metadata/video/%s?embedder=https://www.dailymotion.com&integration=inline", url.PathEscape(vid)),
	}
	const chromeUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
	lastStatus := 0
	var lastErr error

	for _, endpoint := range endpoints {
		req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
		if err != nil {
			lastErr = err
			continue
		}
		req.Header.Set("User-Agent", chromeUA)
		req.Header.Set("Referer", fmt.Sprintf("https://www.dailymotion.com/video/%s", vid))
		req.Header.Set("Origin", "https://www.dailymotion.com")

		resp, err := p.client.Do(req)
		if err != nil {
			lastErr = err
			continue
		}
		lastStatus = resp.StatusCode
		if resp.StatusCode != http.StatusOK {
			resp.Body.Close()
			lastErr = fmt.Errorf("dailymotion player metadata HTTP %d", resp.StatusCode)
			if resp.StatusCode >= 500 || resp.StatusCode == http.StatusTooManyRequests {
				continue
			}
			return nil, lastStatus, lastErr
		}

		var meta struct {
			Qualities map[string][]struct {
				Type string `json:"type"`
				URL  string `json:"url"`
			} `json:"qualities"`
			Subtitles struct {
				Data map[string]struct {
					Label string   `json:"label"`
					URLs  []string `json:"urls"`
				} `json:"data"`
			} `json:"subtitles"`
		}
		decErr := json.NewDecoder(resp.Body).Decode(&meta)
		resp.Body.Close()
		if decErr != nil {
			lastErr = decErr
			continue
		}

		var sources []model.Source
		for _, qKey := range []string{"auto", "1080", "720", "480", "380"} {
			for _, entry := range meta.Qualities[qKey] {
				u := strings.TrimSpace(entry.URL)
				if u == "" {
					continue
				}
				isM3U8 := strings.Contains(strings.ToLower(entry.Type), "mpegurl") || strings.Contains(strings.ToLower(u), ".m3u8")
				label := "1080p HD (AI Drama • Dailymotion)"
				if qKey != "auto" {
					label = fmt.Sprintf("%sp (AI Drama • Dailymotion)", qKey)
				}
				sources = append(sources, model.Source{
					URL:     u,
					Quality: label,
					IsM3U8:  isM3U8,
				})
			}
		}
		if len(sources) == 0 {
			return nil, lastStatus, fmt.Errorf("dailymotion: zero streams returned for %s", vid)
		}

		headers := map[string]string{
			"User-Agent": chromeUA,
			"Referer":    "https://www.dailymotion.com/",
			"Origin":     "https://www.dailymotion.com",
		}
		if err := verifyPlayableStream(ctx, sources[0].URL, headers, sources[0].IsM3U8); err != nil {
			return nil, lastStatus, fmt.Errorf("dailymotion stream unreachable: %w", err)
		}

		var subs []model.Subtitle
		for langCode, sub := range meta.Subtitles.Data {
			if len(sub.URLs) > 0 && strings.TrimSpace(sub.URLs[0]) != "" {
				lbl := strings.TrimSpace(sub.Label)
				if lbl == "" {
					lbl = strings.ToUpper(langCode)
				}
				subs = append(subs, model.Subtitle{
					URL:  sub.URLs[0],
					Lang: lbl,
				})
			}
		}

		return &model.StreamResult{
			Sources:   sources,
			Subtitles: subs,
			Headers:   headers,
			Provider:  "Dailymotion HD",
		}, http.StatusOK, nil
	}
	return nil, lastStatus, lastErr
}

// GetStream fetches live player metadata for `dm-<id>` and resolves adaptive `.m3u8` + captions.
func (p *DailymotionShortProvider) GetStream(ctx context.Context, serverID string) (*model.StreamResult, error) {
	vid := extractDailymotionVideoID(serverID)
	if vid == "" {
		return nil, fmt.Errorf("dailymotion: invalid id %q", serverID)
	}

	res, status, err := p.fetchMetadataStream(ctx, vid)
	if err == nil && res != nil {
		return res, nil
	}

	// If Dailymotion returns HTTP 5xx (broken/removed upload), look up an alternate upload with the same title.
	if status >= 500 || status == http.StatusNotFound {
		var cachedTitle string
		if cached, ok := p.itemCache.Load("dm-" + vid); ok {
			if r, valid := cached.(dmVideoRow); valid {
				cachedTitle = cleanDramaTitle(r.Title)
			}
		}
		if cachedTitle != "" {
			if alts, sErr := p.searchInternal(ctx, cachedTitle, 8, false); sErr == nil {
				for _, alt := range alts {
					altVid := extractDailymotionVideoID(alt.ID)
					if altVid == "" || altVid == vid {
						continue
					}
					if altRes, _, altErr := p.fetchMetadataStream(ctx, altVid); altErr == nil && altRes != nil {
						return altRes, nil
					}
				}
			}
		}
		return nil, fmt.Errorf("this AI drama upload is unavailable on Dailymotion (HTTP %d); try another title", status)
	}

	return nil, err
}
