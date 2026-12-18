package video

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/ejhay26/watch2gether/backend/internal/model"
)

const vixSrcUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36"

var (
	reVixMasterURL = regexp.MustCompile(`(?s)window\.masterPlaylist\s*=.*?url\s*:\s*['"]([^'"]+)['"]`)
	reVixPlaylist  = regexp.MustCompile(`(https?://[^\s'"]+/playlist/[^\s'"]+)`)
	reVixToken     = regexp.MustCompile(`['"]token['"]\s*:\s*['"]([^'"]*)['"]`)
	reVixExpires   = regexp.MustCompile(`['"]expires['"]\s*:\s*['"]([^'"]*)['"]`)
	reVixASN       = regexp.MustCompile(`['"]asn['"]\s*:\s*['"]([^'"]*)['"]`)
	reVixFHD       = regexp.MustCompile(`window\.canPlayFHD\s*=\s*(true|false)`)
)

// VixSrcProvider resolves multi-audio HLS streams and embedded tracks via VixSrc using TMDB IDs.
type VixSrcProvider struct {
	apiKeys []string
	client  *http.Client
}

func NewVixSrcProvider(apiKeys []string) *VixSrcProvider {
	if len(apiKeys) == 0 {
		apiKeys = []string{
			"844dba0bfd8f3a4f3799f6130ef9e335",
			"e9e9d8da18ae29fc430845952232787c",
			"4113f36a3dce79e4deda2209210e3060",
		}
	}
	return &VixSrcProvider{
		apiKeys: apiKeys,
		client: &http.Client{
			Timeout: 10 * time.Second,
		},
	}
}

func (p *VixSrcProvider) baseDomain() string {
	return strings.TrimRight(model.GetProviderURL("vixsrc_domain", "https://vixsrc.to"), "/")
}

func (p *VixSrcProvider) ResolveStream(ctx context.Context, mediaID, title string, season, episode int) (*model.StreamResult, error) {
	tmdbID, mediaType, err := p.resolveTMDBTarget(ctx, mediaID, title, season, episode)
	if err != nil {
		return nil, err
	}

	if mediaType == "tv" {
		if season <= 0 {
			season = 1
		}
		if episode <= 0 {
			episode = 1
		}
	}

	domain := p.baseDomain()
	var apiEndpoint, pageFallback string
	if mediaType == "movie" {
		apiEndpoint = fmt.Sprintf("%s/api/movie/%s", domain, tmdbID)
		pageFallback = fmt.Sprintf("%s/movie/%s", domain, tmdbID)
	} else {
		apiEndpoint = fmt.Sprintf("%s/api/tv/%s/%d/%d", domain, tmdbID, season, episode)
		pageFallback = fmt.Sprintf("%s/tv/%s/%d/%d", domain, tmdbID, season, episode)
	}

	embedURL, err := p.fetchEmbedURL(ctx, apiEndpoint, domain)
	if err != nil || embedURL == "" {
		embedURL = pageFallback
	}

	playlistURL, canFHD, err := p.extractMasterPlaylist(ctx, embedURL, domain)
	if err != nil {
		return nil, err
	}

	headers := map[string]string{
		"Referer":    domain + "/",
		"Origin":     domain,
		"User-Agent": vixSrcUserAgent,
	}

	if err := verifyPlayableStream(ctx, playlistURL, headers, true); err != nil {
		if canFHD {
			if stripped := stripQueryParam(playlistURL, "h"); stripped != "" && stripped != playlistURL {
				if retryErr := verifyPlayableStream(ctx, stripped, headers, true); retryErr == nil {
					playlistURL = stripped
					canFHD = false
					goto resolved
				}
			}
		}
		return nil, fmt.Errorf("vixsrc stream failed probe: %w", err)
	}

resolved:
	if mediaType == "movie" {
		if durSec, dErr := ProbeStreamDurationSeconds(ctx, playlistURL, headers, true); dErr == nil && durSec > 0 && durSec < 1200 {
			return nil, fmt.Errorf("vixsrc stream appears to be a short clip/teaser (%ds)", durSec)
		}
	}
	quality := "720p HD (Multi-Audio HLS)"
	if canFHD {
		quality = "1080p HD (Multi-Audio HLS)"
	}

	return &model.StreamResult{
		Sources: []model.Source{
			{
				URL:     playlistURL,
				Quality: quality,
				IsM3U8:  true,
			},
		},
		Headers:  headers,
		Provider: "VixSrc HD",
	}, nil
}

