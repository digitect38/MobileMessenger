package main

import (
	"bytes"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/gorilla/mux"
)

func TestHandleAddMember(t *testing.T) {
	s, store, _ := newTestServer()
	store.EnsureAIUsers()

	owner, _ := store.CreateUser("alice", "hash", "Alice")
	newMember, _ := store.CreateUser("bob", "hash", "Bob")
	room, _ := store.CreateRoom("Test Group", true, owner.ID)
	store.AddRoomMember(room.ID, owner.ID)

	body, _ := json.Marshal(AddMemberRequest{UserID: newMember.ID})
	req := httptest.NewRequest("POST", "/api/rooms/"+room.ID+"/members", bytes.NewReader(body))
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, owner.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleAddMember(w, req)

	if w.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d; body = %s", w.Code, http.StatusOK, w.Body.String())
	}

	// Verify member was added
	if !store.IsRoomMember(room.ID, newMember.ID) {
		t.Error("bob should be a member of the room")
	}
}

func TestHandleAddMemberBadJSON(t *testing.T) {
	s, store, _ := newTestServer()
	owner, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Test", true, owner.ID)
	store.AddRoomMember(room.ID, owner.ID)

	req := httptest.NewRequest("POST", "/api/rooms/"+room.ID+"/members", strings.NewReader("bad json"))
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, owner.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleAddMember(w, req)

	if w.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusBadRequest)
	}
}

func TestHandleAddMemberNotMember(t *testing.T) {
	s, store, _ := newTestServer()
	owner, _ := store.CreateUser("alice", "hash", "Alice")
	outsider, _ := store.CreateUser("bob", "hash", "Bob")
	target, _ := store.CreateUser("charlie", "hash", "Charlie")
	room, _ := store.CreateRoom("Test", true, owner.ID)
	store.AddRoomMember(room.ID, owner.ID)

	body, _ := json.Marshal(AddMemberRequest{UserID: target.ID})
	req := httptest.NewRequest("POST", "/api/rooms/"+room.ID+"/members", bytes.NewReader(body))
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, outsider.ID, "bob") // bob is not a member
	w := httptest.NewRecorder()

	s.HandleAddMember(w, req)

	if w.Code != http.StatusForbidden {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusForbidden)
	}
}

func TestHandleCreateRoomBadJSON(t *testing.T) {
	s, store, _ := newTestServer()
	user, _ := store.CreateUser("alice", "hash", "Alice")

	req := httptest.NewRequest("POST", "/api/rooms", strings.NewReader("not json"))
	req = addAuthContext(req, user.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleCreateRoom(w, req)

	if w.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusBadRequest)
	}
}

func TestHandleCreateGroupRoom(t *testing.T) {
	s, store, _ := newTestServer()
	alice, _ := store.CreateUser("alice", "hash", "Alice")
	bob, _ := store.CreateUser("bob", "hash", "Bob")
	charlie, _ := store.CreateUser("charlie", "hash", "Charlie")

	body, _ := json.Marshal(CreateRoomRequest{
		Name:    "Team Chat",
		IsGroup: true,
		Members: []string{bob.ID, charlie.ID},
	})
	req := httptest.NewRequest("POST", "/api/rooms", bytes.NewReader(body))
	req = addAuthContext(req, alice.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleCreateRoom(w, req)

	if w.Code != http.StatusCreated {
		t.Fatalf("status = %d, want %d; body = %s", w.Code, http.StatusCreated, w.Body.String())
	}

	var room ChatRoom
	json.NewDecoder(w.Body).Decode(&room)
	if room.Name != "Team Chat" {
		t.Errorf("name = %q, want %q", room.Name, "Team Chat")
	}
	if !room.IsGroup {
		t.Error("expected is_group to be true")
	}
}

func TestHandleGetMessagesPagination(t *testing.T) {
	s, store, _ := newTestServer()
	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Test", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)

	// Create 5 messages
	for i := 0; i < 5; i++ {
		store.CreateMessage(room.ID, user.ID, "msg", "", "text")
	}

	req := httptest.NewRequest("GET", "/api/rooms/"+room.ID+"/messages?limit=2&offset=0", nil)
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, user.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleGetMessages(w, req)

	if w.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusOK)
	}

	var msgs []Message
	json.NewDecoder(w.Body).Decode(&msgs)
	if len(msgs) != 2 {
		t.Errorf("got %d messages, want 2", len(msgs))
	}
}

