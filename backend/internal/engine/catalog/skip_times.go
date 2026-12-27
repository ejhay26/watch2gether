package catalog

import (
	"bytes"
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
)

// SkipSegment represents an intro, recap, outro, or credits window in seconds.
// EndSec == 0 on outro/credits means the segment runs until the end of playback.
type SkipSegment struct {
	Type     string  `json:"type"`
	Label    string  `json:"label"`
	StartSec float64 `json:"start_sec"`
	EndSec   float64 `json:"end_sec"`
	Source   string  `json:"source,omitempty"`
}

type cachedSkipEntry struct {
	fetchedAt time.Time
	segments  []SkipSegment
}

var (
	skipTimesCache  sync.Map
	anilistMalCache sync.Map
	reEpisodeSuffix = regexp.MustCompile(`-(?:s\d+-e\d+|ep\d+).*$`)
)

// ExtractTMDBNumericID parses a canonical TMDB numeric ID from item or episode IDs
// such as "tmdb-tv-64710", "tmdb-tv-64710-s1-e1-gs1-ge1", or "tmdb-movie-1339713".
func ExtractTMDBNumericID(rawID string) (string, bool) {
	id := strings.TrimSpace(rawID)
	if idx := strings.Index(id, "-srv-"); idx != -1 {
		id = id[:idx]
	}
	id = reEpisodeSuffix.ReplaceAllString(id, "")
	if strings.HasPrefix(id, "tmdb-tv-") {
		num := strings.TrimPrefix(id, "tmdb-tv-")
		if n, err := strconv.Atoi(num); err == nil && n > 0 {
			return num, true
		}
	}
	if strings.HasPrefix(id, "tmdb-movie-") {
		num := strings.TrimPrefix(id, "tmdb-movie-")
		if n, err := strconv.Atoi(num); err == nil && n > 0 {
			return num, false
		}
	}
	return "", false
}

type introDBSpan struct {
	StartMS float64  `json:"start_ms"`
	EndMS   *float64 `json:"end_ms"`
}

type introDBMediaPayload struct {
	Intro   []introDBSpan `json:"intro"`
	Recap   []introDBSpan `json:"recap"`
	Outro   []introDBSpan `json:"outro"`
	Credits []introDBSpan `json:"credits"`
	Preview []introDBSpan `json:"preview"`
}

func parseIntroDBMediaResponse(body []byte) []SkipSegment {
	var raw introDBMediaPayload
	if err := json.Unmarshal(body, &raw); err != nil {
		return nil
	}
	var out []SkipSegment
	appendTimed := func(spans []introDBSpan, segType, label string, allowOpenEnd bool) {
		for _, sp := range spans {
			if sp.StartMS < 0 {
				continue
			}
			if !allowOpenEnd {
				if sp.EndMS == nil || *sp.EndMS <= sp.StartMS || (*sp.EndMS-sp.StartMS) < 3000 {
					continue
				}
				out = append(out, SkipSegment{
					Type:     segType,
					Label:    label,
					StartSec: sp.StartMS / 1000.0,
					EndSec:   *sp.EndMS / 1000.0,
					Source:   "TheIntroDB",
				})
				continue
			}
			if sp.StartMS <= 0 {
				continue
			}
			endSec := 0.0
			if sp.EndMS != nil {
				if *sp.EndMS <= sp.StartMS {
					continue
				}
				endSec = *sp.EndMS / 1000.0
			}
			out = append(out, SkipSegment{
				Type:     segType,
				Label:    label,
				StartSec: sp.StartMS / 1000.0,
				EndSec:   endSec,
				Source:   "TheIntroDB",
			})
		}
	}
	appendTimed(raw.Recap, "recap", "Skip Recap", false)
	appendTimed(raw.Intro, "intro", "Skip Intro", false)
	appendTimed(raw.Outro, "outro", "Skip Outro", true)
	appendTimed(raw.Credits, "credits", "Skip Credits", true)
	appendTimed(raw.Preview, "preview", "Skip Preview", true)
	return normalizeSkipSegments(out)
}

func parseAniSkipResponse(body []byte) []SkipSegment {
	var raw struct {
		Found   bool `json:"found"`
		Results []struct {
			SkipType string `json:"skipType"`
			Interval struct {
				StartTime float64 `json:"startTime"`
				EndTime   float64 `json:"endTime"`
			} `json:"interval"`
		} `json:"results"`
	}
	if err := json.Unmarshal(body, &raw); err != nil || !raw.Found {
		return nil
	}
	var out []SkipSegment
	for _, r := range raw.Results {
		if r.Interval.EndTime <= r.Interval.StartTime || (r.Interval.EndTime-r.Interval.StartTime) < 3.0 {
			continue
		}
		var segType, label string
		switch strings.ToLower(strings.TrimSpace(r.SkipType)) {
		case "op", "mixed-op":
			segType, label = "intro", "Skip Intro"
		case "recap":
			segType, label = "recap", "Skip Recap"
		case "ed", "mixed-ed":
			segType, label = "outro", "Skip Outro"
		default:
			continue
		}
		out = append(out, SkipSegment{
			Type:     segType,
			Label:    label,
			StartSec: r.Interval.StartTime,
			EndSec:   r.Interval.EndTime,
			Source:   "AniSkip",
		})
	}
	return normalizeSkipSegments(out)
}

