package main

import (
	"database/sql"
	"log"
	"time"

	"github.com/google/uuid"
	_ "github.com/mattn/go-sqlite3"
)

type Database struct {
	db *sql.DB
}

func NewDatabase(path string) (*Database, error) {
	db, err := sql.Open("sqlite3", path+"?_journal_mode=WAL&_foreign_keys=on")
	if err != nil {
		return nil, err
	}
	d := &Database{db: db}
	if err := d.migrate(); err != nil {
		return nil, err
	}
	return d, nil
}

func (d *Database) migrate() error {
	schema := `
	CREATE TABLE IF NOT EXISTS users (
		id TEXT PRIMARY KEY,
		username TEXT UNIQUE NOT NULL,
		password_hash TEXT NOT NULL,
		display_name TEXT NOT NULL,
		avatar_url TEXT DEFAULT '',
		created_at DATETIME DEFAULT CURRENT_TIMESTAMP
	);

	CREATE TABLE IF NOT EXISTS chat_rooms (
		id TEXT PRIMARY KEY,
		name TEXT NOT NULL,
		is_group BOOLEAN DEFAULT FALSE,
		created_by TEXT NOT NULL,
		created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
		FOREIGN KEY (created_by) REFERENCES users(id)
	);

	CREATE TABLE IF NOT EXISTS room_members (
		room_id TEXT NOT NULL,
		user_id TEXT NOT NULL,
		joined_at DATETIME DEFAULT CURRENT_TIMESTAMP,
		PRIMARY KEY (room_id, user_id),
		FOREIGN KEY (room_id) REFERENCES chat_rooms(id),
		FOREIGN KEY (user_id) REFERENCES users(id)
	);

	CREATE TABLE IF NOT EXISTS messages (
		id TEXT PRIMARY KEY,
		room_id TEXT NOT NULL,
		sender_id TEXT NOT NULL,
		content TEXT DEFAULT '',
		media_url TEXT DEFAULT '',
		message_type TEXT DEFAULT 'text',
		created_at DATETIME DEFAULT CURRENT_TIMESTAMP,
		FOREIGN KEY (room_id) REFERENCES chat_rooms(id),
		FOREIGN KEY (sender_id) REFERENCES users(id)
	);

	CREATE TABLE IF NOT EXISTS read_receipts (
		message_id TEXT NOT NULL,
		user_id TEXT NOT NULL,
		read_at DATETIME DEFAULT CURRENT_TIMESTAMP,
		PRIMARY KEY (message_id, user_id),
		FOREIGN KEY (message_id) REFERENCES messages(id),
		FOREIGN KEY (user_id) REFERENCES users(id)
	);

	CREATE INDEX IF NOT EXISTS idx_messages_room ON messages(room_id, created_at);
	CREATE INDEX IF NOT EXISTS idx_room_members_user ON room_members(user_id);
	`
	_, err := d.db.Exec(schema)
	return err
}

// User operations

func (d *Database) CreateUser(username, passwordHash, displayName string) (*User, error) {
	id := uuid.New().String()
	now := time.Now()
	_, err := d.db.Exec(
		"INSERT INTO users (id, username, password_hash, display_name, created_at) VALUES (?, ?, ?, ?, ?)",
		id, username, passwordHash, displayName, now,
	)
	if err != nil {
		return nil, err
	}
	return &User{ID: id, Username: username, DisplayName: displayName, CreatedAt: now}, nil
}

func (d *Database) GetUserByUsername(username string) (*User, error) {
	u := &User{}
	err := d.db.QueryRow(
		"SELECT id, username, password_hash, display_name, avatar_url, created_at FROM users WHERE username = ?",
		username,
	).Scan(&u.ID, &u.Username, &u.Password, &u.DisplayName, &u.AvatarURL, &u.CreatedAt)
	if err != nil {
		return nil, err
	}
	return u, nil
}

func (d *Database) GetUserByID(id string) (*User, error) {
	u := &User{}
	err := d.db.QueryRow(
		"SELECT id, username, password_hash, display_name, avatar_url, created_at FROM users WHERE id = ?",
		id,
	).Scan(&u.ID, &u.Username, &u.Password, &u.DisplayName, &u.AvatarURL, &u.CreatedAt)
	if err != nil {
		return nil, err
	}
	return u, nil
}

