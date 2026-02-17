package main

import (
	"encoding/json"
	"log"
	"net/http"
	"sync"
	"time"

	"github.com/gorilla/websocket"
)

var upgrader = websocket.Upgrader{
	ReadBufferSize:  1024,
	WriteBufferSize: 1024,
	CheckOrigin:     func(r *http.Request) bool { return true },
}

type Client struct {
	userID   string
	username string
	conn     *websocket.Conn
	send     chan []byte
	hub      *Hub
}

type Hub struct {
	mu       sync.RWMutex
	clients  map[string]*Client // userID -> Client
	server   *Server
}

func NewHub(server *Server) *Hub {
	return &Hub{
		clients: make(map[string]*Client),
		server:  server,
	}
}

func (h *Hub) Register(client *Client) {
	h.mu.Lock()
	// Close existing connection for this user if any
	if old, ok := h.clients[client.userID]; ok {
		close(old.send)
		old.conn.Close()
	}
	h.clients[client.userID] = client
	h.mu.Unlock()

	// Broadcast presence
	h.broadcastPresence(client.userID, client.username, true)
	log.Printf("User %s (%s) connected", client.username, client.userID)
}

func (h *Hub) Unregister(client *Client) {
	h.mu.Lock()
	if c, ok := h.clients[client.userID]; ok && c == client {
		delete(h.clients, client.userID)
	}
	h.mu.Unlock()

	h.broadcastPresence(client.userID, client.username, false)
	log.Printf("User %s (%s) disconnected", client.username, client.userID)
}

func (h *Hub) GetOnlineUsers() []string {
	h.mu.RLock()
	defer h.mu.RUnlock()
	users := make([]string, 0, len(h.clients))
	for uid := range h.clients {
		users = append(users, uid)
	}
	return users
}

func (h *Hub) SendToUser(userID string, data []byte) {
	h.mu.RLock()
	client, ok := h.clients[userID]
	h.mu.RUnlock()
	if ok {
		select {
		case client.send <- data:
		default:
			log.Printf("Send buffer full for user %s, dropping message", userID)
		}
	}
}

func (h *Hub) broadcastPresence(userID, username string, online bool) {
	status := "offline"
	if online {
		status = "online"
	}
	msg := WSMessage{
		Type:      "presence",
		UserID:    userID,
		Username:  username,
		Content:   status,
		Timestamp: time.Now().UTC().Format(time.RFC3339),
	}
	data, _ := json.Marshal(msg)

	h.mu.RLock()
	defer h.mu.RUnlock()
	for _, client := range h.clients {
		select {
		case client.send <- data:
		default:
		}
	}
}

// HandleWebSocket upgrades HTTP to WebSocket and manages the connection
func (s *Server) HandleWebSocket(w http.ResponseWriter, r *http.Request) {
	// Auth via query param
	token := r.URL.Query().Get("token")
	if token == "" {
		http.Error(w, "missing token", http.StatusUnauthorized)
		return
	}

	claims, err := ValidateToken(token, s.config.JWTSecret)
	if err != nil {
		http.Error(w, "invalid token", http.StatusUnauthorized)
		return
	}

	conn, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		log.Printf("WebSocket upgrade error: %v", err)
		return
	}

	client := &Client{
		userID:   claims.UserID,
		username: claims.Username,
		conn:     conn,
		send:     make(chan []byte, 256),
		hub:      s.hub,
	}

	s.hub.Register(client)

	// Set up RabbitMQ consumer for this user
	if err := s.rmq.EnsureUserQueue(claims.UserID); err != nil {
		log.Printf("Failed to ensure user queue: %v", err)
	}

	// Bind to all rooms the user is a member of
	rooms, err := s.db.GetUserRooms(claims.UserID)
	if err == nil {
		for _, room := range rooms {
			if err := s.rmq.BindToRoom(claims.UserID, room.ID); err != nil {
				log.Printf("Failed to bind user %s to room %s: %v", claims.UserID, room.ID, err)
			}
		}
	}

	// Start RabbitMQ consumer -> WebSocket forwarder
	go s.consumeForUser(client)

	// Start read/write pumps
	go client.writePump()
	go client.readPump(s)
}

func (s *Server) consumeForUser(client *Client) {
	msgs, err := s.rmq.Consume(client.userID)
	if err != nil {
		log.Printf("Failed to start consumer for %s: %v", client.userID, err)
		return
	}

	for msg := range msgs {
		select {
		case client.send <- msg.Body:
		default:
			log.Printf("Send buffer full for user %s (from RabbitMQ)", client.userID)
		}
	}
}

