# Messenger App - Development Document

## Project Overview

Flutter(iOS) + Go 백엔드 기반의 실시간 메신저 앱. 다중 AI 프로바이더 통합, 코드 실행, 미디어 공유 기능을 포함한다.

## Architecture

```
Flutter App (iOS)
├── UI Layer (Screens)
├── State Management (Providers)
├── Services (API, WebSocket, LLM, Auth)
└── Models
        │
        │  HTTP REST + WebSocket
        ▼
Go Server (:8080)
├── Handlers (Auth, Chat, Media, Execute)
├── WebSocket Hub (presence, typing, messages)
├── SQLite (WAL mode)
├── RabbitMQ (direct + topic exchange)
└── ChatGPT Bot (optional)
```

## Tech Stack

| Layer | Technology |
|-------|-----------|
| Frontend | Flutter / Dart |
| Backend | Go (gorilla/mux) |
| Database | SQLite (WAL mode, foreign keys) |
| Message Queue | RabbitMQ 3.13 |
| Auth | JWT (HS256, 72h expiry) + bcrypt |
| Real-time | WebSocket + RabbitMQ routing |
| AI | OpenAI, Anthropic, Gemini, Grok, Ollama |

## Directory Structure

### Flutter App (`messenger/app/lib/`)

```
lib/
├── main.dart                    # App entry, provider setup, auth gate
├── config.dart                  # Server URL configuration
├── models/
│   ├── chat_room.dart           # ChatRoom model (1:1 & group)
│   ├── message.dart             # Message model with media support
│   ├── user.dart                # User profile model
│   └── llm_config.dart          # LLM provider enum, models, room ID mapping
├── providers/
│   ├── auth_provider.dart       # Login/register/logout state
│   ├── chat_provider.dart       # Rooms, messages, AI streaming, server persistence
│   ├── settings_provider.dart   # Theme, font, LLM keys, Ollama endpoint
│   └── presence_provider.dart   # Online status, typing indicators
├── services/
│   ├── api_service.dart         # REST API client (rooms, messages, media, AI)
│   ├── websocket_service.dart   # WebSocket with auto-reconnect
│   ├── llm_service.dart         # Multi-provider LLM streaming (SSE)
│   └── auth_service.dart        # SharedPreferences token storage
├── screens/
│   ├── login_screen.dart        # Auth UI
│   ├── chat_list_screen.dart    # Room list + AI agent rooms
│   ├── chat_screen.dart         # Chat UI, archive button
│   ├── new_chat_screen.dart     # Start 1:1 chat
│   ├── group_create_screen.dart # Group creation
│   ├── profile_screen.dart      # Avatar, profile
│   ├── settings_screen.dart     # Theme, font, LLM config, Ollama endpoint
│   ├── code_execution_screen.dart    # C# execution
│   └── artifact_preview_screen.dart  # HTML/Python preview
├── utils/
│   └── artifact_extractor.dart  # Code block extraction, Python/HTML rendering
└── widgets/
    └── user_avatar.dart         # Identicon avatar component
```

### Go Server (`messenger/server/`)

```
server/
├── main.go              # Server init, route registration
├── config.go            # Env-based configuration
├── database.go          # SQLite schema, CRUD, AI users
├── models.go            # Data structures, API types
├── auth.go              # JWT + bcrypt
├── middleware.go         # Auth middleware, CORS
├── handlers_auth.go     # POST /api/login, /api/register
├── handlers_chat.go     # Room/message CRUD, AI message save, archive
├── handlers_media.go    # File upload/download (10MB limit)
├── handlers_execute.go  # C# code execution (30s timeout)
├── websocket.go         # Hub, connections, presence, message routing
├── rabbitmq.go          # Exchange/queue management
└── bot.go               # ChatGPT bot (auto-reply, vision, DALL-E, Sora)
```

## Database Schema

```sql
users (id, username, password_hash, display_name, avatar_url, created_at)
chat_rooms (id, name, is_group, created_by, created_at)
room_members (room_id, user_id, joined_at)
messages (id, room_id, sender_id, content, media_url, message_type, created_at)
read_receipts (message_id, user_id, read_at)
```

AI system users: `ai-openai` (ChatGPT), `ai-anthropic` (Claude), `ai-gemini` (Gemini), `ai-grok` (Grok), `ai-ollama` (Ollama) - 서버 시작 시 자동 생성.

## API Endpoints

### Public
| Method | Path | Description |
|--------|------|-------------|
| POST | `/api/register` | 회원가입 |
| POST | `/api/login` | 로그인 |
| GET | `/api/media/{id}` | 미디어 다운로드 |

### Protected (Bearer Token)
| Method | Path | Description |
|--------|------|-------------|
| GET | `/api/rooms` | 내 채팅방 목록 |
| POST | `/api/rooms` | 채팅방 생성 (1:1 중복 방지) |
| DELETE | `/api/rooms/{id}` | 채팅방 삭제 |
| POST | `/api/rooms/{id}/members` | 멤버 추가 |
| GET | `/api/rooms/{id}/messages` | 메시지 조회 (?limit, ?offset) |
| POST | `/api/rooms/{id}/messages` | AI 메시지 저장 (sender_id) |
| DELETE | `/api/rooms/{id}/messages` | 메시지 아카이브 (?before=RFC3339) |
| POST | `/api/upload` | 파일 업로드 |
| PUT | `/api/users/me/avatar` | 아바타 변경 |
| GET | `/api/users?q=` | 사용자 검색 |
| POST | `/api/execute` | C# 코드 실행 |

