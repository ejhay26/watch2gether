package video

import (
	"context"
	"fmt"
	"strings"

	"github.com/ejhay26/watch2gether/backend/internal/model"
)

type VideoEngine struct {
	archiveProvider    *ArchiveProvider
	featureProvider    *TMDBFeatureProvider
	castleProvider     *CastleProvider
	movieboxProvider   *MovieBoxProvider
	vixsrcProvider     *VixSrcProvider
	dahmerProvider     *DahmerProvider
	dailymotionProvider *DailymotionShortProvider
	trackedSources     *TrackedSourceRegistry
}

func NewVideoEngine(tmdbKeys []string) *VideoEngine {
	return &VideoEngine{
		archiveProvider:     NewArchiveProvider(),
		featureProvider:     NewTMDBFeatureProvider(tmdbKeys),
		castleProvider:      NewCastleProvider(),
		movieboxProvider:    NewMovieBoxProvider(tmdbKeys),
		vixsrcProvider:      NewVixSrcProvider(tmdbKeys),
		dahmerProvider:      NewDahmerProvider(tmdbKeys),
		dailymotionProvider: NewDailymotionShortProvider(),
		trackedSources:      NewTrackedSourceRegistry(),
	}
}

func (e *VideoEngine) GetDailymotionProvider() *DailymotionShortProvider {
	return e.dailymotionProvider
}

func (e *VideoEngine) GetArchiveProvider() *ArchiveProvider {
	return e.archiveProvider
}

func (e *VideoEngine) GetTrackedRegistry() *TrackedSourceRegistry {
	return e.trackedSources
}

// GetServers generates distinct, dynamically labeled real providers & dub options for this media item.
func (e *VideoEngine) GetServers(episodeID string, title string) ([]model.Server, error) {
	return e.GetServersForContent(episodeID, title, true)
}

// GetServersForContent builds server options and omits HiAnime for non-anime films and series.
func (e *VideoEngine) GetServersForContent(episodeID string, title string, includeAnime bool) ([]model.Server, error) {
	return e.GetServersForMeta(episodeID, title, includeAnime, false)
}

