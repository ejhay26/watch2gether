package video

import (
	"context"
	"fmt"
	"io"
	"math"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
)

var streamProbeClient = &http.Client{
	Timeout: 6 * time.Second,
}

func fetchProbeBody(ctx context.Context, targetURL string, headers map[string]string, maxBytes int64) (string, string, int, error) {
	probeCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()

	req, err := http.NewRequestWithContext(probeCtx, "GET", targetURL, nil)
	if err != nil {
		return "", "", 0, err
	}
	for k, v := range headers {
		if k != "" && v != "" {
			req.Header.Set(k, v)
		}
	}
	if req.Header.Get("User-Agent") == "" {
		req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36")
	}

	resp, err := streamProbeClient.Do(req)
	if err != nil {
		return "", "", 0, err
	}
	defer resp.Body.Close()

	ct := strings.ToLower(resp.Header.Get("Content-Type"))
	if resp.StatusCode >= 400 {
		return "", ct, resp.StatusCode, fmt.Errorf("stream HTTP %d", resp.StatusCode)
	}
	if strings.Contains(ct, "text/html") {
		return "", ct, resp.StatusCode, fmt.Errorf("stream returned HTML page (%s)", ct)
	}

	b, _ := io.ReadAll(io.LimitReader(resp.Body, maxBytes))
	return string(b), ct, resp.StatusCode, nil
}

// verifyPlayableStream confirms a resolved media URL responds cleanly without
// returning an HTML error page, HTTP >= 400 error, or empty M3U8 playlist.
func verifyPlayableStream(ctx context.Context, streamURL string, headers map[string]string, isM3U8 bool) error {
	trimmed := strings.TrimSpace(streamURL)
	if trimmed == "" || (!strings.HasPrefix(trimmed, "http://") && !strings.HasPrefix(trimmed, "https://")) {
		return fmt.Errorf("invalid stream URL %q", streamURL)
	}

	probeCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()

	req, err := http.NewRequestWithContext(probeCtx, "GET", trimmed, nil)
	if err != nil {
		return err
	}
	for k, v := range headers {
		if k != "" && v != "" {
			req.Header.Set(k, v)
		}
	}
	if req.Header.Get("User-Agent") == "" {
		req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36")
	}
	if !isM3U8 {
		req.Header.Set("Range", "bytes=0-4095")
	}

	resp, err := streamProbeClient.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()

	if resp.StatusCode >= 400 {
		return fmt.Errorf("stream HTTP %d", resp.StatusCode)
	}

	ct := strings.ToLower(resp.Header.Get("Content-Type"))
	if strings.Contains(ct, "text/html") {
		return fmt.Errorf("stream returned HTML page (%s)", ct)
	}

	snippetBytes, _ := io.ReadAll(io.LimitReader(resp.Body, 4096))
	snippet := strings.TrimSpace(string(snippetBytes))

	if isM3U8 || strings.Contains(strings.ToLower(trimmed), ".m3u8") {
		if !strings.Contains(snippet, "#EXTM3U") {
			if strings.Contains(ct, "text/plain") || strings.HasPrefix(strings.ToLower(snippet), "<!doctype") || strings.HasPrefix(strings.ToLower(snippet), "<html") {
				return fmt.Errorf("playlist response missing #EXTM3U header")
			}
			return fmt.Errorf("invalid M3U8 playlist payload")
		}
	} else if strings.Contains(ct, "text/plain") {
		return fmt.Errorf("stream returned plain text instead of video")
	}

	return nil
}

func resolvePlaylistRef(baseRaw, ref string) string {
	ref = strings.TrimSpace(ref)
	if ref == "" {
		return ""
	}
	if strings.HasPrefix(ref, "http://") || strings.HasPrefix(ref, "https://") {
		return ref
	}
	baseU, err := url.Parse(baseRaw)
	if err != nil {
		return ""
	}
	refU, err := url.Parse(ref)
	if err != nil {
		return ""
	}
	return baseU.ResolveReference(refU).String()
}

