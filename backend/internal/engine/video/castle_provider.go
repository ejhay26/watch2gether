package video

import (
	"bytes"
	"context"
	"crypto/aes"
	"crypto/cipher"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/ejhay26/watch2gether/backend/internal/model"
)

// CastleProvider scrapes multi-audio HLS streams and WebVTT subtitles from the Castle API.
type CastleProvider struct {
	apiKeys    []string
	client     *http.Client
	secKeyMu   sync.RWMutex
	secKey     string
	secKeyTime time.Time
	tmdbHint   sync.Map
	cache      sync.Map
}

type castleTMDBHint struct {
	year             int
	runtimeMinutes   int
	releaseDate      time.Time
	overview         string
	originalLanguage string
	originCountries  []string
}

func NewCastleProvider() *CastleProvider {
	return &CastleProvider{
		apiKeys: []string{
			"844dba0bfd8f3a4f3799f6130ef9e335",
			"e9e9d8da18ae29fc430845952232787c",
			"4113f36a3dce79e4deda2209210e3060",
		},
		client: &http.Client{
			Timeout: 10 * time.Second,
		},
	}
}

type flexString string

func (f *flexString) UnmarshalJSON(data []byte) error {
	trimmed := strings.TrimSpace(string(data))
	if trimmed == "null" || trimmed == "" {
		*f = ""
		return nil
	}
	if strings.HasPrefix(trimmed, "\"") {
		var s string
		if err := json.Unmarshal(data, &s); err != nil {
			return err
		}
		*f = flexString(s)
		return nil
	}
	*f = flexString(trimmed)
	return nil
}

func (f flexString) String() string {
	return string(f)
}

type castleSearchRow struct {
	ID                flexString `json:"id"`
	Title             string     `json:"title"`
	MovieType         int        `json:"movieType"`
	MovieTypeName     string     `json:"movieTypeName"`
	PublishTime       flexString `json:"publishTime"`
	BriefIntroduction string     `json:"briefIntroduction"`
	Countries         []string   `json:"countries"`
	Languages         []string   `json:"languages"`
}

type castleTrack struct {
	Abbreviate string     `json:"abbreviate"`
	Title      string     `json:"title"`
	LanguageID flexString `json:"languageId"`
}

type castleEpisode struct {
	ID     flexString    `json:"id"`
	Number int           `json:"number"`
	Title  string        `json:"title"`
	Tracks []castleTrack `json:"tracks"`
}

type castleSeason struct {
	Number  int        `json:"number"`
	MovieID flexString `json:"movieId"`
}

type castleDetailsData struct {
	ID       flexString      `json:"id"`
	Title    string          `json:"title"`
	Episodes []castleEpisode `json:"episodes"`
	Seasons  []castleSeason  `json:"seasons"`
}

type castleSubtitleItem struct {
	URL   string `json:"url"`
	Title string `json:"title"`
	Lang  string `json:"lang"`
}

type castleVideoData struct {
	VideoURL  string               `json:"videoUrl"`
	IsPreview bool                 `json:"isPreview"`
	Subtitles []castleSubtitleItem `json:"subtitles"`
}

func (p *CastleProvider) baseDomain() string {
	return strings.TrimRight(model.GetProviderURL("castle_domain", "https://api.hlowb.com"), "/")
}

func (p *CastleProvider) defaultHeaders() map[string]string {
	base := p.baseDomain()
	return map[string]string{
		"User-Agent":      "okhttp/4.9.3",
		"Accept":          "application/json",
		"Accept-Language": "en-US,en;q=0.9",
		"Referer":         base,
	}
}

