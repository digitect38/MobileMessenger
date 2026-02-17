package main

import (
	"fmt"
	"strings"
	"sync"
	"time"

	"github.com/google/uuid"
)

// MockStore is an in-memory Store implementation for tests.
type MockStore struct {
	mu           sync.RWMutex
	users        map[string]*User     // id -> User
	usersByName  map[string]*User     // username -> User
	rooms        map[string]*ChatRoom // id -> ChatRoom
	members      map[string]map[string]bool // roomID -> set of userIDs
	messages     map[string][]Message // roomID -> messages (newest first)
	readReceipts map[string]map[string]bool // messageID -> set of userIDs
	aiUsers      map[string]bool
}

func NewMockStore() *MockStore {
	return &MockStore{
		users:        make(map[string]*User),
		usersByName:  make(map[string]*User),
		rooms:        make(map[string]*ChatRoom),
		members:      make(map[string]map[string]bool),
		messages:     make(map[string][]Message),
		readReceipts: make(map[string]map[string]bool),
		aiUsers:      make(map[string]bool),
	}
}

func (s *MockStore) CreateUser(username, passwordHash, displayName string) (*User, error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	if _, exists := s.usersByName[username]; exists {
		return nil, fmt.Errorf("UNIQUE constraint failed: users.username")
	}

	id := uuid.New().String()
	now := time.Now()
	u := &User{
		ID: id, Username: username, Password: passwordHash,
		DisplayName: displayName, CreatedAt: now,
	}
	s.users[id] = u
	s.usersByName[username] = u
	return u, nil
}

func (s *MockStore) GetUserByUsername(username string) (*User, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()

	u, ok := s.usersByName[username]
	if !ok {
		return nil, fmt.Errorf("user not found")
	}
	copy := *u
	return &copy, nil
}

func (s *MockStore) GetUserByID(id string) (*User, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()

	u, ok := s.users[id]
	if !ok {
		return nil, fmt.Errorf("user not found")
	}
	copy := *u
	return &copy, nil
}

func (s *MockStore) SearchUsers(query string) ([]User, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()

	var results []User
	q := strings.ToLower(query)
	for _, u := range s.users {
		if strings.HasPrefix(u.ID, "ai-") {
			continue
		}
		if strings.Contains(strings.ToLower(u.Username), q) ||
			strings.Contains(strings.ToLower(u.DisplayName), q) {
			results = append(results, *u)
		}
	}
	return results, nil
}

func (s *MockStore) UpdateAvatar(userID, avatarURL string) error {
	s.mu.Lock()
	defer s.mu.Unlock()

	u, ok := s.users[userID]
	if !ok {
		return fmt.Errorf("user not found")
	}
	u.AvatarURL = avatarURL
	return nil
}

func (s *MockStore) CreateRoom(name string, isGroup bool, createdBy string) (*ChatRoom, error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	id := uuid.New().String()
	now := time.Now()
	room := &ChatRoom{
		ID: id, Name: name, IsGroup: isGroup,
		CreatedBy: createdBy, CreatedAt: now,
	}
	s.rooms[id] = room
	s.members[id] = make(map[string]bool)
	return room, nil
}

func (s *MockStore) FindOneOnOneRoom(userA, userB string) (*ChatRoom, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()

	for id, room := range s.rooms {
		if room.IsGroup {
			continue
		}
		m := s.members[id]
		if m[userA] && m[userB] {
			copy := *room
			return &copy, nil
		}
	}
	return nil, fmt.Errorf("room not found")
}

func (s *MockStore) DeleteRoom(id string) error {
	s.mu.Lock()
	defer s.mu.Unlock()

	delete(s.rooms, id)
	delete(s.members, id)
	delete(s.messages, id)
	return nil
}

func (s *MockStore) AddRoomMember(roomID, userID string) error {
	s.mu.Lock()
	defer s.mu.Unlock()

	if s.members[roomID] == nil {
		s.members[roomID] = make(map[string]bool)
	}
	s.members[roomID][userID] = true
	return nil
}

