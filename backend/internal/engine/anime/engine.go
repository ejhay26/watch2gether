package anime

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strings"
	"time"

	"github.com/ejhay26/watch2gether/backend/internal/model"
)

type AnimeEngine struct {
	client *http.Client
}

var (
	reAnyOriginPrefix = regexp.MustCompile(`^https?://[^/]+/?`)
	reCardPoster      = regexp.MustCompile(`<div class="film-poster">[\s\S]*?<img\s+(?:data-src|src)="([^"]*)"`)
	reCardLinkTitle   = regexp.MustCompile(`<h3 class="film-name">\s*<a href="([^"]*)"[^>]*title="([^"]*)"`)
	reCardFdInfor     = regexp.MustCompile(`<div class="fd-infor">([\s\S]*?)</div>`)
	reFdiItem         = regexp.MustCompile(`<span class="fdi-item[^"]*">([^<]+)</span>`)
	reDetailMovieType = regexp.MustCompile(`(?i)<span[^>]*class="item"[^>]*>\s*MOVIE\s*</span>`)
	reDurationToken   = regexp.MustCompile(`(?i)^\d+\s*m(?:\s*\d+\s*s)?$`)
)

func unescapeHiAnimeTitle(title string) string {
	t := strings.ReplaceAll(title, "&#039;", "'")
	t = strings.ReplaceAll(t, "&quot;", "\"")
	t = strings.ReplaceAll(t, "&amp;", "&")
	return t
}

func parseHiAnimeCards(html string, rating, ratingSource, year, overviewPrefix string, maxItems int) []model.MediaItem {
	chunks := strings.Split(html, `<div class="flw-item">`)
	if len(chunks) <= 1 {
		return nil
	}
	var items []model.MediaItem
	seen := make(map[string]bool)
	for _, chunk := range chunks[1:] {
		posterM := reCardPoster.FindStringSubmatch(chunk)
		nameM := reCardLinkTitle.FindStringSubmatch(chunk)
		if len(nameM) < 3 {
			continue
		}
		poster := ""
		if len(posterM) > 1 {
			poster = posterM[1]
		}
		slug := stripOriginAndLeadingSlash(nameM[1])
		if slug == "" || seen[slug] {
			continue
		}
		seen[slug] = true

		cleanTitle := unescapeHiAnimeTitle(nameM[2])
		mType := model.MediaTypeTV
		duration := ""
		if infoM := reCardFdInfor.FindStringSubmatch(chunk); len(infoM) > 1 {
			for _, fdi := range reFdiItem.FindAllStringSubmatch(infoM[1], -1) {
				tok := strings.TrimSpace(fdi[1])
				if strings.EqualFold(tok, "MOVIE") {
					mType = model.MediaTypeMovie
				} else if reDurationToken.MatchString(tok) {
					duration = tok
				}
			}
		}

		items = append(items, model.MediaItem{
			ID:           fmt.Sprintf("anime-%s", slug),
			Title:        cleanTitle,
			Type:         mType,
			Poster:       poster,
			Banner:       poster,
			Rating:       rating,
			RatingSource: ratingSource,
			Quality:      "1080p HD",
			Year:         year,
			Duration:     duration,
			Overview:     overviewPrefix + cleanTitle,
		})
		if maxItems > 0 && len(items) >= maxItems {
			break
		}
	}
	return items
}

func detectHiAnimeDetailMovie(html string) bool {
	return reDetailMovieType.MatchString(html)
}

func NewAnimeEngine() *AnimeEngine {
	return &AnimeEngine{
		client: &http.Client{
			Timeout: 10 * time.Second,
		},
	}
}

func (e *AnimeEngine) baseDomain() string {
	return strings.TrimRight(model.GetProviderURL("hianime_domain", "https://hianime.fm"), "/")
}

func stripOriginAndLeadingSlash(link string) string {
	cleaned := reAnyOriginPrefix.ReplaceAllString(strings.TrimSpace(link), "")
	return strings.TrimPrefix(cleaned, "/")
}

type hianimeAjaxResponse struct {
	Status bool   `json:"status"`
	HTML   string `json:"html"`
}

