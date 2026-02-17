package main

import (
	"time"

	"github.com/streadway/amqp"
)

// Store abstracts all database operations.
type Store interface {
	CreateUser(username, passwordHash, displayName string) (*User, error)
	GetUserByUsername(username string) (*User, error)
	GetUserByID(id string) (*User, error)
	SearchUsers(query string) ([]User, error)
	UpdateAvatar(userID, avatarURL string) error
	CreateRoom(name string, isGroup bool, createdBy string) (*ChatRoom, error)
	FindOneOnOneRoom(userA, userB string) (*ChatRoom, error)
	DeleteRoom(id string) error
	AddRoomMember(roomID, userID string) error
	GetUserRooms(userID string) ([]ChatRoom, error)
	GetRoomMembers(roomID string) ([]User, error)
	IsRoomMember(roomID, userID string) bool
	CreateMessage(roomID, senderID, content, mediaURL, msgType string) (*Message, error)
	GetMessages(roomID string, limit, offset int) ([]Message, error)
	DeleteMessagesBefore(roomID string, before time.Time) (int64, error)
	MarkRead(messageID, userID string) error
	EnsureAIUsers() error
	IsAIUser(userID string) bool
}

// MessageBroker abstracts the message queue (RabbitMQ).
type MessageBroker interface {
	EnsureUserQueue(userID string) error
	BindToRoom(userID, roomID string) error
	PublishToRoom(roomID string, msg WSMessage) error
	PublishToUser(userID string, msg WSMessage) error
	Consume(userID string) (<-chan amqp.Delivery, error)
	Close()
}

// AIBot abstracts the AI chat bot.
type AIBot interface {
	HandleMessage(roomID, senderID, content, mediaURL string)
	UserID() string
	Model() string
}

// OpenAIClient abstracts HTTP calls to the OpenAI API.
type OpenAIClient interface {
	ChatCompletion(messages []openAIChatMessage, model string) (string, error)
	GenerateImage(prompt string) ([]byte, error)
	GenerateVideo(prompt string) ([]byte, error)
}
