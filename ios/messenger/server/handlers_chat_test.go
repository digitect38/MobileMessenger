package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/gorilla/mux"
)

// addAuthContext adds claims to the request context (simulates AuthMiddleware).
func addAuthContext(r *http.Request, userID, username string) *http.Request {
	claims := &Claims{UserID: userID, Username: username}
	ctx := context.WithValue(r.Context(), userContextKey, claims)
	return r.WithContext(ctx)
}

func TestHandleListRooms(t *testing.T) {
	s, store, _ := newTestServer()

	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("TestRoom", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)

	req := httptest.NewRequest("GET", "/api/rooms", nil)
	req = addAuthContext(req, user.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleListRooms(w, req)

	if w.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusOK)
	}

	var rooms []ChatRoom
	json.NewDecoder(w.Body).Decode(&rooms)
	if len(rooms) != 1 {
		t.Fatalf("len(rooms) = %d, want 1", len(rooms))
	}
	if rooms[0].Name != "TestRoom" {
		t.Errorf("room name = %q, want %q", rooms[0].Name, "TestRoom")
	}
}

func TestHandleListRoomsEmpty(t *testing.T) {
	s, store, _ := newTestServer()

	user, _ := store.CreateUser("alice", "hash", "Alice")

	req := httptest.NewRequest("GET", "/api/rooms", nil)
	req = addAuthContext(req, user.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleListRooms(w, req)

	if w.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusOK)
	}

	var rooms []ChatRoom
	json.NewDecoder(w.Body).Decode(&rooms)
	if len(rooms) != 0 {
		t.Fatalf("len(rooms) = %d, want 0", len(rooms))
	}
}

func TestHandleCreateRoom(t *testing.T) {
	s, store, _ := newTestServer()

	alice, _ := store.CreateUser("alice", "hash", "Alice")
	bob, _ := store.CreateUser("bob", "hash", "Bob")

	body := fmt.Sprintf(`{"name":"Chat","is_group":false,"members":["%s"]}`, bob.ID)
	req := httptest.NewRequest("POST", "/api/rooms", bytes.NewBufferString(body))
	req.Header.Set("Content-Type", "application/json")
	req = addAuthContext(req, alice.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleCreateRoom(w, req)

	if w.Code != http.StatusCreated {
		t.Fatalf("status = %d, want %d; body: %s", w.Code, http.StatusCreated, w.Body.String())
	}

	var room ChatRoom
	json.NewDecoder(w.Body).Decode(&room)
	if room.Name != "Chat" {
		t.Errorf("room name = %q, want %q", room.Name, "Chat")
	}
}

func TestHandleCreateRoomReusesExisting(t *testing.T) {
	s, store, _ := newTestServer()

	alice, _ := store.CreateUser("alice", "hash", "Alice")
	bob, _ := store.CreateUser("bob", "hash", "Bob")

	// Create existing 1-on-1 room
	existing, _ := store.CreateRoom("Chat", false, alice.ID)
	store.AddRoomMember(existing.ID, alice.ID)
	store.AddRoomMember(existing.ID, bob.ID)

	body := fmt.Sprintf(`{"name":"Chat","is_group":false,"members":["%s"]}`, bob.ID)
	req := httptest.NewRequest("POST", "/api/rooms", bytes.NewBufferString(body))
	req.Header.Set("Content-Type", "application/json")
	req = addAuthContext(req, alice.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleCreateRoom(w, req)

	if w.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusOK)
	}

	var room ChatRoom
	json.NewDecoder(w.Body).Decode(&room)
	if room.ID != existing.ID {
		t.Errorf("Expected reused room %s, got %s", existing.ID, room.ID)
	}
}

func TestHandleDeleteRoom(t *testing.T) {
	s, store, _ := newTestServer()

	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("TestRoom", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)

	req := httptest.NewRequest("DELETE", "/api/rooms/"+room.ID, nil)
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, user.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleDeleteRoom(w, req)

	if w.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusOK)
	}
}

func TestHandleDeleteRoomNotMember(t *testing.T) {
	s, store, _ := newTestServer()

	alice, _ := store.CreateUser("alice", "hash", "Alice")
	bob, _ := store.CreateUser("bob", "hash", "Bob")
	room, _ := store.CreateRoom("TestRoom", false, alice.ID)
	store.AddRoomMember(room.ID, alice.ID)

	req := httptest.NewRequest("DELETE", "/api/rooms/"+room.ID, nil)
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, bob.ID, "bob")
	w := httptest.NewRecorder()

	s.HandleDeleteRoom(w, req)

	if w.Code != http.StatusForbidden {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusForbidden)
	}
}

func TestHandleGetMessages(t *testing.T) {
	s, store, _ := newTestServer()

	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("TestRoom", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)
	store.CreateMessage(room.ID, user.ID, "Hello", "", "text")
	store.CreateMessage(room.ID, user.ID, "World", "", "text")

	req := httptest.NewRequest("GET", "/api/rooms/"+room.ID+"/messages", nil)
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, user.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleGetMessages(w, req)

	if w.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusOK)
	}

	var messages []Message
	json.NewDecoder(w.Body).Decode(&messages)
	if len(messages) != 2 {
		t.Fatalf("len(messages) = %d, want 2", len(messages))
	}
}

