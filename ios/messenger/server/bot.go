package main

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/google/uuid"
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

// openAI vision-compatible message format
type contentPart struct {
	Type     string    `json:"type"`
	Text     string    `json:"text,omitempty"`
	ImageURL *imageURL `json:"image_url,omitempty"`
}

type imageURL struct {
	URL string `json:"url"`
}

type openAIChatMessage struct {
	Role    string      `json:"role"`
	Content interface{} `json:"content"` // string or []contentPart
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

// Image generation types
type imageGenRequest struct {
	Model  string `json:"model"`
	Prompt string `json:"prompt"`
	N      int    `json:"n"`
	Size   string `json:"size"`
}

type imageGenResponse struct {
	Data []struct {
		B64JSON string `json:"b64_json"`
		URL     string `json:"url"`
	} `json:"data"`
	Error *struct {
		Message string `json:"message"`
	} `json:"error,omitempty"`
}

// mediaToDataURI reads a local media file and returns a base64 data URI for the OpenAI vision API
func (b *Bot) mediaToDataURI(mediaURL string) string {
	if mediaURL == "" {
		return ""
	}
	if strings.HasPrefix(mediaURL, "http") {
		return mediaURL
	}
	filename := filepath.Base(mediaURL)
	filePath := filepath.Join(b.server.config.MediaDir, filename)

	data, err := os.ReadFile(filePath)
	if err != nil {
		log.Printf("Bot: failed to read media file %s: %v", filePath, err)
		return ""
	}

	ext := strings.ToLower(filepath.Ext(filename))
	mime := "image/jpeg"
	switch ext {
	case ".png":
		mime = "image/png"
	case ".gif":
		mime = "image/gif"
	case ".webp":
		mime = "image/webp"
	}

	return fmt.Sprintf("data:%s;base64,%s", mime, base64.StdEncoding.EncodeToString(data))
}

// startTyping sends typing indicators every 3 seconds until the returned stop function is called
func (b *Bot) startTyping(roomID string) func() {
	send := func() {
		outMsg := WSMessage{
			Type:      "typing",
			RoomID:    roomID,
			UserID:    b.userID,
			Username:  "ChatGPT",
			Timestamp: time.Now().UTC().Format(time.RFC3339),
		}
		b.server.deliverToRoomViaHub(roomID, outMsg)
	}

	send() // send immediately
	ticker := time.NewTicker(3 * time.Second)
	done := make(chan struct{})

	go func() {
		for {
			select {
			case <-ticker.C:
				send()
			case <-done:
				ticker.Stop()
				return
			}
		}
	}()

	return func() { close(done) }
}

func (b *Bot) HandleMessage(roomID, senderID, content, mediaURL string) {
	if senderID == b.userID {
		return
	}

	// Show typing indicator continuously until we're done
	stopTyping := b.startTyping(roomID)
	defer stopTyping()

	// Fetch recent messages for conversation context
	messages, err := b.server.db.GetMessages(roomID, 10, 0)
	if err != nil {
		log.Printf("Bot: failed to fetch room history: %v", err)
		messages = nil
	}

	// Build OpenAI messages (system prompt + conversation history)
	systemPrompt := `You are ChatGPT, a helpful assistant in a chat room. Keep responses concise and conversational.

When the user asks you to generate, create, draw, or make an image/picture/photo, respond with EXACTLY this format on the first line:
[GENERATE_IMAGE] detailed prompt describing the image to generate

Then on subsequent lines you can add a brief text message about the image.

Example:
User: "draw me a sunset over mountains"
You: "[GENERATE_IMAGE] A photorealistic sunset over snow-capped mountains with orange and purple sky, dramatic lighting, high detail
Here's a beautiful mountain sunset for you!"

Only use [GENERATE_IMAGE] when the user explicitly asks for image generation.`

	chatMessages := []openAIChatMessage{
		{Role: "system", Content: systemPrompt},
	}

	// Messages are returned newest-first, reverse them for chronological order
	for i := len(messages) - 1; i >= 0; i-- {
		m := messages[i]
		role := "user"
		if m.SenderID == b.userID {
			role = "assistant"
		}

		if m.MediaURL != "" && role == "user" {
			parts := []contentPart{}
			if m.Content != "" {
				parts = append(parts, contentPart{Type: "text", Text: m.Content})
			}
			parts = append(parts, contentPart{
				Type:     "image_url",
				ImageURL: &imageURL{URL: b.mediaToDataURI(m.MediaURL)},
			})
			chatMessages = append(chatMessages, openAIChatMessage{Role: role, Content: parts})
		} else {
			chatMessages = append(chatMessages, openAIChatMessage{Role: role, Content: m.Content})
		}
	}

	// If the current message isn't already in history, add it
	alreadyInHistory := len(messages) > 0 && messages[0].SenderID == senderID &&
		messages[0].Content == content && messages[0].MediaURL == mediaURL
	if !alreadyInHistory {
		if mediaURL != "" {
			parts := []contentPart{}
			if content != "" {
				parts = append(parts, contentPart{Type: "text", Text: content})
			}
			parts = append(parts, contentPart{
				Type:     "image_url",
				ImageURL: &imageURL{URL: b.mediaToDataURI(mediaURL)},
			})
			chatMessages = append(chatMessages, openAIChatMessage{Role: "user", Content: parts})
		} else if content != "" {
			chatMessages = append(chatMessages, openAIChatMessage{Role: "user", Content: content})
		}
	}

	// Call OpenAI chat API
	reply, err := b.callOpenAI(chatMessages)
	if err != nil {
		log.Printf("Bot: OpenAI API error: %v", err)
		reply = "Sorry, I'm having trouble connecting to my AI backend right now."
	}

	// Check if GPT wants to generate an image
	if strings.HasPrefix(reply, "[GENERATE_IMAGE]") {
		b.handleImageGeneration(roomID, reply)
		return
	}

	// Regular text reply
	b.sendTextReply(roomID, reply)
}

func (b *Bot) handleImageGeneration(roomID, reply string) {
	// Parse the prompt and optional text from the reply
	lines := strings.SplitN(reply, "\n", 2)
	imagePrompt := strings.TrimPrefix(lines[0], "[GENERATE_IMAGE]")
	imagePrompt = strings.TrimSpace(imagePrompt)

	textReply := ""
	if len(lines) > 1 {
		textReply = strings.TrimSpace(lines[1])
	}

	log.Printf("Bot: generating image with prompt: %s", imagePrompt)

	// Call OpenAI image generation API
	imgData, err := b.generateImage(imagePrompt)
	if err != nil {
		log.Printf("Bot: image generation error: %v", err)
		b.sendTextReply(roomID, "Sorry, I couldn't generate that image: "+err.Error())
		return
	}

	// Save image to disk
	mediaID := uuid.New().String()
	filename := mediaID + ".png"
	filePath := filepath.Join(b.server.config.MediaDir, filename)

	if err := os.MkdirAll(b.server.config.MediaDir, 0755); err != nil {
		log.Printf("Bot: failed to create media dir: %v", err)
		b.sendTextReply(roomID, "Sorry, I generated the image but couldn't save it.")
		return
	}

	if err := os.WriteFile(filePath, imgData, 0644); err != nil {
		log.Printf("Bot: failed to save image: %v", err)
		b.sendTextReply(roomID, "Sorry, I generated the image but couldn't save it.")
		return
	}

	mediaURL := fmt.Sprintf("/api/media/%s", filename)

	// Save message with image to database
	dbMsg, err := b.server.db.CreateMessage(roomID, b.userID, textReply, mediaURL, "text")
	if err != nil {
		log.Printf("Bot: failed to save image reply: %v", err)
		return
	}

	// Deliver
	outMsg := WSMessage{
		Type:      "chat_message",
		RoomID:    roomID,
		MessageID: dbMsg.ID,
		Content:   textReply,
		MediaURL:  mediaURL,
		UserID:    b.userID,
		Username:  "ChatGPT",
		Timestamp: dbMsg.CreatedAt.UTC().Format(time.RFC3339),
	}

	if err := b.server.rmq.PublishToRoom(roomID, outMsg); err != nil {
		log.Printf("Bot: failed to publish to room %s: %v", roomID, err)
		b.server.deliverToRoomViaHub(roomID, outMsg)
	}

	log.Printf("Bot: sent generated image %s to room %s", filename, roomID)
}

func (b *Bot) sendTextReply(roomID, reply string) {
	dbMsg, err := b.server.db.CreateMessage(roomID, b.userID, reply, "", "text")
	if err != nil {
		log.Printf("Bot: failed to save reply: %v", err)
		return
	}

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

func (b *Bot) generateImage(prompt string) ([]byte, error) {
	reqBody := imageGenRequest{
		Model:  "gpt-image-1",
		Prompt: prompt,
		N:      1,
		Size:   "1024x1024",
	}

	jsonData, err := json.Marshal(reqBody)
	if err != nil {
		return nil, fmt.Errorf("failed to marshal request: %w", err)
	}

	req, err := http.NewRequest("POST", "https://api.openai.com/v1/images/generations", bytes.NewReader(jsonData))
	if err != nil {
		return nil, fmt.Errorf("failed to create request: %w", err)
	}

	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+b.key)

	client := &http.Client{Timeout: 120 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return nil, fmt.Errorf("request failed: %w", err)
	}
	defer resp.Body.Close()

	body, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, fmt.Errorf("failed to read response: %w", err)
	}

	var result imageGenResponse
	if err := json.Unmarshal(body, &result); err != nil {
		return nil, fmt.Errorf("failed to parse response: %w", err)
	}

	if result.Error != nil {
		return nil, fmt.Errorf("API error: %s", result.Error.Message)
	}

	if len(result.Data) == 0 {
		return nil, fmt.Errorf("no image data in response")
	}

	// Decode base64 image
	if result.Data[0].B64JSON != "" {
		imgData, err := base64.StdEncoding.DecodeString(result.Data[0].B64JSON)
		if err != nil {
			return nil, fmt.Errorf("failed to decode base64 image: %w", err)
		}
		return imgData, nil
	}

	// Fallback: download from URL
	if result.Data[0].URL != "" {
		imgResp, err := http.Get(result.Data[0].URL)
		if err != nil {
			return nil, fmt.Errorf("failed to download image: %w", err)
		}
		defer imgResp.Body.Close()
		return io.ReadAll(imgResp.Body)
	}

	return nil, fmt.Errorf("no image data or URL in response")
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
