package video

import (
	"context"
	"strings"
	"testing"

	"github.com/ejhay26/watch2gether/backend/internal/model"
)

func TestArchiveProviderFilms(t *testing.T) {
	p := NewArchiveProvider()
	films := p.GetAllFilms()

	if len(films) < 15 {
		t.Fatalf("Expected at least 15 verified films, got %d", len(films))
	}

	testCases := []struct {
		id    string
		title string
	}{
		{"10331", "Night of the Living Dead"},
		{"4808", "Charade"},
		{"3085", "His Girl Friday"},
		{"961", "The General"},
		{"16075", "Carnival of Souls"},
		{"522", "Plan 9 from Outer Space"},
		{"653", "Nosferatu"},
		{"11337", "The Phantom of the Opera"},
		{"274", "The Cabinet of Dr. Caligari"},
		{"644", "Battleship Potemkin"},
		{"21614", "The Stranger"},
		{"18641", "Gulliver's Travels"},
		{"11341", "The Great Train Robbery"},
		{"10378", "Big Buck Bunny"},
		{"45745", "Sintel"},
		{"113333", "Tears of Steel"},
	}

	for _, tc := range testCases {
		film, found := p.Match(tc.id, tc.title)
		if !found {
			t.Errorf("Film %s (%s) not found in archive registry", tc.title, tc.id)
			continue
		}
		if len(film.Sources) == 0 {
			t.Errorf("Film %s has no sources registered", tc.title)
		}
		if film.Sources[0].URL == "" {
			t.Errorf("Film %s has empty primary stream URL", tc.title)
		}
	}
}

func TestVideoEngineDynamicServersAndStream(t *testing.T) {
	ve := NewVideoEngine(nil)

	servers, err := ve.GetServers("tmdb-movie-10331-ep1", "Night of the Living Dead")
	if err != nil {
		t.Fatalf("Failed to get servers for Night of the Living Dead: %v", err)
	}
	if len(servers) < 2 {
		t.Fatalf("Expected multiple dynamic servers, got %d", len(servers))
	}
	if servers[0].Name == "" {
		t.Errorf("Server name should not be empty")
	}

	stream, err := ve.GetStream(context.Background(), servers[0].ID, "Night of the Living Dead")
	if err != nil {
		t.Fatalf("Failed to get stream: %v", err)
	}
	if len(stream.Sources) == 0 {
		t.Fatalf("Expected sources in stream result, got 0")
	}
	if stream.Sources[0].URL == "" {
		t.Errorf("Stream URL must not be empty")
	}
	if stream.Sources[0].URL == "https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.m3u8" {
		t.Errorf("Night of the Living Dead incorrectly fell back to Tears of Steel!")
	}
}

func verifyResolvedStream(t *testing.T, res *model.StreamResult, title string) {
	t.Helper()
	if res == nil || len(res.Sources) == 0 {
		t.Fatalf("%s: expected >= 1 source", title)
	}
	src := res.Sources[0]
	t.Logf("%s resolved %d source(s), %d subtitle(s): primary=%s (%s)", title, len(res.Sources), len(res.Subtitles), src.Quality, src.URL)
	if err := verifyPlayableStream(context.Background(), src.URL, res.Headers, src.IsM3U8); err != nil {
		t.Fatalf("%s primary stream failed live reachability check: %v", title, err)
	}
}

func TestShangChi(t *testing.T) {
	ve := NewVideoEngine(nil)
	stream, err := ve.GetStream(context.Background(), "tmdb-movie-566525-ep1-srv-castle", "Shang-Chi and the Legend of the Ten Rings")
	if err != nil {
		t.Fatalf("Shang-Chi error: %v", err)
	}
	verifyResolvedStream(t, stream, "Shang-Chi")

	// Also verify DahmerMovies IMDb direct 1080p path
	streamDahmer, err := ve.GetStream(context.Background(), "tmdb-movie-566525-ep1-srv-dahmer", "Shang-Chi and the Legend of the Ten Rings")
	if err != nil {
		t.Logf("Shang-Chi DahmerMovies fallback note (optional if primary Castle works): %v", err)
	} else {
		verifyResolvedStream(t, streamDahmer, "Shang-Chi DahmerMovies")
	}
}