func (c *Client) writePump() {
	defer c.conn.Close()
	for msg := range c.send {
		if err := c.conn.WriteMessage(websocket.TextMessage, msg); err != nil {
			return
		}
	}
}

func (c *Client) readPump(s *Server) {
	defer func() {
		c.hub.Unregister(c)
		c.conn.Close()
	}()

	c.conn.SetReadLimit(65536)
	c.conn.SetReadDeadline(time.Now().Add(60 * time.Second))
	c.conn.SetPongHandler(func(string) error {
		c.conn.SetReadDeadline(time.Now().Add(60 * time.Second))
		return nil
	})

	// Start ping ticker
	go func() {
		ticker := time.NewTicker(30 * time.Second)
		defer ticker.Stop()
		for range ticker.C {
			if err := c.conn.WriteMessage(websocket.PingMessage, nil); err != nil {
				return
			}
		}
	}()

	for {
		_, data, err := c.conn.ReadMessage()
		if err != nil {
			return
		}

		var msg WSMessage
		if err := json.Unmarshal(data, &msg); err != nil {
			log.Printf("Invalid WS message from %s: %v", c.userID, err)
			continue
		}

		msg.UserID = c.userID
		msg.Username = c.username
		msg.Timestamp = time.Now().UTC().Format(time.RFC3339)

		s.handleWSMessage(c, msg)
	}
}

func (s *Server) handleWSMessage(client *Client, msg WSMessage) {
	switch msg.Type {
	case "chat_message":
		s.handleChatMessage(client, msg)
	case "typing":
		s.handleTyping(client, msg)
	case "read_receipt":
		s.handleReadReceipt(client, msg)
	}
}

func (s *Server) handleChatMessage(client *Client, msg WSMessage) {
	if msg.RoomID == "" || (msg.Content == "" && msg.MediaURL == "") {
		return
	}

	if !s.db.IsRoomMember(msg.RoomID, client.userID) {
		return
	}

	// Persist message
	dbMsg, err := s.db.CreateMessage(msg.RoomID, client.userID, msg.Content, msg.MediaURL, "text")
	if err != nil {
		log.Printf("Failed to save message: %v", err)
		return
	}

	// Build outgoing message
	outMsg := WSMessage{
		Type:      "chat_message",
		RoomID:    msg.RoomID,
		MessageID: dbMsg.ID,
		Content:   msg.Content,
		MediaURL:  msg.MediaURL,
		UserID:    client.userID,
		Username:  client.username,
		Timestamp: dbMsg.CreatedAt.UTC().Format(time.RFC3339),
	}

	// Publish to RabbitMQ for the room
	if err := s.rmq.PublishToRoom(msg.RoomID, outMsg); err != nil {
		log.Printf("Failed to publish to room %s: %v", msg.RoomID, err)
		// Fallback: direct delivery via hub
		s.deliverToRoomViaHub(msg.RoomID, outMsg)
	}

	// Trigger bot reply if bot is active and is a member of this room
	if s.bot != nil && s.db.IsRoomMember(msg.RoomID, s.bot.UserID()) {
		go s.bot.HandleMessage(msg.RoomID, client.userID, msg.Content, msg.MediaURL)
	}
}

func (s *Server) handleTyping(client *Client, msg WSMessage) {
	if msg.RoomID == "" {
		return
	}

	outMsg := WSMessage{
		Type:      "typing",
		RoomID:    msg.RoomID,
		UserID:    client.userID,
		Username:  client.username,
		Timestamp: msg.Timestamp,
	}

	s.deliverToRoomViaHub(msg.RoomID, outMsg)
}

func (s *Server) handleReadReceipt(client *Client, msg WSMessage) {
	if msg.MessageID == "" {
		return
	}

	if err := s.db.MarkRead(msg.MessageID, client.userID); err != nil {
		log.Printf("Failed to mark read: %v", err)
	}

	outMsg := WSMessage{
		Type:      "read_receipt",
		RoomID:    msg.RoomID,
		MessageID: msg.MessageID,
		UserID:    client.userID,
		Timestamp: msg.Timestamp,
	}

	s.deliverToRoomViaHub(msg.RoomID, outMsg)
}

func (s *Server) deliverToRoomViaHub(roomID string, msg WSMessage) {
	members, err := s.db.GetRoomMembers(roomID)
	if err != nil {
		return
	}
	data, _ := json.Marshal(msg)
	for _, member := range members {
		s.hub.SendToUser(member.ID, data)
	}
}