type zokoConfig struct {
	Src       string `json:"src"`
	Subtitles []struct {
		Src     string `json:"src"`
		Label   string `json:"label"`
		Lang    string `json:"lang"`
		Default bool   `json:"default"`
	} `json:"subtitles"`
}

// Search searches the configured HiAnime domain for anime, cartoons, and animated films/series.
func (e *AnimeEngine) Search(ctx context.Context, query string) ([]model.MediaItem, error) {
	items, err := e.searchSingle(ctx, query)
	if err == nil && len(items) > 0 {
		return items, nil
	}

	// Retry with simplified query variants (e.g. stripping "the movie" and colons)
	reMovieTag := regexp.MustCompile(`(?i)\bthe movie\b|\bmovie\b`)
	reSym := regexp.MustCompile(`[:'"!?,()\[\]]+`)
	simplified := strings.TrimSpace(strings.Join(strings.Fields(reSym.ReplaceAllString(reMovieTag.ReplaceAllString(query, " "), " ")), " "))
	if simplified != "" && !strings.EqualFold(simplified, strings.TrimSpace(query)) {
		if retryItems, rErr := e.searchSingle(ctx, simplified); rErr == nil && len(retryItems) > 0 {
			return retryItems, nil
		}
	}

	return items, err
}

func (e *AnimeEngine) searchSingle(ctx context.Context, query string) ([]model.MediaItem, error) {
	base := e.baseDomain()
	searchURL := fmt.Sprintf("%s/search?keyword=%s", base, url.QueryEscape(query))
	req, err := http.NewRequestWithContext(ctx, "GET", searchURL, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")

	resp, err := e.client.Do(req)
	if err != nil {
		return nil, fmt.Errorf("hianime search request failed: %w", err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("hianime search returned HTTP %d", resp.StatusCode)
	}

	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, err
	}
	html := string(body)
	return parseHiAnimeCards(html, "8.8", "HiAnime", "Anime", "", 0), nil
}

var animeTokenRe = regexp.MustCompile(`[a-z0-9]+`)

// PickBestMatch chooses the best matching anime item for a title query, rejecting blooper specials like NG-shuu.
func PickBestMatch(items []model.MediaItem, query string) *model.MediaItem {
	if len(items) == 0 {
		return nil
	}

	qTokensRaw := animeTokenRe.FindAllString(strings.ToLower(query), -1)
	qJoined := strings.Join(qTokensRaw, " ")
	var qTokens []string
	for _, t := range qTokensRaw {
		if t == "the" || t == "movie" {
			continue
		}
		qTokens = append(qTokens, t)
	}
	if len(qTokens) == 0 {
		qTokens = qTokensRaw
	}

	qSet := make(map[string]bool, len(qTokens))
	for _, t := range qTokens {
		qSet[t] = true
	}

	bestIdx := -1
	bestScore := -10000

	for i, it := range items {
		cTokens := animeTokenRe.FindAllString(strings.ToLower(it.Title), -1)
		cJoined := strings.Join(cTokens, " ")
		cSet := make(map[string]bool, len(cTokens))
		for _, t := range cTokens {
			cSet[t] = true
		}

		score := 0
		if cJoined == qJoined {
			score += 350
		}

		for _, penalty := range []string{"ng shuu", "blooper", "recap", "special", "trailer", "teaser", "preview"} {
			if strings.Contains(cJoined, penalty) && !strings.Contains(qJoined, penalty) {
				score -= 220
			}
		}

		matched := 0
		for _, qt := range qTokens {
			if cSet[qt] {
				matched++
				score += 60
			} else {
				score -= 35
			}
		}
		if matched == len(qTokens) {
			score += 120
		}

		cSigCount := 0
		for _, ct := range cTokens {
			if !qSet[ct] && ct != "the" && ct != "movie" {
				score -= 8
			}
			if ct != "the" && ct != "movie" {
				cSigCount++
			}
		}
		if cSigCount == 0 {
			cSigCount = len(cTokens)
		}
		// Reject loose partial substring matches on short 1-2 word titles like "Odyssey".
		if len(qTokens) <= 2 && (matched == 0 || cSigCount == 0 || float64(matched)/float64(cSigCount) < 0.6) {
			continue
		}

		if score > bestScore {
			bestScore = score
			bestIdx = i
		}
	}

	if bestIdx >= 0 && bestScore > 40 {
		matched := items[bestIdx]
		return &matched
	}
	return nil
}

// GetTrending fetches trending anime and cartoons from the configured HiAnime domain.
func (e *AnimeEngine) GetTrending(ctx context.Context) ([]model.MediaItem, error) {
	req, err := http.NewRequestWithContext(ctx, "GET", e.baseDomain()+"/home", nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")

	resp, err := e.client.Do(req)
	if err != nil || resp.StatusCode != http.StatusOK {
		if resp != nil {
			resp.Body.Close()
		}
		return nil, fmt.Errorf("hianime trending failed")
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, err
	}
	html := string(body)
	return parseHiAnimeCards(html, "9.0", "HiAnime Trending", "2026", "Trending: ", 20), nil
}

// GetDetails fetches detailed metadata for an anime ID
func (e *AnimeEngine) GetDetails(ctx context.Context, animeID string) (*model.MediaDetails, error) {
	slug := strings.TrimPrefix(animeID, "anime-")
	detailsURL := fmt.Sprintf("%s/%s", e.baseDomain(), slug)
	req, err := http.NewRequestWithContext(ctx, "GET", detailsURL, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")

	resp, err := e.client.Do(req)
	if err != nil || resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("failed to fetch anime details")
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, err
	}
	html := string(body)

	reTitle := regexp.MustCompile(`<h2[^>]*class="[^"]*film-name[^"]*"[^>]*data-jname="([^"]*)"`)
	titleMatch := reTitle.FindStringSubmatch(html)
	title := slug
	if len(titleMatch) > 1 && titleMatch[1] != "" {
		title = titleMatch[1]
	}

	rePoster := regexp.MustCompile(`class="film-poster-img"\s+alt="[^"]*"\s+src="([^"]*)"|src="([^"]*)"\s+class="film-poster-img"`)
	posterMatch := rePoster.FindStringSubmatch(html)
	poster := ""
	if len(posterMatch) > 1 {
		if posterMatch[1] != "" {
			poster = posterMatch[1]
		} else if len(posterMatch) > 2 {
			poster = posterMatch[2]
		}
	}

	reDesc := regexp.MustCompile(`<meta property="og:description"\s+content="([^"]*)"`)
	descMatch := reDesc.FindStringSubmatch(html)
	overview := ""
	if len(descMatch) > 1 {
		overview = descMatch[1]
	}

	cleanTitle := unescapeHiAnimeTitle(title)
	isMovie := detectHiAnimeDetailMovie(html)
	mediaType := model.MediaTypeTV
	seasons := []int{1}
	if isMovie {
		mediaType = model.MediaTypeMovie
		seasons = []int{}
	}

	details := &model.MediaDetails{
		MediaItem: model.MediaItem{
			ID:           animeID,
			Title:        cleanTitle,
			Type:         mediaType,
			Poster:       poster,
			Banner:       poster,
			Rating:       "9.0",
			RatingSource: "HiAnime",
			Quality:      "1080p HD",
			Year:         "2026",
			Overview:     overview,
		},
		Genres:        []string{"Anime", "Animation", "Action"},
		Seasons:       seasons,
		TotalEpisodes: 1,
	}

	return details, nil
}

// GetEpisodes extracts all episodes for an anime ID (e.g. "anime-naruto-1335")
func (e *AnimeEngine) GetEpisodes(ctx context.Context, animeID string) ([]model.Episode, error) {
	slug := strings.TrimPrefix(animeID, "anime-")
	parts := strings.Split(slug, "-")
	numID := parts[len(parts)-1]

	base := e.baseDomain()
	epURL := fmt.Sprintf("%s/api/theme/episode/list/%s", base, numID)
	req, err := http.NewRequestWithContext(ctx, "GET", epURL, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")
	req.Header.Set("X-Requested-With", "XMLHttpRequest")
	req.Header.Set("Referer", fmt.Sprintf("%s/%s", base, slug))

	resp, err := e.client.Do(req)
	if err != nil || resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("failed to fetch anime episodes")
	}
	defer resp.Body.Close()

	var ajaxRes hianimeAjaxResponse
	if err := json.NewDecoder(resp.Body).Decode(&ajaxRes); err != nil {
		return nil, err
	}

	reEp := regexp.MustCompile(`data-number="([^"]*)"\s+data-id="([0-9]+)"(?:\s+title="([^"]*)")?`)
	matches := reEp.FindAllStringSubmatch(ajaxRes.HTML, -1)

	var episodes []model.Episode
	for i, m := range matches {
		epNumStr := m[1]
		epID := m[2]
		epTitle := m[3]
		if epTitle == "" {
			epTitle = fmt.Sprintf("Episode %s", epNumStr)
		}

		epNum := i + 1
		episodes = append(episodes, model.Episode{
			ID:       fmt.Sprintf("anime-ep-%s-%s", slug, epID),
			Number:   epNum,
			Season:   1,
			Title:    epTitle,
			Overview: fmt.Sprintf("%s - Episode %s", epTitle, epNumStr),
		})
	}

	return episodes, nil
}

// GetServers resolves available Sub and Dub streaming servers for an episode ID
func (e *AnimeEngine) GetServers(ctx context.Context, episodeID string) ([]model.Server, error) {
	// If episodeID is an anime series ID (e.g. "anime-frieren-beyond-journeys-end-481"), resolve episode 1 first!
	if !strings.HasPrefix(episodeID, "anime-ep-") && strings.HasPrefix(episodeID, "anime-") {
		eps, err := e.GetEpisodes(ctx, episodeID)
		if err == nil && len(eps) > 0 {
			episodeID = eps[0].ID
		}
	}

	parts := strings.Split(episodeID, "-")
	rawEpID := parts[len(parts)-1]

	srvURL := fmt.Sprintf("%s/api/theme/episode/servers?episodeId=%s", e.baseDomain(), rawEpID)
	req, err := http.NewRequestWithContext(ctx, "GET", srvURL, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")
	req.Header.Set("X-Requested-With", "XMLHttpRequest")

	resp, err := e.client.Do(req)
	if err != nil || resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("failed to fetch anime servers")
	}
	defer resp.Body.Close()

	var ajaxRes hianimeAjaxResponse
	if err := json.NewDecoder(resp.Body).Decode(&ajaxRes); err != nil {
		return nil, err
	}

	reSrv := regexp.MustCompile(`data-type="([^"]*)"[\s\S]*?data-server-name="([^"]*)"[\s\S]*?data-hash="([^"]*)"`)
	matches := reSrv.FindAllStringSubmatch(ajaxRes.HTML, -1)

	var subServers []model.Server
	var dubServers []model.Server
	var otherServers []model.Server

	for _, m := range matches {
		dtype := strings.ToUpper(m[1])
		sname := m[2]
		dhash := m[3]

		displayName := fmt.Sprintf("[%s] %s (1080p HD)", dtype, sname)
		if strings.EqualFold(sname, "ZokoAnime") {
			if dtype == "DUB" {
				displayName = "[DUB] English Dub (1080p HD)"
			} else {
				displayName = "[SUB] Japanese Audio (Multi-Sub 1080p)"
			}
		}

		srv := model.Server{
			ID:   fmt.Sprintf("anime-srv-%s-%s-%s", rawEpID, strings.ToLower(m[1]), dhash),
			Name: displayName,
		}

		if strings.EqualFold(sname, "ZokoAnime") {
			if dtype == "DUB" {
				dubServers = append(dubServers, srv)
			} else {
				subServers = append(subServers, srv)
			}
		} else {
			otherServers = append(otherServers, srv)
		}
	}

	var ordered []model.Server
	ordered = append(ordered, subServers...)
	ordered = append(ordered, dubServers...)
	ordered = append(ordered, otherServers...)
	return ordered, nil
}

// GetStream decodes the ZokoAnime / HiAnime player and extracts direct master .m3u8 and subtitles
func (e *AnimeEngine) GetStream(ctx context.Context, serverID string) (*model.StreamResult, error) {
	parts := strings.Split(serverID, "-")
	if len(parts) < 5 {
		return nil, fmt.Errorf("invalid anime server ID")
	}
	rawEpID := parts[2]
	dtype := strings.ToUpper(parts[3]) // "SUB" or "DUB"
	dhash := strings.Join(parts[4:], "-")

	embedBytes, err := base64.StdEncoding.DecodeString(dhash)
	if err != nil {
		return nil, fmt.Errorf("failed to decode embed hash: %w", err)
	}
	embedURL := string(embedBytes)

	// If the embed is not zokoanime, try to find the zokoanime server for this episode matching dtype
	if !strings.Contains(embedURL, "zokoanime.video") {
		servers, err := e.GetServers(ctx, fmt.Sprintf("anime-ep-tmp-%s", rawEpID))
		if err == nil {
			for _, s := range servers {
				if strings.Contains(s.Name, "ZokoAnime") || strings.Contains(s.Name, "English Dub") || strings.Contains(s.Name, "Japanese Audio") {
					if strings.Contains(strings.ToUpper(s.Name), dtype) || strings.Contains(s.ID, strings.ToLower(dtype)) {
						partsZoko := strings.Split(s.ID, "-")
						if len(partsZoko) >= 5 {
							zokoHash := strings.Join(partsZoko[4:], "-")
							if b, err := base64.StdEncoding.DecodeString(zokoHash); err == nil {
								embedURL = string(b)
								break
							}
						}
					}
				}
			}
		}
	}

	// Guarantee correct DUB vs SUB endpoint for zokoanime
	if strings.Contains(embedURL, "zokoanime.video") {
		if dtype == "DUB" && strings.HasSuffix(embedURL, "/sub") {
			embedURL = strings.TrimSuffix(embedURL, "/sub") + "/dub"
		} else if dtype == "SUB" && strings.HasSuffix(embedURL, "/dub") {
			embedURL = strings.TrimSuffix(embedURL, "/dub") + "/sub"
		}
	}

	reqEmbed, err := http.NewRequestWithContext(ctx, "GET", embedURL, nil)
	if err != nil {
		return nil, err
	}
	reqEmbed.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36")
	reqEmbed.Header.Set("Referer", e.baseDomain()+"/")

	respEmbed, err := e.client.Do(reqEmbed)
	if err != nil || respEmbed.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("failed to fetch anime embed")
	}
	defer respEmbed.Body.Close()

	bodyEmbed, err := io.ReadAll(respEmbed.Body)
	if err != nil {
		return nil, err
	}
	embedHTML := string(bodyEmbed)

	reBlob := regexp.MustCompile(`window\.__P\s*=\s*"([^"]*)"`)
	blobMatches := reBlob.FindStringSubmatch(embedHTML)
	if len(blobMatches) < 2 {
		return nil, fmt.Errorf("encrypted stream blob not found in embed")
	}

	rawBytes, err := base64.StdEncoding.DecodeString(blobMatches[1])
	if err != nil {
		return nil, fmt.Errorf("failed to decode stream blob: %w", err)
	}

	xorKey := []byte("otaku-embed-v1")
	decrypted := make([]byte, len(rawBytes))
	for i, b := range rawBytes {
		decrypted[i] = b ^ xorKey[i%len(xorKey)]
	}

	var cfg zokoConfig
	if err := json.Unmarshal(decrypted, &cfg); err != nil {
		return nil, fmt.Errorf("failed to parse decrypted player json: %w", err)
	}

	if cfg.Src == "" {
		return nil, fmt.Errorf("no stream URL in decrypted player config")
	}

	qualityLabel := "1080p Master HLS (HiAnime / Ani-Cli)"
	if dtype == "DUB" {
		qualityLabel = "1080p English Dub (Master HLS)"
	} else {
		qualityLabel = "1080p Japanese Sub (Master HLS)"
	}

	var sources []model.Source
	sources = append(sources, model.Source{
		URL:     cfg.Src,
		Quality: qualityLabel,
		IsM3U8:  true,
	})

	var subtitles []model.Subtitle
	for _, s := range cfg.Subtitles {
		label := s.Label
		if label == "" {
			label = s.Lang
		}
		subtitles = append(subtitles, model.Subtitle{
			URL:  s.Src,
			Lang: label,
		})
	}
	if len(subtitles) == 0 {
		subtitles = append(subtitles, model.Subtitle{URL: "", Lang: "English (Default)"})
	}

	headers := map[string]string{
		"User-Agent": "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36",
		"Referer":    "https://zokoanime.video/",
	}

	return &model.StreamResult{
		Sources:   sources,
		Subtitles: subtitles,
		Headers:   headers,
	}, nil
}
