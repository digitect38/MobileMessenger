package main

import (
	"encoding/json"
	"log"
	"net/http"
	"strconv"
	"time"

	"github.com/gorilla/mux"
)

func (s *Server) HandleListRooms(w http.ResponseWriter, r *http.Request) {
	claims := GetClaims(r)
	rooms, err := s.db.GetUserRooms(claims.UserID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to list rooms"})
		return
	}
	if rooms == nil {
		rooms = []ChatRoom{}
	}

	// Populate members for each room
	for i := range rooms {
		members, err := s.db.GetRoomMembers(rooms[i].ID)
		if err == nil {
			rooms[i].Members = members
		}
	}

	writeJSON(w, http.StatusOK, rooms)
}

func (s *Server) HandleCreateRoom(w http.ResponseWriter, r *http.Request) {
	claims := GetClaims(r)

	var req CreateRoomRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, ErrorResponse{Error: "invalid request body"})
		return
	}

	if !req.IsGroup && len(req.Members) != 1 {
		writeJSON(w, http.StatusBadRequest, ErrorResponse{Error: "1-on-1 chat requires exactly one other member"})
		return
	}

	if req.Name == "" {
		if req.IsGroup {
			req.Name = "New Group"
		} else {
			// Use the other user's name for 1-on-1
			other, err := s.db.GetUserByID(req.Members[0])
			if err != nil {
				req.Name = "Chat"
			} else {
				req.Name = other.DisplayName
			}
		}
	}

	// For 1-on-1 chats, reuse existing room if one exists
	if !req.IsGroup && len(req.Members) == 1 {
		existing, err := s.db.FindOneOnOneRoom(claims.UserID, req.Members[0])
		if err == nil && existing != nil {
			members, _ := s.db.GetRoomMembers(existing.ID)
			existing.Members = members
			writeJSON(w, http.StatusOK, existing)
			return
		}
	}

	room, err := s.db.CreateRoom(req.Name, req.IsGroup, claims.UserID)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to create room"})
		return
	}

	// Add creator as member
	if err := s.db.AddRoomMember(room.ID, claims.UserID); err != nil {
		writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to add creator to room"})
		return
	}

	// Add other members
	for _, memberID := range req.Members {
		if err := s.db.AddRoomMember(room.ID, memberID); err != nil {
			continue
		}
		// Bind member queue to room in RabbitMQ
		if err := s.rmq.BindToRoom(memberID, room.ID); err != nil {
			continue
		}
	}

	// Bind creator to room
	if err := s.rmq.BindToRoom(claims.UserID, room.ID); err != nil {
		// non-fatal
	}

	// Populate members
	members, _ := s.db.GetRoomMembers(room.ID)
	room.Members = members

	writeJSON(w, http.StatusCreated, room)
}

func (s *Server) HandleDeleteRoom(w http.ResponseWriter, r *http.Request) {
	claims := GetClaims(r)
	roomID := mux.Vars(r)["id"]

	if !s.db.IsRoomMember(roomID, claims.UserID) {
		writeJSON(w, http.StatusForbidden, ErrorResponse{Error: "not a member of this room"})
		return
	}

	if err := s.db.DeleteRoom(roomID); err != nil {
		writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to delete room"})
		return
	}

	writeJSON(w, http.StatusOK, map[string]string{"status": "deleted"})
}

func (s *Server) HandleAddMember(w http.ResponseWriter, r *http.Request) {
	claims := GetClaims(r)
	roomID := mux.Vars(r)["id"]

	if !s.db.IsRoomMember(roomID, claims.UserID) {
		writeJSON(w, http.StatusForbidden, ErrorResponse{Error: "not a member of this room"})
		return
	}

	var req AddMemberRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, ErrorResponse{Error: "invalid request body"})
		return
	}

	if err := s.db.AddRoomMember(roomID, req.UserID); err != nil {
		writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to add member"})
		return
	}

	// Bind new member to room in RabbitMQ
	s.rmq.BindToRoom(req.UserID, roomID)

	writeJSON(w, http.StatusOK, map[string]string{"status": "member added"})
}

