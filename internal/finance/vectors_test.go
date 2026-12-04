package finance

import (
	"encoding/json"
	"os"
	"testing"
)

// The shared vectors are also checked by the web frontend and the iOS client.
type sharedVectors struct {
	Totals []struct {
		Entries []struct {
			AmountMinor string `json:"amount_minor"`
			Rate        string `json:"rate"`
		} `json:"entries"`
		TotalMinor string `json:"total_minor"`
		FitsInt64  bool   `json:"fits_int64"`
	} `json:"total_eur_minor"`
	Percent []struct {
		Current  int64   `json:"current,string"`
		Previous int64   `json:"previous,string"`
		BP       *string `json:"bp"`
	} `json:"change_percent_bp"`
}

func TestSharedMoneyVectors(t *testing.T) {
	raw, err := os.ReadFile("../../tests/fixtures/money-vectors.json")
	if err != nil {
		t.Fatal(err)
	}
	var v sharedVectors
	if err := json.Unmarshal(raw, &v); err != nil {
		t.Fatal(err)
	}
	if len(v.Totals) == 0 || len(v.Percent) == 0 {
		t.Fatal("vectors are empty")
	}
	for i, c := range v.Totals {
		entries := make([]Entry, 0, len(c.Entries))
		for _, e := range c.Entries {
			amount, err := ParseMinor(e.AmountMinor)
			if err != nil {
				t.Fatalf("total %d: amount %q: %v", i, e.AmountMinor, err)
			}
			rate, err := ParseRate(e.Rate)
			if err != nil {
				t.Fatalf("total %d: rate %q: %v", i, e.Rate, err)
			}
			entries = append(entries, Entry{Amount: amount, Rate: rate})
		}
		got, err := TotalEURMinor(entries)
		if !c.FitsInt64 {
			if err == nil {
				t.Errorf("total %d: expected an int64 overflow error, got %d", i, got)
			}
			continue
		}
		if err != nil {
			t.Fatalf("total %d: %v", i, err)
		}
		if want := c.TotalMinor; formatInt(got) != want {
			t.Errorf("total %d: got %d, want %s", i, got, want)
		}
	}
	for _, c := range v.Percent {
		got, ok := ChangePercentBasisPointsString(c.Current, c.Previous)
		if c.BP == nil {
			if ok {
				t.Errorf("percent %d→%d: got %s, want unavailable", c.Previous, c.Current, got)
			}
			continue
		}
		if !ok || got != *c.BP {
			t.Errorf("percent %d→%d: got %q, want %s", c.Previous, c.Current, got, *c.BP)
		}
	}
}

func formatInt(v int64) string {
	b, _ := json.Marshal(v)
	return string(b)
}
