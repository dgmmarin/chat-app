package ws

import (
	"sync"

	"github.com/google/uuid"
)

// Hub manages active WebSocket sessions and routes push deliveries to online clients.
type Hub struct {
	mu      sync.RWMutex
	clients map[uuid.UUID][]*Client // account → connections (multi-device)

	register   chan *Client
	unregister chan *Client
	broadcast  chan delivery
}

type delivery struct {
	recipientID uuid.UUID
	payload     []byte // pre-encoded JSON push message
}

func NewHub() *Hub {
	return &Hub{
		clients:    make(map[uuid.UUID][]*Client),
		register:   make(chan *Client, 64),
		unregister: make(chan *Client, 64),
		broadcast:  make(chan delivery, 512),
	}
}

// Run processes hub events. Call once in a dedicated goroutine.
func (h *Hub) Run() {
	for {
		select {
		case c := <-h.register:
			h.mu.Lock()
			h.clients[c.accountID] = append(h.clients[c.accountID], c)
			h.mu.Unlock()

		case c := <-h.unregister:
			h.mu.Lock()
			conns := h.clients[c.accountID]
			for i, existing := range conns {
				if existing == c {
					conns = append(conns[:i], conns[i+1:]...)
					break
				}
			}
			if len(conns) == 0 {
				delete(h.clients, c.accountID)
			} else {
				h.clients[c.accountID] = conns
			}
			h.mu.Unlock()
			close(c.send)

		case d := <-h.broadcast:
			h.mu.RLock()
			conns := h.clients[d.recipientID]
			h.mu.RUnlock()
			for _, c := range conns {
				select {
				case c.send <- d.payload:
				default:
					// slow client — drop frame, client will catch up via GET /v1/messages
				}
			}
		}
	}
}

// Deliver pushes payload to every active session of recipientID.
// Returns true if at least one session was online.
func (h *Hub) Deliver(recipientID uuid.UUID, payload []byte) bool {
	h.mu.RLock()
	n := len(h.clients[recipientID])
	h.mu.RUnlock()
	if n == 0 {
		return false
	}
	h.broadcast <- delivery{recipientID: recipientID, payload: payload}
	return true
}

// IsOnline reports whether the account has any live connections.
func (h *Hub) IsOnline(accountID uuid.UUID) bool {
	h.mu.RLock()
	defer h.mu.RUnlock()
	return len(h.clients[accountID]) > 0
}
