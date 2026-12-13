package video

import (
	"context"
	"fmt"
	"strings"

	"github.com/ejhay26/watch2gether/backend/internal/model"
)

type VideoEngine struct {
	archiveProvider *ArchiveProvider
	featureProvider *TMDBFeatureProvider
	castleProvider  *CastleProvider
	dahmerProvider  *DahmerProvider
	trackedSources  *TrackedSourceRegistry
}

func NewVideoEngine(tmdbKeys []string) *VideoEngine {
	return &VideoEngine{
		archiveProvider: NewArchiveProvider(),
		featureProvider: NewTMDBFeatureProvider(tmdbKeys),
		castleProvider:  NewCastleProvider(),
		dahmerProvider:  NewDahmerProvider(tmdbKeys),
		trackedSources:  NewTrackedSourceRegistry(),
	}
}

func (e *VideoEngine) GetArchiveProvider() *ArchiveProvider {
	return e.archiveProvider
}

func (e *VideoEngine) GetTrackedRegistry() *TrackedSourceRegistry {
	return e.trackedSources
}

// GetServers generates distinct, dynamically labeled real providers & dub options for this media item.
func (e *VideoEngine) GetServers(episodeID string, title string) ([]model.Server, error) {
	return []model.Server{
		{
			ID:    fmt.Sprintf("%s-srv-castle", episodeID),
			Name:  "Castle HD",
			Flag:  "ALL",
			Audio: "Multi-Audio • Fast CDN",
			Badge: "Primary",
		},
		{
			ID:    fmt.Sprintf("%s-srv-flixhq", episodeID),
			Name:  "FlixHQ",
			Flag:  "US",
			Audio: "HLS Mirror",
			Badge: "Mirror",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dahmer", episodeID),
			Name:  "Direct 1080p",
			Flag:  "HD",
			Audio: "BluRay / WebDL Direct",
			Badge: "Direct",
		},
		{
			ID:    fmt.Sprintf("%s-srv-hianime", episodeID),
			Name:  "HiAnime",
			Flag:  "JP",
			Audio: "Anime Sub / Dub",
			Badge: "Anime",
		},
		{
			ID:    fmt.Sprintf("%s-srv-dub-ja", episodeID),
			Name:  "Japanese",
			Flag:  "JP",
			Audio: "Japanese audio",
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
	}, nil
}

func resolveServerPreference(serverSuffix string) (order []string, preferredLang string) {
	s := strings.ToLower(strings.TrimSpace(serverSuffix))
	switch s {
	case "flixhq", "cypher", "2":
		return []string{"flixhq", "castle", "dahmer"}, "en"
	case "dahmer", "breach", "3":
		return []string{"dahmer", "castle", "flixhq"}, "en"
	case "neon", "vyse":
		return []string{"castle", "dahmer", "flixhq"}, "en"
	case "dub-ja", "jett":
		return []string{"castle", "flixhq", "dahmer"}, "ja"
	case "dub-es", "omen":
		return []string{"castle", "flixhq", "dahmer"}, "es"
	case "dub-hi", "fade":
		return []string{"castle", "flixhq", "dahmer"}, "hi"
	case "dub-fr", "chamber":
		return []string{"castle", "flixhq", "dahmer"}, "fr"
	case "dub-de", "killjoy":
		return []string{"castle", "flixhq", "dahmer"}, "de"
	case "dub-pt", "raze":
		return []string{"castle", "flixhq", "dahmer"}, "pt"
	case "dub-it":
		return []string{"castle", "flixhq", "dahmer"}, "it"
	default:
		return []string{"castle", "flixhq", "dahmer"}, "en"
	}
}

// GetStream resolves real, verified stream sources and subtitles across Castle, FlixHQ, DahmerMovies, and Archive.
func (e *VideoEngine) GetStream(ctx context.Context, serverID string, title string) (*model.StreamResult, error) {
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
		}
		e.trackedSources.RecordResolution(title, mediaID, pinned.Provider, res)
		return res, nil
	}

	// 1. Try pre-indexed curated public domain / classic films
	if film, found := e.archiveProvider.Match(mediaID, title); found {
		sources := film.Sources
		if (serverSuffix == "2" || serverSuffix == "cypher" || serverSuffix == "flixhq") && len(sources) > 1 {
			sources = []model.Source{sources[1], sources[0]}
		}
		res := &model.StreamResult{
			Sources:   sources,
			Subtitles: film.Subtitles,
		}
		e.trackedSources.RecordResolution(title, mediaID, "ArchiveProvider (Pre-indexed)", res)
		return res, nil
	}

	// 2. Try modern multi-provider pipeline (Castle, FlixHQ, DahmerMovies) in selected server order
	var errs []string
	if title != "" {
		order, preferredLang := resolveServerPreference(serverSuffix)
		for _, provider := range order {
			switch provider {
			case "castle":
				res, err := e.castleProvider.SearchAndResolve(ctx, mediaID, title, season, episode, preferredLang)
				if err == nil && res != nil && len(res.Sources) > 0 {
					e.trackedSources.RecordResolution(title, mediaID, "CastleProvider", res)
					return res, nil
				}
				if err != nil {
					errs = append(errs, fmt.Sprintf("Castle: %v", err))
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
