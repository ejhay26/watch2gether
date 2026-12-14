package video

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/ejhay26/watch2gether/backend/internal/model"
)

var (
	reHLSResolution = regexp.MustCompile(`RESOLUTION=(\d+)x(\d+)`)
	reHLSBandwidth  = regexp.MustCompile(`BANDWIDTH=(\d+)`)
	hlsExpandClient = &http.Client{Timeout: 1800 * time.Millisecond}
)

type parsedHLSVariant struct {
	source    model.Source
	height    int
	bandwidth int
}

// ParseHLSMasterVariants extracts selectable resolution variants from an HLS master playlist.
func ParseHLSMasterVariants(playlistBody string, masterURL string) []model.Source {
	if !strings.Contains(playlistBody, "#EXT-X-STREAM-INF") {
		return nil
	}
	// Preserve master playlists with separate demuxed audio renditions so audio tracks are not stripped.
	if strings.Contains(strings.ToUpper(playlistBody), "#EXT-X-MEDIA:TYPE=AUDIO") {
		return nil
	}

	baseURL, baseErr := url.Parse(strings.TrimSpace(masterURL))
	lines := strings.Split(strings.ReplaceAll(playlistBody, "\r\n", "\n"), "\n")

	byHeight := make(map[int]parsedHLSVariant)
	var unmeasured []parsedHLSVariant

	for i := 0; i < len(lines); i++ {
		line := strings.TrimSpace(lines[i])
		if !strings.HasPrefix(line, "#EXT-X-STREAM-INF:") {
			continue
		}

		// Find next non-empty, non-comment URI line
		var uriLine string
		for j := i + 1; j < len(lines); j++ {
			cand := strings.TrimSpace(lines[j])
			if cand == "" {
				continue
			}
			if strings.HasPrefix(cand, "#") {
				break
			}
			uriLine = cand
			i = j
			break
		}
		if uriLine == "" {
			continue
		}

		resolvedURL := uriLine
		if baseErr == nil {
			if ref, err := url.Parse(uriLine); err == nil {
				resolvedURL = baseURL.ResolveReference(ref).String()
			}
		}

		height := 0
		if m := reHLSResolution.FindStringSubmatch(line); len(m) == 3 {
			height, _ = strconv.Atoi(m[2])
		}
		bw := 0
		if m := reHLSBandwidth.FindStringSubmatch(line); len(m) == 2 {
			bw, _ = strconv.Atoi(m[1])
		}

		qualityLabel := formatQualityLabel(height, bw)
		variant := parsedHLSVariant{
			source: model.Source{
				URL:     resolvedURL,
				Quality: qualityLabel,
				IsM3U8:  true,
			},
			height:    height,
			bandwidth: bw,
		}

		if height > 0 {
			existing, ok := byHeight[height]
			if !ok || bw > existing.bandwidth {
				byHeight[height] = variant
			}
		} else {
			unmeasured = append(unmeasured, variant)
		}
	}

	list := make([]parsedHLSVariant, 0, len(byHeight)+len(unmeasured))
	for _, v := range byHeight {
		list = append(list, v)
	}
	list = append(list, unmeasured...)

	sort.SliceStable(list, func(i, j int) bool {
		if list[i].height != list[j].height {
			return list[i].height > list[j].height
		}
		return list[i].bandwidth > list[j].bandwidth
	})

	out := make([]model.Source, 0, len(list))
	seenURL := make(map[string]bool)
	for _, v := range list {
		if seenURL[v.source.URL] {
			continue
		}
		seenURL[v.source.URL] = true
		out = append(out, v.source)
	}
	return out
}

func formatQualityLabel(height int, bandwidth int) string {
	var tier string
	switch {
	case height >= 2000:
		tier = "2160p 4K"
	case height >= 1000:
		tier = "1080p HD"
	case height >= 700:
		tier = "720p HD"
	case height >= 460:
		tier = "480p SD"
	case height > 0:
		tier = fmt.Sprintf("%dp", height)
	default:
		tier = "Stream"
	}

	if bandwidth >= 1000000 {
		return fmt.Sprintf("%s • %.1f Mbps", tier, float64(bandwidth)/1000000.0)
	}
	if bandwidth >= 10000 {
		return fmt.Sprintf("%s • %d Kbps", tier, bandwidth/1000)
	}
	return tier
}

// ExpandHLSQualityVariants inspects master .m3u8 playlists on the resolved stream and
// exposes selectable adaptive/resolution variants (1080p/720p/480p/360p) while staying non-fatal.
func ExpandHLSQualityVariants(ctx context.Context, res *model.StreamResult) *model.StreamResult {
	if res == nil || len(res.Sources) == 0 {
		return res
	}

	probeCtx, cancel := context.WithTimeout(ctx, 1800*time.Millisecond)
	defer cancel()

	var expanded []model.Source
	seenURL := make(map[string]bool)
	appendUnique := func(src model.Source) {
		u := strings.TrimSpace(src.URL)
		if u == "" || seenURL[u] {
			return
		}
		seenURL[u] = true
		expanded = append(expanded, src)
	}

	didExpand := false
	for idx, src := range res.Sources {
		isM3U8 := src.IsM3U8 || strings.Contains(strings.ToLower(src.URL), ".m3u8")
		if idx == 0 && isM3U8 && strings.HasPrefix(strings.ToLower(src.URL), "http") {
			req, err := http.NewRequestWithContext(probeCtx, "GET", src.URL, nil)
			if err == nil {
				for k, v := range res.Headers {
					if k != "" && v != "" {
						req.Header.Set(k, v)
					}
				}
				if req.Header.Get("User-Agent") == "" {
					req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36")
				}
				resp, err := hlsExpandClient.Do(req)
				if err == nil {
					if resp.StatusCode == http.StatusOK {
						bodyBytes, readErr := io.ReadAll(io.LimitReader(resp.Body, 256*1024))
						if readErr == nil {
							variants := ParseHLSMasterVariants(string(bodyBytes), src.URL)
							if len(variants) >= 2 {
								didExpand = true
								autoLabel := "Auto (Adaptive)"
								if src.Quality != "" && !strings.Contains(strings.ToLower(src.Quality), "auto") {
									autoLabel = fmt.Sprintf("Auto (%s)", src.Quality)
								}
								appendUnique(model.Source{
									URL:     src.URL,
									Quality: autoLabel,
									IsM3U8:  true,
								})
								for _, v := range variants {
									appendUnique(v)
								}
								resp.Body.Close()
								continue
							}
						}
					}
					resp.Body.Close()
				}
			}
		}
		appendUnique(src)
	}

	if !didExpand {
		return res
	}

	return &model.StreamResult{
		Sources:   expanded,
		Subtitles: res.Subtitles,
		Headers:   res.Headers,
	}
}
