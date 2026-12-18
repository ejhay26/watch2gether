package video

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/cookiejar"
	"net/url"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/ejhay26/watch2gether/backend/internal/model"
)

const movieboxUserAgent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"

var (
	reMovieBoxYear        = regexp.MustCompile(`\b(19\d\d|20\d\d)\b`)
	reMovieBoxBracketTag  = regexp.MustCompile(`\[([^\]]+)\]`)
	reMovieBoxSeasonRange = regexp.MustCompile(`(?i)(?:^|\s)s(\d{1,2})(?:\s*[-–]\s*s?(\d{1,2}))?(?:\s|$)`)
	reMovieBoxSeasonWord  = regexp.MustCompile(`(?i)\bseason\s*(\d{1,2})\b`)
	reMovieBoxToken       = regexp.MustCompile(`[a-z0-9]+`)

	movieboxLangAliases = map[string][]string{
		"tl": {"tl", "fil", "tgl", "tagalog", "filipino"},
		"ko": {"ko", "kr", "kor", "korean"},
		"th": {"th", "tha", "thai"},
		"zh": {"zh", "cn", "cmn", "zho", "chi", "chinese", "mandarin", "cantonese"},
		"id": {"id", "ind", "indonesian", "bahasa"},
		"vi": {"vi", "vie", "vietnamese"},
		"ms": {"ms", "msa", "may", "malay"},
		"ja": {"ja", "jp", "jpn", "japanese"},
		"en": {"en", "eng", "english"},
		"hi": {"hi", "hin", "hindi"},
		"es": {"es", "spa", "spanish"},
		"fr": {"fr", "fra", "fre", "french"},
		"de": {"de", "ger", "deu", "german"},
		"pt": {"pt", "por", "portuguese"},
		"it": {"it", "ita", "italian"},
	}

	movieboxCountryLangs = map[string]string{
		"philippines":    "tl",
		"korea":          "ko",
		"south korea":    "ko",
		"thailand":       "th",
		"china":          "zh",
		"taiwan":         "zh",
		"hong kong":      "zh",
		"indonesia":      "id",
		"vietnam":        "vi",
		"malaysia":       "ms",
		"japan":          "ja",
		"india":          "hi",
		"spain":          "es",
		"mexico":         "es",
		"france":         "fr",
		"germany":        "de",
		"brazil":         "pt",
		"portugal":       "pt",
		"italy":          "it",
		"united states":  "en",
		"united kingdom": "en",
		"canada":         "en",
		"australia":      "en",
	}

	movieboxSearchSuffixes = map[string][]string{
		"tl": {"Tagalog", "Filipino"},
		"id": {"Indonesian"},
		"th": {"Thai"},
		"ko": {"Korean"},
		"zh": {"Mandarin", "Chinese"},
		"vi": {"Vietnamese"},
		"ms": {"Malay"},
		"ja": {"Japanese"},
		"en": {"English"},
		"hi": {"Hindi"},
		"es": {"Spanish"},
		"fr": {"French"},
		"de": {"German"},
		"pt": {"Portuguese"},
		"it": {"Italian"},
	}

	movieboxSubLabels = map[string]string{
		"ar":  "Arabic",
		"bn":  "Bengali",
		"de":  "German",
		"en":  "English",
		"es":  "Spanish",
		"fil": "Filipino",
		"fr":  "French",
		"hi":  "Hindi",
		"id":  "Indonesian",
		"in":  "Indonesian",
		"it":  "Italian",
		"ja":  "Japanese",
		"ko":  "Korean",
		"ms":  "Malay",
		"pt":  "Portuguese",
		"ru":  "Russian",
		"th":  "Thai",
		"tl":  "Filipino (Tagalog)",
		"vi":  "Vietnamese",
		"zh":  "Chinese",
	}
)

type movieboxDubRef struct {
	SubjectID  string `json:"subjectId"`
	LanName    string `json:"lanName"`
	DetailPath string `json:"detailPath"`
}

type movieboxSearchItem struct {
	SubjectID   string           `json:"subjectId"`
	SubjectType int              `json:"subjectType"`
	Title       string           `json:"title"`
	DetailPath  string           `json:"detailPath"`
	ReleaseDate string           `json:"releaseDate"`
	CountryName string           `json:"countryName"`
	Duration    int              `json:"duration"`
	Dubs        []movieboxDubRef `json:"dubs"`
}

