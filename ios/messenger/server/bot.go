package main

import (
	"bytes"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"mime"
	"mime/multipart"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"
)

// httpOpenAIClient implements OpenAIClient using real HTTP calls.
type httpOpenAIClient struct {
	key string
}

func (c *httpOpenAIClient) ChatCompletion(messages []openAIChatMessage, model string) (string, error) {
	reqBody := openAIRequest{
		Model:    model,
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
	req.Header.Set("Authorization", "Bearer "+c.key)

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

func (c *httpOpenAIClient) GenerateImage(prompt string) ([]byte, error) {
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
	req.Header.Set("Authorization", "Bearer "+c.key)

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

func (c *httpOpenAIClient) GenerateVideo(prompt string) ([]byte, error) {
	// Step 1: Create video generation job via multipart/form-data
	body := &bytes.Buffer{}
	writer := multipart.NewWriter(body)
	writer.WriteField("model", "sora-2")
	writer.WriteField("prompt", prompt)
	writer.WriteField("seconds", "4")
	writer.WriteField("size", "1280x720")
	writer.Close()

	req, err := http.NewRequest("POST", "https://api.openai.com/v1/videos", body)
	if err != nil {
		return nil, fmt.Errorf("failed to create request: %w", err)
	}
	req.Header.Set("Content-Type", writer.FormDataContentType())
	req.Header.Set("Authorization", "Bearer "+c.key)

	client := &http.Client{Timeout: 30 * time.Second}
	resp, err := client.Do(req)
	if err != nil {
		return nil, fmt.Errorf("request failed: %w", err)
	}
	defer resp.Body.Close()

	respBody, err := io.ReadAll(resp.Body)
	if err != nil {
		return nil, fmt.Errorf("failed to read response: %w", err)
	}

	// Check content type - if it's not JSON, the API returned an error page
	ct := resp.Header.Get("Content-Type")
	mediaType, _, _ := mime.ParseMediaType(ct)
	if mediaType != "application/json" {
		return nil, fmt.Errorf("unexpected response (status %d): %s", resp.StatusCode, string(respBody[:min(len(respBody), 200)]))
	}

	var createResp videoGenResponse
	if err := json.Unmarshal(respBody, &createResp); err != nil {
		return nil, fmt.Errorf("failed to parse create response: %w (body: %s)", err, string(respBody[:min(len(respBody), 200)]))
	}

	if createResp.Error != nil {
		return nil, fmt.Errorf("API error: %s", createResp.Error.Message)
	}

	if createResp.ID == "" {
		return nil, fmt.Errorf("no video ID in response: %s", string(respBody[:min(len(respBody), 200)]))
	}

	videoID := createResp.ID
	log.Printf("Bot: video job created: %s", videoID)

	// Step 2: Poll for completion (up to 5 minutes)
	pollClient := &http.Client{Timeout: 15 * time.Second}
	deadline := time.Now().Add(5 * time.Minute)

	for time.Now().Before(deadline) {
		time.Sleep(5 * time.Second)

		pollReq, err := http.NewRequest("GET", fmt.Sprintf("https://api.openai.com/v1/videos/%s", videoID), nil)
		if err != nil {
			return nil, fmt.Errorf("failed to create poll request: %w", err)
		}
		pollReq.Header.Set("Authorization", "Bearer "+c.key)

		pollResp, err := pollClient.Do(pollReq)
		if err != nil {
			log.Printf("Bot: poll error (will retry): %v", err)
			continue
		}

		pollBody, err := io.ReadAll(pollResp.Body)
		pollResp.Body.Close()
		if err != nil {
			continue
		}

		var status videoGenResponse
		if err := json.Unmarshal(pollBody, &status); err != nil {
			continue
		}

		if status.Error != nil {
			return nil, fmt.Errorf("video generation failed: %s", status.Error.Message)
		}

		log.Printf("Bot: video %s status: %s", videoID, status.Status)

		if status.Status == "completed" || status.Status == "succeeded" {
			break
		}
		if status.Status == "failed" || status.Status == "error" {
			return nil, fmt.Errorf("video generation failed with status: %s", status.Status)
		}
	}

	// Step 3: Download the video
	dlReq, err := http.NewRequest("GET", fmt.Sprintf("https://api.openai.com/v1/videos/%s/content", videoID), nil)
	if err != nil {
		return nil, fmt.Errorf("failed to create download request: %w", err)
	}
	dlReq.Header.Set("Authorization", "Bearer "+c.key)

	dlClient := &http.Client{Timeout: 120 * time.Second}
	dlResp, err := dlClient.Do(dlReq)
	if err != nil {
		return nil, fmt.Errorf("failed to download video: %w", err)
	}
	defer dlResp.Body.Close()

	if dlResp.StatusCode != http.StatusOK {
		errBody, _ := io.ReadAll(dlResp.Body)
		return nil, fmt.Errorf("download failed (status %d): %s", dlResp.StatusCode, string(errBody[:min(len(errBody), 200)]))
	}

	videoData, err := io.ReadAll(dlResp.Body)
	if err != nil {
		return nil, fmt.Errorf("failed to read video data: %w", err)
	}

	log.Printf("Bot: downloaded video %s (%d bytes)", videoID, len(videoData))
	return videoData, nil
}

// Bot implements AIBot using OpenAI APIs.
type Bot struct {
	userID   string
	model    string
	server   *Server
	aiClient OpenAIClient
}

func NewBot(s *Server) (*Bot, error) {
	return NewBotWithClient(s, &httpOpenAIClient{key: s.config.OpenAIKey})
}

func NewBotWithClient(s *Server, client OpenAIClient) (*Bot, error) {
	user, err := s.db.GetUserByID("ai-openai")
	if err != nil {
		return nil, fmt.Errorf("failed to find ai-openai user: %w", err)
	}
	log.Printf("Bot using AI user: %s (%s)", user.Username, user.ID)

	return &Bot{
		userID:   user.ID,
		model:    s.config.OpenAIModel,
		server:   s,
		aiClient: client,
	}, nil
}

func (b *Bot) UserID() string {
	return b.userID
}

func (b *Bot) Model() string {
	return b.model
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

// Video generation types (Sora API)
type videoGenResponse struct {
	ID     string `json:"id"`
	Status string `json:"status"`
	Error  *struct {
		Message string `json:"message"`
	} `json:"error,omitempty"`
}

// isImageURL checks if a media URL points to a supported image format
func isImageURL(url string) bool {
	lower := strings.ToLower(url)
	for _, ext := range []string{".png", ".jpg", ".jpeg", ".gif", ".webp"} {
		if strings.HasSuffix(lower, ext) {
			return true
		}
	}
	return false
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
	mimeType := "image/jpeg"
	switch ext {
	case ".png":
		mimeType = "image/png"
	case ".gif":
		mimeType = "image/gif"
	case ".webp":
		mimeType = "image/webp"
	}

	return fmt.Sprintf("data:%s;base64,%s", mimeType, base64.StdEncoding.EncodeToString(data))
}

// startTyping sends typing indicators every 3 seconds until the returned stop function is called.
func (b *Bot) startTyping(roomID string, activity string) func() {
	send := func() {
		outMsg := WSMessage{
			Type:      "typing",
			RoomID:    roomID,
			UserID:    b.userID,
			Username:  "ChatGPT",
			Content:   activity,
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

	var once sync.Once
	return func() { once.Do(func() { close(done) }) }
}

func (b *Bot) HandleMessage(roomID, senderID, content, mediaURL string) {
	if senderID == b.userID {
		return
	}

	// Show typing indicator continuously until we're done
	stopTyping := b.startTyping(roomID, "typing")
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

When the user asks you to generate, create, or make a video/clip/animation, respond with EXACTLY this format on the first line:
[GENERATE_VIDEO] detailed prompt describing the video to generate

Then on subsequent lines you can add a brief text message.

Examples:
User: "draw me a sunset over mountains"
You: "[GENERATE_IMAGE] A photorealistic sunset over snow-capped mountains with orange and purple sky, dramatic lighting, high detail
Here's a beautiful mountain sunset for you!"

User: "make me a video of a cat playing"
You: "[GENERATE_VIDEO] A cute orange tabby cat playfully batting at a ball of yarn in a cozy living room, natural lighting, cinematic
Here's a fun cat video for you!"

Only use [GENERATE_IMAGE] when the user explicitly asks for image generation.
Only use [GENERATE_VIDEO] when the user explicitly asks for video generation.`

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

		if m.MediaURL != "" && role == "user" && isImageURL(m.MediaURL) {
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
		if mediaURL != "" && isImageURL(mediaURL) {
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
	reply, err := b.aiClient.ChatCompletion(chatMessages, b.model)
	if err != nil {
		log.Printf("Bot: OpenAI API error: %v", err)
		reply = "Sorry, I'm having trouble connecting to my AI backend right now."
	}

	// Check if GPT wants to generate an image
	if strings.HasPrefix(reply, "[GENERATE_IMAGE]") {
		stopTyping()                                               // stop generic "typing"
		stopImgTyping := b.startTyping(roomID, "generating image") // start specific
		defer stopImgTyping()
		b.handleImageGeneration(roomID, reply)
		return
	}

	// Check if GPT wants to generate a video
	if strings.HasPrefix(reply, "[GENERATE_VIDEO]") {
		stopTyping()                                               // stop generic "typing"
		stopVidTyping := b.startTyping(roomID, "generating video") // start specific
		defer stopVidTyping()
		b.handleVideoGeneration(roomID, reply)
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
	imgData, err := b.aiClient.GenerateImage(imagePrompt)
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

func (b *Bot) handleVideoGeneration(roomID, reply string) {
	lines := strings.SplitN(reply, "\n", 2)
	videoPrompt := strings.TrimPrefix(lines[0], "[GENERATE_VIDEO]")
	videoPrompt = strings.TrimSpace(videoPrompt)

	textReply := ""
	if len(lines) > 1 {
		textReply = strings.TrimSpace(lines[1])
	}

	log.Printf("Bot: generating video with prompt: %s", videoPrompt)

	videoData, err := b.aiClient.GenerateVideo(videoPrompt)
	if err != nil {
		log.Printf("Bot: video generation error: %v", err)
		b.sendTextReply(roomID, "Sorry, I couldn't generate that video: "+err.Error())
		return
	}

	mediaID := uuid.New().String()
	filename := mediaID + ".mp4"
	filePath := filepath.Join(b.server.config.MediaDir, filename)

	if err := os.MkdirAll(b.server.config.MediaDir, 0755); err != nil {
		log.Printf("Bot: failed to create media dir: %v", err)
		b.sendTextReply(roomID, "Sorry, I generated the video but couldn't save it.")
		return
	}

	if err := os.WriteFile(filePath, videoData, 0644); err != nil {
		log.Printf("Bot: failed to save video: %v", err)
		b.sendTextReply(roomID, "Sorry, I generated the video but couldn't save it.")
		return
	}

	mediaURL := fmt.Sprintf("/api/media/%s", filename)

	dbMsg, err := b.server.db.CreateMessage(roomID, b.userID, textReply, mediaURL, "text")
	if err != nil {
		log.Printf("Bot: failed to save video reply: %v", err)
		return
	}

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

	log.Printf("Bot: sent generated video %s to room %s", filename, roomID)
}
