package api

import "testing"

// 业务错误码由文案键派生：大写，点号与连字符换下划线 —— 键与码不会各改一半。
func TestErrorCode(t *testing.T) {
	cases := map[string]string{
		"auth.required":        "AUTH_REQUIRED",
		"asset.unknown":        "ASSET_UNKNOWN",
		"valid.password.short": "VALID_PASSWORD_SHORT",
		"library.query-long":   "LIBRARY_QUERY_LONG",
		"texture.png":          "TEXTURE_PNG",
	}
	for key, want := range cases {
		if got := errorCode(key); got != want {
			t.Errorf("errorCode(%q) = %q，想要 %q", key, got, want)
		}
	}
}
