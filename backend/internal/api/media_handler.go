package api

import (
	"bytes"
	"compress/gzip"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/ejhay26/watch2gether/backend/internal/engine/catalog"
	"github.com/ejhay26/watch2gether/backend/internal/engine/subtitle"
	"github.com/ejhay26/watch2gether/backend/internal/engine/video"
	"github.com/ejhay26/watch2gether/backend/internal/model"
	"github.com/ejhay26/watch2gether/backend/internal/scraper"
	"github.com/gofiber/fiber/v2"
)

type MediaHandler struct {
	scraper scraper.Scraper
}

func NewMediaHandler(s scraper.Scraper) *MediaHandler {
	return &MediaHandler{scraper: s}
}

func (h *MediaHandler) RegisterRoutes(router fiber.Router) {
	api := router.Group("/api/v1")

	api.Get("/health", h.Health)
	api.Get("/trending", h.GetTrending)
	api.Get("/discover", h.GetDiscover)
	api.Get("/recommendations", h.GetRecommendations)
	api.Get("/search", h.Search)
	api.Get("/details", h.GetDetails)
	api.Get("/episodes", h.GetEpisodes)
	api.Get("/skip-times", h.GetSkipTimes)
	api.Get("/servers", h.GetServers)
	api.Get("/sources", h.GetSources)
	api.Get("/sources/tracked", h.GetTrackedSources)
	api.Get("/sources/config", h.GetSourceConfig)
	api.Post("/sources/update", h.UpdateSourceConfig)
	api.Get("/subtitles/vtt", h.GetVTTSubtitles)
	api.Get("/subtitles/proxy", h.ProxySubtitles)
	api.Get("/subtitles/search", h.SearchSubtitles)
}

func (h *MediaHandler) Health(c *fiber.Ctx) error {
	return c.JSON(fiber.Map{
		"status":  "ok",
		"service": "watch2gether-backend",
		"version": "1.0.6",
	})
}

func parseIncludeIntimate(c *fiber.Ctx) bool {
	v := strings.TrimSpace(c.Query("include_intimate"))
	return v == "1" || strings.EqualFold(v, "true")
}

func (h *MediaHandler) GetTrending(c *fiber.Ctx) error {
	includeIntimate := parseIncludeIntimate(c)
	var items []scraper.MediaItem
	var err error
	if mgr, ok := h.scraper.(*scraper.Manager); ok {
		items, err = mgr.GetTrendingWithOptions(includeIntimate)
	} else {
		items, err = h.scraper.GetTrending()
	}
	if err != nil {
		return c.Status(fiber.StatusInternalServerError).JSON(fiber.Map{
			"error": err.Error(),
		})
	}
	return c.JSON(fiber.Map{
		"items": items,
	})
}

func (h *MediaHandler) GetRecommendations(c *fiber.Ctx) error {
	mediaID := c.Query("id")
	includeIntimate := parseIncludeIntimate(c)
	if mediaID == "" {
		return h.GetTrending(c)
	}

	if mgr, ok := h.scraper.(*scraper.Manager); ok {
		items, err := mgr.GetRecommendationsWithOptions(mediaID, includeIntimate)
		if err == nil && len(items) > 0 {
			return c.JSON(fiber.Map{
				"items": items,
			})
		}
	}

	return h.GetTrending(c)
}

func (h *MediaHandler) GetDiscover(c *fiber.Ctx) error {
	category := c.Query("category", "popular_movies")
	page, err := strconv.Atoi(c.Query("page", "1"))
	if err != nil || page < 1 {
		page = 1
	}
	mediaType := strings.TrimSpace(c.Query("type"))
	genre := strings.TrimSpace(c.Query("genre"))
	year := strings.TrimSpace(c.Query("year"))
	sortBy := strings.TrimSpace(c.Query("sort"))
	includeIntimate := parseIncludeIntimate(c)

	if mgr, ok := h.scraper.(*scraper.Manager); ok {
		var items []scraper.MediaItem
		if strings.EqualFold(category, "filtered") || mediaType != "" || genre != "" || year != "" || sortBy != "" {
			items, err = mgr.DiscoverFiltered(mediaType, genre, year, sortBy, page, includeIntimate)
		} else {
			items, err = mgr.GetDiscoverCategoryWithOptions(category, page, includeIntimate)
		}
		if err != nil {
			return c.Status(fiber.StatusBadGateway).JSON(fiber.Map{
				"error":    err.Error(),
				"category": category,
				"page":     page,
			})
		}
		return c.JSON(fiber.Map{
			"category": category,
			"page":     page,
			"items":    items,
		})
	}

	items, err := h.scraper.GetTrending()
	if err != nil {
		return c.Status(fiber.StatusInternalServerError).JSON(fiber.Map{
			"error": err.Error(),
		})
	}
	return c.JSON(fiber.Map{
		"category": category,
		"page":     page,
		"items":    items,
	})
}

