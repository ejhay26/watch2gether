package video

import (
	"context"
	"encoding/base64"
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

	"github.com/ejhay26/watch2gether/backend/internal/model"
)

var reDahmerSize = regexp.MustCompile(`(?i)(\d+(?:\.\d+)?)\s*(gb|mb|tb)`)

func parseDahmerSizeGB(text string) float64 {
	m := reDahmerSize.FindStringSubmatch(text)
	if len(m) < 3 {
		return 0
	}
	val, err := strconv.ParseFloat(m[1], 64)
	if err != nil {
		return 0
	}
	switch strings.ToLower(m[2]) {
	case "mb":
		return val / 1024.0
	case "tb":
		return val * 1024.0
	default:
		return val
	}
}

func dahmerStreamPriority(name, title string) (rank int, sizeGB float64) {
	combined := strings.ToLower(name + " " + title)
	sizeGB = parseDahmerSizeGB(combined)
	isRemux := strings.Contains(combined, "remux")
	isHuge := sizeGB >= 20.0
	is1080 := strings.Contains(combined, "1080p")
	is720 := strings.Contains(combined, "720p")
	is4k := strings.Contains(combined, "2160p") || strings.Contains(combined, "4k")

	switch {
	case is1080 && !isHuge && !isRemux:
		return 0, sizeGB
	case is720 && !isHuge && !isRemux:
		return 1, sizeGB
	case is1080 && !isRemux:
		return 2, sizeGB
	case is4k && !isHuge && !isRemux:
		return 3, sizeGB
	case !isHuge && !isRemux:
		return 4, sizeGB
	case !isRemux:
		return 5, sizeGB
	default:
		return 6, sizeGB
	}
}

// DahmerProvider resolves direct 1080p BluRay/WEB-DL MKV/MP4 streams via Stremio-style IMDb lookup.
type DahmerProvider struct {
	apiKeys   []string
	client    *http.Client
	imdbCache sync.Map
	resCache  sync.Map
}

func NewDahmerProvider(apiKeys []string) *DahmerProvider {
	if len(apiKeys) == 0 {
		apiKeys = []string{
			"844dba0bfd8f3a4f3799f6130ef9e335",
			"e9e9d8da18ae29fc430845952232787c",
			"4113f36a3dce79e4deda2209210e3060",
		}
	}
	return &DahmerProvider{
		apiKeys: apiKeys,
		client: &http.Client{
			Timeout: 10 * time.Second,
		},
	}
}

func (p *DahmerProvider) baseDomain() string {
	return strings.TrimRight(model.GetProviderURL("dahmer_domain", "https://st.111477.xyz"), "/")
}

func (p *DahmerProvider) resolveIMDBID(ctx context.Context, mediaID, title string, isMovie bool) (string, error) {
	if strings.HasPrefix(mediaID, "tt") {
		return mediaID, nil
	}

	cacheKey := mediaID + "|" + strings.ToLower(strings.TrimSpace(title))
	if cached, ok := p.imdbCache.Load(cacheKey); ok {
		if imdbID, valid := cached.(string); valid && imdbID != "" {
			return imdbID, nil
		}
	}

	apiKey := p.apiKeys[0]
	mediaType := "movie"
	if !isMovie {
		mediaType = "tv"
	}

	var tmdbID string
	parts := strings.Split(mediaID, "-")
	if len(parts) >= 3 && parts[0] == "tmdb" {
		mediaType = parts[1]
		tmdbID = parts[2]
	}

	if tmdbID == "" && title != "" {
		searchURL := fmt.Sprintf("https://api.themoviedb.org/3/search/%s?query=%s&api_key=%s", mediaType, url.QueryEscape(title), apiKey)
		req, err := http.NewRequestWithContext(ctx, "GET", searchURL, nil)
		if err == nil {
			resp, err := p.client.Do(req)
			if err == nil && resp.StatusCode == http.StatusOK {
				var sr tmdbSearchResponse
				if json.NewDecoder(resp.Body).Decode(&sr) == nil && len(sr.Results) > 0 {
					tmdbID = fmt.Sprintf("%d", sr.Results[0].ID)
				}
				resp.Body.Close()
			} else if resp != nil {
				resp.Body.Close()
			}
		}
	}

	if tmdbID == "" {
		return "", fmt.Errorf("dahmer: unable to resolve TMDB ID for %q", title)
	}

	extURL := fmt.Sprintf("https://api.themoviedb.org/3/%s/%s/external_ids?api_key=%s", mediaType, tmdbID, apiKey)
	reqExt, err := http.NewRequestWithContext(ctx, "GET", extURL, nil)
	if err != nil {
		return "", err
	}
	respExt, err := p.client.Do(reqExt)
	if err != nil {
		return "", err
	}
	defer respExt.Body.Close()

	if respExt.StatusCode != http.StatusOK {
		return "", fmt.Errorf("dahmer: TMDB external_ids HTTP %d", respExt.StatusCode)
	}

	var extRes tmdbExternalIDsResponse
	if err := json.NewDecoder(respExt.Body).Decode(&extRes); err != nil {
		return "", err
	}
	if !strings.HasPrefix(extRes.IMDBID, "tt") {
		return "", fmt.Errorf("dahmer: missing IMDb ID for TMDB %s/%s", mediaType, tmdbID)
	}

	p.imdbCache.Store(cacheKey, extRes.IMDBID)
	return extRes.IMDBID, nil
}