func (d *Database) SearchUsers(query string) ([]User, error) {
	rows, err := d.db.Query(
		"SELECT id, username, display_name, avatar_url, created_at FROM users WHERE (username LIKE ? OR display_name LIKE ?) AND id NOT LIKE 'ai-%' LIMIT 20",
		"%"+query+"%", "%"+query+"%",
	)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var users []User
	for rows.Next() {
		var u User
		if err := rows.Scan(&u.ID, &u.Username, &u.DisplayName, &u.AvatarURL, &u.CreatedAt); err != nil {
			return nil, err
		}
		users = append(users, u)
	}
	return users, nil
}

func (d *Database) UpdateAvatar(userID, avatarURL string) error {
	_, err := d.db.Exec("UPDATE users SET avatar_url = ? WHERE id = ?", avatarURL, userID)
	return err
}

// Chat room operations

func (d *Database) CreateRoom(name string, isGroup bool, createdBy string) (*ChatRoom, error) {
	id := uuid.New().String()
	now := time.Now()
	_, err := d.db.Exec(
		"INSERT INTO chat_rooms (id, name, is_group, created_by, created_at) VALUES (?, ?, ?, ?, ?)",
		id, name, isGroup, createdBy, now,
	)
	if err != nil {
		return nil, err
	}
	return &ChatRoom{ID: id, Name: name, IsGroup: isGroup, CreatedBy: createdBy, CreatedAt: now}, nil
}

func (d *Database) FindOneOnOneRoom(userID1, userID2 string) (*ChatRoom, error) {
	row := d.db.QueryRow(`
		SELECT cr.id, cr.name, cr.is_group, cr.created_by, cr.created_at
		FROM chat_rooms cr
		JOIN room_members rm1 ON cr.id = rm1.room_id AND rm1.user_id = ?
		JOIN room_members rm2 ON cr.id = rm2.room_id AND rm2.user_id = ?
		WHERE cr.is_group = 0
	`, userID1, userID2)

	var room ChatRoom
	err := row.Scan(&room.ID, &room.Name, &room.IsGroup, &room.CreatedBy, &room.CreatedAt)
	if err != nil {
		return nil, err
	}
	return &room, nil
}

func (d *Database) DeleteRoom(roomID string) error {
	tx, err := d.db.Begin()
	if err != nil {
		return err
	}
	tx.Exec("DELETE FROM messages WHERE room_id = ?", roomID)
	tx.Exec("DELETE FROM room_members WHERE room_id = ?", roomID)
	tx.Exec("DELETE FROM chat_rooms WHERE id = ?", roomID)
	return tx.Commit()
}

func (d *Database) AddRoomMember(roomID, userID string) error {
	_, err := d.db.Exec(
		"INSERT OR IGNORE INTO room_members (room_id, user_id, joined_at) VALUES (?, ?, ?)",
		roomID, userID, time.Now(),
	)
	return err
}

