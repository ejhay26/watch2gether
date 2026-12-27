package catalog

import (
	"context"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestExtractTMDBNumericID(t *testing.T) {
	id, isTV := ExtractTMDBNumericID("tmdb-tv-64710-s1-e1-gs1-ge1")
	if id != "64710" || !isTV {
		t.Fatalf("expected (64710, true), got (%q, %v)", id, isTV)
	}
	id, isTV = ExtractTMDBNumericID("tmdb-movie-1339713-srv-castle")
	if id != "1339713" || isTV {
		t.Fatalf("expected (1339713, false), got (%q, %v)", id, isTV)
	}
	if id, _ := ExtractTMDBNumericID("anime-noragami-1305"); id != "" {
		t.Fatalf("expected empty tmdb id for anime slug, got %q", id)
	}
}

func TestParseIntroDBAndAniSkipResponses(t *testing.T) {
	introPayload := []byte(`{
		"tmdb_id": 64710,
		"recap": [{"start_ms": 0, "end_ms": 0}],
		"intro": [{"start_ms": 202996, "end_ms": 293027}],
		"credits": [{"start_ms": 1345078, "end_ms": null}]
	}`)
	segs := parseIntroDBMediaResponse(introPayload)
	if len(segs) != 2 {
		t.Fatalf("expected 2 valid segments (skipping 0..0 recap stub), got %+v", segs)
	}
	if segs[0].Type != "intro" || segs[0].Label != "Skip Intro" || segs[0].StartSec < 202.9 || segs[0].EndSec > 293.1 {
		t.Fatalf("unexpected intro segment: %+v", segs[0])
	}
	if segs[1].Type != "credits" || segs[1].Label != "Skip Credits" || segs[1].EndSec != 0 {
		t.Fatalf("unexpected credits segment: %+v", segs[1])
	}

	aniPayload := []byte(`{
		"found": true,
		"results": [
			{"skipType": "op", "interval": {"startTime": 203.18, "endTime": 293.18}},
			{"skipType": "ed", "interval": {"startTime": 1363.75, "endTime": 1448.75}}
		]
	}`)
	aniSegs := parseAniSkipResponse(aniPayload)
	if len(aniSegs) != 2 || aniSegs[0].Type != "intro" || aniSegs[1].Type != "outro" {
		t.Fatalf("unexpected AniSkip parse result: %+v", aniSegs)
	}
}

func TestFetchSkipSegmentsMockHTTP(t *testing.T) {
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		switch r.URL.Path {
		case "/v2/media":
			_, _ = w.Write([]byte(`{"intro":[{"start_ms":85000,"end_ms":175000}]}`))
		case "/graphql":
			_, _ = w.Write([]byte(`{"data":{"Media":{"idMal":20507}}}`))
		case "/v2/skip-times/20507/2":
			_, _ = w.Write([]byte(`{"found":true,"results":[{"skipType":"op","interval":{"startTime":90,"endTime":180}}]}`))
		default:
			http.NotFound(w, r)
		}
	}))
	defer srv.Close()

	client := srv.Client()
	ctx := context.Background()

	idb := fetchTheIntroDBSegments(ctx, client, srv.URL, "1396", true, 1, 1)
	if len(idb) != 1 || idb[0].StartSec != 85 || idb[0].EndSec != 175 {
		t.Fatalf("expected mock IntroDB intro 85..175, got %+v", idb)
	}

	malID := resolveMALIDViaAniList(ctx, client, srv.URL+"/graphql", "Noragami")
	if malID != 20507 {
		t.Fatalf("expected malID=20507, got %d", malID)
	}
	ani := fetchAniSkipSegments(ctx, client, srv.URL, malID, 2, 1450)
	if len(ani) != 1 || ani[0].StartSec != 90 || ani[0].EndSec != 180 {
		t.Fatalf("expected mock AniSkip op 90..180, got %+v", ani)
	}
}