func (h *MediaHandler) Search(c *fiber.Ctx) error {
	query := c.Query("q")
	if query == "" {
		return c.Status(fiber.StatusBadRequest).JSON(fiber.Map{
			"error": "Query parameter 'q' is required",
		})
	}
	mediaType := strings.TrimSpace(c.Query("type"))
	genre := strings.TrimSpace(c.Query("genre"))
	year := strings.TrimSpace(c.Query("year"))
	sortBy := strings.TrimSpace(c.Query("sort"))
	includeIntimate := parseIncludeIntimate(c)

	var items []scraper.MediaItem
	var err error
	runSearch := func(q string) ([]scraper.MediaItem, error) {
		if mgr, ok := h.scraper.(*scraper.Manager); ok {
			if mediaType != "" || genre != "" || year != "" || sortBy != "" {
				return mgr.SearchFiltered(q, mediaType, genre, year, sortBy, includeIntimate)
			}
			return mgr.SearchWithOptions(q, includeIntimate)
		}
		return h.scraper.Search(q)
	}

	items, err = runSearch(query)
	if err != nil {
		return c.Status(fiber.StatusInternalServerError).JSON(fiber.Map{
			"error": err.Error(),
		})
	}
	if len(items) == 0 {
		for _, fb := range scraper.FuzzyFallbackQueries(query) {
			if fbItems, fbErr := runSearch(fb); fbErr == nil && len(fbItems) > 0 {
				items = fbItems
				break
			}
		}
	}
	didYouMean := scraper.SuggestSearchCorrection(query, items)
	return c.JSON(fiber.Map{
		"query":        query,
		"did_you_mean": didYouMean,
		"items":        items,
	})
}

func (h *MediaHandler) GetDetails(c *fiber.Ctx) error {
	id := c.Query("id")
	if id == "" {
		return c.Status(fiber.StatusBadRequest).JSON(fiber.Map{
			"error": "Query parameter 'id' is required",
		})
	}

	details, err := h.scraper.GetDetails(id)
	if err != nil {
		return c.Status(fiber.StatusInternalServerError).JSON(fiber.Map{
			"error": err.Error(),
		})
	}
	return c.JSON(details)
}

func (h *MediaHandler) GetEpisodes(c *fiber.Ctx) error {
	id := c.Query("id")
	if id == "" {
		return c.Status(fiber.StatusBadRequest).JSON(fiber.Map{
			"error": "Query parameter 'id' is required",
		})
	}

	seasonStr := c.Query("season", "1")
	season, _ := strconv.Atoi(seasonStr)
	if season < 1 {
		season = 1
	}

	episodes, err := h.scraper.GetEpisodes(id, season)
	if err != nil {
		return c.Status(fiber.StatusInternalServerError).JSON(fiber.Map{
			"error": err.Error(),
		})
	}
	return c.JSON(fiber.Map{
		"episodes": episodes,
	})
}

func (h *MediaHandler) GetSkipTimes(c *fiber.Ctx) error {
	id := strings.TrimSpace(c.Query("id"))
	title := strings.TrimSpace(c.Query("title"))
	season, _ := strconv.Atoi(c.Query("season", "1"))
	if season < 1 {
		season = 1
	}
	episode, _ := strconv.Atoi(c.Query("episode", "1"))
	if episode < 1 {
		episode = 1
	}
	durSec, _ := strconv.ParseFloat(c.Query("duration", "0"), 64)
	isAnime := strings.EqualFold(c.Query("anime"), "1") || strings.EqualFold(c.Query("anime"), "true")

	segments := []catalog.SkipSegment{}
	if mgr, ok := h.scraper.(*scraper.Manager); ok && mgr.GetCatalogEngine() != nil {
		segments = mgr.GetCatalogEngine().GetSkipTimes(c.Context(), id, title, season, episode, durSec, isAnime)
	}
	return c.JSON(fiber.Map{
		"segments": segments,
	})
}