// GetServersForMeta builds server options prioritized by content type:
// dm- -> Dailymotion HD only; isAnime -> HiAnime first; isAsian -> MovieBox HD first; else Castle HD first.
func (e *VideoEngine) GetServersForMeta(episodeID string, title string, isAnime bool, isAsian bool) ([]model.Server, error) {
	if strings.HasPrefix(strings.TrimSpace(episodeID), "dm-") && e.dailymotionProvider != nil {
		return e.dailymotionProvider.GetServers(episodeID), nil
	}

	castleSrv := model.Server{
		ID:    fmt.Sprintf("%s-srv-castle", episodeID),
		Name:  "Castle HD",
		Flag:  "ALL",
		Audio: "Multi-Audio • Fast CDN",
		Badge: "Primary",
	}
	movieboxSrv := model.Server{
		ID:    fmt.Sprintf("%s-srv-moviebox", episodeID),
		Name:  "MovieBox HD",
		Flag:  "AS",
		Audio: "Asian & Global • 4K/1080p",
		Badge: "Asian",
	}
	vixsrcSrv := model.Server{
		ID:    fmt.Sprintf("%s-srv-vixsrc", episodeID),
		Name:  "VixSrc HD",
		Flag:  "HD",
		Audio: "Multi-Audio • Subtitles",
		Badge: "HLS",
	}
	flixhqSrv := model.Server{
		ID:    fmt.Sprintf("%s-srv-flixhq", episodeID),
		Name:  "FlixHQ",
		Flag:  "US",
		Audio: "HLS Mirror",
		Badge: "Mirror",
	}
	dahmerSrv := model.Server{
		ID:    fmt.Sprintf("%s-srv-dahmer", episodeID),
		Name:  "Direct 1080p",
		Flag:  "HD",
		Audio: "BluRay / WebDL Direct",
		Badge: "Direct",
	}
	hianimeSrv := model.Server{
		ID:    fmt.Sprintf("%s-srv-hianime", episodeID),
		Name:  "HiAnime",
		Flag:  "JP",
		Audio: "Anime Sub / Dub",
		Badge: "Anime",
	}

	var servers []model.Server
	if isAnime {
		hianimeSrv.Badge = "Primary"
		castleSrv.Badge = "Alt"
		servers = []model.Server{hianimeSrv, castleSrv, movieboxSrv, vixsrcSrv, flixhqSrv, dahmerSrv}
	} else if isAsian {
		movieboxSrv.Badge = "Primary"
		castleSrv.Badge = "Global"
		servers = []model.Server{movieboxSrv, castleSrv, vixsrcSrv, flixhqSrv, dahmerSrv}
	} else {
		servers = []model.Server{castleSrv, movieboxSrv, vixsrcSrv, flixhqSrv, dahmerSrv, hianimeSrv}
		if !isAnime {
			// Retain non-anime exclusion behavior
			servers = []model.Server{castleSrv, movieboxSrv, vixsrcSrv, flixhqSrv, dahmerSrv}
		}
	}
	servers = append(servers, []model.Server{
		{
			ID:    fmt.Sprintf("%s-srv-dub-en", episodeID),
			Name:  "English Dub",
			Flag:  "EN",
			Audio: "English audio",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dub-tl", episodeID),
			Name:  "Filipino / Tagalog",
			Flag:  "PH",
			Audio: "Tagalog / Filipino dub",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dub-ko", episodeID),
			Name:  "Korean",
			Flag:  "KR",
			Audio: "Korean audio",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dub-ja", episodeID),
			Name:  "Japanese",
			Flag:  "JP",
			Audio: "Japanese audio",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dub-th", episodeID),
			Name:  "Thai",
			Flag:  "TH",
			Audio: "Thai audio",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dub-zh", episodeID),
			Name:  "Chinese / Mandarin",
			Flag:  "CN",
			Audio: "Chinese audio",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dub-id", episodeID),
			Name:  "Indonesian",
			Flag:  "ID",
			Audio: "Indonesian dub",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dub-vi", episodeID),
			Name:  "Vietnamese",
			Flag:  "VN",
			Audio: "Vietnamese audio",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dub-ms", episodeID),
			Name:  "Malay",
			Flag:  "MY",
			Audio: "Malay audio",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dub-es", episodeID),
			Name:  "Spanish",
			Flag:  "ES",
			Audio: "Spanish audio",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dub-hi", episodeID),
			Name:  "Hindi",
			Flag:  "IN",
			Audio: "Hindi audio",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dub-fr", episodeID),
			Name:  "French",
			Flag:  "FR",
			Audio: "French audio",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dub-de", episodeID),
			Name:  "German",
			Flag:  "DE",
			Audio: "German audio",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dub-pt", episodeID),
			Name:  "Portuguese",
			Flag:  "PT",
			Audio: "Portuguese audio",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dub-it", episodeID),
			Name:  "Italian",
			Flag:  "IT",
			Audio: "Italian audio",
		},
	}...)
	return servers, nil
}