func (s *Server) HandleGetMessages(w http.ResponseWriter, r *http.Request) {
	claims := GetClaims(r)
	roomID := mux.Vars(r)["id"]

	if !s.db.IsRoomMember(roomID, claims.UserID) {
		writeJSON(w, http.StatusForbidden, ErrorResponse{Error: "not a member of this room"})
		return
	}

	limit := 50
	offset := 0
	if l := r.URL.Query().Get("limit"); l != "" {
		if v, err := strconv.Atoi(l); err == nil && v > 0 && v <= 100 {
			limit = v
		}
	}
	if o := r.URL.Query().Get("offset"); o != "" {
		if v, err := strconv.Atoi(o); err == nil && v >= 0 {
			offset = v
		}
	}

	messages, err := s.db.GetMessages(roomID, limit, offset)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to get messages"})
		return
	}
	if messages == nil {
		messages = []Message{}
	}

	writeJSON(w, http.StatusOK, messages)
}

// SaveAIMessageRequest is the body for POST /api/rooms/{id}/messages
type SaveAIMessageRequest struct {
	SenderID string `json:"sender_id"`
	Content  string `json:"content"`
	MediaURL string `json:"media_url"`
}

func (s *Server) HandleSaveAIMessage(w http.ResponseWriter, r *http.Request) {
	claims := GetClaims(r)
	roomID := mux.Vars(r)["id"]

	if !s.db.IsRoomMember(roomID, claims.UserID) {
		writeJSON(w, http.StatusForbidden, ErrorResponse{Error: "not a member of this room"})
		return
	}

	var req SaveAIMessageRequest
	if err := json.NewDecoder(r.Body).Decode(&req); err != nil {
		writeJSON(w, http.StatusBadRequest, ErrorResponse{Error: "invalid request body"})
		return
	}

	// Default sender_id to authenticated user if empty
	if req.SenderID == "" {
		req.SenderID = claims.UserID
	}

	// sender_id must be either the authenticated user or an AI user
	if req.SenderID != claims.UserID && !s.db.IsAIUser(req.SenderID) {
		writeJSON(w, http.StatusBadRequest, ErrorResponse{Error: "sender_id must be the current user or an AI user"})
		return
	}

	msg, err := s.db.CreateMessage(roomID, req.SenderID, req.Content, req.MediaURL, "text")
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to save message"})
		return
	}

	writeJSON(w, http.StatusCreated, msg)
}

func (s *Server) HandleArchiveMessages(w http.ResponseWriter, r *http.Request) {
	claims := GetClaims(r)
	roomID := mux.Vars(r)["id"]

	if !s.db.IsRoomMember(roomID, claims.UserID) {
		writeJSON(w, http.StatusForbidden, ErrorResponse{Error: "not a member of this room"})
		return
	}

	beforeStr := r.URL.Query().Get("before")
	if beforeStr == "" {
		writeJSON(w, http.StatusBadRequest, ErrorResponse{Error: "query parameter 'before' required (RFC3339)"})
		return
	}

	before, err := time.Parse(time.RFC3339, beforeStr)
	if err != nil {
		writeJSON(w, http.StatusBadRequest, ErrorResponse{Error: "invalid 'before' format, use RFC3339"})
		return
	}

	deleted, err := s.db.DeleteMessagesBefore(roomID, before)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to archive messages"})
		return
	}

	writeJSON(w, http.StatusOK, map[string]interface{}{"deleted": deleted})
}

func (s *Server) HandleAIStatus(w http.ResponseWriter, r *http.Request) {
	enabled := s.bot != nil
	model := ""
	if s.bot != nil {
		model = s.bot.Model()
	}
	log.Printf("AI status request: chatgpt_enabled=%v model=%s", enabled, model)
	writeJSON(w, http.StatusOK, map[string]interface{}{
		"chatgpt_enabled": enabled,
		"model":           model,
	})
}

func (s *Server) HandleSearchUsers(w http.ResponseWriter, r *http.Request) {
	query := r.URL.Query().Get("q")
	if query == "" {
		writeJSON(w, http.StatusBadRequest, ErrorResponse{Error: "query parameter 'q' required"})
		return
	}

	users, err := s.db.SearchUsers(query)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, ErrorResponse{Error: "failed to search users"})
		return
	}
	if users == nil {
		users = []User{}
	}

	writeJSON(w, http.StatusOK, users)
}