func (h *MediaHandler) GetServers(c *fiber.Ctx) error {
	episodeId := c.Query("episodeId")
	if episodeId == "" {
		return c.Status(fiber.StatusBadRequest).JSON(fiber.Map{
			"error": "Query parameter 'episodeId' is required",
		})
	}
	title := c.Query("title")

	var servers []scraper.Server
	var err error
	if mgr, ok := h.scraper.(*scraper.Manager); ok {
		servers, err = mgr.GetServersWithTitle(episodeId, title)
	} else {
		servers, err = h.scraper.GetServers(episodeId)
	}
	if err != nil {
		return c.Status(fiber.StatusInternalServerError).JSON(fiber.Map{
			"error": err.Error(),
		})
	}
	return c.JSON(fiber.Map{
		"servers": servers,
	})
}

func (h *MediaHandler) GetSources(c *fiber.Ctx) error {
	serverId := c.Query("serverId")
	if serverId == "" {
		return c.Status(fiber.StatusBadRequest).JSON(fiber.Map{
			"error": "Query parameter 'serverId' is required",
		})
	}
	title := c.Query("title")

	var stream *scraper.StreamResult
	var err error
	if mgr, ok := h.scraper.(*scraper.Manager); ok {
		stream, err = mgr.GetStreamWithTitle(serverId, title)
	} else {
		stream, err = h.scraper.GetStream(serverId)
	}
	if err != nil {
		return c.Status(fiber.StatusInternalServerError).JSON(fiber.Map{
			"error": err.Error(),
		})
	}
	stream = video.ExpandHLSQualityVariants(c.Context(), stream)
	return c.JSON(stream)
}

func (h *MediaHandler) GetVTTSubtitles(c *fiber.Ctx) error {
	lang := c.Query("lang", "en")
	title := c.Query("title", "Feature Presentation")

	c.Set("Content-Type", "text/vtt; charset=utf-8")
	c.Set("Access-Control-Allow-Origin", "*")

	vtt := fmt.Sprintf(`WEBVTT - %s [%s]

1
00:00:01.000 --> 00:00:06.000
[%s - Audio Stream Active]

2
00:00:06.500 --> 00:00:12.000
Subtitles synchronized with multi-source video playback.
`, title, strings.ToUpper(lang), title)

	return c.SendString(vtt)
}

func (h *MediaHandler) ProxySubtitles(c *fiber.Ctx) error {
	rawURL := c.Query("url")
	if rawURL == "" {
		return c.Status(fiber.StatusBadRequest).JSON(fiber.Map{
			"error": "Missing 'url' query parameter",
		})
	}

	client := &http.Client{Timeout: 15 * time.Second}
	req, err := http.NewRequest("GET", rawURL, nil)
	if err != nil {
		return c.Status(fiber.StatusBadRequest).JSON(fiber.Map{"error": err.Error()})
	}
	req.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36")
	req.Header.Set("Accept", "*/*")
	if strings.Contains(strings.ToLower(rawURL), "hakunaymatata.com") {
		ref := strings.TrimRight(model.GetProviderURL("moviebox_referer", "https://123movienow.cc"), "/") + "/"
		req.Header.Set("Referer", ref)
	}

	resp, err := client.Do(req)
	if err != nil {
		return c.Status(fiber.StatusBadGateway).JSON(fiber.Map{"error": err.Error()})
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return c.Status(fiber.StatusBadGateway).JSON(fiber.Map{
			"error": fmt.Sprintf("Upstream server returned %d", resp.StatusCode),
		})
	}

	bodyBytes, err := io.ReadAll(resp.Body)
	if err != nil {
		return c.Status(fiber.StatusInternalServerError).JSON(fiber.Map{"error": err.Error()})
	}

	// Decompress gzip if upstream returns compressed payload (e.g. OpenSubtitles .gz or raw gzip stream)
	if bytes.HasPrefix(bodyBytes, []byte{0x1f, 0x8b}) || strings.HasSuffix(strings.ToLower(rawURL), ".gz") {
		if gzReader, err := gzip.NewReader(bytes.NewReader(bodyBytes)); err == nil {
			if decompressed, err := io.ReadAll(gzReader); err == nil {
				bodyBytes = decompressed
			}
			gzReader.Close()
		}
	}

	content, convErr := subtitle.ConvertSubtitleToVTT(string(bodyBytes))
	if convErr != nil {
		return c.Status(fiber.StatusBadGateway).JSON(fiber.Map{
			"error": convErr.Error(),
		})
	}
	c.Set("Content-Type", "text/vtt; charset=utf-8")
	c.Set("Access-Control-Allow-Origin", "*")
	return c.SendString(content)
}

