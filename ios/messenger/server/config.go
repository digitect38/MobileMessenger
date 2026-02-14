package main

import (
	"os"
)

type Config struct {
	Port        string
	RabbitMQURL string
	JWTSecret   string
	DBPath      string
	MediaDir    string
	OpenAIKey   string
	OpenAIModel string
}

func LoadConfig() *Config {
	return &Config{
		Port:        getEnv("PORT", "8080"),
		RabbitMQURL: getEnv("RABBITMQ_URL", "amqp://messenger:messenger123@localhost:5672/"),
		JWTSecret:   getEnv("JWT_SECRET", "messenger-secret-key-change-in-production"),
		DBPath:      getEnv("DB_PATH", "messenger.db"),
		MediaDir:    getEnv("MEDIA_DIR", "uploads"),
		OpenAIKey:   getEnv("OPENAI_API_KEY", ""),
		OpenAIModel: getEnv("OPENAI_MODEL", "gpt-5.2"),
	}
}

func getEnv(key, fallback string) string {
	if val := os.Getenv(key); val != "" {
		return val
	}
	return fallback
}