func (s *MockStore) GetUserRooms(userID string) ([]ChatRoom, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()

	var rooms []ChatRoom
	for roomID, memberSet := range s.members {
		if memberSet[userID] {
			if room, ok := s.rooms[roomID]; ok {
				rooms = append(rooms, *room)
			}
		}
	}
	return rooms, nil
}

func (s *MockStore) GetRoomMembers(roomID string) ([]User, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()

	memberSet := s.members[roomID]
	if memberSet == nil {
		return nil, nil
	}
	var users []User
	for uid := range memberSet {
		if u, ok := s.users[uid]; ok {
			users = append(users, *u)
		}
	}
	return users, nil
}

func (s *MockStore) IsRoomMember(roomID, userID string) bool {
	s.mu.RLock()
	defer s.mu.RUnlock()

	m := s.members[roomID]
	return m != nil && m[userID]
}

func (s *MockStore) CreateMessage(roomID, senderID, content, mediaURL, msgType string) (*Message, error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	id := uuid.New().String()
	now := time.Now()

	senderName := ""
	if u, ok := s.users[senderID]; ok {
		senderName = u.DisplayName
	}

	msg := Message{
		ID: id, RoomID: roomID, SenderID: senderID, SenderName: senderName,
		Content: content, MediaURL: mediaURL, MessageType: msgType, CreatedAt: now,
	}
	// Store newest first
	s.messages[roomID] = append([]Message{msg}, s.messages[roomID]...)
	return &msg, nil
}

func (s *MockStore) GetMessages(roomID string, limit, offset int) ([]Message, error) {
	s.mu.RLock()
	defer s.mu.RUnlock()

	msgs := s.messages[roomID]
	if offset >= len(msgs) {
		return nil, nil
	}
	end := offset + limit
	if end > len(msgs) {
		end = len(msgs)
	}
	result := make([]Message, end-offset)
	copy(result, msgs[offset:end])
	return result, nil
}

func (s *MockStore) DeleteMessagesBefore(roomID string, before time.Time) (int64, error) {
	s.mu.Lock()
	defer s.mu.Unlock()

	msgs := s.messages[roomID]
	var kept []Message
	var deleted int64
	for _, m := range msgs {
		if m.CreatedAt.Before(before) {
			deleted++
		} else {
			kept = append(kept, m)
		}
	}
	s.messages[roomID] = kept
	return deleted, nil
}

func (s *MockStore) MarkRead(messageID, userID string) error {
	s.mu.Lock()
	defer s.mu.Unlock()

	if s.readReceipts[messageID] == nil {
		s.readReceipts[messageID] = make(map[string]bool)
	}
	s.readReceipts[messageID][userID] = true
	return nil
}

func (s *MockStore) EnsureAIUsers() error {
	s.mu.Lock()
	defer s.mu.Unlock()

	aiUsers := []struct {
		ID, Username, DisplayName string
	}{
		{"ai-openai", "ai-openai", "ChatGPT"},
		{"ai-anthropic", "ai-anthropic", "Claude"},
		{"ai-gemini", "ai-gemini", "Gemini"},
		{"ai-grok", "ai-grok", "Grok"},
		{"ai-ollama", "ai-ollama", "Ollama"},
	}

	for _, u := range aiUsers {
		if _, exists := s.users[u.ID]; !exists {
			user := &User{
				ID: u.ID, Username: u.Username,
				Password: "!ai-system-user", DisplayName: u.DisplayName,
				CreatedAt: time.Now(),
			}
			s.users[u.ID] = user
			s.usersByName[u.Username] = user
			s.aiUsers[u.ID] = true
		}
	}
	return nil
}

func (s *MockStore) IsAIUser(userID string) bool {
	s.mu.RLock()
	defer s.mu.RUnlock()
	return s.aiUsers[userID]
}
