package video

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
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
	ID          string `json:"id"`
	Title       string `json:"title"`
	Description string `json:"description"`
	Thumbnail   string `json:"thumbnail_720_url"`
	Duration    int    `json:"duration"`
	CreatedTime int64  `json:"created_time"`
	OwnerName   string `json:"owner.screenname"`
}

var aiShortQueries = []string{
	"AI short film series",
	"AI sci fi short film",
	"AI generated short drama",
	"AI horror short film",
	"micro drama full episode",
	"AI cyberpunk short film",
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
	desc := strings.TrimSpace(r.Description)
	if desc == "" && r.OwnerName != "" {
		desc = "AI short film series by " + r.OwnerName
	}
	if len([]rune(desc)) > 260 {
		runes := []rune(desc)
		desc = string(runes[:257]) + "..."
	}
	item := model.MediaItem{
		ID:           id,
		Title:        strings.TrimSpace(r.Title),
		Type:         model.MediaTypeMovie,
		Poster:       strings.TrimSpace(r.Thumbnail),
		Banner:       strings.TrimSpace(r.Thumbnail),
		Year:         yr,
		Rating:       "AI",
		RatingSource: "Shorts",
		AgeRating:    "13+",
		Quality:      "AI Short • HD",
		Duration:     formatDMDuration(r.Duration),
		Overview:     desc,
	}
	p.itemCache.Store(id, r)
	return item
}

// Search searches public Dailymotion AI short films & vertical micro-dramas matching query.
func (p *DailymotionShortProvider) Search(ctx context.Context, query string, limit int) ([]model.MediaItem, error) {
	if limit <= 0 {
		limit = 16
	}
	qTrim := strings.TrimSpace(query)
	if qTrim == "" {
		qTrim = "AI short film series"
	}
	endpoint := fmt.Sprintf(
		"https://api.dailymotion.com/videos?search=%s&fields=id,title,description,thumbnail_720_url,duration,created_time,owner.screenname&limit=%d&sort=trending",
		url.QueryEscape(qTrim),
		limit,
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

	out := make([]model.MediaItem, 0, len(payload.List))
	for _, r := range payload.List {
		if r.ID == "" || strings.TrimSpace(r.Title) == "" || r.Duration < 40 || r.Duration > 3600 {
			continue
		}
		out = append(out, p.rowToMediaItem(r))
	}
	return out, nil
}

// GetDiscoverShorts returns paginated AI short film series & micro-dramas.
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
		"https://api.dailymotion.com/videos?search=%s&fields=id,title,description,thumbnail_720_url,duration,created_time,owner.screenname&limit=18&page=%d&sort=trending",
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

	out := make([]model.MediaItem, 0, len(payload.List))
	for _, r := range payload.List {
		if r.ID == "" || strings.TrimSpace(r.Title) == "" || r.Duration < 45 || r.Duration > 2400 {
			continue
		}
		out = append(out, p.rowToMediaItem(r))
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
			"https://api.dailymotion.com/video/%s?fields=id,title,description,thumbnail_720_url,duration,created_time,owner.screenname",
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
		Genres:    []string{"AI Shorts", "Short Series"},
		Director:  creator,
		Studio:    "Dailymotion Shorts",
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
func (p *DailymotionShortProvider) GetStream(ctx context.Context, serverID string) (*model.StreamResult, error) {
	vid := extractDailymotionVideoID(serverID)
	if vid == "" {
		return nil, fmt.Errorf("dailymotion: invalid id %q", serverID)
	}

	endpoint := fmt.Sprintf("https://www.dailymotion.com/player/metadata/video/%s", url.PathEscape(vid))
	req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64)")
	req.Header.Set("Referer", "https://www.dailymotion.com/")

	resp, err := p.client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("dailymotion player metadata HTTP %d", resp.StatusCode)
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
	if err := json.NewDecoder(resp.Body).Decode(&meta); err != nil {
		return nil, err
	}

	var sources []model.Source
	for _, qKey := range []string{"auto", "1080", "720", "480", "380"} {
		for _, entry := range meta.Qualities[qKey] {
			u := strings.TrimSpace(entry.URL)
			if u == "" {
				continue
			}
			isM3U8 := strings.Contains(strings.ToLower(entry.Type), "mpegurl") || strings.Contains(strings.ToLower(u), ".m3u8")
			label := "1080p HD (AI Shorts • Dailymotion)"
			if qKey != "auto" {
				label = fmt.Sprintf("%sp (AI Shorts • Dailymotion)", qKey)
			}
			sources = append(sources, model.Source{
				URL:     u,
				Quality: label,
				IsM3U8:  isM3U8,
			})
		}
	}
	if len(sources) == 0 {
		return nil, fmt.Errorf("dailymotion: zero streams returned for %s", vid)
	}

	headers := map[string]string{
		"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64)",
		"Referer":    "https://www.dailymotion.com/",
		"Origin":     "https://www.dailymotion.com",
	}
	if err := verifyPlayableStream(ctx, sources[0].URL, headers, sources[0].IsM3U8); err != nil {
		return nil, fmt.Errorf("dailymotion stream unreachable: %w", err)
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
	}, nil
}
