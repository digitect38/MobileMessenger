package main

import (
	"testing"
	"time"
)

func TestHashPassword(t *testing.T) {
	hash, err := HashPassword("testpass123")
	if err != nil {
		t.Fatalf("HashPassword failed: %v", err)
	}
	if hash == "" {
		t.Fatal("HashPassword returned empty string")
	}
	if hash == "testpass123" {
		t.Fatal("HashPassword returned plaintext password")
	}
}

func TestCheckPassword(t *testing.T) {
	hash, _ := HashPassword("correct-password")

	if !CheckPassword("correct-password", hash) {
		t.Error("CheckPassword should return true for correct password")
	}
	if CheckPassword("wrong-password", hash) {
		t.Error("CheckPassword should return false for wrong password")
	}
}

func TestGenerateAndValidateToken(t *testing.T) {
	secret := "test-secret-key"
	token, err := GenerateToken("user-123", "alice", secret)
	if err != nil {
		t.Fatalf("GenerateToken failed: %v", err)
	}
	if token == "" {
		t.Fatal("GenerateToken returned empty token")
	}

	claims, err := ValidateToken(token, secret)
	if err != nil {
		t.Fatalf("ValidateToken failed: %v", err)
	}
	if claims.UserID != "user-123" {
		t.Errorf("UserID = %q, want %q", claims.UserID, "user-123")
	}
	if claims.Username != "alice" {
		t.Errorf("Username = %q, want %q", claims.Username, "alice")
	}
}

func TestValidateTokenWrongSecret(t *testing.T) {
	token, _ := GenerateToken("user-123", "alice", "secret-1")
	_, err := ValidateToken(token, "secret-2")
	if err == nil {
		t.Error("ValidateToken should fail with wrong secret")
	}
}

func TestValidateTokenExpired(t *testing.T) {
	// We can't easily create an expired token without manipulating time,
	// but we can test that a garbage token fails.
	_, err := ValidateToken("not-a-valid-token", "secret")
	if err == nil {
		t.Error("ValidateToken should fail with invalid token")
	}
}

func TestValidateTokenEmpty(t *testing.T) {
	_, err := ValidateToken("", "secret")
	if err == nil {
		t.Error("ValidateToken should fail with empty token")
	}
}

func TestGenerateTokenExpiry(t *testing.T) {
	secret := "test-secret"
	token, _ := GenerateToken("user-1", "bob", secret)
	claims, err := ValidateToken(token, secret)
	if err != nil {
		t.Fatalf("ValidateToken failed: %v", err)
	}
	// Token should expire ~72 hours from now
	expiry := claims.ExpiresAt.Time
	expected := time.Now().Add(72 * time.Hour)
	diff := expiry.Sub(expected)
	if diff < -time.Minute || diff > time.Minute {
		t.Errorf("Token expiry off by %v", diff)
	}
}