func sumM3U8ExtInfDuration(body string) (int, bool) {
	lines := strings.Split(body, "\n")
	var total float64
	segments := 0
	hasEndlist := false
	isVOD := false
	for _, raw := range lines {
		line := strings.TrimSpace(raw)
		if line == "#EXT-X-ENDLIST" {
			hasEndlist = true
		} else if strings.HasPrefix(line, "#EXT-X-PLAYLIST-TYPE:VOD") {
			isVOD = true
		} else if strings.HasPrefix(line, "#EXTINF:") {
			valStr := strings.TrimPrefix(line, "#EXTINF:")
			if commaIdx := strings.Index(valStr, ","); commaIdx >= 0 {
				valStr = valStr[:commaIdx]
			}
			if sec, err := strconv.ParseFloat(strings.TrimSpace(valStr), 64); err == nil && sec > 0 {
				total += sec
				segments++
			}
		}
	}
	if segments == 0 {
		return 0, false
	}
	// Sliding-window playlists without ENDLIST/VOD and very few segments don't expose full runtime.
	if !hasEndlist && !isVOD && segments <= 12 {
		return 0, false
	}
	return int(math.Round(total)), hasEndlist || isVOD || segments > 12
}

// ProbeStreamDurationSeconds inspects an HLS .m3u8 playlist (following master variant once if needed)
// to estimate full VOD duration in seconds. Direct progressive MP4 returns (0, nil).
func ProbeStreamDurationSeconds(ctx context.Context, streamURL string, headers map[string]string, isM3U8 bool) (int, error) {
	trimmed := strings.TrimSpace(streamURL)
	if trimmed == "" || (!isM3U8 && !strings.Contains(strings.ToLower(trimmed), ".m3u8")) {
		return 0, nil
	}

	body, _, _, err := fetchProbeBody(ctx, trimmed, headers, 512*1024)
	if err != nil {
		return 0, err
	}
	if !strings.Contains(body, "#EXTM3U") {
		return 0, nil
	}

	if strings.Contains(body, "#EXTINF:") {
		if sec, ok := sumM3U8ExtInfDuration(body); ok {
			return sec, nil
		}
		return 0, nil
	}

	// Master playlist: follow first variant URL.
	if strings.Contains(body, "#EXT-X-STREAM-INF") {
		lines := strings.Split(body, "\n")
		expectURI := false
		for _, raw := range lines {
			line := strings.TrimSpace(raw)
			if strings.HasPrefix(line, "#EXT-X-STREAM-INF") {
				expectURI = true
				continue
			}
			if expectURI && line != "" && !strings.HasPrefix(line, "#") {
				variantURL := resolvePlaylistRef(trimmed, line)
				if variantURL != "" {
					vBody, _, _, vErr := fetchProbeBody(ctx, variantURL, headers, 512*1024)
					if vErr == nil && strings.Contains(vBody, "#EXTINF:") {
						if sec, ok := sumM3U8ExtInfDuration(vBody); ok {
							return sec, nil
						}
					}
				}
				break
			}
		}
	}

	return 0, nil
}

// DurationMatchesExpected checks whether actualSec reasonably agrees with expectedMin.
// Unknown durations (<= 0) always pass so incomplete metadata does not hide working streams.
func DurationMatchesExpected(actualSec int, expectedMin int, isMovie bool) bool {
	if actualSec <= 0 || expectedMin <= 0 {
		return true
	}
	expSec := expectedMin * 60
	ratio := float64(actualSec) / float64(expSec)
	if isMovie && expectedMin >= 65 {
		// Reject trailers/promos (< 20m) and wildly mismatched runtimes (tolerating CAM cuts +/- variance).
		if actualSec < 1200 {
			return false
		}
		return ratio >= 0.55 && ratio <= 1.65
	}
	if expectedMin >= 15 {
		return ratio >= 0.35 && ratio <= 2.20
	}
	return true
}

// DurationPenalty scores agreement between known candidate duration (sec) and TMDB runtime (min).
func DurationPenalty(actualSec int, expectedMin int, isMovie bool) int {
	if actualSec <= 0 || expectedMin <= 0 {
		return 0
	}
	if !DurationMatchesExpected(actualSec, expectedMin, isMovie) {
		return -400
	}
	expSec := expectedMin * 60
	diff := math.Abs(float64(actualSec-expSec)) / float64(expSec)
	if diff <= 0.12 {
		return 110
	}
	if diff <= 0.25 {
		return 40
	}
	return -40
}