func (p *DahmerProvider) ResolveDirectStream(ctx context.Context, mediaID, title string, season, episode int) (*model.StreamResult, error) {
	isMovie := !strings.Contains(strings.ToLower(mediaID), "-tv-") && !strings.HasPrefix(strings.ToLower(mediaID), "anime-")
	if season < 1 {
		season = 1
	}
	if episode < 1 {
		episode = 1
	}

	imdbID, err := p.resolveIMDBID(ctx, mediaID, title, isMovie)
	if err != nil {
		return nil, err
	}

	cacheKey := fmt.Sprintf("dahmer|%s|%d|%d", imdbID, season, episode)
	if cached, ok := p.resCache.Load(cacheKey); ok {
		if res, valid := cached.(*model.StreamResult); valid && res != nil && len(res.Sources) > 0 {
			return res, nil
		}
	}

	apiKey := p.apiKeys[0]
	rawCfg := fmt.Sprintf("https://a.111477.xyz/:A11::tmdb=%s::limit=8", apiKey)
	tag := base64.StdEncoding.EncodeToString([]byte(rawCfg))

	var endpoint string
	if isMovie {
		endpoint = fmt.Sprintf("%s/config/%s/stream/movie/%s.json", p.baseDomain(), tag, imdbID)
	} else {
		endpoint = fmt.Sprintf("%s/config/%s/stream/series/%s:%d:%d.json", p.baseDomain(), tag, imdbID, season, episode)
	}

	req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")

	resp, err := p.client.Do(req)
	if err != nil {
		return nil, fmt.Errorf("dahmer fetch error: %w", err)
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("dahmer HTTP %d", resp.StatusCode)
	}

	var stremio struct {
		Streams []struct {
			Name  string `json:"name"`
			Title string `json:"title"`
			URL   string `json:"url"`
		} `json:"streams"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&stremio); err != nil {
		return nil, fmt.Errorf("dahmer parse error: %w", err)
	}

	if len(stremio.Streams) == 0 {
		return nil, fmt.Errorf("dahmer: 0 streams for %s", imdbID)
	}

	// Prioritize fast, lightweight 1080p/720p streams (<20 GB) ahead of multi-dozen GB 4K remuxes.
	sort.SliceStable(stremio.Streams, func(i, j int) bool {
		ri, si := dahmerStreamPriority(stremio.Streams[i].Name, stremio.Streams[i].Title)
		rj, sj := dahmerStreamPriority(stremio.Streams[j].Name, stremio.Streams[j].Title)
		if ri != rj {
			return ri < rj
		}
		if si > 0 && sj > 0 && si != sj {
			return si < sj
		}
		return false
	})

	var sources []model.Source
	var lastProbeErr error
	checked := 0
	for _, s := range stremio.Streams {
		if len(sources) >= 3 || checked >= 5 {
			break
		}
		if strings.TrimSpace(s.URL) == "" {
			continue
		}
		checked++
		if err := verifyPlayableStream(ctx, s.URL, nil, false); err != nil {
			lastProbeErr = err
			continue
		}
		label := strings.TrimSpace(strings.ReplaceAll(s.Name, "\n", " "))
		if label == "" {
			label = "Direct 1080p"
		}
		if !strings.Contains(strings.ToLower(label), "dahmer") {
			label = fmt.Sprintf("%s (Direct)", label)
		}
		sources = append(sources, model.Source{
			URL:     s.URL,
			Quality: label,
			IsM3U8:  strings.Contains(strings.ToLower(s.URL), ".m3u8"),
		})
	}

	if len(sources) == 0 {
		if lastProbeErr != nil {
			return nil, fmt.Errorf("dahmer streams failed probe: %w", lastProbeErr)
		}
		return nil, fmt.Errorf("dahmer: no playable direct streams verified for %s", imdbID)
	}

	result := &model.StreamResult{
		Sources: sources,
		Subtitles: []model.Subtitle{
			{URL: "", Lang: "English (Auto)"},
		},
	}
	p.resCache.Store(cacheKey, result)
	return result, nil
}
