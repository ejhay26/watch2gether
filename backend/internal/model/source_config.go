package model

import (
	"fmt"
	"sort"
	"strings"
	"sync"
	"time"
)

type RemoteSourceConfig struct {
	Version   string            `json:"version"`
	UpdatedAt string            `json:"updated_at"`
	Providers map[string]string `json:"providers"`
	Notes     string            `json:"notes"`
}

var (
	sourceCfgMu     sync.RWMutex
	activeSourceCfg = RemoteSourceConfig{
		Version:   "1.1.63",
		UpdatedAt: time.Now().UTC().Format(time.RFC3339),
		Providers: map[string]string{
			"castle_domain":         "https://api.hlowb.com",
			"moviebox_api_domain":   "https://h5-api.aoneroom.com",
			"moviebox_web_domain":   "https://h5.aoneroom.com",
			"moviebox_referer":      "https://123movienow.cc",
			"vixsrc_domain":         "https://vixsrc.to",
			"flixhq_domain":         "https://flixhq.ws",
			"flixhq_to_domain":      "https://flixhq.to",
			"hianime_domain":        "https://hianime.fm",
			"dahmer_domain":         "https://st.111477.xyz",
			"opensubtitles_stremio": "https://opensubtitles-v3.strem.io",
			"wyzie_subtitles":       "https://sub.wyzie.ru",
		},
		Notes: "Built-in default source configuration",
	}
)

func cloneSourceConfig(src RemoteSourceConfig) RemoteSourceConfig {
	cp := src
	cp.Providers = make(map[string]string, len(src.Providers))
	for k, v := range src.Providers {
		cp.Providers[k] = v
	}
	return cp
}

func GetSourceConfig() RemoteSourceConfig {
	sourceCfgMu.RLock()
	defer sourceCfgMu.RUnlock()
	return cloneSourceConfig(activeSourceCfg)
}

func GetProviderURL(key, fallback string) string {
	sourceCfgMu.RLock()
	defer sourceCfgMu.RUnlock()
	if v, ok := activeSourceCfg.Providers[key]; ok && v != "" {
		return v
	}
	return fallback
}

// UpdateSourceConfigWithDiff applies incoming provider overrides and reports whether anything changed.
func UpdateSourceConfigWithDiff(version, notes string, providers map[string]string) (RemoteSourceConfig, bool, []string) {
	sourceCfgMu.Lock()
	defer sourceCfgMu.Unlock()

	var changes []string
	changed := false

	keys := make([]string, 0, len(providers))
	for k := range providers {
		keys = append(keys, k)
	}
	sort.Strings(keys)

	for _, k := range keys {
		cleaned := strings.TrimRight(strings.TrimSpace(providers[k]), "/")
		if cleaned == "" {
			continue
		}
		prev, exists := activeSourceCfg.Providers[k]
		if !exists || prev == "" {
			activeSourceCfg.Providers[k] = cleaned
			changes = append(changes, fmt.Sprintf("added %s (%s)", k, cleaned))
			changed = true
		} else if prev != cleaned {
			activeSourceCfg.Providers[k] = cleaned
			changes = append(changes, fmt.Sprintf("updated %s: %s -> %s", k, prev, cleaned))
			changed = true
		}
	}

	verTrimmed := strings.TrimSpace(version)
	if verTrimmed != "" && verTrimmed != activeSourceCfg.Version {
		changes = append(changes, fmt.Sprintf("version %s -> %s", activeSourceCfg.Version, verTrimmed))
		activeSourceCfg.Version = verTrimmed
		changed = true
	}

	if changed {
		if notesTrimmed := strings.TrimSpace(notes); notesTrimmed != "" {
			activeSourceCfg.Notes = notesTrimmed
		}
		activeSourceCfg.UpdatedAt = time.Now().UTC().Format(time.RFC3339)
	}

	return cloneSourceConfig(activeSourceCfg), changed, changes
}

func UpdateSourceConfig(version, notes string, providers map[string]string) RemoteSourceConfig {
	cfg, _, _ := UpdateSourceConfigWithDiff(version, notes, providers)
	return cfg
}
