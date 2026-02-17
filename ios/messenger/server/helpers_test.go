package main

import (
	"github.com/gorilla/mux"
)

// newTestServer creates a Server with mock dependencies for testing.
func newTestServer() (*Server, *MockStore, *MockBroker) {
	store := NewMockStore()
	broker := NewMockBroker()
	config := &Config{
		Port:        "0",
		JWTSecret:   "test-secret",
		DBPath:      ":memory:",
		MediaDir:    "/tmp/test-media",
		OpenAIKey:   "test-key",
		OpenAIModel: "gpt-test",
	}

	s := &Server{
		config: config,
		db:     store,
		rmq:    broker,
		router: mux.NewRouter(),
	}
	s.hub = NewHub(s)
	return s, store, broker
}
