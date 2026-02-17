package main

import (
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestHandleExecuteCodeEmptyCode(t *testing.T) {
	s, _, _ := newTestServer()

	body := `{"code": "", "language": "csharp"}`
	req := httptest.NewRequest("POST", "/api/execute", strings.NewReader(body))
	req = addAuthContext(req, "user-1", "alice")
	w := httptest.NewRecorder()

	s.HandleExecuteCode(w, req)

	if w.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusBadRequest)
	}
}

func TestHandleExecuteCodeUnsupportedLanguage(t *testing.T) {
	s, _, _ := newTestServer()

	body := `{"code": "print('hi')", "language": "python"}`
	req := httptest.NewRequest("POST", "/api/execute", strings.NewReader(body))
	req = addAuthContext(req, "user-1", "alice")
	w := httptest.NewRecorder()

	s.HandleExecuteCode(w, req)

	if w.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusBadRequest)
	}

	var resp ErrorResponse
	json.NewDecoder(w.Body).Decode(&resp)
	if !strings.Contains(resp.Error, "unsupported language") {
		t.Errorf("error = %q, want 'unsupported language' mention", resp.Error)
	}
}

func TestHandleExecuteCodeBadJSON(t *testing.T) {
	s, _, _ := newTestServer()

	req := httptest.NewRequest("POST", "/api/execute", strings.NewReader("not json"))
	req = addAuthContext(req, "user-1", "alice")
	w := httptest.NewRecorder()

	s.HandleExecuteCode(w, req)

	if w.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusBadRequest)
	}
}

func TestHandleExecuteCodeAcceptsCSharpAliases(t *testing.T) {
	s, _, _ := newTestServer()

	// Test all three aliases: csharp, cs, c#
	aliases := []string{"csharp", "cs", "c#"}
	for _, lang := range aliases {
		body := `{"code": "Console.WriteLine(\"hello\");", "language": "` + lang + `"}`
		req := httptest.NewRequest("POST", "/api/execute", strings.NewReader(body))
		req = addAuthContext(req, "user-1", "alice")
		w := httptest.NewRecorder()

		s.HandleExecuteCode(w, req)

		// May fail if dotnet is not installed, which is OK
		// We just want to verify it doesn't return "unsupported language"
		if w.Code == http.StatusBadRequest {
			var resp ErrorResponse
			json.NewDecoder(w.Body).Decode(&resp)
			if strings.Contains(resp.Error, "unsupported language") {
				t.Errorf("language %q should be supported, got: %s", lang, resp.Error)
			}
		}
	}
}

func TestHandleExecuteCodeUnsupportedLanguages(t *testing.T) {
	s, _, _ := newTestServer()

	langs := []string{"ruby", "java", "rust", "go", ""}
	for _, lang := range langs {
		body := `{"code": "x", "language": "` + lang + `"}`
		req := httptest.NewRequest("POST", "/api/execute", strings.NewReader(body))
		req = addAuthContext(req, "user-1", "alice")
		w := httptest.NewRecorder()

		s.HandleExecuteCode(w, req)

		if w.Code != http.StatusBadRequest {
			t.Errorf("language %q: status = %d, want %d", lang, w.Code, http.StatusBadRequest)
		}
	}
}