func normalizeSkipSegments(segs []SkipSegment) []SkipSegment {
	if len(segs) == 0 {
		return []SkipSegment{}
	}
	sort.SliceStable(segs, func(i, j int) bool {
		if segs[i].StartSec != segs[j].StartSec {
			return segs[i].StartSec < segs[j].StartSec
		}
		return segs[i].Type < segs[j].Type
	})
	seenType := make(map[string]bool, len(segs))
	out := make([]SkipSegment, 0, len(segs))
	for _, s := range segs {
		key := fmt.Sprintf("%s:%.1f", s.Type, s.StartSec)
		if seenType[key] {
			continue
		}
		seenType[key] = true
		out = append(out, s)
	}
	return out
}

func fetchTheIntroDBSegments(ctx context.Context, client *http.Client, baseURL, tmdbID string, isTV bool, season, episode int) []SkipSegment {
	if tmdbID == "" {
		return nil
	}
	q := url.Values{}
	q.Set("tmdb_id", tmdbID)
	if isTV {
		if season < 1 {
			season = 1
		}
		if episode < 1 {
			episode = 1
		}
		q.Set("season", strconv.Itoa(season))
		q.Set("episode", strconv.Itoa(episode))
	}
	endpoint := strings.TrimRight(baseURL, "/") + "/v2/media?" + q.Encode()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36")
	req.Header.Set("Accept", "application/json")

	resp, err := client.Do(req)
	if err != nil {
		return nil
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil
	}
	var buf bytes.Buffer
	if _, err := buf.ReadFrom(resp.Body); err != nil {
		return nil
	}
	return parseIntroDBMediaResponse(buf.Bytes())
}

func resolveMALIDViaAniList(ctx context.Context, client *http.Client, graphQLURL, title string) int {
	clean := strings.TrimSpace(title)
	if clean == "" {
		return 0
	}
	cacheKey := strings.ToLower(clean)
	if v, ok := anilistMalCache.Load(cacheKey); ok {
		if malID, valid := v.(int); valid {
			return malID
		}
	}
	payload, err := json.Marshal(map[string]any{
		"query":     `query($s:String){Media(search:$s,type:ANIME){idMal}}`,
		"variables": map[string]string{"s": clean},
	})
	if err != nil {
		return 0
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, graphQLURL, bytes.NewReader(payload))
	if err != nil {
		return 0
	}
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json")
	req.Header.Set("User-Agent", "Mozilla/5.0")

	resp, err := client.Do(req)
	if err != nil {
		return 0
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return 0
	}
	var res struct {
		Data struct {
			Media struct {
				IDMal int `json:"idMal"`
			} `json:"Media"`
		} `json:"data"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&res); err != nil {
		return 0
	}
	if res.Data.Media.IDMal > 0 {
		anilistMalCache.Store(cacheKey, res.Data.Media.IDMal)
	}
	return res.Data.Media.IDMal
}

func fetchAniSkipSegments(ctx context.Context, client *http.Client, baseURL string, malID, episode int, durationSec float64) []SkipSegment {
	if malID <= 0 || episode < 1 {
		return nil
	}
	endpoint := fmt.Sprintf(
		"%s/v2/skip-times/%d/%d?types=op&types=ed&types=recap&types=mixed-op&types=mixed-ed&episodeLength=%.0f",
		strings.TrimRight(baseURL, "/"),
		malID,
		episode,
		durationSec,
	)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return nil
	}
	req.Header.Set("Accept", "application/json")
	req.Header.Set("User-Agent", "Mozilla/5.0")

	resp, err := client.Do(req)
	if err != nil {
		return nil
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil
	}
	var buf bytes.Buffer
	if _, err := buf.ReadFrom(resp.Body); err != nil {
		return nil
	}
	return parseAniSkipResponse(buf.Bytes())
}

// GetSkipTimes resolves crowdsourced intro/recap/outro/credits skip windows from
// TheIntroDB (all TMDB series/movies) and AniSkip (anime fallback via AniList MAL lookup).
// Never returns an upstream error so video playback is never disrupted.
func (c *CatalogEngine) GetSkipTimes(ctx context.Context, mediaID, title string, season, episode int, durationSec float64, isAnime bool) []SkipSegment {
	if strings.HasPrefix(strings.TrimSpace(mediaID), "dm-") {
		return []SkipSegment{}
	}
	cacheKey := fmt.Sprintf("%s:%d:%d", strings.TrimSpace(mediaID), season, episode)
	if cached, ok := skipTimesCache.Load(cacheKey); ok {
		if entry, valid := cached.(cachedSkipEntry); valid && time.Since(entry.fetchedAt) < 15*time.Minute {
			return entry.segments
		}
	}

	lookupCtx, cancel := context.WithTimeout(ctx, 4*time.Second)
	defer cancel()

	client := &http.Client{Timeout: 3500 * time.Millisecond}
	var segments []SkipSegment

	if tmdbID, isTV := ExtractTMDBNumericID(mediaID); tmdbID != "" {
		segments = fetchTheIntroDBSegments(lookupCtx, client, "https://api.theintrodb.org", tmdbID, isTV, season, episode)
	}

	if len(segments) == 0 && (isAnime || strings.HasPrefix(strings.TrimSpace(mediaID), "anime-")) && strings.TrimSpace(title) != "" {
		epNum := episode
		if epNum < 1 {
			epNum = 1
		}
		if malID := resolveMALIDViaAniList(lookupCtx, client, "https://graphql.anilist.co", title); malID > 0 {
			segments = fetchAniSkipSegments(lookupCtx, client, "https://api.aniskip.com", malID, epNum, durationSec)
		}
	}

	if segments == nil {
		segments = []SkipSegment{}
	}
	skipTimesCache.Store(cacheKey, cachedSkipEntry{
		fetchedAt: time.Now(),
		segments:  segments,
	})
	return segments
}