func resolveServerPreference(serverSuffix string) (order []string, preferredLang string) {
	s := strings.ToLower(strings.TrimSpace(serverSuffix))
	switch s {
	case "moviebox":
		return []string{"moviebox", "castle", "vixsrc", "dahmer", "flixhq"}, ""
	case "vixsrc":
		return []string{"vixsrc", "moviebox", "dahmer", "castle", "flixhq"}, ""
	case "flixhq", "cypher", "2":
		return []string{"flixhq", "moviebox", "vixsrc", "castle", "dahmer"}, ""
	case "dahmer", "breach", "3":
		return []string{"dahmer", "moviebox", "vixsrc", "castle", "flixhq"}, ""
	case "neon", "vyse":
		return []string{"castle", "moviebox", "vixsrc", "dahmer", "flixhq"}, ""
	case "dub-tl":
		return []string{"moviebox-dub", "castle", "moviebox", "vixsrc", "flixhq", "dahmer"}, "tl"
	case "dub-id":
		return []string{"moviebox-dub", "castle", "moviebox", "vixsrc", "flixhq", "dahmer"}, "id"
	case "dub-th":
		return []string{"moviebox-dub", "castle", "moviebox", "vixsrc", "flixhq", "dahmer"}, "th"
	case "dub-ko":
		return []string{"moviebox-dub", "castle", "moviebox", "vixsrc", "flixhq", "dahmer"}, "ko"
	case "dub-zh":
		return []string{"moviebox-dub", "castle", "moviebox", "vixsrc", "flixhq", "dahmer"}, "zh"
	case "dub-vi":
		return []string{"moviebox-dub", "castle", "moviebox", "vixsrc", "flixhq", "dahmer"}, "vi"
	case "dub-ms":
		return []string{"moviebox-dub", "castle", "moviebox", "vixsrc", "flixhq", "dahmer"}, "ms"
	case "dub-en":
		return []string{"castle", "moviebox-dub", "moviebox", "vixsrc", "flixhq", "dahmer"}, "en"
	case "dub-ja", "jett":
		return []string{"castle", "moviebox-dub", "moviebox", "vixsrc", "flixhq", "dahmer"}, "ja"
	case "dub-es", "omen":
		return []string{"castle", "moviebox-dub", "moviebox", "vixsrc", "flixhq", "dahmer"}, "es"
	case "dub-hi", "fade":
		return []string{"castle", "moviebox-dub", "moviebox", "vixsrc", "flixhq", "dahmer"}, "hi"
	case "dub-fr", "chamber":
		return []string{"castle", "moviebox-dub", "moviebox", "vixsrc", "flixhq", "dahmer"}, "fr"
	case "dub-de", "killjoy":
		return []string{"castle", "moviebox-dub", "moviebox", "vixsrc", "flixhq", "dahmer"}, "de"
	case "dub-pt", "raze":
		return []string{"castle", "moviebox-dub", "moviebox", "vixsrc", "flixhq", "dahmer"}, "pt"
	case "dub-it":
		return []string{"castle", "moviebox-dub", "moviebox", "vixsrc", "flixhq", "dahmer"}, "it"
	default:
		return []string{"castle", "moviebox", "vixsrc", "dahmer", "flixhq"}, ""
	}
}