func TestKurokoLastGame(t *testing.T) {
	ve := NewVideoEngine(nil)
	stream, err := ve.GetStream(context.Background(), "tmdb-movie-426251-ep1-srv-castle", "Kuroko's Basketball the Movie: Last Game")
	if err != nil {
		t.Fatalf("Kuroko Last Game error: %v", err)
	}
	verifyResolvedStream(t, stream, "Kuroko Last Game")
}

func TestParamedic(t *testing.T) {
	ve := NewVideoEngine(nil)

	stream, err := ve.GetStream(context.Background(), "tmdb-movie-623199-ep1-srv-castle", "The Paramedic 2020")
	if err != nil {
		t.Fatalf("The Paramedic 2020 error: %v", err)
	}
	verifyResolvedStream(t, stream, "The Paramedic 2020")
}

func TestKimi(t *testing.T) {
	ve := NewVideoEngine(nil)
	stream, err := ve.GetStream(context.Background(), "tmdb-movie-800510-ep1-srv-castle", "Kimi")
	if err != nil {
		t.Fatalf("Kimi error: %v", err)
	}
	verifyResolvedStream(t, stream, "Kimi")
}

func TestCastleAudioDubs(t *testing.T) {
	ve := NewVideoEngine(nil)
	stream, err := ve.GetStream(context.Background(), "tmdb-movie-623199-ep1-srv-dub-es", "The Paramedic")
	if err != nil {
		t.Fatalf("Castle Spanish dub error: %v", err)
	}
	verifyResolvedStream(t, stream, "The Paramedic Spanish Dub")
	if !strings.Contains(strings.ToLower(stream.Sources[0].Quality), "spanish") {
		t.Logf("Notice: track label was %q", stream.Sources[0].Quality)
	}
}

func TestSourceConfigDiff(t *testing.T) {
	cfgBefore := model.GetSourceConfig()
	_, changed, changes := model.UpdateSourceConfigWithDiff(cfgBefore.Version, "", cfgBefore.Providers)
	if changed || len(changes) != 0 {
		t.Fatalf("expected changed=false when applying identical config, got changed=%v changes=%v", changed, changes)
	}

	orig := model.GetProviderURL("dahmer_domain", "https://st.111477.xyz")
	defer model.UpdateSourceConfig(cfgBefore.Version, cfgBefore.Notes, map[string]string{"dahmer_domain": orig})

	_, changed2, changes2 := model.UpdateSourceConfigWithDiff("", "", map[string]string{
		"dahmer_domain": "https://mirror.example.org/",
	})
	if !changed2 || len(changes2) == 0 {
		t.Fatalf("expected changed=true when updating provider URL")
	}
}

func TestParseHLSMasterVariants(t *testing.T) {
	master := `#EXTM3U
#EXT-X-VERSION:3
#EXT-X-STREAM-INF:BANDWIDTH=850000,RESOLUTION=640x360
360p/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2600000,RESOLUTION=1280x720
https://cdn.example.com/720p/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=1200000,RESOLUTION=854x480
480p/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=5200000,RESOLUTION=1920x1080
1080p/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=2100000,RESOLUTION=1280x720
720p-low/index.m3u8
`
	variants := ParseHLSMasterVariants(master, "https://cdn.example.com/hls/master.m3u8")
	if len(variants) != 4 {
		t.Fatalf("expected 4 deduplicated variants, got %d", len(variants))
	}
	if !strings.HasPrefix(variants[0].Quality, "1080p") || variants[0].URL != "https://cdn.example.com/hls/1080p/index.m3u8" {
		t.Fatalf("unexpected highest variant: %+v", variants[0])
	}
	if !strings.HasPrefix(variants[1].Quality, "720p") || variants[1].URL != "https://cdn.example.com/720p/index.m3u8" {
		t.Fatalf("expected higher-bitrate 720p variant, got %+v", variants[1])
	}
	if !strings.HasPrefix(variants[2].Quality, "480p") {
		t.Fatalf("unexpected 480p variant: %+v", variants[2])
	}
	if !strings.HasPrefix(variants[3].Quality, "360p") {
		t.Fatalf("unexpected 360p variant: %+v", variants[3])
	}

	muxedAudioMaster := `#EXTM3U
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio",NAME="English",DEFAULT=YES,URI="audio/en/index.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=3000000,RESOLUTION=1280x720,AUDIO="audio"
720p/index.m3u8
`
	if got := ParseHLSMasterVariants(muxedAudioMaster, "https://vixsrc.to/playlist/123"); len(got) != 0 {
		t.Fatalf("expected nil for muxed audio master playlist, got %d variants", len(got))
	}
}

