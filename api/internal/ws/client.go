package ws

import (
	"time"

	"github.com/google/uuid"
	"github.com/gorilla/websocket"
	"go.uber.org/zap"
)

const (
	writeWait      = 10 * time.Second
	pongWait       = 60 * time.Second
	pingPeriod     = (pongWait * 9) / 10
	maxMessageSize = 512 * 1024 // 512 KB inbound
)

// Client wraps a WebSocket connection belonging to one account session.
type Client struct {
	hub       *Hub
	accountID uuid.UUID
	conn      *websocket.Conn
	send      chan []byte
	log       *zap.Logger
}

// NewClient creates a Client, registers it with the hub, and returns it.
// Call Serve() to start the read/write pumps.
func NewClient(hub *Hub, accountID uuid.UUID, conn *websocket.Conn, log *zap.Logger) *Client {
	c := &Client{
		hub:       hub,
		accountID: accountID,
		conn:      conn,
		send:      make(chan []byte, 256),
		log:       log,
	}
	hub.register <- c
	return c
}

// Serve starts the write pump in a goroutine and runs the read pump synchronously.
// Blocks until the connection is closed; safe to call in the HTTP handler goroutine.
func (c *Client) Serve() {
	go c.writePump()
	c.readPump()
}

// readPump drains inbound frames (clients don't send message data over WS in this
// protocol — messages go via POST /v1/messages). It exists to handle pong frames
// and detect disconnections.
func (c *Client) readPump() {
	defer func() {
		c.hub.unregister <- c
		c.conn.Close()
	}()

	c.conn.SetReadLimit(maxMessageSize)
	c.conn.SetReadDeadline(time.Now().Add(pongWait)) //nolint:errcheck
	c.conn.SetPongHandler(func(string) error {
		return c.conn.SetReadDeadline(time.Now().Add(pongWait))
	})

	for {
		_, _, err := c.conn.ReadMessage()
		if err != nil {
			if websocket.IsUnexpectedCloseError(err, websocket.CloseGoingAway, websocket.CloseAbnormalClosure) {
				c.log.Debug("ws unexpected close", zap.Stringer("account", c.accountID), zap.Error(err))
			}
			return
		}
		// Discard — inbound client frames are not part of this protocol
	}
}

// writePump forwards queued push messages and periodic pings to the WebSocket.
// gorilla/websocket requires exactly one concurrent writer.
func (c *Client) writePump() {
	ticker := time.NewTicker(pingPeriod)
	defer func() {
		ticker.Stop()
		c.conn.Close()
	}()

	for {
		select {
		case msg, ok := <-c.send:
			c.conn.SetWriteDeadline(time.Now().Add(writeWait)) //nolint:errcheck
			if !ok {
				// Hub closed the channel (account deleted / hub shutting down)
				c.conn.WriteMessage(websocket.CloseMessage, []byte{}) //nolint:errcheck
				return
			}
			if err := c.conn.WriteMessage(websocket.TextMessage, msg); err != nil {
				return
			}

		case <-ticker.C:
			c.conn.SetWriteDeadline(time.Now().Add(writeWait)) //nolint:errcheck
			if err := c.conn.WriteMessage(websocket.PingMessage, nil); err != nil {
				return
			}
		}
	}
}
