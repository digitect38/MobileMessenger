package main

import (
	"os"
	"testing"
)

func TestLoadConfigDefaults(t *testing.T) {
	// Clear env vars to ensure defaults
	os.Unsetenv("PORT")
	os.Unsetenv("RABBITMQ_URL")
	os.Unsetenv("JWT_SECRET")
	os.Unsetenv("DB_PATH")
	os.Unsetenv("MEDIA_DIR")
	os.Unsetenv("OPENAI_API_KEY")
	os.Unsetenv("OPENAI_MODEL")

	cfg := LoadConfig()

	if cfg.Port != "8080" {
		t.Errorf("Port = %q, want %q", cfg.Port, "8080")
	}
	if cfg.DBPath != "messenger.db" {
		t.Errorf("DBPath = %q, want %q", cfg.DBPath, "messenger.db")
	}
	if cfg.MediaDir != "uploads" {
		t.Errorf("MediaDir = %q, want %q", cfg.MediaDir, "uploads")
	}
	if cfg.OpenAIKey != "" {
		t.Errorf("OpenAIKey = %q, want empty", cfg.OpenAIKey)
	}
	if cfg.OpenAIModel != "gpt-5.2" {
		t.Errorf("OpenAIModel = %q, want %q", cfg.OpenAIModel, "gpt-5.2")
	}
}

func TestLoadConfigFromEnv(t *testing.T) {
	os.Setenv("PORT", "9090")
	os.Setenv("DB_PATH", "/tmp/test.db")
	os.Setenv("OPENAI_API_KEY", "sk-test")
	defer func() {
		os.Unsetenv("PORT")
		os.Unsetenv("DB_PATH")
		os.Unsetenv("OPENAI_API_KEY")
	}()

	cfg := LoadConfig()

	if cfg.Port != "9090" {
		t.Errorf("Port = %q, want %q", cfg.Port, "9090")
	}
	if cfg.DBPath != "/tmp/test.db" {
		t.Errorf("DBPath = %q, want %q", cfg.DBPath, "/tmp/test.db")
	}
	if cfg.OpenAIKey != "sk-test" {
		t.Errorf("OpenAIKey = %q, want %q", cfg.OpenAIKey, "sk-test")
	}
}

func TestGetEnvFallback(t *testing.T) {
	os.Unsetenv("NONEXISTENT_KEY_123")
	val := getEnv("NONEXISTENT_KEY_123", "default-value")
	if val != "default-value" {
		t.Errorf("got %q, want %q", val, "default-value")
	}
}

func TestGetEnvOverride(t *testing.T) {
	os.Setenv("TEST_KEY_XYZ", "override")
	defer os.Unsetenv("TEST_KEY_XYZ")

	val := getEnv("TEST_KEY_XYZ", "default")
	if val != "override" {
		t.Errorf("got %q, want %q", val, "override")
	}
}
