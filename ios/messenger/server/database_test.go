package main

import (
	"testing"
	"time"
)

func newTestDB(t *testing.T) *Database {
	t.Helper()
	db, err := NewDatabase(":memory:")
	if err != nil {
		t.Fatalf("NewDatabase(:memory:) failed: %v", err)
	}
	t.Cleanup(func() { db.Close() })
	return db
}

func TestDatabaseCreateAndGetUser(t *testing.T) {
	db := newTestDB(t)

	user, err := db.CreateUser("alice", "hash123", "Alice")
	if err != nil {
		t.Fatalf("CreateUser: %v", err)
	}
	if user.Username != "alice" {
		t.Errorf("Username = %q, want %q", user.Username, "alice")
	}

	fetched, err := db.GetUserByUsername("alice")
	if err != nil {
		t.Fatalf("GetUserByUsername: %v", err)
	}
	if fetched.ID != user.ID {
		t.Errorf("ID mismatch: %q vs %q", fetched.ID, user.ID)
	}
	if fetched.Password != "hash123" {
		t.Errorf("Password = %q, want %q", fetched.Password, "hash123")
	}

	fetchedByID, err := db.GetUserByID(user.ID)
	if err != nil {
		t.Fatalf("GetUserByID: %v", err)
	}
	if fetchedByID.Username != "alice" {
		t.Errorf("Username = %q, want %q", fetchedByID.Username, "alice")
	}
}

func TestDatabaseCreateUserDuplicate(t *testing.T) {
	db := newTestDB(t)

	db.CreateUser("alice", "hash", "Alice")
	_, err := db.CreateUser("alice", "hash2", "Alice2")
	if err == nil {
		t.Error("Expected error for duplicate username")
	}
}

func TestDatabaseSearchUsers(t *testing.T) {
	db := newTestDB(t)

	db.CreateUser("alice", "hash", "Alice Wonder")
	db.CreateUser("bob", "hash", "Bob Builder")

	results, err := db.SearchUsers("alice")
	if err != nil {
		t.Fatalf("SearchUsers: %v", err)
	}
	if len(results) != 1 {
		t.Fatalf("len(results) = %d, want 1", len(results))
	}
	if results[0].Username != "alice" {
		t.Errorf("Username = %q, want %q", results[0].Username, "alice")
	}
}

func TestDatabaseSearchUsersExcludesAI(t *testing.T) {
	db := newTestDB(t)

	db.EnsureAIUsers()
	db.CreateUser("alice", "hash", "Alice")

	results, err := db.SearchUsers("ai")
	if err != nil {
		t.Fatalf("SearchUsers: %v", err)
	}
	// Should not include AI users
	for _, u := range results {
		if u.Username == "ai-openai" {
			t.Error("AI users should be excluded from search")
		}
	}
}

func TestDatabaseUpdateAvatar(t *testing.T) {
	db := newTestDB(t)

	user, _ := db.CreateUser("alice", "hash", "Alice")
	err := db.UpdateAvatar(user.ID, "/avatar.png")
	if err != nil {
		t.Fatalf("UpdateAvatar: %v", err)
	}

	fetched, _ := db.GetUserByID(user.ID)
	if fetched.AvatarURL != "/avatar.png" {
		t.Errorf("AvatarURL = %q, want %q", fetched.AvatarURL, "/avatar.png")
	}
}

func TestDatabaseRoomOperations(t *testing.T) {
	db := newTestDB(t)

	alice, _ := db.CreateUser("alice", "hash", "Alice")
	bob, _ := db.CreateUser("bob", "hash", "Bob")

	// Create room
	room, err := db.CreateRoom("TestRoom", false, alice.ID)
	if err != nil {
		t.Fatalf("CreateRoom: %v", err)
	}

	// Add members
	db.AddRoomMember(room.ID, alice.ID)
	db.AddRoomMember(room.ID, bob.ID)

	// Check membership
	if !db.IsRoomMember(room.ID, alice.ID) {
		t.Error("alice should be a member")
	}
	if !db.IsRoomMember(room.ID, bob.ID) {
		t.Error("bob should be a member")
	}

	// Get rooms
	rooms, err := db.GetUserRooms(alice.ID)
	if err != nil {
		t.Fatalf("GetUserRooms: %v", err)
	}
	if len(rooms) != 1 {
		t.Fatalf("len(rooms) = %d, want 1", len(rooms))
	}

	// Get members
	members, err := db.GetRoomMembers(room.ID)
	if err != nil {
		t.Fatalf("GetRoomMembers: %v", err)
	}
	if len(members) != 2 {
		t.Fatalf("len(members) = %d, want 2", len(members))
	}

	// Find 1-on-1 room
	found, err := db.FindOneOnOneRoom(alice.ID, bob.ID)
	if err != nil {
		t.Fatalf("FindOneOnOneRoom: %v", err)
	}
	if found.ID != room.ID {
		t.Errorf("found room %q, want %q", found.ID, room.ID)
	}
}

func TestDatabaseDeleteRoom(t *testing.T) {
	db := newTestDB(t)

	alice, _ := db.CreateUser("alice", "hash", "Alice")
	room, _ := db.CreateRoom("TestRoom", false, alice.ID)
	db.AddRoomMember(room.ID, alice.ID)
	db.CreateMessage(room.ID, alice.ID, "hello", "", "text")

	err := db.DeleteRoom(room.ID)
	if err != nil {
		t.Fatalf("DeleteRoom: %v", err)
	}

	rooms, _ := db.GetUserRooms(alice.ID)
	if len(rooms) != 0 {
		t.Error("Room should be deleted")
	}
}

