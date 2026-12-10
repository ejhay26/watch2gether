package model

import (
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
		Version:   "1.1.42",
		UpdatedAt: time.Now().UTC().Format(time.RFC3339),
		Providers: map[string]string{
			"flixhq_domain":         "https://flixhq.ws",
			"flixhq_to_domain":      "https://flixhq.to",
			"hianime_domain":        "https://hianime.to",
			"opensubtitles_stremio": "https://opensubtitles-v3.strem.io",
			"wyzie_subtitles":       "https://sub.wyzie.ru",
		},
		Notes: "Built-in default source configuration",
	}
)

func GetSourceConfig() RemoteSourceConfig {
	sourceCfgMu.RLock()
	defer sourceCfgMu.RUnlock()
	cp := activeSourceCfg
	cp.Providers = make(map[string]string, len(activeSourceCfg.Providers))
	for k, v := range activeSourceCfg.Providers {
		cp.Providers[k] = v
	}
	return cp
}

func GetProviderURL(key, fallback string) string {
	sourceCfgMu.RLock()
	defer sourceCfgMu.RUnlock()
	if v, ok := activeSourceCfg.Providers[key]; ok && v != "" {
		return v
	}
	return fallback
}

func UpdateSourceConfig(version, notes string, providers map[string]string) RemoteSourceConfig {
	sourceCfgMu.Lock()
	defer sourceCfgMu.Unlock()
	for k, v := range providers {
		if v != "" {
			activeSourceCfg.Providers[k] = v
		}
	}
	if version != "" {
		activeSourceCfg.Version = version
	}
	if notes != "" {
		activeSourceCfg.Notes = notes
	}
	activeSourceCfg.UpdatedAt = time.Now().UTC().Format(time.RFC3339)
	return activeSourceCfg
}
