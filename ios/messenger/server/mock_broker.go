package main

import (
	"sync"

	"github.com/streadway/amqp"
)

// MockBroker is an in-memory MessageBroker for tests.
type MockBroker struct {
	mu        sync.Mutex
	queues    map[string]bool                // userID -> queue exists
	bindings  map[string]map[string]bool     // userID -> set of roomIDs
	published []publishedMessage             // all published messages for inspection
	channels  map[string]chan amqp.Delivery  // userID -> delivery channel
}

type publishedMessage struct {
	RoomID  string
	UserID  string // empty if published to room
	Message WSMessage
}

func NewMockBroker() *MockBroker {
	return &MockBroker{
		queues:   make(map[string]bool),
		bindings: make(map[string]map[string]bool),
		channels: make(map[string]chan amqp.Delivery),
	}
}

func (b *MockBroker) EnsureUserQueue(userID string) error {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.queues[userID] = true
	return nil
}

func (b *MockBroker) BindToRoom(userID, roomID string) error {
	b.mu.Lock()
	defer b.mu.Unlock()
	if b.bindings[userID] == nil {
		b.bindings[userID] = make(map[string]bool)
	}
	b.bindings[userID][roomID] = true
	return nil
}

func (b *MockBroker) PublishToRoom(roomID string, msg WSMessage) error {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.published = append(b.published, publishedMessage{RoomID: roomID, Message: msg})
	return nil
}

func (b *MockBroker) PublishToUser(userID string, msg WSMessage) error {
	b.mu.Lock()
	defer b.mu.Unlock()
	b.published = append(b.published, publishedMessage{UserID: userID, Message: msg})
	return nil
}

func (b *MockBroker) Consume(userID string) (<-chan amqp.Delivery, error) {
	b.mu.Lock()
	defer b.mu.Unlock()
	ch := make(chan amqp.Delivery, 256)
	b.channels[userID] = ch
	return ch, nil
}

func (b *MockBroker) Close() {}

// GetPublished returns all published messages (for test assertions).
func (b *MockBroker) GetPublished() []publishedMessage {
	b.mu.Lock()
	defer b.mu.Unlock()
	result := make([]publishedMessage, len(b.published))
	copy(result, b.published)
	return result
}