func (p *VixSrcProvider) resolveTMDBTarget(ctx context.Context, mediaID, title string, season, episode int) (string, string, error) {
	id := strings.TrimSpace(mediaID)
	if strings.HasPrefix(id, "tmdb-movie-") {
		parts := strings.Split(id, "-")
		if len(parts) >= 3 && parts[2] != "" {
			return parts[2], "movie", nil
		}
	} else if strings.HasPrefix(id, "tmdb-tv-") {
		parts := strings.Split(id, "-")
		if len(parts) >= 3 && parts[2] != "" {
			return parts[2], "tv", nil
		}
	}

	mediaType := "movie"
	if season > 0 && episode > 0 && !strings.HasPrefix(id, "movie-") {
		mediaType = "tv"
	}

	if id != "" {
		if _, err := strconv.Atoi(id); err == nil {
			return id, mediaType, nil
		}
	}

	clean := strings.TrimSpace(title)
	if clean == "" || len(p.apiKeys) == 0 {
		return "", "", fmt.Errorf("vixsrc: unable to determine TMDB ID for %q (%q)", mediaID, title)
	}

	variants := cleanTitleForSearchVariants(clean)
	if len(variants) == 0 {
		variants = []string{clean}
	}

	searchURL := fmt.Sprintf(
		"https://api.themoviedb.org/3/search/%s?query=%s&api_key=%s",
		mediaType,
		url.QueryEscape(variants[0]),
		p.apiKeys[0],
	)
	req, err := http.NewRequestWithContext(ctx, "GET", searchURL, nil)
	if err != nil {
		return "", "", err
	}
	resp, err := p.client.Do(req)
	if err != nil {
		return "", "", err
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return "", "", fmt.Errorf("vixsrc TMDB search HTTP %d", resp.StatusCode)
	}

	var sr tmdbSearchResponse
	if err := json.NewDecoder(resp.Body).Decode(&sr); err != nil || len(sr.Results) == 0 {
		return "", "", fmt.Errorf("vixsrc: no TMDB search match for %q", clean)
	}
	return fmt.Sprintf("%d", sr.Results[0].ID), mediaType, nil
}

func (p *VixSrcProvider) fetchEmbedURL(ctx context.Context, apiURL, domain string) (string, error) {
	req, err := http.NewRequestWithContext(ctx, "GET", apiURL, nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("User-Agent", vixSrcUserAgent)
	req.Header.Set("Referer", domain+"/")
	req.Header.Set("Accept", "application/json, text/plain, */*")

	resp, err := p.client.Do(req)
	if err != nil {
		return "", fmt.Errorf("vixsrc api fetch error: %w", err)
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("vixsrc api HTTP %d", resp.StatusCode)
	}

	var payload struct {
		Src string `json:"src"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&payload); err != nil {
		return "", fmt.Errorf("vixsrc api parse error: %w", err)
	}
	src := strings.TrimSpace(payload.Src)
	if src == "" {
		return "", fmt.Errorf("vixsrc api returned empty embed src")
	}
	if strings.HasPrefix(src, "/") {
		return domain + src, nil
	}
	return src, nil
}

func (p *VixSrcProvider) extractMasterPlaylist(ctx context.Context, embedURL, domain string) (string, bool, error) {
	req, err := http.NewRequestWithContext(ctx, "GET", embedURL, nil)
	if err != nil {
		return "", false, err
	}
	req.Header.Set("User-Agent", vixSrcUserAgent)
	req.Header.Set("Referer", domain+"/")

	resp, err := p.client.Do(req)
	if err != nil {
		return "", false, fmt.Errorf("vixsrc embed fetch error: %w", err)
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return "", false, fmt.Errorf("vixsrc embed HTTP %d", resp.StatusCode)
	}

	bodyBytes, err := io.ReadAll(io.LimitReader(resp.Body, 512*1024))
	if err != nil {
		return "", false, err
	}
	html := string(bodyBytes)

	var masterURL string
	if m := reVixMasterURL.FindStringSubmatch(html); len(m) > 1 {
		masterURL = strings.TrimSpace(m[1])
	} else if m := reVixPlaylist.FindStringSubmatch(html); len(m) > 1 {
		masterURL = strings.TrimSpace(m[1])
	}
	if masterURL == "" {
		return "", false, fmt.Errorf("vixsrc: master playlist URL not found in embed page")
	}

	parsed, err := url.Parse(masterURL)
	if err != nil {
		return "", false, fmt.Errorf("vixsrc invalid playlist url: %w", err)
	}
	q := parsed.Query()
	if m := reVixToken.FindStringSubmatch(html); len(m) > 1 && m[1] != "" {
		q.Set("token", m[1])
	}
	if m := reVixExpires.FindStringSubmatch(html); len(m) > 1 && m[1] != "" {
		q.Set("expires", m[1])
	}
	if m := reVixASN.FindStringSubmatch(html); len(m) > 1 && m[1] != "" {
		q.Set("asn", m[1])
	}

	canFHD := false
	if m := reVixFHD.FindStringSubmatch(html); len(m) > 1 {
		canFHD = strings.EqualFold(m[1], "true")
	}
	// Passing h=1 triggers HTTP 403 on titles where VixSrc disables FHD.
	if canFHD {
		q.Set("h", "1")
	}
	parsed.RawQuery = q.Encode()
	return parsed.String(), canFHD, nil
}

func stripQueryParam(rawURL, key string) string {
	u, err := url.Parse(rawURL)
	if err != nil {
		return rawURL
	}
	q := u.Query()
	q.Del(key)
	u.RawQuery = q.Encode()
	return u.String()
}