// GetStream resolves real, verified stream sources and subtitles across Dailymotion, Castle, MovieBox, VixSrc, FlixHQ, DahmerMovies, and Archive.
func (e *VideoEngine) GetStream(ctx context.Context, serverID string, title string) (*model.StreamResult, error) {
	if strings.HasPrefix(strings.TrimSpace(serverID), "dm-") && e.dailymotionProvider != nil {
		return e.dailymotionProvider.GetStream(ctx, serverID)
	}

	season, episode := parseEpisodeFromServerID(serverID)

	mediaID := serverID
	serverSuffix := ""
	if idx := strings.Index(serverID, "-srv-"); idx != -1 {
		mediaID = serverID[:idx]
		serverSuffix = serverID[idx+len("-srv-"):]
	}
	if strings.Contains(mediaID, "-ep") {
		mediaID = strings.Split(mediaID, "-ep")[0]
	} else if strings.Contains(mediaID, "-s") {
		mediaID = strings.Split(mediaID, "-s")[0]
	}

	// 0. Check Tracked Pinned Sources (Guarantees zero regression on verified catalog titles)
	if pinned, found := e.trackedSources.GetPinned(title, mediaID); found {
		sources := pinned.Sources
		if (serverSuffix == "2" || serverSuffix == "cypher" || serverSuffix == "flixhq") && len(sources) > 1 {
			sources = []model.Source{sources[1], sources[0]}
		}
		res := &model.StreamResult{
			Sources:   sources,
			Subtitles: pinned.Subtitles,
			Headers:   pinned.Headers,
			Provider:  pinned.Provider,
		}
		e.trackedSources.RecordResolution(title, mediaID, pinned.Provider, res)
		return res, nil
	}

	// 1. Try pre-indexed curated public domain / classic films
	if film, found := e.archiveProvider.Match(mediaID, title); found {
		sources := film.Sources
		if (serverSuffix == "2" || serverSuffix == "flixhq" || serverSuffix == "cypher") && len(sources) > 1 {
			sources = []model.Source{sources[1], sources[0]}
		}
		res := &model.StreamResult{
			Sources:   sources,
			Subtitles: film.Subtitles,
			Provider:  "Classic Archive",
		}
		e.trackedSources.RecordResolution(title, mediaID, "ArchiveProvider (Pre-indexed)", res)
		return res, nil
	}

	// 2. Try modern multi-provider pipeline (Castle, MovieBox, VixSrc, FlixHQ, DahmerMovies) in selected server order
	var errs []string
	if title != "" {
		order, preferredLang := resolveServerPreference(serverSuffix)
		for _, provider := range order {
			switch provider {
			case "castle":
				res, err := e.castleProvider.SearchAndResolve(ctx, mediaID, title, season, episode, preferredLang)
				if err == nil && res != nil && len(res.Sources) > 0 {
					res.Provider = "Castle HD"
					e.trackedSources.RecordResolution(title, mediaID, "CastleProvider", res)
					return res, nil
				}
				if err != nil {
					errs = append(errs, fmt.Sprintf("Castle: %v", err))
				}

			case "moviebox-dub":
				res, err := e.movieboxProvider.SearchAndResolve(ctx, mediaID, title, season, episode, preferredLang, true)
				if err == nil && res != nil && len(res.Sources) > 0 {
					res.Provider = "MovieBox HD"
					e.trackedSources.RecordResolution(title, mediaID, "MovieBoxProvider (Dub)", res)
					return res, nil
				}
				if err != nil {
					errs = append(errs, fmt.Sprintf("MovieBox Dub: %v", err))
				}

			case "moviebox":
				res, err := e.movieboxProvider.SearchAndResolve(ctx, mediaID, title, season, episode, "", false)
				if err == nil && res != nil && len(res.Sources) > 0 {
					res.Provider = "MovieBox HD"
					e.trackedSources.RecordResolution(title, mediaID, "MovieBoxProvider", res)
					return res, nil
				}
				if err != nil {
					errs = append(errs, fmt.Sprintf("MovieBox: %v", err))
				}

			case "vixsrc":
				res, err := e.vixsrcProvider.ResolveStream(ctx, mediaID, title, season, episode)
				if err == nil && res != nil && len(res.Sources) > 0 {
					if res.Provider == "" {
						res.Provider = "VixSrc HD"
					}
					e.trackedSources.RecordResolution(title, mediaID, "VixSrcProvider", res)
					return res, nil
				}
				if err != nil {
					errs = append(errs, fmt.Sprintf("VixSrc: %v", err))
				}

			case "flixhq":
				res, err := e.featureProvider.ResolveFeatureStream(ctx, mediaID, title)
				if err == nil && res != nil && len(res.Sources) > 0 {
					sources := make([]model.Source, len(res.Sources))
					copy(sources, res.Sources)
					result := &model.StreamResult{
						Sources:   sources,
						Subtitles: res.Subtitles,
						Headers:   res.Headers,
						Provider:  "FlixHQ",
					}
					e.trackedSources.RecordResolution(title, mediaID, "FlixHQ Feature Scraper", result)
					return result, nil
				}
				if err != nil {
					errs = append(errs, fmt.Sprintf("FlixHQ: %v", err))
				}

			case "dahmer":
				res, err := e.dahmerProvider.ResolveDirectStream(ctx, mediaID, title, season, episode)
				if err == nil && res != nil && len(res.Sources) > 0 {
					res.Provider = "Direct 1080p"
					e.trackedSources.RecordResolution(title, mediaID, "DahmerProvider", res)
					return res, nil
				}
				if err != nil {
					errs = append(errs, fmt.Sprintf("DahmerMovies: %v", err))
				}
			}
		}
	}

	// 3. Fallback to dynamic archive for classic, vintage, and catalog films
	if title != "" {
		film, err := e.archiveProvider.SearchDynamicArchive(ctx, mediaID, title, "")
		if err == nil && film != nil && len(film.Sources) > 0 {
			sources := film.Sources
			if (serverSuffix == "2" || serverSuffix == "flixhq") && len(sources) > 1 {
				sources = []model.Source{sources[1], sources[0]}
			}
			result := &model.StreamResult{
				Sources:   sources,
				Subtitles: film.Subtitles,
				Provider:  "ArchiveOrg",
			}
			e.trackedSources.RecordResolution(title, mediaID, "ArchiveOrg Dynamic Fallback", result)
			return result, nil
		}
		if err != nil {
			errs = append(errs, fmt.Sprintf("ArchiveOrg: %v", err))
		}
	}

	if len(errs) > 0 {
		return nil, fmt.Errorf("no playable stream found for %q (%s)", title, strings.Join(errs, " | "))
	}
	return nil, fmt.Errorf("no verified video stream found for %q across any provider", title)
}
