package main

import (
	"strings"
	"testing"
	"time"
)

func TestBotSkipsSelfMessages(t *testing.T) {
	s, store, _ := newTestServer()
	store.EnsureAIUsers()

	mockClient := &MockOpenAIClient{ChatResponse: "hello"}
	bot, err := NewBotWithClient(s, mockClient)
	if err != nil {
		t.Fatalf("NewBotWithClient: %v", err)
	}
	s.bot = bot

	room, _ := store.CreateRoom("test", false, "ai-openai")
	store.AddRoomMember(room.ID, "ai-openai")

	// Bot sends to itself — should be a no-op
	bot.HandleMessage(room.ID, bot.UserID(), "hello", "")

	if len(mockClient.ChatCalls) != 0 {
		t.Error("Bot should skip self-messages but called OpenAI")
	}
}

func TestBotTextReply(t *testing.T) {
	s, store, broker := newTestServer()
	store.EnsureAIUsers()

	mockClient := &MockOpenAIClient{ChatResponse: "I'm doing great!"}
	bot, _ := NewBotWithClient(s, mockClient)
	s.bot = bot

	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Chat", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)
	store.AddRoomMember(room.ID, "ai-openai")

	bot.HandleMessage(room.ID, user.ID, "How are you?", "")

	// Verify ChatCompletion was called
	if len(mockClient.ChatCalls) != 1 {
		t.Fatalf("ChatCalls = %d, want 1", len(mockClient.ChatCalls))
	}

	// Verify message was saved
	msgs, _ := store.GetMessages(room.ID, 10, 0)
	found := false
	for _, m := range msgs {
		if m.SenderID == "ai-openai" && m.Content == "I'm doing great!" {
			found = true
			break
		}
	}
	if !found {
		t.Error("Bot reply not saved to store")
	}

	// Verify message was published
	published := broker.GetPublished()
	if len(published) == 0 {
		t.Error("No messages published to broker")
	}
}

func TestBotImageGeneration(t *testing.T) {
	s, store, broker := newTestServer()
	store.EnsureAIUsers()

	mockClient := &MockOpenAIClient{
		ChatResponse: "[GENERATE_IMAGE] A sunset over mountains\nHere's your image!",
		ImageData:    []byte{0x89, 0x50, 0x4E, 0x47}, // fake PNG header
	}
	bot, _ := NewBotWithClient(s, mockClient)
	s.bot = bot

	// Create temp media dir
	s.config.MediaDir = t.TempDir()

	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Chat", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)
	store.AddRoomMember(room.ID, "ai-openai")

	bot.HandleMessage(room.ID, user.ID, "draw me a sunset", "")

	// Verify image was saved to store
	msgs, _ := store.GetMessages(room.ID, 10, 0)
	found := false
	for _, m := range msgs {
		if m.SenderID == "ai-openai" && m.MediaURL != "" {
			found = true
			break
		}
	}
	if !found {
		t.Error("Image message not saved to store")
	}

	// Verify publish
	published := broker.GetPublished()
	if len(published) == 0 {
		t.Error("No messages published")
	}
}

func TestBotVideoGeneration(t *testing.T) {
	s, store, _ := newTestServer()
	store.EnsureAIUsers()

	mockClient := &MockOpenAIClient{
		ChatResponse: "[GENERATE_VIDEO] A cat playing\nHere's your video!",
		VideoData:    []byte{0x00, 0x00, 0x00, 0x20}, // fake video data
	}
	bot, _ := NewBotWithClient(s, mockClient)
	s.bot = bot

	s.config.MediaDir = t.TempDir()

	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Chat", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)
	store.AddRoomMember(room.ID, "ai-openai")

	bot.HandleMessage(room.ID, user.ID, "make me a cat video", "")

	// Verify video was saved to store
	msgs, _ := store.GetMessages(room.ID, 10, 0)
	found := false
	for _, m := range msgs {
		if m.SenderID == "ai-openai" && strings.Contains(m.MediaURL, ".mp4") {
			found = true
			break
		}
	}
	if !found {
		t.Error("Video message not saved to store")
	}
}

func TestBotConversationContext(t *testing.T) {
	s, store, _ := newTestServer()
	store.EnsureAIUsers()

	mockClient := &MockOpenAIClient{ChatResponse: "context reply"}
	bot, _ := NewBotWithClient(s, mockClient)
	s.bot = bot

	user, _ := store.CreateUser("alice", "hash", "Alice")
	room, _ := store.CreateRoom("Chat", false, user.ID)
	store.AddRoomMember(room.ID, user.ID)
	store.AddRoomMember(room.ID, "ai-openai")

	// Pre-populate some history
	store.CreateMessage(room.ID, user.ID, "first message", "", "text")
	// Sleep briefly so messages have distinct times
	time.Sleep(10 * time.Millisecond)
	store.CreateMessage(room.ID, "ai-openai", "first reply", "", "text")

	bot.HandleMessage(room.ID, user.ID, "second message", "")

	if len(mockClient.ChatCalls) != 1 {
		t.Fatalf("ChatCalls = %d, want 1", len(mockClient.ChatCalls))
	}

	// Check that context includes system prompt + history
	msgs := mockClient.ChatCalls[0]
	if len(msgs) < 3 {
		t.Fatalf("context messages = %d, want >= 3 (system + 2 history + 1 current)", len(msgs))
	}
	if msgs[0].Role != "system" {
		t.Errorf("first message role = %q, want system", msgs[0].Role)
	}
}

func TestBotUserIDMethod(t *testing.T) {
	s, store, _ := newTestServer()
	store.EnsureAIUsers()

	mockClient := &MockOpenAIClient{}
	bot, _ := NewBotWithClient(s, mockClient)

	if bot.UserID() != "ai-openai" {
		t.Errorf("UserID() = %q, want %q", bot.UserID(), "ai-openai")
	}
}

func TestBotModelMethod(t *testing.T) {
	s, store, _ := newTestServer()
	store.EnsureAIUsers()

	mockClient := &MockOpenAIClient{}
	bot, _ := NewBotWithClient(s, mockClient)

	if bot.Model() != "gpt-test" {
		t.Errorf("Model() = %q, want %q", bot.Model(), "gpt-test")
	}
}