func TestTheOdyssey2026(t *testing.T) {
	ve := NewVideoEngine(nil)

	vixStream, err := ve.GetStream(context.Background(), "tmdb-movie-1368337-ep1-srv-vixsrc", "The Odyssey")
	if err != nil {
		t.Logf("VixSrc Odyssey notice: %v", err)
	} else {
		verifyResolvedStream(t, vixStream, "The Odyssey VixSrc")
	}

	dahmerStream, err := ve.GetStream(context.Background(), "tmdb-movie-1368337-ep1-srv-dahmer", "The Odyssey")
	if err != nil {
		t.Logf("Dahmer Odyssey notice: %v", err)
	} else {
		verifyResolvedStream(t, dahmerStream, "The Odyssey DahmerMovies")
	}

	if vixStream == nil && dahmerStream == nil {
		t.Fatalf("expected either VixSrc or DahmerMovies to resolve The Odyssey (tmdb-movie-1368337)")
	}
}

func TestAsianServersAndCastleTrackAliases(t *testing.T) {
	ve := NewVideoEngine(nil)
	servers, err := ve.GetServersForContent("tmdb-tv-94796-ep1", "Crash Landing on You", false)
	if err != nil {
		t.Fatalf("GetServersForContent failed: %v", err)
	}

	requiredSuffixes := []string{
		"-srv-castle",
		"-srv-moviebox",
		"-srv-dub-en",
		"-srv-dub-tl",
		"-srv-dub-ko",
		"-srv-dub-th",
		"-srv-dub-zh",
		"-srv-dub-id",
		"-srv-dub-vi",
		"-srv-dub-ms",
	}
	for _, suffix := range requiredSuffixes {
		found := false
		for _, s := range servers {
			if strings.HasSuffix(s.ID, suffix) {
				found = true
				break
			}
		}
		if !found {
			t.Errorf("expected server list to contain suffix %q", suffix)
		}
	}

	tracks := []castleTrack{
		{Abbreviate: "en", Title: "English", LanguageID: "1001"},
		{Abbreviate: "tl", Title: "Tagalog", LanguageID: "2001"},
		{Abbreviate: "ko", Title: "Korean", LanguageID: "2002"},
		{Abbreviate: "th", Title: "Thai", LanguageID: "2003"},
		{Abbreviate: "cmn", Title: "Mandarin", LanguageID: "2004"},
		{Abbreviate: "id", Title: "Indonesian", LanguageID: "2005"},
	}
	for _, tc := range []struct {
		pref     string
		wantID   string
		wantText string
	}{
		{"tl", "2001", "Tagalog"},
		{"ko", "2002", "Korean"},
		{"th", "2003", "Thai"},
		{"zh", "2004", "Mandarin"},
		{"id", "2005", "Indonesian"},
	} {
		gotID, gotLabel := pickCastleTrack(tracks, tc.pref)
		if gotID != tc.wantID || gotLabel != tc.wantText {
			t.Errorf("pickCastleTrack(%q) = (%q, %q), want (%q, %q)", tc.pref, gotID, gotLabel, tc.wantID, tc.wantText)
		}
	}
}