func TestHandleSaveAIMessageWithMedia(t *testing.T) {
	s, store, _ := newTestServer()
	store.EnsureAIUsers()
	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("AI Chat", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)
	store.AddRoomMember(room.ID, "ai-openai")

	body := `{"sender_id": "ai-openai", "content": "Here is the image", "media_url": "/api/media/img.png"}`
	req := httptest.NewRequest("POST", "/api/rooms/"+room.ID+"/messages", strings.NewReader(body))
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, user.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleSaveAIMessage(w, req)

	if w.Code != http.StatusCreated {
		t.Fatalf("status = %d, want %d; body = %s", w.Code, http.StatusCreated, w.Body.String())
	}

	var msg Message
	json.NewDecoder(w.Body).Decode(&msg)
	if msg.MediaURL != "/api/media/img.png" {
		t.Errorf("media_url = %q, want %q", msg.MediaURL, "/api/media/img.png")
	}
}

func TestHandleSaveAIMessageBadJSON(t *testing.T) {
	s, store, _ := newTestServer()
	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Test", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)

	req := httptest.NewRequest("POST", "/api/rooms/"+room.ID+"/messages", strings.NewReader("bad"))
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, user.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleSaveAIMessage(w, req)

	if w.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusBadRequest)
	}
}

func TestHandleDeleteRoomDeletesMessages(t *testing.T) {
	s, store, _ := newTestServer()
	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Delete Me", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)
	store.CreateMessage(room.ID, user.ID, "test msg", "", "text")

	req := httptest.NewRequest("DELETE", "/api/rooms/"+room.ID, nil)
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, user.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleDeleteRoom(w, req)

	if w.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusOK)
	}

	// Messages should be gone too
	msgs, _ := store.GetMessages(room.ID, 50, 0)
	if len(msgs) != 0 {
		t.Errorf("expected 0 messages after room delete, got %d", len(msgs))
	}
}

func TestHandleSearchUsersPartialMatch(t *testing.T) {
	s, store, _ := newTestServer()
	store.CreateUser("alice", "hash", "Alice Wonderland")
	store.CreateUser("bob", "hash", "Bob Builder")
	store.CreateUser("charlie", "hash", "Charlie Chaplin")

	req := httptest.NewRequest("GET", "/api/users?q=ali", nil)
	req = addAuthContext(req, "x", "x")
	w := httptest.NewRecorder()

	s.HandleSearchUsers(w, req)

	if w.Code != http.StatusOK {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusOK)
	}

	var users []User
	json.NewDecoder(w.Body).Decode(&users)
	if len(users) != 1 {
		t.Fatalf("got %d users, want 1", len(users))
	}
	if users[0].Username != "alice" {
		t.Errorf("username = %q, want alice", users[0].Username)
	}
}

func TestHandleArchiveMessagesInvalidDate(t *testing.T) {
	s, store, _ := newTestServer()
	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Test", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)

	req := httptest.NewRequest("DELETE", "/api/rooms/"+room.ID+"/messages?before=not-a-date", nil)
	req = mux.SetURLVars(req, map[string]string{"id": room.ID})
	req = addAuthContext(req, user.ID, "alice")
	w := httptest.NewRecorder()

	s.HandleArchiveMessages(w, req)

	if w.Code != http.StatusBadRequest {
		t.Fatalf("status = %d, want %d", w.Code, http.StatusBadRequest)
	}
}