func (h *MediaHandler) SearchSubtitles(c *fiber.Ctx) error {
	query := c.Query("q")
	imdb := c.Query("imdb")
	lang := c.Query("lang")

	mgr, ok := h.scraper.(*scraper.Manager)
	if !ok || mgr.GetSubtitleEngine() == nil {
		return c.JSON(fiber.Map{
			"subtitles": []interface{}{},
		})
	}

	subs, err := mgr.GetSubtitleEngine().SearchSubtitles(c.Context(), query, imdb, lang)
	if err != nil {
		return c.Status(fiber.StatusInternalServerError).JSON(fiber.Map{"error": err.Error()})
	}
	return c.JSON(fiber.Map{
		"subtitles": subs,
	})
}

func (h *MediaHandler) GetTrackedSources(c *fiber.Ctx) error {
	mgr, ok := h.scraper.(*scraper.Manager)
	if !ok {
		return c.JSON(fiber.Map{
			"total":   0,
			"sources": []interface{}{},
		})
	}
	tracked := mgr.GetVideoEngine().GetTrackedRegistry().GetAllTracked()
	return c.JSON(fiber.Map{
		"total":   len(tracked),
		"sources": tracked,
	})
}

func (h *MediaHandler) GetSourceConfig(c *fiber.Ctx) error {
	return c.JSON(model.GetSourceConfig())
}

func (h *MediaHandler) UpdateSourceConfig(c *fiber.Ctx) error {
	var req struct {
		ConfigURL string            `json:"config_url"`
		Providers map[string]string `json:"providers"`
	}
	_ = c.BodyParser(&req)

	// If direct providers map was posted, apply it immediately
	if len(req.Providers) > 0 {
		cleaned := make(map[string]string, len(req.Providers))
		for k, v := range req.Providers {
			if strings.TrimSpace(v) != "" {
				cleaned[k] = strings.TrimRight(strings.TrimSpace(v), "/")
			}
		}
		cfg, changed, changes := model.UpdateSourceConfigWithDiff("", "Custom provider URLs applied live without restart.", cleaned)
		if !changed {
			return c.JSON(fiber.Map{
				"status":  "up_to_date",
				"changed": false,
				"changes": []string{},
				"message": fmt.Sprintf("Sources are already up to date (v%s) — no new changes found.", cfg.Version),
				"config":  cfg,
			})
		}
		return c.JSON(fiber.Map{
			"status":  "updated",
			"changed": true,
			"changes": changes,
			"message": fmt.Sprintf("Applied %d custom source change(s): %s", len(changes), strings.Join(changes, "; ")),
			"config":  cfg,
		})
	}

	targetURL := strings.TrimSpace(req.ConfigURL)
	if targetURL == "" {
		targetURL = "https://raw.githubusercontent.com/ejhay26/watch2gether/main/sources.json"
	}

	client := &http.Client{Timeout: 10 * time.Second}
	resp, err := client.Get(targetURL)
	if err != nil {
		return c.Status(fiber.StatusBadGateway).JSON(fiber.Map{
			"error": fmt.Sprintf("Failed to fetch remote sources: %v", err),
		})
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return c.Status(fiber.StatusBadGateway).JSON(fiber.Map{
			"error": fmt.Sprintf("Remote source config returned HTTP %d", resp.StatusCode),
		})
	}

	var fetched model.RemoteSourceConfig
	bodyBytes, err := io.ReadAll(resp.Body)
	if err != nil {
		return c.Status(fiber.StatusInternalServerError).JSON(fiber.Map{"error": err.Error()})
	}

	if err := json.Unmarshal(bodyBytes, &fetched); err != nil {
		return c.Status(fiber.StatusBadRequest).JSON(fiber.Map{
			"error": fmt.Sprintf("Invalid sources.json format: %v", err),
		})
	}

	cleaned := make(map[string]string, len(fetched.Providers))
	for k, v := range fetched.Providers {
		cleaned[k] = strings.TrimRight(strings.TrimSpace(v), "/")
	}
	cfg, changed, changes := model.UpdateSourceConfigWithDiff(fetched.Version, fetched.Notes, cleaned)
	if !changed {
		return c.JSON(fiber.Map{
			"status":  "up_to_date",
			"changed": false,
			"changes": []string{},
			"message": fmt.Sprintf("Sources are already up to date (v%s) — no new changes found.", cfg.Version),
			"config":  cfg,
		})
	}

	return c.JSON(fiber.Map{
		"status":  "updated",
		"changed": true,
		"changes": changes,
		"message": fmt.Sprintf("Updated sources to v%s (%d change(s)): %s", cfg.Version, len(changes), strings.Join(changes, "; ")),
		"config":  cfg,
	})
}
