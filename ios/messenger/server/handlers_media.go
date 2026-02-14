package main

import (
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"path/filepath"

	"github.com/google/uuid"
	"github.com/gorilla/mux"
)

func (s *Server) HandleUpload(w http.ResponseWriter, r *http.Request) {
	_ = GetClaims(r) // ensure authenticated

	if err := r.ParseMultipartForm(10 << 20); err != nil { // 10 MB limit
		writeJSON(w, http.StatusBadRequest, ErrorResponse{Error: "file too large (max 10MB)"})
		return
	}

	file, header, err := r.FormFile("file")
	if err != nil {
		writeJSON(w, http.StatusBadRequest, ErrorResponse{Error: "no file provided"})
		return
	}
	defer file.Close()

	// Generate unique filename
	ext := filepath.Ext(header.Filename)
	mediaID := uuid.New().String()
	filename := mediaID + ext

	// Ensure upload directory exists
	if err := os.MkdirAll(s.config.MediaDir, 0755); err != nil {
		writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to create upload directory"})
		return
	}

	dst, err := os.Create(filepath.Join(s.config.MediaDir, filename))
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to save file"})
		return
	}
	defer dst.Close()

	if _, err := io.Copy(dst, file); err != nil {
		writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to save file"})
		return
	}

	mediaURL := fmt.Sprintf("/api/media/%s", filename)
	writeJSON(w, http.StatusCreated, map[string]string{
		"media_id":  mediaID,
		"media_url": mediaURL,
		"filename":  filename,
	})
}

func (s *Server) HandleUpdateAvatar(w http.ResponseWriter, r *http.Request) {
	claims := GetClaims(r)

	var req struct {
		AvatarURL string `json:"avatar_url"`
	}
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, ErrorResponse{Error: "invalid request body"})
		return
	}

	if err := s.db.UpdateAvatar(claims.UserID, req.AvatarURL); err != nil {
		writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to update avatar"})
		return
	}

	user, err := s.db.GetUserByID(claims.UserID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to fetch user"})
		return
	}
	user.Password = ""
	writeJSON(w, http.StatusOK, user)
}

func (s *Server) HandleGetMedia(w http.ResponseWriter, r *http.Request) {
	id := mux.Vars(r)["id"]
	filePath := filepath.Join(s.config.MediaDir, filepath.Base(id))

	if _, err := os.Stat(filePath); os.IsNotExist(err) {
		writeJSON(w, http.StatusNotFound, ErrorResponse{Error: "file not found"})
		return
	}

	http.ServeFile(w, r, filePath)
}