func (p *CastleProvider) getSecurityKey(ctx context.Context, forceRefresh bool) (string, error) {
	if !forceRefresh {
		p.secKeyMu.RLock()
		if p.secKey != "" && time.Since(p.secKeyTime) < 30*time.Minute {
			k := p.secKey
			p.secKeyMu.RUnlock()
			return k, nil
		}
		p.secKeyMu.RUnlock()
	}

	endpoint := fmt.Sprintf("%s/v0.1/system/getSecurityKey/1?channel=IndiaA&clientType=1&lang=en-US", p.baseDomain())
	req, err := http.NewRequestWithContext(ctx, "GET", endpoint, nil)
	if err != nil {
		return "", err
	}
	for k, v := range p.defaultHeaders() {
		req.Header.Set(k, v)
	}

	resp, err := p.client.Do(req)
	if err != nil {
		return "", err
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return "", fmt.Errorf("castle security key HTTP %d", resp.StatusCode)
	}

	var parsed struct {
		Code int    `json:"code"`
		Data string `json:"data"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&parsed); err != nil {
		return "", fmt.Errorf("castle security key decode: %w", err)
	}
	if strings.TrimSpace(parsed.Data) == "" {
		return "", fmt.Errorf("castle empty security key (code %d)", parsed.Code)
	}

	p.secKeyMu.Lock()
	p.secKey = strings.TrimSpace(parsed.Data)
	p.secKeyTime = time.Now()
	p.secKeyMu.Unlock()

	return parsed.Data, nil
}

func decodeBase64Flexible(s string) ([]byte, error) {
	cleaned := strings.TrimSpace(s)
	if b, err := base64.StdEncoding.DecodeString(cleaned); err == nil {
		return b, nil
	}
	return base64.RawStdEncoding.DecodeString(strings.TrimRight(cleaned, "="))
}

func decryptCastlePayload(rawBody []byte, secKeyB64 string) ([]byte, error) {
	trimmed := strings.TrimSpace(string(rawBody))
	if trimmed == "" {
		return nil, fmt.Errorf("empty castle response")
	}

	cipherB64 := trimmed
	if strings.HasPrefix(trimmed, "{") {
		var envelope struct {
			Code int             `json:"code"`
			Msg  string          `json:"msg"`
			Data json.RawMessage `json:"data"`
		}
		if err := json.Unmarshal([]byte(trimmed), &envelope); err == nil {
			dataTrimmed := strings.TrimSpace(string(envelope.Data))
			if strings.HasPrefix(dataTrimmed, "{") || strings.HasPrefix(dataTrimmed, "[") {
				// Already plain JSON
				return []byte(trimmed), nil
			}
			var asStr string
			if err := json.Unmarshal(envelope.Data, &asStr); err == nil && asStr != "" {
				cipherB64 = asStr
			} else if envelope.Code != 0 && envelope.Code != 200 {
				return nil, fmt.Errorf("castle API error %d: %s", envelope.Code, envelope.Msg)
			}
		}
	} else if strings.HasPrefix(trimmed, "\"") {
		var unquoted string
		if err := json.Unmarshal([]byte(trimmed), &unquoted); err == nil {
			cipherB64 = unquoted
		}
	}

	secBytes, err := decodeBase64Flexible(secKeyB64)
	if err != nil {
		return nil, fmt.Errorf("castle key base64 decode: %w", err)
	}
	keyMaterial := append(secBytes, []byte("T!BgJB")...)
	key16 := make([]byte, 16)
	copy(key16, keyMaterial)

	cipherBytes, err := decodeBase64Flexible(cipherB64)
	if err != nil {
		return nil, fmt.Errorf("castle payload base64 decode: %w", err)
	}
	if len(cipherBytes) == 0 || len(cipherBytes)%aes.BlockSize != 0 {
		return nil, fmt.Errorf("castle invalid cipher length %d", len(cipherBytes))
	}

	block, err := aes.NewCipher(key16)
	if err != nil {
		return nil, err
	}

	plain := make([]byte, len(cipherBytes))
	cipher.NewCBCDecrypter(block, key16).CryptBlocks(plain, cipherBytes)

	padLen := int(plain[len(plain)-1])
	if padLen < 1 || padLen > aes.BlockSize || padLen > len(plain) {
		return nil, fmt.Errorf("castle invalid PKCS7 padding %d", padLen)
	}
	for i := len(plain) - padLen; i < len(plain); i++ {
		if int(plain[i]) != padLen {
			return nil, fmt.Errorf("castle corrupted PKCS7 padding")
		}
	}
	return plain[:len(plain)-padLen], nil
}

func (p *CastleProvider) doDecryptedRequest(ctx context.Context, method, endpoint string, body []byte) ([]byte, error) {
	secKey, err := p.getSecurityKey(ctx, false)
	if err != nil {
		return nil, err
	}

	for attempt := 0; attempt < 2; attempt++ {
		var bodyReader io.Reader
		if len(body) > 0 {
			bodyReader = bytes.NewReader(body)
		}
		req, err := http.NewRequestWithContext(ctx, method, endpoint, bodyReader)
		if err != nil {
			return nil, err
		}
		for k, v := range p.defaultHeaders() {
			req.Header.Set(k, v)
		}
		if method == "POST" {
			req.Header.Set("Content-Type", "application/json; charset=utf-8")
		}

		resp, err := p.client.Do(req)
		if err != nil {
			return nil, err
		}
		raw, readErr := io.ReadAll(resp.Body)
		resp.Body.Close()
		if readErr != nil {
			return nil, readErr
		}
		if resp.StatusCode >= 400 {
			return nil, fmt.Errorf("castle HTTP %d", resp.StatusCode)
		}

		plain, decErr := decryptCastlePayload(raw, secKey)
		if decErr == nil {
			return plain, nil
		}
		if attempt == 0 {
			secKey, err = p.getSecurityKey(ctx, true)
			if err != nil {
				return nil, decErr
			}
			continue
		}
		return nil, decErr
	}

	return nil, fmt.Errorf("castle request exhausted retries")
}

func buildCastleSearchQueries(title string) []string {
	reYear := regexp.MustCompile(`\b(19\d\d|20\d\d)\b`)
	reMultiSpace := regexp.MustCompile(`\s+`)

	noYear := strings.TrimSpace(reMultiSpace.ReplaceAllString(reYear.ReplaceAllString(title, ""), " "))
	baseTitle := noYear
	if baseTitle == "" {
		baseTitle = strings.TrimSpace(title)
	}

	reMovieTag := regexp.MustCompile(`(?i)\bthe movie\b|\bmovie\b`)
	noMovieTag := strings.TrimSpace(reMultiSpace.ReplaceAllString(strings.ReplaceAll(reMovieTag.ReplaceAllString(baseTitle, ""), ":", " "), " "))

	var candidates []string
	seen := make(map[string]bool)
	addCandidate := func(s string) {
		s = strings.TrimSpace(s)
		key := strings.ToLower(s)
		if s != "" && !seen[key] {
			seen[key] = true
			candidates = append(candidates, s)
		}
	}

	addCandidate(baseTitle)
	addCandidate(noMovieTag)

	if idx := strings.Index(baseTitle, ":"); idx > 2 {
		addCandidate(baseTitle[:idx])
	}
	if idx := strings.Index(strings.ToLower(baseTitle), " and "); idx > 2 {
		addCandidate(baseTitle[:idx])
	}
	addCandidate(title)

	return candidates
}

var (
	castleTokenRegex = regexp.MustCompile(`[a-z0-9]+`)
	castleYearRegex  = regexp.MustCompile(`\b(19\d\d|20\d\d)\b`)
)

func (p *CastleProvider) resolveTMDBHint(ctx context.Context, mediaID string) *castleTMDBHint {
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
		if h, valid := cached.(*castleTMDBHint); valid {
			return h
		}
	}

	hCtx, cancel := context.WithTimeout(ctx, 3*time.Second)
	defer cancel()

	apiKey := "844dba0bfd8f3a4f3799f6130ef9e335"
	if len(p.apiKeys) > 0 && p.apiKeys[0] != "" {
		apiKey = p.apiKeys[0]
	}
	endpoint := fmt.Sprintf("https://api.themoviedb.org/3/%s/%s?api_key=%s", mType, tmdbID, apiKey)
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
		Overview         string   `json:"overview"`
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
	hint := &castleTMDBHint{
		year:             yr,
		runtimeMinutes:   rtMin,
		releaseDate:      relDate,
		overview:         strings.TrimSpace(payload.Overview),
		originalLanguage: strings.ToLower(strings.TrimSpace(payload.OriginalLanguage)),
		originCountries:  payload.OriginCountry,
	}
	p.tmdbHint.Store(cacheKey, hint)
	return hint
}

func castleTokens(s string) []string {
	return castleTokenRegex.FindAllString(strings.ToLower(s), -1)
}

func extractCastleRowTime(row castleSearchRow) (time.Time, bool) {
	pub := strings.TrimSpace(row.PublishTime.String())
	if pub == "" {
		return time.Time{}, false
	}
	// Castle returns Unix epoch milliseconds as an integer (e.g. 1778839200000 = 2026-05-15).
	if ts, err := strconv.ParseInt(pub, 10, 64); err == nil {
		if ts >= 100000000000 {
			t := time.UnixMilli(ts).UTC()
			if t.Year() >= 1900 && t.Year() <= 2100 {
				return t, true
			}
		} else if ts >= 100000000 {
			t := time.Unix(ts, 0).UTC()
			if t.Year() >= 1900 && t.Year() <= 2100 {
				return t, true
			}
		}
	}
	if len(pub) >= 10 {
		if t, err := time.Parse("2006-01-02", pub[:10]); err == nil && t.Year() >= 1900 && t.Year() <= 2100 {
			return t, true
		}
	}
	return time.Time{}, false
}

func extractCastleRowYear(row castleSearchRow) int {
	if t, ok := extractCastleRowTime(row); ok {
		return t.Year()
	}
	pub := strings.TrimSpace(row.PublishTime.String())
	if len(pub) == 4 || (len(pub) > 4 && (pub[4] == '-' || pub[4] == '/' || pub[4] == 'T')) {
		if yr, err := strconv.Atoi(pub[:4]); err == nil && yr >= 1900 && yr <= 2100 {
			return yr
		}
	}
	if matches := castleYearRegex.FindAllString(row.Title, -1); len(matches) > 0 {
		if yr, err := strconv.Atoi(matches[len(matches)-1]); err == nil {
			return yr
		}
	}
	return 0
}

// classifyCastleRowMediaType determines whether a Castle search row represents a movie or TV series.
// Castle uses movieType=2 ("Movies") for films and movieType=1 ("TV shows") for series.
func classifyCastleRowMediaType(row castleSearchRow) (isRowMovie bool, known bool) {
	typeName := strings.ToLower(strings.TrimSpace(row.MovieTypeName))
	if typeName != "" {
		if strings.Contains(typeName, "movie") || strings.Contains(typeName, "film") {
			return true, true
		}
		if strings.Contains(typeName, "tv") || strings.Contains(typeName, "series") || strings.Contains(typeName, "show") || strings.Contains(typeName, "drama") {
			return false, true
		}
	}
	if row.MovieType == 2 {
		return true, true
	}
	if row.MovieType == 1 {
		return false, true
	}
	return false, false
}

func castleOverviewOverlapScore(tmdbOverview, castleIntro string) int {
	if strings.TrimSpace(tmdbOverview) == "" || strings.TrimSpace(castleIntro) == "" {
		return 0
	}
	stop := map[string]bool{
		"that": true, "with": true, "from": true, "this": true, "their": true,
		"about": true, "into": true, "after": true, "when": true, "they": true,
		"have": true, "will": true, "been": true, "find": true, "finds": true,
		"more": true, "than": true, "what": true, "where": true, "which": true,
		"while": true, "them": true, "only": true, "soon": true,
	}
	tokenize := func(s string) map[string]bool {
		out := make(map[string]bool)
		for _, tok := range castleTokens(s) {
			if len(tok) >= 4 && !stop[tok] {
				out[tok] = true
			}
		}
		return out
	}
	a := tokenize(tmdbOverview)
	b := tokenize(castleIntro)
	if len(a) == 0 || len(b) == 0 {
		return 0
	}
	shared := 0
	for tok := range a {
		if b[tok] {
			shared++
		}
	}
	if shared == 0 {
		return 0
	}
	denom := len(a)
	if len(b) < denom {
		denom = len(b)
	}
	return int((float64(shared) / float64(denom)) * 240.0)
}

func castleCountryMatchesCode(countries []string, isoCode string) bool {
	iso := strings.ToUpper(strings.TrimSpace(isoCode))
	for _, c := range countries {
		cn := strings.ToLower(strings.TrimSpace(c))
		switch iso {
		case "US":
			if strings.Contains(cn, "united states") || cn == "usa" {
				return true
			}
		case "GB":
			if strings.Contains(cn, "united kingdom") || cn == "uk" {
				return true
			}
		case "KR":
			if strings.Contains(cn, "korea") {
				return true
			}
		case "JP":
			if strings.Contains(cn, "japan") {
				return true
			}
		case "PH":
			if strings.Contains(cn, "philippines") {
				return true
			}
		case "TH":
			if strings.Contains(cn, "thailand") {
				return true
			}
		case "CN", "TW", "HK":
			if strings.Contains(cn, "china") || strings.Contains(cn, "taiwan") || strings.Contains(cn, "hong kong") {
				return true
			}
		case "ID":
			if strings.Contains(cn, "indonesia") {
				return true
			}
		case "IN":
			if strings.Contains(cn, "india") {
				return true
			}
		case "ES":
			if strings.Contains(cn, "spain") {
				return true
			}
		case "FR":
			if strings.Contains(cn, "france") {
				return true
			}
		case "DE":
			if strings.Contains(cn, "germany") {
				return true
			}
		}
	}
	return false
}

func scoreCastleRow(row castleSearchRow, rawQuery string, isMovie bool) int {
	return scoreCastleRowWithHint(row, rawQuery, nil, 0, isMovie)
}

func scoreCastleRowWithYear(row castleSearchRow, rawQuery string, expectedYear int, isMovie bool) int {
	return scoreCastleRowWithHint(row, rawQuery, nil, expectedYear, isMovie)
}

func scoreCastleRowWithHint(row castleSearchRow, rawQuery string, hint *castleTMDBHint, expectedYear int, isMovie bool) int {
	queryYear := expectedYear
	if queryYear == 0 && hint != nil && hint.year > 0 {
		queryYear = hint.year
	}
	if queryYear == 0 {
		if matches := castleYearRegex.FindAllString(rawQuery, -1); len(matches) > 0 {
			queryYear, _ = strconv.Atoi(matches[len(matches)-1])
		}
	}
	queryTokens := castleTokens(castleYearRegex.ReplaceAllString(rawQuery, " "))
	rowTokens := castleTokens(castleYearRegex.ReplaceAllString(row.Title, " "))
	if len(queryTokens) == 0 || len(rowTokens) == 0 {
		return -1000
	}

	rowJoined := strings.Join(rowTokens, " ")
	queryJoined := strings.Join(queryTokens, " ")

	// Reject behind-the-scenes / bloopers / trailers unless explicitly searched
	for _, junk := range []string{"ng shuu", "making of", "behind the scenes", "trailer", "teaser", "featurette"} {
		if strings.Contains(rowJoined, junk) && !strings.Contains(queryJoined, junk) {
			return -1000
		}
	}

	// Strictly enforce movie vs TV series media type match when known
	rowIsMovie, typeKnown := classifyCastleRowMediaType(row)
	if typeKnown && rowIsMovie != isMovie {
		return -1000
	}

	// Ignore filler words ("the", "movie") when checking content tokens
	sigQuery := make([]string, 0, len(queryTokens))
	for _, tok := range queryTokens {
		if tok == "the" || tok == "movie" {
			continue
		}
		sigQuery = append(sigQuery, tok)
	}
	if len(sigQuery) == 0 {
		sigQuery = queryTokens
	}

	rawNoYear := strings.TrimSpace(castleYearRegex.ReplaceAllString(rawQuery, ""))
	hasColon := strings.Contains(rawNoYear, ":")
	var subtitleTokens []string
	if hasColon {
		if colonIdx := strings.Index(rawNoYear, ":"); colonIdx >= 0 {
			for _, st := range castleTokens(rawNoYear[colonIdx+1:]) {
				if st != "the" && st != "a" && st != "an" && st != "of" && st != "in" && st != "and" && st != "movie" {
					subtitleTokens = append(subtitleTokens, st)
				}
			}
		}
	}

	rowSet := make(map[string]bool, len(rowTokens))
	for _, t := range rowTokens {
		rowSet[t] = true
	}
	querySet := make(map[string]bool, len(sigQuery))
	for _, t := range sigQuery {
		querySet[t] = true
	}

	// Enforce 100% token presence for 2-word titles (e.g. "Avengers Doomsday", "Ang Probinsyano")
	// and require every colon-subtitle keyword (and >=75% overall tokens) when ':' is present.
	if len(sigQuery) <= 2 {
		for _, qt := range sigQuery {
			if !rowSet[qt] {
				return -1000
			}
		}
	} else if hasColon {
		for _, st := range subtitleTokens {
			if !rowSet[st] {
				return -1000
			}
		}
	}

	score := 0
	if rowJoined == queryJoined {
		score += 350
	} else if rowJoined == strings.Join(sigQuery, " ") {
		score += 320
	}

	matched := 0
	for _, qt := range sigQuery {
		if rowSet[qt] {
			matched++
			score += 65
		} else {
			score -= 40
		}
	}
	if len(sigQuery) >= 3 && hasColon {
		minReq := int(float64(len(sigQuery))*0.75 + 0.9999)
		if matched < minReq {
			return -1000
		}
	}
	if matched == len(sigQuery) {
		score += 120
	}

	for _, rt := range rowTokens {
		if !querySet[rt] && rt != "the" && rt != "movie" {
			score -= 10
		}
	}

	if typeKnown && rowIsMovie == isMovie {
		score += 60
	}

	rowYear := extractCastleRowYear(row)
	if queryYear > 0 && rowYear > 0 {
		diff := rowYear - queryYear
		if diff < 0 {
			diff = -diff
		}
		if isMovie && diff >= 2 {
			return -1000
		}
		if diff == 0 {
			score += 220
		} else if diff == 1 {
			score += 60
		} else {
			score -= 120
		}
	}

	if hint != nil {
		if !hint.releaseDate.IsZero() {
			if rowTime, ok := extractCastleRowTime(row); ok {
				days := rowTime.Sub(hint.releaseDate).Hours() / 24.0
				if days < 0 {
					days = -days
				}
				if days <= 45 {
					score += 140
				} else if days <= 120 {
					score += 60
				}
			}
		}
		score += castleOverviewOverlapScore(hint.overview, row.BriefIntroduction)
		if len(hint.originCountries) > 0 && len(row.Countries) > 0 {
			for _, oc := range hint.originCountries {
				if castleCountryMatchesCode(row.Countries, oc) {
					score += 100
					break
				}
			}
		}
		if hint.originalLanguage != "" && !isIndianOriginLang(hint.originalLanguage) && len(row.Languages) > 0 {
			hasOrigOrEn := false
			allIndian := true
			for _, l := range row.Languages {
				ll := strings.ToLower(strings.TrimSpace(l))
				if ll == "english" || ll == "en" || ll == hint.originalLanguage {
					hasOrigOrEn = true
				}
				if !isIndianRegionalCastleTrack(castleTrack{Title: ll}) {
					allIndian = false
				}
			}
			if hasOrigOrEn {
				score += 90
			} else if allIndian {
				score -= 90
			}
		}
	}

	return score
}

func (p *CastleProvider) searchRows(ctx context.Context, query string) ([]castleSearchRow, error) {
	endpoint := fmt.Sprintf(
		"%s/film-api/v1.1.0/movie/searchByKeyword?channel=IndiaA&clientType=1&keyword=%s&lang=en-US&mode=1&packageName=com.external.castle&page=1&size=15",
		p.baseDomain(),
		url.QueryEscape(query),
	)
	plain, err := p.doDecryptedRequest(ctx, "GET", endpoint, nil)
	if err != nil {
		return nil, err
	}

	var wrapped struct {
		Data struct {
			Rows []castleSearchRow `json:"rows"`
		} `json:"data"`
		Rows []castleSearchRow `json:"rows"`
	}
	if err := json.Unmarshal(plain, &wrapped); err != nil {
		return nil, fmt.Errorf("castle search parse: %w", err)
	}
	if len(wrapped.Data.Rows) > 0 {
		return wrapped.Data.Rows, nil
	}
	return wrapped.Rows, nil
}

func (p *CastleProvider) fetchMovieDetails(ctx context.Context, movieID string) (*castleDetailsData, error) {
	endpoint := fmt.Sprintf(
		"%s/film-api/v1.9.9/movie?channel=IndiaA&clientType=1&lang=en-US&movieId=%s&packageName=com.external.castle",
		p.baseDomain(),
		url.QueryEscape(movieID),
	)
	plain, err := p.doDecryptedRequest(ctx, "GET", endpoint, nil)
	if err != nil {
		return nil, err
	}

	var wrapped struct {
		Data *castleDetailsData `json:"data"`
		ID   flexString         `json:"id"`
	}
	if err := json.Unmarshal(plain, &wrapped); err != nil {
		return nil, fmt.Errorf("castle details parse: %w", err)
	}
	if wrapped.Data != nil {
		return wrapped.Data, nil
	}
	var direct castleDetailsData
	if err := json.Unmarshal(plain, &direct); err != nil {
		return nil, fmt.Errorf("castle direct details parse: %w", err)
	}
	return &direct, nil
}

func isIndianOriginLang(lang string) bool {
	switch strings.ToLower(strings.TrimSpace(lang)) {
	case "hi", "ta", "te", "ml", "kn", "mr", "bn", "pa", "gu", "or", "bho":
		return true
	default:
		return false
	}
}

func isIndianRegionalCastleTrack(t castleTrack) bool {
	abb := strings.ToLower(strings.TrimSpace(t.Abbreviate))
	title := strings.ToLower(strings.TrimSpace(t.Title))
	for _, token := range []string{
		"hi", "hin", "hindi", "ta", "tam", "tamil", "te", "tel", "telugu",
		"ml", "mal", "malayalam", "kn", "kan", "kannada", "mr", "mar", "marathi",
		"bn", "ben", "bengali", "pa", "pan", "punjabi", "gu", "guj", "gujarati", "bho", "bhojpuri",
	} {
		if abb == token || title == token || (len(token) >= 4 && strings.Contains(title, token)) {
			return true
		}
	}
	return false
}

func pickCastleTrack(tracks []castleTrack, preferredLang string) (languageID string, langLabel string) {
	id, lbl, _ := pickCastleTrackWithOrigin(tracks, preferredLang, "")
	return id, lbl
}

func pickCastleTrackWithOrigin(tracks []castleTrack, preferredLang string, originalLang string) (languageID string, langLabel string, ok bool) {
	if len(tracks) == 0 {
		return "1003", "Original", true
	}

	langAlias := map[string][]string{
		"en": {"en", "eng", "english", "orig"},
		"tl": {"tl", "fil", "tgl", "tagalog", "filipino"},
		"ko": {"ko", "kr", "kor", "korean"},
		"ja": {"ja", "jp", "jpn", "japanese"},
		"th": {"th", "tha", "thai"},
		"zh": {"zh", "cn", "cmn", "zho", "chi", "chinese", "mandarin", "cantonese"},
		"id": {"id", "in", "ind", "indonesian", "bahasa"},
		"vi": {"vi", "vie", "vietnamese"},
		"ms": {"ms", "msa", "may", "malay"},
		"es": {"es", "spa", "spanish"},
		"hi": {"hi", "hin", "hindi"},
		"fr": {"fr", "fra", "fre", "french"},
		"de": {"de", "ger", "deu", "german"},
		"pt": {"pt", "por", "portuguese"},
		"it": {"it", "ita", "italian"},
	}

	matchAlias := func(t castleTrack, target string) bool {
		abb := strings.ToLower(strings.TrimSpace(t.Abbreviate))
		title := strings.ToLower(strings.TrimSpace(t.Title))
		if target == "" {
			return false
		}
		if aliases, ok := langAlias[target]; ok {
			for _, a := range aliases {
				if abb == a || title == a || (len(a) >= 4 && strings.Contains(title, a)) {
					return true
				}
			}
		}
		return abb == target || title == target || (len(target) >= 4 && strings.Contains(title, target))
	}

	trackLabel := func(t castleTrack, fallback string) string {
		if strings.TrimSpace(t.Title) != "" {
			return strings.TrimSpace(t.Title)
		}
		if strings.TrimSpace(t.Abbreviate) != "" {
			return strings.ToUpper(strings.TrimSpace(t.Abbreviate))
		}
		return fallback
	}

	// 1. Explicit dub language requested
	if preferredLang != "" {
		for _, t := range tracks {
			if matchAlias(t, strings.ToLower(preferredLang)) {
				return t.LanguageID.String(), trackLabel(t, strings.ToUpper(preferredLang)), true
			}
		}
	}

	// 2. Film's original language (e.g., tl/ko/ja/es)
	orig := strings.ToLower(strings.TrimSpace(originalLang))
	if orig != "" {
		for _, t := range tracks {
			if matchAlias(t, orig) {
				return t.LanguageID.String(), trackLabel(t, strings.ToUpper(orig)), true
			}
		}
	}

	// 3. English track
	for _, t := range tracks {
		if matchAlias(t, "en") {
			return t.LanguageID.String(), trackLabel(t, "English"), true
		}
	}

	// 4. Non-Indian fallback track (unless the film itself is Indian)
	allowIndian := isIndianOriginLang(orig)
	for _, t := range tracks {
		if allowIndian || !isIndianRegionalCastleTrack(t) {
			return t.LanguageID.String(), trackLabel(t, "Original"), true
		}
	}

	// 5. All tracks on Castle are Indian regional dubs for a non-Indian film -> fail over to next provider
	if orig != "" && !allowIndian {
		return "", "", false
	}

	first := tracks[0]
	langID := first.LanguageID.String()
	if langID == "" {
		langID = "1003"
	}
	return langID, trackLabel(first, "Original"), true
}

func (p *CastleProvider) fetchVideo(ctx context.Context, movieID, episodeID, languageID, resolution string) (*castleVideoData, error) {
	payload := map[string]string{
		"mode":           "1",
		"appMarket":      "GuanWang",
		"clientType":     "1",
		"woolUser":       "false",
		"apkSignKey":     "ED0955EB04E67A1D9F3305B95454FED485261475",
		"androidVersion": "13",
		"movieId":        movieID,
		"episodeId":      episodeID,
		"languageId":     languageID,
		"isNewUser":      "true",
		"resolution":     resolution,
		"packageName":    "com.external.castle",
	}
	bodyBytes, err := json.Marshal(payload)
	if err != nil {
		return nil, err
	}

	endpoint := fmt.Sprintf("%s/film-api/v2.0.1/movie/getVideo2?clientType=1&packageName=com.external.castle&channel=IndiaA&lang=en-US", p.baseDomain())
	plain, err := p.doDecryptedRequest(ctx, "POST", endpoint, bodyBytes)
	if err != nil {
		return nil, err
	}

	var wrapped struct {
		Data *castleVideoData `json:"data"`
	}
	if err := json.Unmarshal(plain, &wrapped); err != nil {
		return nil, fmt.Errorf("castle video parse: %w", err)
	}
	if wrapped.Data != nil {
		return wrapped.Data, nil
	}
	var direct castleVideoData
	if err := json.Unmarshal(plain, &direct); err != nil {
		return nil, fmt.Errorf("castle direct video parse: %w", err)
	}
	return &direct, nil
}

// SearchAndResolve searches Castle for the given title and returns verified playable sources + VTT subtitles.
func (p *CastleProvider) SearchAndResolve(ctx context.Context, mediaID, title string, season, episode int, preferredLang string) (*model.StreamResult, error) {
	if strings.TrimSpace(title) == "" {
		return nil, fmt.Errorf("castle: empty title")
	}
	if season < 1 {
		season = 1
	}
	if episode < 1 {
		episode = 1
	}

	cacheKey := fmt.Sprintf("castle|%s|%s|%d|%d|%s", strings.ToLower(strings.TrimSpace(mediaID)), strings.ToLower(strings.TrimSpace(title)), season, episode, strings.ToLower(preferredLang))
	if cached, ok := p.cache.Load(cacheKey); ok {
		if res, valid := cached.(*model.StreamResult); valid && res != nil && len(res.Sources) > 0 {
			return res, nil
		}
	}

	isMovie := !strings.Contains(strings.ToLower(mediaID), "-tv-") && !strings.HasPrefix(strings.ToLower(mediaID), "anime-")
	hint := p.resolveTMDBHint(ctx, mediaID)
	expectedYear := 0
	origLang := ""
	if hint != nil {
		expectedYear = hint.year
		origLang = hint.originalLanguage
	}
	queries := buildCastleSearchQueries(title)

	type rankedRow struct {
		row   castleSearchRow
		score int
	}
	var candidates []rankedRow
	seenIDs := make(map[string]bool)

	var searchErrs []string
	for _, q := range queries {
		rows, err := p.searchRows(ctx, q)
		if err != nil {
			searchErrs = append(searchErrs, err.Error())
			continue
		}
		for _, r := range rows {
			id := r.ID.String()
			if id == "" || seenIDs[id] {
				continue
			}
			sc := scoreCastleRowWithHint(r, title, hint, expectedYear, isMovie)
			if sc > 0 {
				seenIDs[id] = true
				candidates = append(candidates, rankedRow{row: r, score: sc})
			}
		}
		if len(candidates) > 0 {
			break
		}
	}

	if len(candidates) == 0 {
		if len(searchErrs) > 0 {
			return nil, fmt.Errorf("castle search failed: %s", searchErrs[0])
		}
		return nil, fmt.Errorf("castle: no matching title found for %q", title)
	}

	// Highest score first
	for i := 0; i < len(candidates); i++ {
		for j := i + 1; j < len(candidates); j++ {
			if candidates[j].score > candidates[i].score {
				candidates[i], candidates[j] = candidates[j], candidates[i]
			}
		}
	}

	headers := p.defaultHeaders()
	var lastErr error

	limit := len(candidates)
	if limit > 3 {
		limit = 3
	}
	for _, cand := range candidates[:limit] {
		movieID := cand.row.ID.String()
		details, err := p.fetchMovieDetails(ctx, movieID)
		if err != nil {
			lastErr = err
			continue
		}

		// Switch season if TV series specifies season > 1
		if season > 1 && len(details.Seasons) > 0 {
			for _, s := range details.Seasons {
				if s.Number == season && s.MovieID.String() != "" && s.MovieID.String() != movieID {
					if seasonDetails, sErr := p.fetchMovieDetails(ctx, s.MovieID.String()); sErr == nil && len(seasonDetails.Episodes) > 0 {
						movieID = s.MovieID.String()
						details = seasonDetails
					}
					break
				}
			}
		}

		if len(details.Episodes) == 0 {
			lastErr = fmt.Errorf("castle: movie %q has 0 episodes", cand.row.Title)
			continue
		}
		if isMovie && len(details.Episodes) > 2 {
			lastErr = fmt.Errorf("castle: rejecting multi-episode TV item %q (%d eps) for movie", cand.row.Title, len(details.Episodes))
			continue
		}

		targetEp := details.Episodes[0]
		if !isMovie && episode > 1 {
			for _, ep := range details.Episodes {
				if ep.Number == episode {
					targetEp = ep
					break
				}
			}
		}

		epID := targetEp.ID.String()
		if epID == "" {
			lastErr = fmt.Errorf("castle: empty episodeId for %q", cand.row.Title)
			continue
		}

		langID, langLabel, okTrack := pickCastleTrackWithOrigin(targetEp.Tracks, preferredLang, origLang)
		if !okTrack {
			lastErr = fmt.Errorf("castle: only Indian regional dubs available for non-Indian title %q", cand.row.Title)
			continue
		}

		var sources []model.Source
		var subtitles []model.Subtitle
		seenSubURL := make(map[string]bool)
		seenVideoURL := make(map[string]bool)

		// Collect both 720p HD (2) and 480p SD (1) so users can step down quality to save data
		for _, resAttempt := range []struct {
			code  string
			label string
		}{
			{code: "2", label: "720p HD"},
			{code: "1", label: "480p SD"},
		} {
			vData, err := p.fetchVideo(ctx, movieID, epID, langID, resAttempt.code)
			if err != nil {
				lastErr = err
				continue
			}
			if vData.IsPreview || strings.TrimSpace(vData.VideoURL) == "" {
				continue
			}
			if seenVideoURL[vData.VideoURL] {
				continue
			}
			if err := verifyPlayableStream(ctx, vData.VideoURL, headers, true); err != nil {
				lastErr = fmt.Errorf("castle stream unreachable: %w", err)
				continue
			}
			if hint != nil && hint.runtimeMinutes > 0 {
				if durSec, dErr := ProbeStreamDurationSeconds(ctx, vData.VideoURL, headers, true); dErr == nil && durSec > 0 {
					if !DurationMatchesExpected(durSec, hint.runtimeMinutes, isMovie) {
						lastErr = fmt.Errorf("castle stream duration %ds mismatches TMDB %dm for %q", durSec, hint.runtimeMinutes, cand.row.Title)
						continue
					}
				}
			}
			seenVideoURL[vData.VideoURL] = true

			sources = append(sources, model.Source{
				URL:     vData.VideoURL,
				Quality: fmt.Sprintf("%s (Castle • %s)", resAttempt.label, langLabel),
				IsM3U8:  true,
			})
			for _, s := range vData.Subtitles {
				subURL := strings.TrimSpace(s.URL)
				if subURL == "" || seenSubURL[subURL] {
					continue
				}
				seenSubURL[subURL] = true
				lbl := strings.TrimSpace(s.Title)
				if lbl == "" {
					lbl = strings.TrimSpace(s.Lang)
				}
				if lbl == "" {
					lbl = "Subtitles"
				}
				subtitles = append(subtitles, model.Subtitle{
					URL:  subURL,
					Lang: lbl,
				})
			}
		}

		if len(sources) > 0 {
			if len(subtitles) == 0 {
				subtitles = append(subtitles, model.Subtitle{URL: "", Lang: "English (Auto)"})
			}
			result := &model.StreamResult{
				Sources:   sources,
				Subtitles: subtitles,
				Headers:   headers,
			}
			p.cache.Store(cacheKey, result)
			return result, nil
		}
	}

	if lastErr != nil {
		return nil, lastErr
	}
	return nil, fmt.Errorf("castle: no playable stream returned for %q", title)
}

func parseEpisodeFromServerID(serverID string) (season int, episode int) {
	season = 1
	episode = 1
	reSE := regexp.MustCompile(`-s(\d+)-e(\d+)`)
	if m := reSE.FindStringSubmatch(serverID); len(m) == 3 {
		if s, err := strconv.Atoi(m[1]); err == nil && s > 0 {
			season = s
		}
		if e, err := strconv.Atoi(m[2]); err == nil && e > 0 {
			episode = e
		}
		return season, episode
	}
	reEp := regexp.MustCompile(`-ep(\d+)`)
	if m := reEp.FindStringSubmatch(serverID); len(m) == 2 {
		if e, err := strconv.Atoi(m[1]); err == nil && e > 0 {
			episode = e
		}
	}
	return season, episode
}