type movieboxDetailResponse struct {
	Code int `json:"code"`
	Data struct {
		Subject movieboxSearchItem `json:"subject"`
	} `json:"data"`
}

type movieboxStreamItem struct {
	Format      string `json:"format"`
	ID          string `json:"id"`
	URL         string `json:"url"`
	Resolutions string `json:"resolutions"`
}

type movieboxPlayResponse struct {
	Code int `json:"code"`
	Data struct {
		Streams []movieboxStreamItem `json:"streams"`
	} `json:"data"`
}

type movieboxCaptionItem struct {
	ID      string `json:"id"`
	Lan     string `json:"lan"`
	LanName string `json:"lanName"`
	URL     string `json:"url"`
}

type movieboxDownloadItem struct {
	ID         string `json:"id"`
	URL        string `json:"url"`
	Resolution int    `json:"resolution"`
}

type movieboxDownloadResponse struct {
	Code int `json:"code"`
	Data struct {
		Downloads []movieboxDownloadItem `json:"downloads"`
		Captions  []movieboxCaptionItem  `json:"captions"`
	} `json:"data"`
}

type movieboxTMDBHint struct {
	year             int
	runtimeMinutes   int
	releaseDate      time.Time
	originCountries  []string
	originalLanguage string
}

// MovieBoxProvider resolves high-speed MP4 streams, Asian & global dubs, and multi-language captions from MovieBox H5 APIs.
type MovieBoxProvider struct {
	apiKeys  []string
	client   *http.Client
	tmdbHint sync.Map
	resCache sync.Map
}

// NewMovieBoxProvider constructs a MovieBoxProvider with an isolated cookie jar and TMDB metadata keys.
func NewMovieBoxProvider(apiKeys []string) *MovieBoxProvider {
	if len(apiKeys) == 0 {
		apiKeys = []string{
			"844dba0bfd8f3a4f3799f6130ef9e335",
			"e9e9d8da18ae29fc430845952232787c",
			"4113f36a3dce79e4deda2209210e3060",
		}
	}
	jar, _ := cookiejar.New(nil)
	return &MovieBoxProvider{
		apiKeys: apiKeys,
		client: &http.Client{
			Timeout: 12 * time.Second,
			Jar:     jar,
		},
	}
}

func (p *MovieBoxProvider) apiDomains() []string {
	primary := strings.TrimRight(model.GetProviderURL("moviebox_api_domain", "https://h5-api.aoneroom.com"), "/")
	candidates := []string{primary, "https://moviebox.ph", "https://123movienow.cc"}
	out := make([]string, 0, len(candidates))
	seen := make(map[string]bool, len(candidates))
	for _, c := range candidates {
		if c != "" && !seen[c] {
			seen[c] = true
			out = append(out, c)
		}
	}
	return out
}

func (p *MovieBoxProvider) webDomain() string {
	return strings.TrimRight(model.GetProviderURL("moviebox_web_domain", "https://h5.aoneroom.com"), "/")
}

func (p *MovieBoxProvider) playbackReferer() string {
	return strings.TrimRight(model.GetProviderURL("moviebox_referer", "https://123movienow.cc/"), "/") + "/"
}

func (p *MovieBoxProvider) apiHeaders(referer string) map[string]string {
	web := p.webDomain()
	if referer == "" {
		referer = web + "/"
	}
	return map[string]string{
		"Content-Type":  "application/json",
		"Accept":        "application/json, text/plain, */*",
		"Origin":        web,
		"Referer":       referer,
		"X-Client-Info": `{"timezone":"Asia/Manila"}`,
		"User-Agent":    movieboxUserAgent,
	}
}

