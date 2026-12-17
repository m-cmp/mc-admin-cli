package rest

import "testing"

func TestMaskSecret(t *testing.T) {
	cases := map[string]string{
		"":                  "****",
		"short":             "****",
		"12345678":          "****",
		"eyJhbGciOiJSUzI1N": "eyJh****",
	}
	for in, want := range cases {
		if got := maskSecret(in); got != want {
			t.Errorf("maskSecret(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestMaskHeaderValue(t *testing.T) {
	cases := []struct{ name, value, want string }{
		{"Authorization", "Bearer eyJhbGciOiJSUzI1N", "Bearer eyJh****"},
		{"authorization", "Basic dXNlcjpwYXNzd29yZA==", "Basic dXNl****"},
		{"Proxy-Authorization", "Basic abc", "Basic ****"},
		{"Authorization", "rawtokenvalue-without-scheme", "rawt****"},
		{"Cookie", "session=abcdef0123456789; other=1", "sess****"},
		{"X-Api-Key", "k-1234567890", "k-12****"},
		{"X-Refresh-Token", "abc", "****"},
		{"X-Client-Secret", "0123456789abcdef", "0123****"},
		{"Content-Type", "application/json", "application/json"},
		{"Accept", "*/*", "*/*"},
	}
	for _, c := range cases {
		if got := maskHeaderValue(c.name, c.value); got != c.want {
			t.Errorf("maskHeaderValue(%q, %q) = %q, want %q", c.name, c.value, got, c.want)
		}
	}
}
