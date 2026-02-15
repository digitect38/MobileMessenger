package main

import (
	"encoding/json"
	"fmt"
	"log"
	"sync"

	"github.com/streadway/amqp"
)

type RabbitMQ struct {
	conn     *amqp.Connection
	channel  *amqp.Channel
	mu       sync.Mutex
	queues   map[string]bool // track declared queues
}

func NewRabbitMQ(url string) (*RabbitMQ, error) {
	conn, err := amqp.Dial(url)
	if err != nil {
		return nil, fmt.Errorf("failed to connect to RabbitMQ: %w", err)
	}

	ch, err := conn.Channel()
	if err != nil {
		conn.Close()
		return nil, fmt.Errorf("failed to open channel: %w", err)
	}

	rmq := &RabbitMQ{
		conn:    conn,
		channel: ch,
		queues:  make(map[string]bool),
	}

	// Declare the direct exchange for 1-on-1 messaging
	if err := ch.ExchangeDeclare("messenger.direct", "direct", true, false, false, false, nil); err != nil {
		return nil, fmt.Errorf("failed to declare direct exchange: %w", err)
	}

	// Declare the topic exchange for group messaging
	if err := ch.ExchangeDeclare("messenger.group", "topic", true, false, false, false, nil); err != nil {
		return nil, fmt.Errorf("failed to declare group exchange: %w", err)
	}

	return rmq, nil
}

// EnsureUserQueue creates a queue for a user and binds it to the direct exchange
func (r *RabbitMQ) EnsureUserQueue(userID string) error {
	r.mu.Lock()
	defer r.mu.Unlock()

	queueName := fmt.Sprintf("user.%s", userID)
	if r.queues[queueName] {
		return nil
	}

	_, err := r.channel.QueueDeclare(queueName, true, false, false, false, nil)
	if err != nil {
		return fmt.Errorf("failed to declare queue %s: %w", queueName, err)
	}

	// Bind to direct exchange so this user receives direct messages
	if err := r.channel.QueueBind(queueName, userID, "messenger.direct", false, nil); err != nil {
		return fmt.Errorf("failed to bind queue: %w", err)
	}

	r.queues[queueName] = true
	return nil
}

// BindToRoom binds a user's queue to a room's topic on the group exchange
func (r *RabbitMQ) BindToRoom(userID, roomID string) error {
	r.mu.Lock()
	defer r.mu.Unlock()

	queueName := fmt.Sprintf("user.%s", userID)
	return r.channel.QueueBind(queueName, fmt.Sprintf("room.%s", roomID), "messenger.group", false, nil)
}

// PublishToUser sends a message to a specific user via the direct exchange
func (r *RabbitMQ) PublishToUser(userID string, msg WSMessage) error {
	body, err := json.Marshal(msg)
	if err != nil {
		return err
	}
	return r.channel.Publish("messenger.direct", userID, false, false, amqp.Publishing{
		ContentType: "application/json",
		Body:        body,
	})
}

// PublishToRoom sends a message to all members of a room via the group exchange
func (r *RabbitMQ) PublishToRoom(roomID string, msg WSMessage) error {
	body, err := json.Marshal(msg)
	if err != nil {
		return err
	}
	return r.channel.Publish("messenger.group", fmt.Sprintf("room.%s", roomID), false, false, amqp.Publishing{
		ContentType: "application/json",
		Body:        body,
	})
}

// Consume starts consuming messages from a user's queue
func (r *RabbitMQ) Consume(userID string) (<-chan amqp.Delivery, error) {
	queueName := fmt.Sprintf("user.%s", userID)
	consumerTag := fmt.Sprintf("consumer.%s", userID)
	_ = r.channel.Cancel(consumerTag, false)
	return r.channel.Consume(queueName, consumerTag, true, false, false, false, nil)
}

// Close closes the RabbitMQ connection
func (r *RabbitMQ) Close() {
	if r.channel != nil {
		if err := r.channel.Close(); err != nil {
			log.Printf("Error closing RabbitMQ channel: %v", err)
		}
	}
	if r.conn != nil {
		if err := r.conn.Close(); err != nil {
			log.Printf("Error closing RabbitMQ connection: %v", err)
		}
	}
}