func (p *MovieBoxProvider) doJSON(ctx context.Context, method, endpoint string, body []byte, referer string, target interface{}) error {
	var bodyReader io.Reader
	if len(body) > 0 {
		bodyReader = bytes.NewReader(body)
	}
	req, err := http.NewRequestWithContext(ctx, method, endpoint, bodyReader)
	if err != nil {
		return err
	}
	for k, v := range p.apiHeaders(referer) {
		req.Header.Set(k, v)
	}
	resp, err := p.client.Do(req)
	if err != nil {
		return err
	}
	defer resp.Body.Close()
	if resp.StatusCode >= 400 {
		return fmt.Errorf("moviebox HTTP %d", resp.StatusCode)
	}
	return json.NewDecoder(resp.Body).Decode(target)
}

func (p *MovieBoxProvider) resolveTMDBHint(ctx context.Context, mediaID string) *movieboxTMDBHint {
	parts := strings.Split(strings.TrimSpace(mediaID), "-")
	if len(parts) < 3 || parts[0] != "tmdb" {
		return nil
	}
	mType := parts[1]
	tmdbID := parts[2]
	if _, err := strconv.Atoi(tmdbID); err != nil || (mType != "movie" && mType != "tv") {
		return nil
	}
	cacheKey := mType + ":" + tmdbID
	if cached, ok := p.tmdbHint.Load(cacheKey); ok {
		if h, valid := cached.(*movieboxTMDBHint); valid {
			return h
		}
	}

	hCtx, cancel := context.WithTimeout(ctx, 3*time.Second)
	defer cancel()

	endpoint := fmt.Sprintf("https://api.themoviedb.org/3/%s/%s?api_key=%s", mType, tmdbID, p.apiKeys[0])
	req, err := http.NewRequestWithContext(hCtx, "GET", endpoint, nil)
	if err != nil {
		return nil
	}
	resp, err := p.client.Do(req)
	if err != nil {
		return nil
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil
	}

	var payload struct {
		ReleaseDate      string   `json:"release_date"`
		FirstAirDate     string   `json:"first_air_date"`
		OriginalLanguage string   `json:"original_language"`
		OriginCountry    []string `json:"origin_country"`
		Runtime          int      `json:"runtime"`
		EpisodeRunTime   []int    `json:"episode_run_time"`
	}
	if json.NewDecoder(resp.Body).Decode(&payload) != nil {
		return nil
	}
	rtMin := payload.Runtime
	if rtMin <= 0 && len(payload.EpisodeRunTime) > 0 {
		rtMin = payload.EpisodeRunTime[0]
	}

	dateStr := payload.ReleaseDate
	if dateStr == "" {
		dateStr = payload.FirstAirDate
	}
	yr := 0
	var relDate time.Time
	if len(dateStr) >= 4 {
		yr, _ = strconv.Atoi(dateStr[:4])
	}
	if len(dateStr) >= 10 {
		if parsed, pErr := time.Parse("2006-01-02", dateStr[:10]); pErr == nil {
			relDate = parsed
		}
	}
	hint := &movieboxTMDBHint{
		year:             yr,
		runtimeMinutes:   rtMin,
		releaseDate:      relDate,
		originCountries:  payload.OriginCountry,
		originalLanguage: strings.ToLower(strings.TrimSpace(payload.OriginalLanguage)),
	}
	p.tmdbHint.Store(cacheKey, hint)
	return hint
}

func (p *MovieBoxProvider) searchKeyword(ctx context.Context, keyword string, subjectType int) ([]movieboxSearchItem, error) {
	bodyBytes, err := json.Marshal(map[string]interface{}{
		"keyword":     keyword,
		"page":        1,
		"perPage":     12,
		"subjectType": subjectType,
	})
	if err != nil {
		return nil, err
	}

	var lastErr error
	for _, host := range p.apiDomains() {
		endpoint := host + "/wefeed-h5api-bff/subject/search"
		var res struct {
			Code int `json:"code"`
			Data struct {
				Items []movieboxSearchItem `json:"items"`
			} `json:"data"`
		}
		if err := p.doJSON(ctx, "POST", endpoint, bodyBytes, "", &res); err != nil {
			lastErr = err
			continue
		}
		return res.Data.Items, nil
	}
	if lastErr != nil {
		return nil, lastErr
	}
	return nil, fmt.Errorf("moviebox: no search hosts responded")
}