func TestDatabaseMessageOperations(t *testing.T) {
	db := newTestDB(t)

	alice, _ := db.CreateUser("alice", "hash", "Alice")
	room, _ := db.CreateRoom("Chat", false, alice.ID)
	db.AddRoomMember(room.ID, alice.ID)

	// Create messages
	msg1, err := db.CreateMessage(room.ID, alice.ID, "Hello", "", "text")
	if err != nil {
		t.Fatalf("CreateMessage: %v", err)
	}
	if msg1.Content != "Hello" {
		t.Errorf("Content = %q, want %q", msg1.Content, "Hello")
	}
	if msg1.SenderName != "Alice" {
		t.Errorf("SenderName = %q, want %q", msg1.SenderName, "Alice")
	}

	db.CreateMessage(room.ID, alice.ID, "World", "", "text")

	// Get messages
	msgs, err := db.GetMessages(room.ID, 50, 0)
	if err != nil {
		t.Fatalf("GetMessages: %v", err)
	}
	if len(msgs) != 2 {
		t.Fatalf("len(msgs) = %d, want 2", len(msgs))
	}

	// Messages should be newest first
	if msgs[0].Content != "World" {
		t.Errorf("First message content = %q, want %q", msgs[0].Content, "World")
	}
}

func TestDatabaseDeleteMessagesBefore(t *testing.T) {
	db := newTestDB(t)

	alice, _ := db.CreateUser("alice", "hash", "Alice")
	room, _ := db.CreateRoom("Chat", false, alice.ID)
	db.AddRoomMember(room.ID, alice.ID)

	db.CreateMessage(room.ID, alice.ID, "old", "", "text")
	time.Sleep(10 * time.Millisecond)
	cutoff := time.Now()
	time.Sleep(10 * time.Millisecond)
	db.CreateMessage(room.ID, alice.ID, "new", "", "text")

	deleted, err := db.DeleteMessagesBefore(room.ID, cutoff)
	if err != nil {
		t.Fatalf("DeleteMessagesBefore: %v", err)
	}
	if deleted != 1 {
		t.Errorf("deleted = %d, want 1", deleted)
	}

	msgs, _ := db.GetMessages(room.ID, 50, 0)
	if len(msgs) != 1 {
		t.Fatalf("remaining = %d, want 1", len(msgs))
	}
	if msgs[0].Content != "new" {
		t.Errorf("remaining message = %q, want %q", msgs[0].Content, "new")
	}
}

func TestDatabaseMarkRead(t *testing.T) {
	db := newTestDB(t)

	alice, _ := db.CreateUser("alice", "hash", "Alice")
	room, _ := db.CreateRoom("Chat", false, alice.ID)
	db.AddRoomMember(room.ID, alice.ID)
	msg, _ := db.CreateMessage(room.ID, alice.ID, "test", "", "text")

	err := db.MarkRead(msg.ID, alice.ID)
	if err != nil {
		t.Fatalf("MarkRead: %v", err)
	}

	// Marking again should not error (INSERT OR IGNORE)
	err = db.MarkRead(msg.ID, alice.ID)
	if err != nil {
		t.Fatalf("MarkRead duplicate: %v", err)
	}
}

func TestDatabaseEnsureAIUsers(t *testing.T) {
	db := newTestDB(t)

	err := db.EnsureAIUsers()
	if err != nil {
		t.Fatalf("EnsureAIUsers: %v", err)
	}

	// Check AI users exist
	for _, id := range []string{"ai-openai", "ai-anthropic", "ai-gemini", "ai-grok", "ai-ollama"} {
		user, err := db.GetUserByID(id)
		if err != nil {
			t.Errorf("AI user %s not found: %v", id, err)
			continue
		}
		if !db.IsAIUser(user.ID) {
			t.Errorf("IsAIUser(%q) = false, want true", user.ID)
		}
	}

	// Calling again should not error
	err = db.EnsureAIUsers()
	if err != nil {
		t.Fatalf("EnsureAIUsers second call: %v", err)
	}
}

func TestDatabaseIsAIUser(t *testing.T) {
	db := newTestDB(t)

	if db.IsAIUser("ai-openai") != true {
		t.Error("ai-openai should be an AI user")
	}
	if db.IsAIUser("regular-user") != false {
		t.Error("regular-user should not be an AI user")
	}
}

func TestDatabaseGetMessagesWithLimit(t *testing.T) {
	db := newTestDB(t)

	alice, _ := db.CreateUser("alice", "hash", "Alice")
	room, _ := db.CreateRoom("Chat", false, alice.ID)
	db.AddRoomMember(room.ID, alice.ID)

	for i := 0; i < 10; i++ {
		db.CreateMessage(room.ID, alice.ID, "msg", "", "text")
	}

	msgs, _ := db.GetMessages(room.ID, 3, 0)
	if len(msgs) != 3 {
		t.Errorf("len(msgs) = %d, want 3", len(msgs))
	}

	msgs, _ = db.GetMessages(room.ID, 3, 5)
	if len(msgs) != 3 {
		t.Errorf("len(msgs) = %d, want 3", len(msgs))
	}
}
