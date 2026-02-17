package main

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestHandleRegister(t *testing.T) {
	s, _, _ := newTestServer()

	body := `{"username":"alice","password":"pass123","display_name":"Alice"}`
	req := httptest.NewRequest("POST", "/api/register", bytes.NewBufferString(body))
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()

	s.HandleRegister(w, req)

	if w.Code != http.StatusCreated {
		t.Fatalf("status = %d, want %d; body: %s", w.Code, http.StatusCreated, w.Body.String())
	}

	var resp LoginResponse
	if err := json.NewDecoder(w.Body).Decode(&resp); err != nil {
		t.Fatalf("Failed to decode response: %v", err)
	}
	if resp.Token == "" {
		t.Error("Expected non-empty token")
	}
	if resp.User.Username != "alice" {
		t.Errorf("Username = %q, want %q", resp.User.Username, "alice")
	}
	if resp.User.DisplayName != "Alice" {
		t.Errorf("DisplayName = %q, want %q", resp.User.DisplayName, "Alice")
	}
}

func TestHandleRegisterDuplicate(t *testing.T) {
	s, store, _ := newTestServer()

	hash, _ := HashPassword("pass123")
	store.CreateUser("alice", hash, "Alice")

	body := `{"username":"alice","password":"pass456","display_name":"Alice2"}`
	req := httptest.NewRequest("POST", "/api/register", bytes.NewBufferString(body))
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()

	s.HandleRegister(w, req)

	if w.Code != http.StatusConflict {
		t.Fatalf("status = %d, want %d; body: %s", w.Code, http.StatusConflict, w.Body.String())
	}
}

func TestHandleRegisterMissingFields(t *testing.T) {
	s, _, _ := newTestServer()

	body := `{"username":"","password":""}`
	req := httptest.NewRequest("POST", "/api/register", bytes.NewBufferString(body))
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()

	s.HandleRegister(w, req)

	if w.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusBadRequest)
	}
}

func TestHandleRegisterShortPassword(t *testing.T) {
	s, _, _ := newTestServer()

	body := `{"username":"alice","password":"abc"}`
	req := httptest.NewRequest("POST", "/api/register", bytes.NewBufferString(body))
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()

	s.HandleRegister(w, req)

	if w.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusBadRequest)
	}
}

func TestHandleLogin(t *testing.T) {
	s, store, _ := newTestServer()

	hash, _ := HashPassword("pass123")
	store.CreateUser("alice", hash, "Alice")

	body := `{"username":"alice","password":"pass123"}`
	req := httptest.NewRequest("POST", "/api/login", bytes.NewBufferString(body))
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()

	s.HandleLogin(w, req)

	if w.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d; body: %s", w.Code, http.StatusOK, w.Body.String())
	}

	var resp LoginResponse
	json.NewDecoder(w.Body).Decode(&resp)
	if resp.Token == "" {
		t.Error("Expected non-empty token")
	}
}

func TestHandleLoginWrongPassword(t *testing.T) {
	s, store, _ := newTestServer()

	hash, _ := HashPassword("pass123")
	store.CreateUser("alice", hash, "Alice")

	body := `{"username":"alice","password":"wrong"}`
	req := httptest.NewRequest("POST", "/api/login", bytes.NewBufferString(body))
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()

	s.HandleLogin(w, req)

	if w.Code != http.StatusUnauthorized {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusUnauthorized)
	}
}

func TestHandleLoginNonexistentUser(t *testing.T) {
	s, _, _ := newTestServer()

	body := `{"username":"nobody","password":"pass123"}`
	req := httptest.NewRequest("POST", "/api/login", bytes.NewBufferString(body))
	req.Header.Set("Content-Type", "application/json")
	w := httptest.NewRecorder()

	s.HandleLogin(w, req)

	if w.Code != http.StatusUnauthorized {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusUnauthorized)
	}
}