func (d *Database) GetUserRooms(userID string) ([]ChatRoom, error) {
	rows, err := d.db.Query(`
		SELECT cr.id, cr.name, cr.is_group, cr.created_by, cr.created_at
		FROM chat_rooms cr
		JOIN room_members rm ON cr.id = rm.room_id
		WHERE rm.user_id = ?
		ORDER BY cr.created_at DESC
	`, userID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var rooms []ChatRoom
	for rows.Next() {
		var r ChatRoom
		if err := rows.Scan(&r.ID, &r.Name, &r.IsGroup, &r.CreatedBy, &r.CreatedAt); err != nil {
			return nil, err
		}
		rooms = append(rooms, r)
	}
	return rooms, nil
}

func (d *Database) GetRoomMembers(roomID string) ([]User, error) {
	rows, err := d.db.Query(`
		SELECT u.id, u.username, u.display_name, u.avatar_url, u.created_at
		FROM users u
		JOIN room_members rm ON u.id = rm.user_id
		WHERE rm.room_id = ?
	`, roomID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var users []User
	for rows.Next() {
		var u User
		if err := rows.Scan(&u.ID, &u.Username, &u.DisplayName, &u.AvatarURL, &u.CreatedAt); err != nil {
			return nil, err
		}
		users = append(users, u)
	}
	return users, nil
}

func (d *Database) IsRoomMember(roomID, userID string) bool {
	var count int
	err := d.db.QueryRow("SELECT COUNT(*) FROM room_members WHERE room_id = ? AND user_id = ?", roomID, userID).Scan(&count)
	return err == nil && count > 0
}

// Message operations

func (d *Database) CreateMessage(roomID, senderID, content, mediaURL, msgType string) (*Message, error) {
	id := uuid.New().String()
	now := time.Now()
	_, err := d.db.Exec(
		"INSERT INTO messages (id, room_id, sender_id, content, media_url, message_type, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)",
		id, roomID, senderID, content, mediaURL, msgType, now,
	)
	if err != nil {
		return nil, err
	}

	sender, _ := d.GetUserByID(senderID)
	senderName := ""
	if sender != nil {
		senderName = sender.DisplayName
	}

	return &Message{
		ID: id, RoomID: roomID, SenderID: senderID, SenderName: senderName,
		Content: content, MediaURL: mediaURL, MessageType: msgType, CreatedAt: now,
	}, nil
}

func (d *Database) GetMessages(roomID string, limit, offset int) ([]Message, error) {
	rows, err := d.db.Query(`
		SELECT m.id, m.room_id, m.sender_id, u.display_name, m.content, m.media_url, m.message_type, m.created_at
		FROM messages m
		JOIN users u ON m.sender_id = u.id
		WHERE m.room_id = ?
		ORDER BY m.created_at DESC
		LIMIT ? OFFSET ?
	`, roomID, limit, offset)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var messages []Message
	for rows.Next() {
		var m Message
		if err := rows.Scan(&m.ID, &m.RoomID, &m.SenderID, &m.SenderName, &m.Content, &m.MediaURL, &m.MessageType, &m.CreatedAt); err != nil {
			log.Printf("Error scanning message: %v", err)
			continue
		}
		messages = append(messages, m)
	}
	return messages, nil
}

// Read receipts

func (d *Database) MarkRead(messageID, userID string) error {
	_, err := d.db.Exec(
		"INSERT OR IGNORE INTO read_receipts (message_id, user_id, read_at) VALUES (?, ?, ?)",
		messageID, userID, time.Now(),
	)
	return err
}

// AI user operations

func (d *Database) EnsureAIUsers() error {
	aiUsers := []struct {
		ID          string
		Username    string
		DisplayName string
	}{
		{"ai-openai", "ai-openai", "ChatGPT"},
		{"ai-anthropic", "ai-anthropic", "Claude"},
		{"ai-gemini", "ai-gemini", "Gemini"},
		{"ai-grok", "ai-grok", "Grok"},
		{"ai-ollama", "ai-ollama", "Ollama"},
	}

	for _, u := range aiUsers {
		_, err := d.db.Exec(
			"INSERT OR IGNORE INTO users (id, username, password_hash, display_name, created_at) VALUES (?, ?, ?, ?, ?)",
			u.ID, u.Username, "!ai-system-user", u.DisplayName, time.Now(),
		)
		if err != nil {
			return err
		}
	}
	return nil
}

func (d *Database) IsAIUser(userID string) bool {
	aiUsers := map[string]bool{
		"ai-openai": true, "ai-anthropic": true,
		"ai-gemini": true, "ai-grok": true,
		"ai-ollama": true,
	}
	return aiUsers[userID]
}

func (d *Database) DeleteMessagesBefore(roomID string, before time.Time) (int64, error) {
	result, err := d.db.Exec(
		"DELETE FROM messages WHERE room_id = ? AND created_at < ?",
		roomID, before,
	)
	if err != nil {
		return 0, err
	}
	return result.RowsAffected()
}

func (d *Database) Close() error {
	return d.db.Close()
}