func stripMovieBoxTitleParts(raw string) (core string, bracketTags []string, seasonStart int, seasonEnd int, year int) {
	for _, m := range reMovieBoxBracketTag.FindAllStringSubmatch(raw, -1) {
		if len(m) >= 2 {
			bracketTags = append(bracketTags, strings.ToLower(strings.TrimSpace(m[1])))
		}
	}
	withoutBrackets := reMovieBoxBracketTag.ReplaceAllString(raw, " ")
	if sm := reMovieBoxSeasonRange.FindStringSubmatch(withoutBrackets); len(sm) >= 2 {
		seasonStart, _ = strconv.Atoi(sm[1])
		seasonEnd = seasonStart
		if len(sm) >= 3 && sm[2] != "" {
			if endVal, err := strconv.Atoi(sm[2]); err == nil && endVal >= seasonStart {
				seasonEnd = endVal
			}
		}
		withoutBrackets = reMovieBoxSeasonRange.ReplaceAllString(withoutBrackets, " ")
	} else if wm := reMovieBoxSeasonWord.FindStringSubmatch(withoutBrackets); len(wm) >= 2 {
		seasonStart, _ = strconv.Atoi(wm[1])
		seasonEnd = seasonStart
		withoutBrackets = reMovieBoxSeasonWord.ReplaceAllString(withoutBrackets, " ")
	}
	if ym := reMovieBoxYear.FindAllString(withoutBrackets, -1); len(ym) > 0 {
		year, _ = strconv.Atoi(ym[len(ym)-1])
		withoutBrackets = reMovieBoxYear.ReplaceAllString(withoutBrackets, " ")
	}
	core = strings.Join(strings.Fields(withoutBrackets), " ")
	return core, bracketTags, seasonStart, seasonEnd, year
}

func significantMovieBoxTokens(s string) []string {
	all := reMovieBoxToken.FindAllString(strings.ToLower(s), -1)
	if len(all) <= 1 {
		return all
	}
	stop := map[string]bool{
		"the": true, "a": true, "an": true, "of": true, "in": true,
		"on": true, "to": true, "and": true, "at": true, "movie": true, "film": true,
	}
	sig := make([]string, 0, len(all))
	for _, tok := range all {
		if !stop[tok] {
			sig = append(sig, tok)
		}
	}
	if len(sig) == 0 {
		return all
	}
	return sig
}

func movieboxLangMatchesText(langCode, text string) bool {
	code := strings.ToLower(strings.TrimSpace(langCode))
	t := strings.ToLower(strings.TrimSpace(text))
	if code == "" || t == "" {
		return false
	}
	if aliases, ok := movieboxLangAliases[code]; ok {
		for _, a := range aliases {
			if t == a || (len(a) >= 4 && strings.Contains(t, a)) {
				return true
			}
		}
	}
	return t == code || (len(code) >= 4 && strings.Contains(t, code))
}

func movieboxLangDisplayName(langCode string) string {
	code := strings.ToLower(strings.TrimSpace(langCode))
	if lbl, ok := movieboxSubLabels[code]; ok {
		return lbl
	}
	return strings.ToUpper(code)
}

func movieboxCountryMatchesCode(countryName, isoCode string) bool {
	cn := strings.ToLower(strings.TrimSpace(countryName))
	iso := strings.ToUpper(strings.TrimSpace(isoCode))
	switch iso {
	case "PH":
		return strings.Contains(cn, "philippines")
	case "KR":
		return strings.Contains(cn, "korea")
	case "TH":
		return strings.Contains(cn, "thailand")
	case "CN", "TW", "HK":
		return strings.Contains(cn, "china") || strings.Contains(cn, "taiwan") || strings.Contains(cn, "hong kong")
	case "ID":
		return strings.Contains(cn, "indonesia")
	case "JP":
		return strings.Contains(cn, "japan")
	case "US":
		return strings.Contains(cn, "united states") || cn == "usa"
	case "GB":
		return strings.Contains(cn, "united kingdom") || cn == "uk"
	case "VN":
		return strings.Contains(cn, "vietnam")
	case "MY":
		return strings.Contains(cn, "malaysia")
	case "IN":
		return strings.Contains(cn, "india")
	default:
		return false
	}
}

type movieboxCandidateMatch struct {
	item               movieboxSearchItem
	targetSubjectID    string
	targetDetailPath   string
	score              int
	matchedDub         bool
	resolvedDubLabel   string
}