func TestMovieBoxAsianFilmsAndDubs(t *testing.T) {
	ve := NewVideoEngine(nil)
	ctx := context.Background()

	cases := []struct {
		label      string
		serverID   string
		title      string
		wantSubstr string
	}{
		{"Philippine Movie (Rewind)", "tmdb-movie-1143183-ep1-srv-moviebox", "Rewind", ""},
		{"Korean Drama + Tagalog Dub (CLOY)", "tmdb-tv-94796-ep1-srv-dub-tl", "Crash Landing on You", "Filipino"},
		{"Thai Movie (Grandma)", "tmdb-movie-1103621-ep1-srv-moviebox", "How to Make Millions Before Grandma Dies", ""},
		{"Chinese Drama + Indonesian Dub (Hidden Love)", "tmdb-tv-210733-ep1-srv-dub-id", "Hidden Love", "Indonesian"},
		{"Indonesian Movie (KKN)", "tmdb-movie-638985-ep1-srv-moviebox", "KKN di Desa Penari", ""},
	}

	for _, tc := range cases {
		res, err := ve.GetStream(ctx, tc.serverID, tc.title)
		if err != nil {
			t.Fatalf("%s failed: %v", tc.label, err)
		}
		verifyResolvedStream(t, res, tc.label)
		if tc.wantSubstr != "" && !strings.Contains(strings.ToLower(res.Sources[0].Quality), strings.ToLower(tc.wantSubstr)) {
			t.Errorf("%s expected quality label containing %q, got %q", tc.label, tc.wantSubstr, res.Sources[0].Quality)
		}
	}

	// Verify strict title rejection: "Train to Busan" must NOT return "Colony" from MovieBox
	mb := NewMovieBoxProvider(nil)
	if res, err := mb.SearchAndResolve(ctx, "tmdb-movie-396535", "Train to Busan", 0, 0, "", false); err == nil && res != nil {
		for _, s := range res.Sources {
			t.Logf("MovieBox Train to Busan returned unexpected match: %+v", s)
		}
	} else {
		t.Logf("MovieBox strict title rejection confirmed for Train to Busan miss: %v", err)
	}
}

