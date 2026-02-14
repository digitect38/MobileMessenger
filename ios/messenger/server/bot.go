package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net/http"
	"time"
)

type Bot struct {
	userID string
	key    string
	model  string
	server *Server
}

func NewBot(s *Server) (*Bot, error) {
	// Find or create the bot user
	user, err := s.db.GetUserByUsername("chatgpt")
	if err != nil {
		// User doesn't exist, create it
		user, err = s.db.CreateUser("chatgpt", "!bot-no-login!", "ChatGPT")
		if err != nil {
			return nil, fmt.Errorf("failed to create bot user: %w", err)
		}
		log.Printf("Created bot user: %s (%s)", user.Username, user.ID)
	} else {
		log.Printf("Reusing existing bot user: %s (%s)", user.Username, user.ID)
	}

	return &Bot{
		userID: user.ID,
		key:    s.config.OpenAIKey,
		model:  s.config.OpenAIModel,
		server: s,
	}, nil
}

type openAIChatMessage struct {
	Role    string `json:"role"`
	Content string `json:"content"`
}

type openAIRequest struct {
	Model    string              `json:"model"`
	Messages []openAIChatMessage `json:"messages"`
}

type openAIResponse struct {
	Choices []struct {
		Message struct {
			Content string `json:"content"`
		} `json:"message"`
	} `json:"choices"`
	Error *struct {
		Message string `json:"message"`
	} `json:"error,omitempty"`
}

func (b *Bot) HandleMessage(roomID, senderID, content string) {
	// Prevent self-reply loops
	if senderID == b.userID {
		return
	}

	// Fetch recent messages for conversation context
	messages, err := b.server.db.GetMessages(roomID, 10, 0)
	if err != nil {
		log.Printf("Bot: failed to fetch room history: %v", err)
		messages = nil
	}

	// Build OpenAI messages (system prompt + conversation history)
	chatMessages := []openAIChatMessage{
		{
			Role:    "system",
			Content: "You are ChatGPT, a helpful assistant in a chat room. Keep responses concise and conversational.",
		},
	}

	// Messages are returned newest-first, reverse them for chronological order
	for i := len(messages) - 1; i >= 0; i-- {
		m := messages[i]
		role := "user"
		if m.SenderID == b.userID {
			role = "assistant"
		}
		chatMessages = append(chatMessages, openAIChatMessage{
			Role:    role,
			Content: m.Content,
		})
	}

	// If the current message isn't already in history, add it
	if len(messages) == 0 || messages[0].Content != content || messages[0].SenderID != senderID {
		chatMessages = append(chatMessages, openAIChatMessage{
			Role:    "user",
			Content: content,
		})
	}

	// Call OpenAI API
	reply, err := b.callOpenAI(chatMessages)
	if err != nil {
		log.Printf("Bot: OpenAI API error: %v", err)
		reply = "Sorry, I'm having trouble connecting to my AI backend right now."
	}

	// Save the reply to the database
	dbMsg, err := b.server.db.CreateMessage(roomID, b.userID, reply, "", "text")
	if err != nil {
		log.Printf("Bot: failed to save reply: %v", err)
		return
	}

	// Deliver via hub (and RabbitMQ)
	outMsg := WSMessage{
		Type:      "chat_message",
		RoomID:    roomID,
		MessageID: dbMsg.ID,
		Content:   reply,
		UserID:    b.userID,
		Username:  "ChatGPT",
		Timestamp: dbMsg.CreatedAt.UTC().Format(time.RFC3339),
	}

	if err := b.server.rmq.PublishToRoom(roomID, outMsg); err != nil {
		log.Printf("Bot: failed to publish to room %s: %v", roomID, err)
		b.server.deliverToRoomViaHub(roomID, outMsg)
	}
}

func (b *Bot) callOpenAI(messages []openAIChatMessage) (string, error) {
	reqBody := openAIRequest{
		Model:    b.model,
		Messages: messages,
	}

	jsonData, err := json.Marshal(reqBody)
	if err != nil {
		return "", fmt.Errorf("failed to marshal request: %w", err)
	}

	req, err := http.NewRequest("POST", "https://api.openai.com/v1/chat/completions", bytes.NewReader(jsonData))
	if err != nil {
		return "", fmt.Errorf("failed to create request: %w", err)
	}

	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+b.key)

	client := &http.Client{Timeout: 30 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return "", fmt.Errorf("request failed: %w", err)
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return "", fmt.Errorf("failed to read response: %w", err)
	}

	var result openAIResponse
	if err := json.Unmarshal(body, &result); err != nil {
		return "", fmt.Errorf("failed to parse response: %w", err)
	}

	if result.Error != nil {
		return "", fmt.Errorf("API error: %s", result.Error.Message)
	}

	if len(result.Choices) == 0 {
		return "", fmt.Errorf("no choices in response")
	}

	return result.Choices[0].Message.Content, nil
}