func TestHandleGetMessagesNotMember(t *testing.T) {
	s, store, _ := newTestServer()

	alice, _ := store.CreateUser("alice", "hash", "Alice")
	bob, _ := store.CreateUser("bob", "hash", "Bob")
	room, _ := store.CreateRoom("TestRoom", false, alice.ID)
	store.AddRoomMember(room.ID, alice.ID)

	req := httptest.NewRequest("GET", "/api/rooms/"+room.ID+"/messages", nil)
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, bob.ID, "bob")
	w := httptest.NewRecorder()

	s.HandleGetMessages(w, req)

	if w.Code != http.StatusForbidden {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusForbidden)
	}
}

func TestHandleSaveAIMessage(t *testing.T) {
	s, store, _ := newTestServer()
	store.EnsureAIUsers()

	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Chat", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)

	body := `{"sender_id":"ai-openai","content":"Hello from AI","media_url":""}`
	req := httptest.NewRequest("POST", "/api/rooms/"+room.ID+"/messages", bytes.NewBufferString(body))
	req.Header.Set("Content-Type", "application/json")
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, user.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleSaveAIMessage(w, req)

	if w.Code != http.StatusCreated {
		t.Fatalf("status = %d, want %d; body: %s", w.Code, http.StatusCreated, w.Body.String())
	}
}

func TestHandleSaveAIMessageRejectNonAISender(t *testing.T) {
	s, store, _ := newTestServer()

	alice, _ := store.CreateUser("alice", "hash", "Alice")
	bob, _ := store.CreateUser("bob", "hash", "Bob")
	room, _ := store.CreateRoom("Chat", false, alice.ID)
	store.AddRoomMember(room.ID, alice.ID)

	// Try to send as bob (neither alice nor an AI user)
	body := fmt.Sprintf(`{"sender_id":"%s","content":"fake"}`, bob.ID)
	req := httptest.NewRequest("POST", "/api/rooms/"+room.ID+"/messages", bytes.NewBufferString(body))
	req.Header.Set("Content-Type", "application/json")
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, alice.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleSaveAIMessage(w, req)

	if w.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusBadRequest)
	}
}

func TestHandleArchiveMessages(t *testing.T) {
	s, store, _ := newTestServer()

	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Chat", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)
	store.CreateMessage(room.ID, user.ID, "old msg", "", "text")

	before := time.Now().Add(time.Hour).UTC().Format(time.RFC3339)
	req := httptest.NewRequest("DELETE", "/api/rooms/"+room.ID+"/messages?before="+before, nil)
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, user.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleArchiveMessages(w, req)

	if w.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d; body: %s", w.Code, http.StatusOK, w.Body.String())
	}

	var resp map[string]interface{}
	json.NewDecoder(w.Body).Decode(&resp)
	deleted := int(resp["deleted"].(float64))
	if deleted != 1 {
		t.Errorf("deleted = %d, want 1", deleted)
	}
}

func TestHandleArchiveMessagesMissingBefore(t *testing.T) {
	s, store, _ := newTestServer()

	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Chat", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)

	req := httptest.NewRequest("DELETE", "/api/rooms/"+room.ID+"/messages", nil)
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, user.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleArchiveMessages(w, req)

	if w.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusBadRequest)
	}
}

func TestHandleAIStatus(t *testing.T) {
	s, _, _ := newTestServer()

	// No bot configured
	req := httptest.NewRequest("GET", "/api/ai/status", nil)
	w := httptest.NewRecorder()

	s.HandleAIStatus(w, req)

	if w.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusOK)
	}

	var resp map[string]interface{}
	json.NewDecoder(w.Body).Decode(&resp)
	if resp["chatgpt_enabled"] != false {
		t.Error("Expected chatgpt_enabled=false when no bot")
	}
}

func TestHandleAIStatusWithBot(t *testing.T) {
	s, store, _ := newTestServer()
	store.EnsureAIUsers()

	mockClient := &MockOpenAIClient{ChatResponse: "hi"}
	bot, err := NewBotWithClient(s, mockClient)
	if err != nil {
		t.Fatalf("Failed to create bot: %v", err)
	}
	s.bot = bot

	req := httptest.NewRequest("GET", "/api/ai/status", nil)
	w := httptest.NewRecorder()

	s.HandleAIStatus(w, req)

	var resp map[string]interface{}
	json.NewDecoder(w.Body).Decode(&resp)
	if resp["chatgpt_enabled"] != true {
		t.Error("Expected chatgpt_enabled=true with bot")
	}
	if resp["model"] != "gpt-test" {
		t.Errorf("model = %v, want gpt-test", resp["model"])
	}
}

func TestHandleSearchUsers(t *testing.T) {
	s, store, _ := newTestServer()

	store.CreateUser("alice", "hash", "Alice Wonder")
	store.CreateUser("bob", "hash", "Bob Builder")

	req := httptest.NewRequest("GET", "/api/users?q=alice", nil)
	req = addAuthContext(req, "some-user", "someone")
	w := httptest.NewRecorder()

	s.HandleSearchUsers(w, req)

	if w.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusOK)
	}

	var users []User
	json.NewDecoder(w.Body).Decode(&users)
	if len(users) != 1 {
		t.Fatalf("len(users) = %d, want 1", len(users))
	}
	if users[0].Username != "alice" {
		t.Errorf("username = %q, want %q", users[0].Username, "alice")
	}
}

func TestHandleSearchUsersNoQuery(t *testing.T) {
	s, _, _ := newTestServer()

	req := httptest.NewRequest("GET", "/api/users", nil)
	req = addAuthContext(req, "some-user", "someone")
	w := httptest.NewRecorder()

	s.HandleSearchUsers(w, req)

	if w.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusBadRequest)
	}
}