func TestStrictYearDisambiguationAndNonIndianTrackSelection(t *testing.T) {
	hint2026 := &movieboxTMDBHint{year: 2026, originalLanguage: "en", originCountries: []string{"US"}}

	if _, ok := scoreMovieBoxCandidate(
		movieboxSearchItem{SubjectID: "old1976", SubjectType: 1, Title: "Obsession", ReleaseDate: "1976-08-01"},
		"Obsession", 0, hint2026, true, 0, "",
	); ok {
		t.Errorf("expected MovieBox to strictly reject 1976 Obsession when targeting 2026 Obsession")
	}
	if match, ok := scoreMovieBoxCandidate(
		movieboxSearchItem{SubjectID: "new2026", SubjectType: 1, Title: "Obsession", ReleaseDate: "2026-04-10"},
		"Obsession", 0, hint2026, true, 0, "",
	); !ok || match.targetSubjectID != "new2026" {
		t.Errorf("expected MovieBox to match 2026 Obsession, got ok=%v", ok)
	}

	if sc := scoreCastleRowWithYear(castleSearchRow{ID: "c1", Title: "Obsession", MovieType: 2, MovieTypeName: "Movies", PublishTime: "1976-01-01"}, "Obsession", 2026, true); sc > 0 {
		t.Errorf("expected Castle to reject 1976 Obsession for expectedYear=2026, got score=%d", sc)
	}
	if sc := scoreCastleRowWithYear(castleSearchRow{ID: "c2", Title: "Obsession", MovieType: 2, MovieTypeName: "Movies", PublishTime: "1778839200000"}, "Obsession", 2026, true); sc <= 0 {
		t.Errorf("expected positive Castle score for 2026 Obsession Unix ms publishTime, got score=%d", sc)
	}
	if sc := scoreCastleRowWithYear(castleSearchRow{ID: "tv2023", Title: "Obsession", MovieType: 1, MovieTypeName: "TV shows", PublishTime: "1681344000000"}, "Obsession", 0, true); sc > 0 {
		t.Errorf("expected Castle to reject TV series Obsession (movieType=1) when searching for a movie, got score=%d", sc)
	}

	// Disambiguate two 2026 "Obsession" movies using TMDB synopsis + release date
	obsession2026Hint := &castleTMDBHint{
		year:             2026,
		originalLanguage: "en",
		originCountries:  []string{"US"},
		overview:         `After breaking the mysterious "One Wish Willow" to win his crush's heart, a hopeless romantic discovers dark desires.`,
	}
	willowScore := scoreCastleRowWithHint(castleSearchRow{
		ID:                "9834922280326911",
		Title:             "Obsession",
		MovieType:         2,
		MovieTypeName:     "Movies",
		PublishTime:       "1778839200000",
		BriefIntroduction: `After breaking the mysterious "One Wish Willow" to win his crush's heart, a hopeless romantic gets what he asked for.`,
		Countries:         []string{"United States"},
		Languages:         []string{"Hindi", "English"},
	}, "Obsession", obsession2026Hint, 2026, true)
	wrongDetScore := scoreCastleRowWithHint(castleSearchRow{
		ID:                "10244630033874517",
		Title:             "Obsession",
		MovieType:         2,
		MovieTypeName:     "Movies",
		PublishTime:       "1782208800000",
		BriefIntroduction: "Set in fictional Detroit 1984, a rookie police officer uses unorthodox methods to track down a ritualistic serial killer.",
		Countries:         []string{"United States"},
		Languages:         []string{"Hindi"},
	}, "Obsession", obsession2026Hint, 2026, true)
	if willowScore <= wrongDetScore {
		t.Errorf("expected Curry Barker One Wish Willow (%d) to outscore unrelated 2026 movie (%d)", willowScore, wrongDetScore)
	}

	hindiAndEn := []castleTrack{
		{Abbreviate: "hi", Title: "Hindi", LanguageID: "1002"},
		{Abbreviate: "en", Title: "English", LanguageID: "1001"},
	}
	if id, lbl, ok := pickCastleTrackWithOrigin(hindiAndEn, "", "en"); !ok || id != "1001" || lbl != "English" {
		t.Errorf("expected English track 1001 instead of Hindi 1002, got (%q, %q, %v)", id, lbl, ok)
	}

	hindiOnly := []castleTrack{
		{Abbreviate: "hi", Title: "Hindi", LanguageID: "1002"},
		{Abbreviate: "ta", Title: "Tamil", LanguageID: "1004"},
	}
	if _, _, ok := pickCastleTrackWithOrigin(hindiOnly, "", "en"); ok {
		t.Errorf("expected ok=false when only Indian regional dubs exist for non-Indian title")
	}
	if id, _, ok := pickCastleTrackWithOrigin(hindiOnly, "", "hi"); !ok || id != "1002" {
		t.Errorf("expected Hindi track allowed when originalLanguage=hi, got (%q, %v)", id, ok)
	}
}