func scoreMovieBoxCandidate(
	item movieboxSearchItem,
	cleanQueryTitle string,
	expectedYear int,
	hint *movieboxTMDBHint,
	isMovie bool,
	season int,
	preferredLang string,
) (movieboxCandidateMatch, bool) {
	queryTokens := significantMovieBoxTokens(cleanQueryTitle)
	coreTitle, bracketTags, sStart, sEnd, itemTitleYear := stripMovieBoxTitleParts(item.Title)
	candTokens := significantMovieBoxTokens(coreTitle)
	if len(queryTokens) == 0 || len(candTokens) == 0 {
		return movieboxCandidateMatch{}, false
	}

	candSet := make(map[string]bool, len(candTokens))
	for _, t := range candTokens {
		candSet[t] = true
	}
	querySet := make(map[string]bool, len(queryTokens))
	for _, t := range queryTokens {
		querySet[t] = true
	}

	matchedQuery := 0
	for _, qt := range queryTokens {
		if candSet[qt] {
			matchedQuery++
		}
	}
	if len(queryTokens) <= 2 && matchedQuery < len(queryTokens) {
		return movieboxCandidateMatch{}, false
	}
	if colonIdx := strings.Index(cleanQueryTitle, ":"); colonIdx >= 0 {
		subTokens := significantMovieBoxTokens(cleanQueryTitle[colonIdx+1:])
		for _, st := range subTokens {
			if !candSet[st] {
				return movieboxCandidateMatch{}, false
			}
		}
		if len(queryTokens) <= 2 && matchedQuery < len(queryTokens) {
			return movieboxCandidateMatch{}, false
		}
	}
	overlap := float64(matchedQuery) / float64(len(queryTokens))
	if overlap < 0.60 {
		return movieboxCandidateMatch{}, false
	}

	matchedCand := 0
	for _, ct := range candTokens {
		if querySet[ct] {
			matchedCand++
		}
	}
	precision := float64(matchedCand) / float64(len(candTokens))
	if overlap < 0.99 && precision < 0.45 {
		return movieboxCandidateMatch{}, false
	}

	score := int(overlap * 400.0)
	if strings.EqualFold(coreTitle, cleanQueryTitle) || strings.Join(candTokens, " ") == strings.Join(queryTokens, " ") {
		score += 320
	}
	score += int(precision * 140.0)

	// Media type score (MovieBox subjectType: 1 = movie, 2 = series)
	if isMovie {
		if item.SubjectType == 1 {
			score += 250
		} else if item.SubjectType > 1 {
			score -= 300
		}
	} else {
		if item.SubjectType == 2 {
			score += 250
		} else if item.SubjectType == 1 {
			score -= 300
		}
	}

	// Year match
	effYear := expectedYear
	if effYear == 0 && hint != nil && hint.year > 0 {
		effYear = hint.year
	}
	itemYear := 0
	if len(item.ReleaseDate) >= 4 {
		itemYear, _ = strconv.Atoi(item.ReleaseDate[:4])
	}
	if itemYear == 0 {
		itemYear = itemTitleYear
	}
	if effYear > 0 && itemYear > 0 {
		diff := itemYear - effYear
		if diff < 0 {
			diff = -diff
		}
		if isMovie && diff >= 2 {
			return movieboxCandidateMatch{}, false
		}
		if !isMovie && diff >= 3 && sStart == 0 {
			return movieboxCandidateMatch{}, false
		}
		switch {
		case diff == 0:
			score += 200
		case diff == 1:
			score += 60
		default:
			score -= 120
		}
	}
	if hint != nil && !hint.releaseDate.IsZero() && len(item.ReleaseDate) >= 10 {
		if itemDate, dErr := time.Parse("2006-01-02", item.ReleaseDate[:10]); dErr == nil {
			days := itemDate.Sub(hint.releaseDate).Hours() / 24.0
			if days < 0 {
				days = -days
			}
			if days <= 45 {
				score += 100
			}
		}
	}

	if item.Duration > 0 && hint != nil && hint.runtimeMinutes > 0 {
		if !DurationMatchesExpected(item.Duration, hint.runtimeMinutes, isMovie) {
			return movieboxCandidateMatch{}, false
		}
		score += DurationPenalty(item.Duration, hint.runtimeMinutes, isMovie)
	}

	// Country / original language hint match
	countryMatched := false
	if hint != nil && len(hint.originCountries) > 0 {
		for _, oc := range hint.originCountries {
			if movieboxCountryMatchesCode(item.CountryName, oc) {
				score += 180
				countryMatched = true
				break
			}
		}
	}
	if !countryMatched && hint != nil && hint.originalLanguage != "" {
		nativeLang := movieboxCountryLangs[strings.ToLower(strings.TrimSpace(item.CountryName))]
		if nativeLang != "" && nativeLang == hint.originalLanguage {
			score += 160
		}
	}

	// Season preference for series
	if !isMovie && season > 0 && sStart > 0 {
		if season >= sStart && season <= sEnd {
			score += 150
		} else {
			score -= 90
		}
	}

	out := movieboxCandidateMatch{
		item:             item,
		targetSubjectID:  item.SubjectID,
		targetDetailPath: item.DetailPath,
		score:            score,
	}

	// Dub & audio preference matching
	hasBracketDub := len(bracketTags) > 0
	if preferredLang == "" {
		if !hasBracketDub {
			score += 220
		} else {
			score -= 180
		}
	} else {
		for _, tag := range bracketTags {
			if movieboxLangMatchesText(preferredLang, tag) {
				score += 650
				out.matchedDub = true
				out.resolvedDubLabel = movieboxLangDisplayName(preferredLang) + " Dub"
				break
			}
		}
		if !out.matchedDub {
			for _, d := range item.Dubs {
				if movieboxLangMatchesText(preferredLang, d.LanName) && d.SubjectID != "" {
					score += 620
					out.matchedDub = true
					out.targetSubjectID = d.SubjectID
					if d.DetailPath != "" {
						out.targetDetailPath = d.DetailPath
					}
					out.resolvedDubLabel = strings.TrimSpace(d.LanName) + " Dub"
					break
				}
			}
		}
		if !out.matchedDub && !hasBracketDub {
			nativeLang := movieboxCountryLangs[strings.ToLower(strings.TrimSpace(item.CountryName))]
			if nativeLang != "" && nativeLang == strings.ToLower(strings.TrimSpace(preferredLang)) {
				score += 450
				out.matchedDub = true
				out.resolvedDubLabel = movieboxLangDisplayName(preferredLang)
			}
		}
		if !out.matchedDub && hasBracketDub {
			score -= 220
		}
	}

	out.score = score
	return out, true
}