### WebSocket
| Path | Description |
|------|-------------|
| `/ws?token=JWT` | 실시간 메시지, 타이핑, 읽음 확인 |

## AI Integration

### Supported Providers

| Provider | API Format | Auth | Streaming |
|----------|-----------|------|-----------|
| OpenAI (ChatGPT) | OpenAI Chat API | Bearer token | SSE |
| Anthropic (Claude) | Anthropic Messages API | x-api-key header | SSE |
| Google (Gemini) | Gemini GenerateContent | API key in URL | SSE |
| xAI (Grok) | OpenAI-compatible | Bearer token | SSE |
| Ollama (Local) | OpenAI-compatible | None | SSE |

### AI Message Flow (Server Persistence)

```
1. User sends message
   ├── Local UI 즉시 표시
   ├── POST /api/rooms/{id}/messages → 서버 DB 저장
   └── LLM API 호출 (streaming)

2. AI responds (streaming)
   ├── Placeholder message 실시간 업데이트
   └── 완료 후 POST /api/rooms/{id}/messages → 서버 DB 저장

3. App restart / 다른 기기 로그인
   └── GET /api/rooms/{id}/messages → 서버에서 전체 대화 복원
```

### AI Room Mapping
- Local room ID: `ai-openai`, `ai-anthropic`, etc.
- Server room: `POST /api/rooms` with AI user as member → UUID room
- `_aiServerRoomIds` cache: `LlmProvider → serverRoomId`

### Special Features (OpenAI only)
- Image generation: `[IMAGE: prompt]` → DALL-E 3
- Video generation: `[VIDEO: prompt]` → Sora (polling)
- Vision: 이미지 첨부 시 분석

### Ollama Configuration
- Endpoint: `http://localhost:11434` (configurable)
- Auth 불필요 (로컬 실행)
- `_streamOpenAICompatible()` 재사용 (OpenAI-compatible API)
- 모델: llama3.1, deepseek-coder-v2, mixtral, qwen2.5, gemma2, phi3

## Features

### Communication
- 실시간 WebSocket 메시징 (auto-reconnect)
- 타이핑 인디케이터 & 읽음 확인
- 1:1 / 그룹 채팅
- RabbitMQ 기반 메시지 라우팅

### Media
- 이미지/비디오 업로드 (10MB)
- 아바타 관리
- 이미지 캐싱 (CachedNetworkImage)
- 전체화면 이미지/비디오 뷰어

### Code Execution
- Python (Pyodide, 클라이언트 측)
- C# (.NET, 서버 측, 30초 타임아웃)
- matplotlib 차트 렌더링
- HTML/CSS/JS artifact 미리보기

### UI Customization
- 8 color themes (Magenta, Blue, Green, Orange, Teal, Red, Indigo, Dark)
- 15 font families
- 4 font sizes (Small/Medium/Large/Extra Large)

### Message Management
- Swipe-to-delete 대화
- AI 메시지 아카이브 (24시간 이전 메시지 삭제)
- 서버 영구 저장 (AI 포함)

## Infrastructure

### Docker Compose
```yaml
RabbitMQ 3.13 + Management UI
- AMQP: port 5672
- Management: port 15672
- Credentials: messenger / messenger123
```

### Server Configuration (Environment Variables)
| Variable | Default | Description |
|----------|---------|-------------|
| PORT | 8080 | Server port |
| RABBITMQ_URL | amqp://messenger:messenger123@localhost:5672/ | RabbitMQ |
| JWT_SECRET | your-secret-key-change-in-production | JWT signing |
| DB_PATH | messenger.db | SQLite file |
| MEDIA_DIR | uploads | Media storage |
| OPENAI_API_KEY | (empty) | Bot용 OpenAI key |
| OPENAI_MODEL | gpt-4o | Bot 모델 |

## Development History

| Commit | Description |
|--------|-------------|
| `f56c02d` | AI 메시지 서버 영구 저장, 아카이브, Ollama 프로바이더 추가 |
| `8de52b0` | AI 방 미표시 및 Anthropic API 400 에러 수정 |
| `51d05d5` | AI 에이전트를 별도 친구로 채팅 리스트에 추가 |
| `4654b93` | C#/.NET 서버 코드 실행, Python 패키지 관리 개선 |
| `eb43776` | Pyodide 기반 Python 코드 실행 |
| `1185b04` | 대화 스와이프 삭제, 서버 크래시 버그 수정 |
| `0423630` | 연결 상태 인디케이터 |
| `605a3e3` | 코드 하이라이팅, 1:1 채팅방 중복 제거 |
| `7076299` | HTML/CSS/JS artifact 미리보기 |
| `29e5358` | 설정 화면 (테마, 폰트) |
| `8ce1622` | Sora 비디오 생성, 구문 강조, 활동 기반 타이핑 |
| `7677368` | 비디오 재생, 아바타 업로드, Magenta 테마 |
| `e0f3125` | Identicon 아바타, 봇 타이핑 인디케이터 |
| `1025a5d` | AI 이미지 생성, 전체화면 이미지 뷰어 |
| `47d13a7` | 이미지 업로드/표시 |
| `6971c11` | LaTeX 수학 렌더링, gpt-5.2 업데이트 |
| `b064283` | ChatGPT 봇 (OpenAI API 자동 응답) |

## Running

```bash
# 1. Infrastructure
cd messenger && docker compose up -d

# 2. Server
cd server && go build -o messenger-server . && ./messenger-server

# 3. App
cd app && flutter build ios --debug
xcrun devicectl device install app --device <DEVICE_ID> build/ios/iphoneos/Runner.app
```