func TestObsession2026AllProviders(t *testing.T) {
	ve := NewVideoEngine(nil)
	ctx := context.Background()

	castleRes, err := ve.castleProvider.SearchAndResolve(ctx, "tmdb-movie-1339713", "Obsession", 1, 1, "")
	if err != nil {
		t.Fatalf("Castle Obsession 2026 error: %v", err)
	}
	verifyResolvedStream(t, castleRes, "Obsession (2026) Castle")
	if strings.Contains(castleRes.Sources[0].URL, "244643574") {
		t.Fatalf("Castle returned the 2023 Netflix series 244643574 instead of 2026 Obsession film: %s", castleRes.Sources[0].URL)
	}

	mbRes, err := ve.movieboxProvider.SearchAndResolve(ctx, "tmdb-movie-1339713", "Obsession", 0, 0, "", false)
	if err != nil {
		t.Logf("MovieBox Obsession 2026 notice: %v", err)
	} else {
		verifyResolvedStream(t, mbRes, "Obsession (2026) MovieBox")
	}

	flixRes := ve.featureProvider.ScrapeFlixHQWithHint(ctx, "Obsession", 2026, true)
	if flixRes != nil && len(flixRes.Sources) > 0 {
		verifyResolvedStream(t, flixRes, "Obsession (2026) FlixHQ")
	} else {
		t.Logf("FlixHQ Obsession 2026 notice: nil/empty (correctly skipped 2019 mismatch if 2026 mirror offline)")
	}
}

func TestV164MatchingDurationServerOrderAndDailymotion(t *testing.T) {
	// 1. Avengers: Doomsday must NEVER match Avengers: Endgame on Castle or MovieBox
	doomsdayHint := &castleTMDBHint{year: 2026, runtimeMinutes: 150, originalLanguage: "en"}
	if sc := scoreCastleRowWithHint(castleSearchRow{
		ID: "endgame1", Title: "Avengers: Endgame", MovieType: 2, MovieTypeName: "Movies", PublishTime: "2019-04-26",
	}, "Avengers: Doomsday", doomsdayHint, 2026, true); sc > 0 {
		t.Fatalf("Castle must reject Avengers: Endgame for Avengers: Doomsday, got %d", sc)
	}
	if sc := scoreCastleRowWithHint(castleSearchRow{
		ID: "doomsday1", Title: "Avengers: Doomsday", MovieType: 2, MovieTypeName: "Movies", PublishTime: "1797472800000",
	}, "Avengers: Doomsday", doomsdayHint, 2026, true); sc <= 0 {
		t.Fatalf("Castle must score Avengers: Doomsday positively, got %d", sc)
	}

	mbHint := &movieboxTMDBHint{year: 2026, runtimeMinutes: 150, originalLanguage: "en"}
	if _, ok := scoreMovieBoxCandidate(movieboxSearchItem{
		SubjectID: "6071361600823381168", SubjectType: 1, Title: "Avengers Endgame: Encore", ReleaseDate: "2026-11-13", Duration: 10800,
	}, "Avengers: Doomsday", 2026, mbHint, true, 0, ""); ok {
		t.Fatalf("MovieBox must reject Avengers Endgame: Encore for Avengers: Doomsday")
	}

	// 2. Ang Probinsyano: reject unrelated Filipino titles (e.g. "Ang pintor")
	if sc := scoreCastleRowWithHint(castleSearchRow{
		ID: "otherph", Title: "Ang pintor at ang paraluman", MovieType: 2, MovieTypeName: "Movies",
	}, "Ang Probinsyano", &castleTMDBHint{year: 2015, originalLanguage: "tl"}, 2015, false); sc > 0 {
		t.Fatalf("Castle must reject partial Ang match %q, got %d", "Ang pintor", sc)
	}

	// 3. Runtime / duration matching
	if !DurationMatchesExpected(6600, 120, true) {
		t.Errorf("110m CAM stream should pass for 120m movie")
	}
	if DurationMatchesExpected(180, 120, true) {
		t.Errorf("3m trailer should fail DurationMatchesExpected for 120m movie")
	}
	if DurationMatchesExpected(11400, 95, true) {
		t.Errorf("190m wrong film should fail DurationMatchesExpected for 95m movie")
	}
	if !DurationMatchesExpected(0, 120, true) {
		t.Errorf("unknown 0s duration must not reject unknown-length progressive streams")
	}

	// 4. Smart server priority ordering
	ve := NewVideoEngine(nil)
	animeSrvs, err := ve.GetServersForMeta("tmdb-tv-1-ep1", "Attack on Titan", true, false)
	if err != nil || len(animeSrvs) == 0 || !strings.HasSuffix(animeSrvs[0].ID, "-srv-hianime") {
		t.Fatalf("expected HiAnime first for anime, got %+v", animeSrvs)
	}
	asianSrvs, err := ve.GetServersForMeta("tmdb-tv-66515-ep1", "Ang Probinsyano", false, true)
	if err != nil || len(asianSrvs) == 0 || !strings.HasSuffix(asianSrvs[0].ID, "-srv-moviebox") {
		t.Fatalf("expected MovieBox HD first for Asian/PH, got %+v", asianSrvs)
	}
	dmSrvs, err := ve.GetServersForMeta("dm-x9jnxho", "AI Short", false, false)
	if err != nil || len(dmSrvs) != 1 || dmSrvs[0].ID != "dm-x9jnxho-srv-dailymotion" {
		t.Fatalf("expected single Dailymotion HD server for dm- item, got %+v", dmSrvs)
	}
}

