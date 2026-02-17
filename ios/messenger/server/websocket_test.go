package main

import (
	"testing"
	"time"
)

func TestHandleChatMessagePersistsAndPublishes(t *testing.T) {
	s, store, broker := newTestServer()

	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Chat", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)

	client := &Client{
		userID:   user.ID,
		username: "alice",
		hub:      s.hub,
		send:     make(chan []byte, 256),
	}

	msg := WSMessage{
		Type:      "chat_message",
		RoomID:    room.ID,
		Content:   "Hello!",
		UserID:    user.ID,
		Username:  "alice",
		Timestamp: time.Now().UTC().Format(time.RFC3339),
	}

	s.handleChatMessage(client, msg)

	// Check message persisted
	msgs, _ := store.GetMessages(room.ID, 10, 0)
	if len(msgs) != 1 {
		t.Fatalf("messages = %d, want 1", len(msgs))
	}
	if msgs[0].Content != "Hello!" {
		t.Errorf("content = %q, want %q", msgs[0].Content, "Hello!")
	}

	// Check message published
	published := broker.GetPublished()
	if len(published) != 1 {
		t.Fatalf("published = %d, want 1", len(published))
	}
	if published[0].RoomID != room.ID {
		t.Errorf("published roomID = %q, want %q", published[0].RoomID, room.ID)
	}
}

func TestHandleChatMessageEmptyContent(t *testing.T) {
	s, store, broker := newTestServer()

	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Chat", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)

	client := &Client{
		userID:   user.ID,
		username: "alice",
		hub:      s.hub,
		send:     make(chan []byte, 256),
	}

	msg := WSMessage{
		Type:   "chat_message",
		RoomID: room.ID,
		// Empty content and no media
	}

	s.handleChatMessage(client, msg)

	// Should be rejected
	published := broker.GetPublished()
	if len(published) != 0 {
		t.Error("Expected no messages published for empty content")
	}
}

func TestHandleChatMessageNotMember(t *testing.T) {
	s, store, broker := newTestServer()

	alice, _ := store.CreateUser("alice", "hash", "Alice")
	bob, _ := store.CreateUser("bob", "hash", "Bob")
	room, _ := store.CreateRoom("Chat", false, alice.ID)
	store.AddRoomMember(room.ID, alice.ID)

	client := &Client{
		userID:   bob.ID,
		username: "bob",
		hub:      s.hub,
		send:     make(chan []byte, 256),
	}

	msg := WSMessage{
		Type:    "chat_message",
		RoomID:  room.ID,
		Content: "Sneaky!",
	}

	s.handleChatMessage(client, msg)

	published := broker.GetPublished()
	if len(published) != 0 {
		t.Error("Expected no messages published for non-member")
	}
}

func TestHandleChatMessageTriggersBotReply(t *testing.T) {
	s, store, broker := newTestServer()
	store.EnsureAIUsers()

	mockClient := &MockOpenAIClient{ChatResponse: "bot says hi"}
	bot, _ := NewBotWithClient(s, mockClient)
	s.bot = bot

	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Chat", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)
	store.AddRoomMember(room.ID, "ai-openai")

	client := &Client{
		userID:   user.ID,
		username: "alice",
		hub:      s.hub,
		send:     make(chan []byte, 256),
	}

	msg := WSMessage{
		Type:      "chat_message",
		RoomID:    room.ID,
		Content:   "Hello bot!",
		Timestamp: time.Now().UTC().Format(time.RFC3339),
	}

	s.handleChatMessage(client, msg)

	// Wait a bit for goroutine
	time.Sleep(500 * time.Millisecond)

	// Bot should have responded
	if len(mockClient.ChatCalls) == 0 {
		t.Error("Bot was not triggered")
	}

	// Verify bot reply was published (user msg + bot reply)
	published := broker.GetPublished()
	if len(published) < 2 {
		t.Errorf("published = %d, want >= 2 (user msg + bot reply)", len(published))
	}
}

func TestHandleTypingForwarding(t *testing.T) {
	s, store, _ := newTestServer()

	alice, _ := store.CreateUser("alice", "hash", "Alice")
	bob, _ := store.CreateUser("bob", "hash", "Bob")
	room, _ := store.CreateRoom("Chat", false, alice.ID)
	store.AddRoomMember(room.ID, alice.ID)
	store.AddRoomMember(room.ID, bob.ID)

	// Register bob in the hub
	bobClient := &Client{
		userID:   bob.ID,
		username: "bob",
		hub:      s.hub,
		send:     make(chan []byte, 256),
	}
	s.hub.Register(bobClient)

	aliceClient := &Client{
		userID:   alice.ID,
		username: "alice",
		hub:      s.hub,
		send:     make(chan []byte, 256),
	}

	msg := WSMessage{
		Type:      "typing",
		RoomID:    room.ID,
		Timestamp: time.Now().UTC().Format(time.RFC3339),
	}

	s.handleTyping(aliceClient, msg)

	// Bob should receive typing indicator
	select {
	case data := <-bobClient.send:
		if len(data) == 0 {
			t.Error("Expected non-empty typing indicator")
		}
	case <-time.After(time.Second):
		t.Error("Bob did not receive typing indicator")
	}
}

func TestHandleReadReceipt(t *testing.T) {
	s, store, _ := newTestServer()

	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Chat", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)
	msg, _ := store.CreateMessage(room.ID, user.ID, "test", "", "text")

	client := &Client{
		userID:   user.ID,
		username: "alice",
		hub:      s.hub,
		send:     make(chan []byte, 256),
	}

	wsMsg := WSMessage{
		Type:      "read_receipt",
		RoomID:    room.ID,
		MessageID: msg.ID,
		Timestamp: time.Now().UTC().Format(time.RFC3339),
	}

	s.handleReadReceipt(client, wsMsg)

	// Verify read receipt was saved
	store.mu.RLock()
	receipts := store.readReceipts[msg.ID]
	store.mu.RUnlock()

	if receipts == nil || !receipts[user.ID] {
		t.Error("Read receipt not saved")
	}
}

func TestHandleWSMessageRouting(t *testing.T) {
	s, store, _ := newTestServer()

	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Chat", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)

	client := &Client{
		userID:   user.ID,
		username: "alice",
		hub:      s.hub,
		send:     make(chan []byte, 256),
	}

	// Test that handleWSMessage routes to correct handlers
	// Chat message
	chatMsg := WSMessage{
		Type:    "chat_message",
		RoomID:  room.ID,
		Content: "test",
	}
	s.handleWSMessage(client, chatMsg)

	msgs, _ := store.GetMessages(room.ID, 10, 0)
	if len(msgs) != 1 {
		t.Error("chat_message was not routed correctly")
	}
}