func (p *MovieBoxProvider) fetchPlayAndDownload(ctx context.Context, subjectID, detailPath string, season, episode int) ([]movieboxStreamItem, []movieboxDownloadItem, []movieboxCaptionItem, error) {
	web := p.webDomain()
	playRef := fmt.Sprintf("%s/spa/videoPlayPage/movies/%s?id=%s&type=/movie/detail", web, url.PathEscape(detailPath), url.QueryEscape(subjectID))

	q := url.Values{}
	q.Set("subjectId", subjectID)
	q.Set("se", strconv.Itoa(season))
	q.Set("ep", strconv.Itoa(episode))
	if detailPath != "" {
		q.Set("detail_path", detailPath)
	}

	var playResp movieboxPlayResponse
	playErr := p.doJSON(ctx, "GET", web+"/wefeed-h5-bff/web/subject/play?"+q.Encode(), nil, playRef, &playResp)

	var dlResp movieboxDownloadResponse
	dlErr := p.doJSON(ctx, "GET", web+"/wefeed-h5-bff/web/subject/download?"+q.Encode(), nil, playRef, &dlResp)

	if playErr != nil && dlErr != nil {
		return nil, nil, nil, playErr
	}
	return playResp.Data.Streams, dlResp.Data.Downloads, dlResp.Data.Captions, nil
}

func normalizeMovieBoxSubLabel(lan, lanName string) string {
	code := strings.ToLower(strings.TrimSpace(lan))
	if friendly, ok := movieboxSubLabels[code]; ok {
		return friendly
	}
	name := strings.TrimSpace(lanName)
	if name != "" {
		return name
	}
	if code != "" {
		return strings.ToUpper(code)
	}
	return "Subtitles"
}

