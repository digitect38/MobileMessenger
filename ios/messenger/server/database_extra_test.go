package main

import (
	"testing"
	"time"
)

func TestDatabaseFindOneOnOneRoomSkipsGroupRooms(t *testing.T) {
	db := newTestDB(t)

	userA, _ := db.CreateUser("alice", "hash", "Alice")
	userB, _ := db.CreateUser("bob", "hash", "Bob")

	// Create a group room with both users
	group, _ := db.CreateRoom("Group", true, userA.ID)
	db.AddRoomMember(group.ID, userA.ID)
	db.AddRoomMember(group.ID, userB.ID)

	// FindOneOnOneRoom should not find the group room
	_, err := db.FindOneOnOneRoom(userA.ID, userB.ID)
	if err == nil {
		t.Error("should not find group room as 1-on-1")
	}

	// Now create a 1-on-1 room
	dm, _ := db.CreateRoom("DM", false, userA.ID)
	db.AddRoomMember(dm.ID, userA.ID)
	db.AddRoomMember(dm.ID, userB.ID)

	found, err := db.FindOneOnOneRoom(userA.ID, userB.ID)
	if err != nil {
		t.Fatalf("FindOneOnOneRoom failed: %v", err)
	}
	if found.ID != dm.ID {
		t.Errorf("found room %q, want %q", found.ID, dm.ID)
	}
}

func TestDatabaseGetMessagesOffset(t *testing.T) {
	db := newTestDB(t)
	user, _ := db.CreateUser("alice", "hash", "Alice")
	room, _ := db.CreateRoom("Test", false, user.ID)
	db.AddRoomMember(room.ID, user.ID)

	// Create 10 messages
	for i := 0; i < 10; i++ {
		db.CreateMessage(room.ID, user.ID, "msg", "", "text")
		time.Sleep(time.Millisecond) // ensure ordering
	}

	// Get with offset
	msgs, err := db.GetMessages(room.ID, 3, 5)
	if err != nil {
		t.Fatalf("GetMessages failed: %v", err)
	}
	if len(msgs) != 3 {
		t.Errorf("got %d messages, want 3", len(msgs))
	}
}

func TestDatabaseGetMessagesOffsetBeyondEnd(t *testing.T) {
	db := newTestDB(t)
	user, _ := db.CreateUser("alice", "hash", "Alice")
	room, _ := db.CreateRoom("Test", false, user.ID)
	db.AddRoomMember(room.ID, user.ID)

	db.CreateMessage(room.ID, user.ID, "only one", "", "text")

	msgs, err := db.GetMessages(room.ID, 50, 100)
	if err != nil {
		t.Fatalf("GetMessages failed: %v", err)
	}
	if len(msgs) != 0 {
		t.Errorf("got %d messages, want 0", len(msgs))
	}
}

func TestDatabaseDeleteMessagesBeforeKeepsLater(t *testing.T) {
	db := newTestDB(t)
	user, _ := db.CreateUser("alice", "hash", "Alice")
	room, _ := db.CreateRoom("Test", false, user.ID)
	db.AddRoomMember(room.ID, user.ID)

	db.CreateMessage(room.ID, user.ID, "old msg", "", "text")
	time.Sleep(10 * time.Millisecond)
	cutoff := time.Now()
	time.Sleep(10 * time.Millisecond)
	db.CreateMessage(room.ID, user.ID, "new msg", "", "text")

	deleted, err := db.DeleteMessagesBefore(room.ID, cutoff)
	if err != nil {
		t.Fatalf("DeleteMessagesBefore failed: %v", err)
	}
	if deleted != 1 {
		t.Errorf("deleted = %d, want 1", deleted)
	}

	remaining, _ := db.GetMessages(room.ID, 50, 0)
	if len(remaining) != 1 {
		t.Fatalf("remaining = %d, want 1", len(remaining))
	}
	if remaining[0].Content != "new msg" {
		t.Errorf("remaining msg = %q, want %q", remaining[0].Content, "new msg")
	}
}

func TestDatabaseCreateMessageWithMedia(t *testing.T) {
	db := newTestDB(t)
	user, _ := db.CreateUser("alice", "hash", "Alice")
	room, _ := db.CreateRoom("Test", false, user.ID)
	db.AddRoomMember(room.ID, user.ID)

	msg, err := db.CreateMessage(room.ID, user.ID, "look at this", "/api/media/img.png", "image")
	if err != nil {
		t.Fatalf("CreateMessage failed: %v", err)
	}
	if msg.MediaURL != "/api/media/img.png" {
		t.Errorf("media_url = %q", msg.MediaURL)
	}
	if msg.MessageType != "image" {
		t.Errorf("message_type = %q, want image", msg.MessageType)
	}
}

func TestDatabaseGetUserByIDNotFound(t *testing.T) {
	db := newTestDB(t)
	_, err := db.GetUserByID("nonexistent")
	if err == nil {
		t.Error("expected error for nonexistent user")
	}
}

func TestDatabaseGetUserByUsernameNotFound(t *testing.T) {
	db := newTestDB(t)
	_, err := db.GetUserByUsername("nobody")
	if err == nil {
		t.Error("expected error for nonexistent username")
	}
}

func TestDatabaseIsRoomMemberFalse(t *testing.T) {
	db := newTestDB(t)
	user, _ := db.CreateUser("alice", "hash", "Alice")
	room, _ := db.CreateRoom("Test", false, user.ID)
	// Don't add member

	if db.IsRoomMember(room.ID, user.ID) {
		t.Error("should not be a member")
	}
}

func TestDatabaseEnsureAIUsersIdempotent(t *testing.T) {
	db := newTestDB(t)

	// Call twice — should not error
	if err := db.EnsureAIUsers(); err != nil {
		t.Fatalf("first call failed: %v", err)
	}
	if err := db.EnsureAIUsers(); err != nil {
		t.Fatalf("second call failed: %v", err)
	}

	// Verify all 5 AI users exist
	for _, id := range []string{"ai-openai", "ai-anthropic", "ai-gemini", "ai-grok", "ai-ollama"} {
		if !db.IsAIUser(id) {
			t.Errorf("%s should be an AI user", id)
		}
	}
}

func TestDatabaseMarkReadIdempotent(t *testing.T) {
	db := newTestDB(t)
	user, _ := db.CreateUser("alice", "hash", "Alice")
	room, _ := db.CreateRoom("Test", false, user.ID)
	db.AddRoomMember(room.ID, user.ID)
	msg, _ := db.CreateMessage(room.ID, user.ID, "hi", "", "text")

	// Mark read twice — should not error
	if err := db.MarkRead(msg.ID, user.ID); err != nil {
		t.Fatalf("first MarkRead failed: %v", err)
	}
	if err := db.MarkRead(msg.ID, user.ID); err != nil {
		t.Fatalf("second MarkRead failed: %v", err)
	}
}