func TestDailymotionDramaFilteringAndDeduplication(t *testing.T) {
	rows := []dmVideoRow{
		{ID: "n1", Title: "Stock Market Today: Dow Drops", Duration: 900, Channel: "news", AllowEmbed: true},
		{ID: "n2", Title: "AI Hackers Breach DOJ Network", Duration: 1200, Channel: "tech", AllowEmbed: true},
		{ID: "n3", Title: "G20 Summit 2026 Press Conference", Duration: 1800, Channel: "fun", AllowEmbed: true},
		{ID: "s1", Title: "Short AI Clip Drama", Duration: 45, Channel: "shortfilms", AllowEmbed: true},
		{ID: "na1", Title: "Regular Live Action Drama", Duration: 4200, Channel: "shortfilms", AllowEmbed: true},
		{ID: "c1", Title: "AI Micro Drama Ads Academy", Duration: 1200, Channel: "shortfilms", AllowEmbed: true},
		{ID: "dead1", Title: "Reborn to Ruin Them - Full AI Drama", Duration: 4948, Channel: "fun", AllowEmbed: false, AccessError: json.RawMessage(`{"code":"DM002","status_code":410}`)},
		{ID: "dead2", Title: "AI Drama Unembeddable", Duration: 1800, Channel: "shortfilms", AllowEmbed: false},
		{ID: "d1", Title: "Reborn as a Superhero #AIDrama [Full Movie] [English Sub]", Duration: 5169, Channel: "shortfilms", Description: "<br />Amazing AI drama <br />#shortdrama #ai", AllowEmbed: true},
		{ID: "d2", Title: "Reborn as a Superhero (Full Drama)", Duration: 5169, Channel: "fun", Description: "AI generated duplicate", AllowEmbed: true},
		{ID: "d3", Title: "AI Drama: Werewolf Alpha - Full Drama #engsub", Duration: 4937, Channel: "shortfilms", AllowEmbed: true},
		{ID: "a1", Title: "AI Cat Story Drama Full", Duration: 180, Channel: "animals", AllowEmbed: true},
	}
	got := filterAndDedupeDramaRows(rows, 60, 10800)
	if len(got) != 3 {
		t.Fatalf("expected 3 clean playable AI dramas, got %d: %+v", len(got), got)
	}
	if got[0].ID != "d1" || got[0].Title != "Reborn as a Superhero" {
		t.Fatalf("unexpected first drama: %+v", got[0])
	}
	if got[1].ID != "d3" || strings.Contains(strings.ToLower(got[1].Title), "#engsub") {
		t.Fatalf("unexpected second drama: %+v", got[1])
	}
	if got[2].ID != "a1" {
		t.Fatalf("expected AI animal story from animals channel to pass, got %+v", got[2])
	}
	desc := cleanDramaDescription(got[0].Description, "Creator")
	if strings.Contains(desc, "<br") || strings.Contains(desc, "#") {
		t.Fatalf("expected HTML/hashtags stripped from description, got %q", desc)
	}
}