// SearchAndResolve resolves playable MP4 streams and multi-language captions from MovieBox.
// When requireDubMatch is true and preferredLang is non-empty, it returns an error if no matching dub or native audio track exists.
func (p *MovieBoxProvider) SearchAndResolve(
	ctx context.Context,
	mediaID string,
	title string,
	season int,
	episode int,
	preferredLang string,
	requireDubMatch bool,
) (*model.StreamResult, error) {
	if strings.TrimSpace(title) == "" {
		return nil, fmt.Errorf("moviebox: empty title")
	}

	isMovie := !strings.Contains(strings.ToLower(mediaID), "-tv-") && !strings.HasPrefix(strings.ToLower(mediaID), "anime-")
	if isMovie {
		season = 0
		episode = 0
	} else {
		if season < 1 {
			season = 1
		}
		if episode < 1 {
			episode = 1
		}
	}

	prefCode := strings.ToLower(strings.TrimSpace(preferredLang))
	cacheKey := fmt.Sprintf("moviebox|%s|%s|%d|%d|%s|%t", strings.ToLower(strings.TrimSpace(mediaID)), strings.ToLower(strings.TrimSpace(title)), season, episode, prefCode, requireDubMatch)
	if cached, ok := p.resCache.Load(cacheKey); ok {
		if res, valid := cached.(*model.StreamResult); valid && res != nil && len(res.Sources) > 0 {
			return res, nil
		}
	}

	cleanCore, _, _, _, expectedYear := stripMovieBoxTitleParts(title)
	if cleanCore == "" {
		cleanCore = strings.TrimSpace(title)
	}
	hint := p.resolveTMDBHint(ctx, mediaID)

	subjectType := 2
	if isMovie {
		subjectType = 1
	}

	searchKeywords := []string{cleanCore}
	if prefCode != "" {
		if suffixes, ok := movieboxSearchSuffixes[prefCode]; ok && len(suffixes) > 0 {
			searchKeywords = append(searchKeywords, cleanCore+" "+suffixes[0])
		}
	}

	var allItems []movieboxSearchItem
	seenSubjectKeys := make(map[string]bool)
	var searchErrs []string

	collectItems := func(items []movieboxSearchItem) {
		for _, it := range items {
			k := it.SubjectID + "|" + strings.ToLower(strings.TrimSpace(it.Title))
			if it.SubjectID != "" && !seenSubjectKeys[k] {
				seenSubjectKeys[k] = true
				allItems = append(allItems, it)
			}
		}
	}

	for _, kw := range searchKeywords {
		items, err := p.searchKeyword(ctx, kw, subjectType)
		if err != nil {
			searchErrs = append(searchErrs, err.Error())
			continue
		}
		if len(items) == 0 {
			items, err = p.searchKeyword(ctx, kw, 0)
			if err != nil {
				searchErrs = append(searchErrs, err.Error())
				continue
			}
		}
		collectItems(items)
	}

	if len(allItems) == 0 {
		if len(searchErrs) > 0 {
			return nil, fmt.Errorf("moviebox search failed for %q: %s", title, strings.Join(searchErrs, "; "))
		}
		return nil, fmt.Errorf("moviebox: no results for %q", title)
	}

	var matches []movieboxCandidateMatch
	for _, it := range allItems {
		if cand, ok := scoreMovieBoxCandidate(it, cleanCore, expectedYear, hint, isMovie, season, prefCode); ok {
			matches = append(matches, cand)
		}
	}
	if len(matches) == 0 {
		return nil, fmt.Errorf("moviebox: no accurate title match for %q", title)
	}

	sort.SliceStable(matches, func(i, j int) bool {
		return matches[i].score > matches[j].score
	})

	if prefCode != "" && requireDubMatch && !matches[0].matchedDub {
		return nil, fmt.Errorf("moviebox: no %s dub found for %q", prefCode, title)
	}

	// Enrich top match with detail dubs when explicit dub requested and initial search row had no bracket match
	if prefCode != "" && !matches[0].matchedDub && matches[0].item.SubjectID != "" {
		var detail movieboxDetailResponse
		detailEndpoint := fmt.Sprintf("%s/wefeed-h5-bff/web/subject/detail?subjectId=%s", p.webDomain(), url.QueryEscape(matches[0].item.SubjectID))
		if p.doJSON(ctx, "GET", detailEndpoint, nil, "", &detail) == nil && len(detail.Data.Subject.Dubs) > 0 {
			for _, d := range detail.Data.Subject.Dubs {
				if movieboxLangMatchesText(prefCode, d.LanName) && d.SubjectID != "" {
					matches[0].matchedDub = true
					matches[0].targetSubjectID = d.SubjectID
					if d.DetailPath != "" {
						matches[0].targetDetailPath = d.DetailPath
					}
					matches[0].resolvedDubLabel = strings.TrimSpace(d.LanName) + " Dub"
					break
				}
			}
		}
	}

	playbackHeaders := map[string]string{
		"Referer":    p.playbackReferer(),
		"User-Agent": movieboxUserAgent,
	}

	var lastErr error
	limit := len(matches)
	if limit > 3 {
		limit = 3
	}
	for i := 0; i < limit; i++ {
		cand := matches[i]
		if requireDubMatch && prefCode != "" && !cand.matchedDub {
			continue
		}

		streams, downloads, captions, err := p.fetchPlayAndDownload(ctx, cand.targetSubjectID, cand.targetDetailPath, season, episode)
		if err != nil {
			lastErr = err
			continue
		}

		type rawMedia struct {
			url string
			res int
		}
		var rawList []rawMedia
		seenURL := make(map[string]bool)
		for _, s := range streams {
			u := strings.TrimSpace(s.URL)
			if u == "" || seenURL[u] {
				continue
			}
			seenURL[u] = true
			r, _ := strconv.Atoi(strings.TrimSpace(s.Resolutions))
			rawList = append(rawList, rawMedia{url: u, res: r})
		}
		if len(rawList) == 0 {
			for _, d := range downloads {
				u := strings.TrimSpace(d.URL)
				if u == "" || seenURL[u] {
					continue
				}
				seenURL[u] = true
				rawList = append(rawList, rawMedia{url: u, res: d.Resolution})
			}
		}
		if len(rawList) == 0 {
			lastErr = fmt.Errorf("moviebox: zero streams returned for %q", cand.item.Title)
			continue
		}

		sort.SliceStable(rawList, func(a, b int) bool {
			return rawList[a].res > rawList[b].res
		})

		if err := verifyPlayableStream(ctx, rawList[0].url, playbackHeaders, false); err != nil {
			lastErr = fmt.Errorf("moviebox stream unreachable: %w", err)
			continue
		}

		sources := make([]model.Source, 0, len(rawList))
		for _, rm := range rawList {
			resLabel := "HD"
			if rm.res > 0 {
				resLabel = fmt.Sprintf("%dp", rm.res)
			}
			qLabel := fmt.Sprintf("%s (MovieBox)", resLabel)
			if cand.resolvedDubLabel != "" {
				qLabel = fmt.Sprintf("%s (MovieBox • %s)", resLabel, cand.resolvedDubLabel)
			}
			sources = append(sources, model.Source{
				URL:     rm.url,
				Quality: qLabel,
				IsM3U8:  strings.Contains(strings.ToLower(rm.url), ".m3u8"),
			})
		}

		subtitles := make([]model.Subtitle, 0, len(captions))
		seenSub := make(map[string]bool)
		for _, c := range captions {
			su := strings.TrimSpace(c.URL)
			if su == "" || seenSub[su] {
				continue
			}
			seenSub[su] = true
			subtitles = append(subtitles, model.Subtitle{
				URL:  su,
				Lang: normalizeMovieBoxSubLabel(c.Lan, c.LanName),
			})
		}

		result := &model.StreamResult{
			Sources:   sources,
			Subtitles: subtitles,
			Headers:   playbackHeaders,
		}
		p.resCache.Store(cacheKey, result)
		return result, nil
	}

	if lastErr != nil {
		return nil, lastErr
	}
	return nil, fmt.Errorf("moviebox: no playable stream found for %q", title)
}
