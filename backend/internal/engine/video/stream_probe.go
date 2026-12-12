package video

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"
)

var streamProbeClient = &http.Client{
	Timeout: 5 * time.Second,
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
