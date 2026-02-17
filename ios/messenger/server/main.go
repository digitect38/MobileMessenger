package main

import (
	"log"
	"net/http"

	"github.com/gorilla/mux"
)

type Server struct {
	config *Config
	db     Store
	rmq    MessageBroker
	hub    *Hub
	router *mux.Router
	bot    AIBot
}

func main() {
	config := LoadConfig()

	// Initialize database
	db, err := NewDatabase(config.DBPath)
	if err != nil {
		log.Fatalf("Failed to initialize database: %v", err)
	}
	defer db.Close()
	log.Println("Database initialized")

	// Initialize RabbitMQ
	rmq, err := NewRabbitMQ(config.RabbitMQURL)
	if err != nil {
		log.Fatalf("Failed to connect to RabbitMQ: %v", err)
	}
	defer rmq.Close()
	log.Println("RabbitMQ connected")

	// Ensure AI system users exist
	if err := db.EnsureAIUsers(); err != nil {
		log.Printf("Warning: failed to create AI users: %v", err)
	} else {
		log.Println("AI system users ready")
	}

	// Create server
	s := &Server{
		config: config,
		db:     db,
		rmq:    rmq,
		router: mux.NewRouter(),
	}
	s.hub = NewHub(s)

	// Initialize ChatGPT bot if API key is configured
	if config.OpenAIKey != "" {
		bot, err := NewBot(s)
		if err != nil {
			log.Printf("Failed to initialize ChatGPT bot: %v", err)
		} else {
			s.bot = bot
			log.Println("ChatGPT bot initialized")
		}
	} else {
		log.Println("ChatGPT bot disabled (no OPENAI_API_KEY set)")
	}

	// Setup routes
	s.setupRoutes()

	log.Printf("Server starting on :%s", config.Port)
	if err := http.ListenAndServe(":"+config.Port, CORSMiddleware(s.router)); err != nil {
		log.Fatalf("Server failed: %v", err)
	}
}

func (s *Server) setupRoutes() {
	// Public routes
	s.router.HandleFunc("/api/register", s.HandleRegister).Methods("POST", "OPTIONS")
	s.router.HandleFunc("/api/login", s.HandleLogin).Methods("POST", "OPTIONS")

	// WebSocket (auth via query param)
	s.router.HandleFunc("/ws", s.HandleWebSocket)

	// Media download (public with filename)
	s.router.HandleFunc("/api/media/{id}", s.HandleGetMedia).Methods("GET")

	// AI status (public, no auth)
	s.router.HandleFunc("/api/ai/status", s.HandleAIStatus).Methods("GET", "OPTIONS")

	// Protected routes
	api := s.router.PathPrefix("/api").Subrouter()
	api.Use(s.AuthMiddleware)

	api.HandleFunc("/rooms", s.HandleListRooms).Methods("GET")
	api.HandleFunc("/rooms", s.HandleCreateRoom).Methods("POST")
	api.HandleFunc("/rooms/{id}", s.HandleDeleteRoom).Methods("DELETE")
	api.HandleFunc("/rooms/{id}/members", s.HandleAddMember).Methods("POST")
	api.HandleFunc("/rooms/{id}/messages", s.HandleGetMessages).Methods("GET")
	api.HandleFunc("/rooms/{id}/messages", s.HandleSaveAIMessage).Methods("POST")
	api.HandleFunc("/rooms/{id}/messages", s.HandleArchiveMessages).Methods("DELETE")
	api.HandleFunc("/upload", s.HandleUpload).Methods("POST")
	api.HandleFunc("/users/me/avatar", s.HandleUpdateAvatar).Methods("PUT")
	api.HandleFunc("/users", s.HandleSearchUsers).Methods("GET")
	api.HandleFunc("/execute", s.HandleExecuteCode).Methods("POST")
}
