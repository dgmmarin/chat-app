package api

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"time"

	"github.com/google/uuid"
	"github.com/gorilla/websocket"
	"go.uber.org/zap"

	"github.com/diverse-chat/api/internal/accounts"
	"github.com/diverse-chat/api/internal/auth"
	"github.com/diverse-chat/api/internal/devices"
	"github.com/diverse-chat/api/internal/keys"
	"github.com/diverse-chat/api/internal/messages"
	appMiddleware "github.com/diverse-chat/api/internal/middleware"
	"github.com/diverse-chat/api/internal/store"
	"github.com/diverse-chat/api/internal/ws"
)

var wsUpgrader = websocket.Upgrader{
	ReadBufferSize:  4096,
	WriteBufferSize: 4096,
	// In production, lock this down to trusted origins.
	CheckOrigin: func(r *http.Request) bool { return true },
}

// Server is the HTTP handler struct. Services are injected; nil means not yet implemented.
type Server struct {
	log      *zap.Logger
	accounts accounts.Service
	keys     keys.Service
	messages messages.Service
	devs     devices.Service
	hub      *ws.Hub
	healthFn func(context.Context) error
	limiter  appMiddleware.Limiter // for per-account rate limiting
}

// Options for constructing a Server.
type Options struct {
	Log      *zap.Logger
	Accounts accounts.Service
	Keys     keys.Service
	Messages messages.Service
	Devices  devices.Service
	Hub      *ws.Hub
	HealthFn func(context.Context) error
	Limiter  appMiddleware.Limiter
}

func NewServer(opts Options) *Server {
	return &Server{
		log:      opts.Log,
		accounts: opts.Accounts,
		keys:     opts.Keys,
		messages: opts.Messages,
		devs:     opts.Devices,
		hub:      opts.Hub,
		healthFn: opts.HealthFn,
		limiter:  opts.Limiter,
	}
}

// Compile-time interface check.
var _ ServerInterface = (*Server)(nil)

// ─── Accounts ────────────────────────────────────────────────────────────────

func (s *Server) PostV1AccountsRegister(w http.ResponseWriter, r *http.Request) {
	if s.accounts == nil {
		writeNotImplemented(w)
		return
	}
	var req RegisterRequest
	if !decodeJSON(w, r, &req) {
		return
	}
	if req.Identifier == "" || (req.Transport != "sms" && req.Transport != "email") {
		writeBadRequest(w, "identifier and transport (sms|email) are required")
		return
	}
	if err := s.accounts.Register(r.Context(), req.Identifier, req.Transport); err != nil {
		writeInternalError(w, s.log, err)
		return
	}
	w.WriteHeader(http.StatusAccepted)
}

func (s *Server) PostV1AccountsVerify(w http.ResponseWriter, r *http.Request) {
	if s.accounts == nil {
		writeNotImplemented(w)
		return
	}
	var req VerifyRequest
	if !decodeJSON(w, r, &req) {
		return
	}
	if req.Identifier == "" || req.Code == "" {
		writeBadRequest(w, "identifier and code are required")
		return
	}
	pair, err := s.accounts.Verify(r.Context(), req.Identifier, req.Code, req.RegistrationID)
	if errors.Is(err, accounts.ErrInvalidCode) {
		writeJSONError(w, http.StatusUnauthorized, "invalid_code", "invalid or expired verification code")
		return
	}
	if err != nil {
		writeInternalError(w, s.log, err)
		return
	}
	writeJSON(w, http.StatusOK, TokenPairResponse{
		AccessToken:  pair.AccessToken,
		RefreshToken: pair.RefreshToken,
		ExpiresIn:    pair.ExpiresIn,
	})
}

func (s *Server) DeleteV1Accounts(w http.ResponseWriter, r *http.Request) {
	if s.accounts == nil {
		writeNotImplemented(w)
		return
	}
	accountID, ok := auth.AccountIDFromContext(r.Context())
	if !ok {
		writeJSONError(w, http.StatusUnauthorized, "unauthorized", "missing account context")
		return
	}
	if err := s.accounts.Delete(r.Context(), accountID); err != nil {
		writeInternalError(w, s.log, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *Server) GetV1AccountsMe(w http.ResponseWriter, r *http.Request) {
	if s.accounts == nil {
		writeNotImplemented(w)
		return
	}
	accountID, ok := auth.AccountIDFromContext(r.Context())
	if !ok {
		writeJSONError(w, http.StatusUnauthorized, "unauthorized", "missing account context")
		return
	}
	acct, err := s.accounts.GetByID(r.Context(), accountID)
	if err != nil {
		writeInternalError(w, s.log, err)
		return
	}
	writeJSON(w, http.StatusOK, MeResponse{
		AccountID:      acct.ID.String(),
		RegistrationID: acct.RegistrationID,
	})
}

// ─── Discovery ─────────────────────────────────────────────────────────────────

func (s *Server) GetV1AccountsLookup(w http.ResponseWriter, r *http.Request) {
	if s.accounts == nil {
		writeNotImplemented(w)
		return
	}
	hash := r.URL.Query().Get("hash")
	if hash == "" {
		writeBadRequest(w, "hash query parameter is required")
		return
	}
	result, err := s.accounts.LookupByHash(r.Context(), hash)
	if errors.Is(err, accounts.ErrNotFound) {
		writeJSONError(w, http.StatusNotFound, "not_found", "no account with that identifier")
		return
	}
	if err != nil {
		writeInternalError(w, s.log, err)
		return
	}
	writeJSON(w, http.StatusOK, LookupResponse{AccountID: result.AccountID})
}

func (s *Server) PostV1AccountsLookupBatch(w http.ResponseWriter, r *http.Request) {
	if s.accounts == nil {
		writeNotImplemented(w)
		return
	}
	var req BatchLookupRequest
	if !decodeJSON(w, r, &req) {
		return
	}
	if len(req.Hashes) == 0 {
		writeJSON(w, http.StatusOK, BatchLookupResponse{Results: map[string]string{}})
		return
	}
	results, err := s.accounts.BatchLookup(r.Context(), req.Hashes)
	if err != nil {
		writeInternalError(w, s.log, err)
		return
	}
	resp := BatchLookupResponse{Results: make(map[string]string, len(results))}
	for hash, r := range results {
		resp.Results[hash] = r.AccountID
	}
	writeJSON(w, http.StatusOK, resp)
}

// ─── Auth ─────────────────────────────────────────────────────────────────────

func (s *Server) PostV1AuthRefresh(w http.ResponseWriter, r *http.Request) {
	if s.accounts == nil {
		writeNotImplemented(w)
		return
	}
	var req RefreshRequest
	if !decodeJSON(w, r, &req) {
		return
	}
	if req.RefreshToken == "" {
		writeBadRequest(w, "refreshToken is required")
		return
	}
	pair, err := s.accounts.Refresh(r.Context(), req.RefreshToken)
	if errors.Is(err, accounts.ErrInvalidCode) {
		writeJSONError(w, http.StatusUnauthorized, "invalid_token", "invalid or expired refresh token")
		return
	}
	if err != nil {
		writeInternalError(w, s.log, err)
		return
	}
	writeJSON(w, http.StatusOK, TokenPairResponse{
		AccessToken:  pair.AccessToken,
		RefreshToken: pair.RefreshToken,
		ExpiresIn:    pair.ExpiresIn,
	})
}

// ─── Keys ─────────────────────────────────────────────────────────────────────

func (s *Server) PutV1Keys(w http.ResponseWriter, r *http.Request) {
	if s.keys == nil {
		writeNotImplemented(w)
		return
	}
	accountID, ok := auth.AccountIDFromContext(r.Context())
	if !ok {
		writeJSONError(w, http.StatusUnauthorized, "unauthorized", "missing account context")
		return
	}
	var req KeyUploadRequest
	if !decodeJSON(w, r, &req) {
		return
	}
	if len(req.IdentityKey) == 0 || len(req.PQSignedPrekey.KEMPublicKey) == 0 {
		writeBadRequest(w, "identityKey and pqSignedPrekey are required")
		return
	}

	uploadReq := buildUploadRequest(req)
	if err := s.keys.Upload(r.Context(), accountID, uploadReq); err != nil {
		if errors.Is(err, keys.ErrMissingPQKey) {
			writeBadRequest(w, err.Error())
			return
		}
		writeInternalError(w, s.log, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *Server) GetV1KeysCount(w http.ResponseWriter, r *http.Request) {
	if s.keys == nil {
		writeNotImplemented(w)
		return
	}
	accountID, ok := auth.AccountIDFromContext(r.Context())
	if !ok {
		writeJSONError(w, http.StatusUnauthorized, "unauthorized", "missing account context")
		return
	}
	count, err := s.keys.Count(r.Context(), accountID)
	if err != nil {
		writeInternalError(w, s.log, err)
		return
	}
	writeJSON(w, http.StatusOK, KeyCountResponse{
		ECOneTimePrekeys: count.ECOneTimePrekeys,
		PQOneTimePrekeys: count.PQOneTimePrekeys,
		LowPrekeys:       count.LowPrekeys,
	})
}

func (s *Server) GetV1KeysUserId(w http.ResponseWriter, r *http.Request, userIDStr string) {
	if s.keys == nil {
		writeNotImplemented(w)
		return
	}
	userID, err := uuid.Parse(userIDStr)
	if err != nil {
		writeBadRequest(w, "invalid user ID")
		return
	}
	bundle, err := s.keys.GetBundle(r.Context(), userID)
	if errors.Is(err, store.ErrNotFound) {
		writeJSONError(w, http.StatusNotFound, "not_found", "user not found")
		return
	}
	if err != nil {
		writeInternalError(w, s.log, err)
		return
	}
	writeJSON(w, http.StatusOK, bundleToResponse(bundle))
}

// ─── Messages ────────────────────────────────────────────────────────────────

func (s *Server) PostV1MessagesRecipientId(w http.ResponseWriter, r *http.Request, recipientIDStr string) {
	if s.messages == nil {
		writeNotImplemented(w)
		return
	}
	senderID, ok := auth.AccountIDFromContext(r.Context())
	if !ok {
		writeJSONError(w, http.StatusUnauthorized, "unauthorized", "missing account context")
		return
	}
	recipientID, err := uuid.Parse(recipientIDStr)
	if err != nil {
		writeBadRequest(w, "invalid recipient ID")
		return
	}
	var req EnvelopeRequest
	if !decodeJSON(w, r, &req) {
		return
	}
	if len(req.Ciphertext) == 0 {
		writeBadRequest(w, "ciphertext is required")
		return
	}

	// Per-account message rate limit: 100 sends per minute
	if s.limiter != nil {
		allowed, err := s.limiter.RateLimit(r.Context(),
			fmt.Sprintf("rl:send:%s", senderID), 100, time.Minute)
		if err == nil && !allowed {
			writeJSONError(w, http.StatusTooManyRequests, "rate_limited", "too many requests")
			return
		}
	}

	msg, err := s.messages.Send(r.Context(), &messages.SendRequest{
		SenderID:    &senderID,
		RecipientID: recipientID,
		Envelope:    req.Ciphertext,
		MsgType:     req.Type,
	})
	if errors.Is(err, store.ErrNotFound) {
		writeJSONError(w, http.StatusNotFound, "not_found", "recipient not found")
		return
	}
	if err != nil {
		writeInternalError(w, s.log, err)
		return
	}
	writeJSON(w, http.StatusAccepted, SendMessageResponse{MessageID: msg.ID})
}

func (s *Server) GetV1Messages(w http.ResponseWriter, r *http.Request, params GetMessagesParams) {
	if s.messages == nil {
		writeNotImplemented(w)
		return
	}
	accountID, ok := auth.AccountIDFromContext(r.Context())
	if !ok {
		writeJSONError(w, http.StatusUnauthorized, "unauthorized", "missing account context")
		return
	}
	msgs, err := s.messages.GetPending(r.Context(), accountID, params.Limit)
	if err != nil {
		writeInternalError(w, s.log, err)
		return
	}
	resp := MessagesResponse{Messages: make([]StoredEnvelope, 0, len(msgs))}
	for _, m := range msgs {
		resp.Messages = append(resp.Messages, StoredEnvelope{
			MessageID:  m.ID,
			SenderID:   m.SenderID,
			Ciphertext: m.Envelope,
			Type:       m.MsgType,
			CreatedAt:  m.CreatedAt,
		})
	}
	writeJSON(w, http.StatusOK, resp)
}

func (s *Server) PostV1Receipts(w http.ResponseWriter, r *http.Request) {
	if s.messages == nil {
		writeNotImplemented(w)
		return
	}
	senderID, ok := auth.AccountIDFromContext(r.Context())
	if !ok {
		writeJSONError(w, http.StatusUnauthorized, "unauthorized", "missing account context")
		return
	}
	var req ReceiptRequest
	if !decodeJSON(w, r, &req) {
		return
	}
	if req.RecipientID == uuid.Nil || len(req.Envelope) == 0 {
		writeBadRequest(w, "recipientId and envelope are required")
		return
	}
	if err := s.messages.SubmitReceipt(r.Context(), &senderID, req.RecipientID, req.Envelope); err != nil {
		writeInternalError(w, s.log, err)
		return
	}
	w.WriteHeader(http.StatusAccepted)
}

// ─── Devices ──────────────────────────────────────────────────────────────────

func (s *Server) GetV1Devices(w http.ResponseWriter, r *http.Request) {
	if s.devs == nil {
		writeNotImplemented(w)
		return
	}
	accountID, ok := auth.AccountIDFromContext(r.Context())
	if !ok {
		writeJSONError(w, http.StatusUnauthorized, "unauthorized", "missing account context")
		return
	}
	list, err := s.devs.List(r.Context(), accountID)
	if err != nil {
		writeInternalError(w, s.log, err)
		return
	}
	resp := make([]Device, 0, len(list))
	for _, d := range list {
		resp = append(resp, Device{ID: d.ID, Name: d.Name, CreatedAt: d.CreatedAt, LastSeen: d.LastSeen})
	}
	writeJSON(w, http.StatusOK, resp)
}

func (s *Server) PostV1Devices(w http.ResponseWriter, r *http.Request) {
	if s.devs == nil {
		writeNotImplemented(w)
		return
	}
	accountID, ok := auth.AccountIDFromContext(r.Context())
	if !ok {
		writeJSONError(w, http.StatusUnauthorized, "unauthorized", "missing account context")
		return
	}
	var req DeviceLinkRequest
	if !decodeJSON(w, r, &req) {
		return
	}
	if req.Name == "" || len(req.IdentityKey) == 0 {
		writeBadRequest(w, "name and identityKey are required")
		return
	}
	d, err := s.devs.Link(r.Context(), accountID, req.Name, req.IdentityKey)
	if err != nil {
		writeInternalError(w, s.log, err)
		return
	}
	writeJSON(w, http.StatusCreated, Device{ID: d.ID, Name: d.Name, CreatedAt: d.CreatedAt, LastSeen: d.LastSeen})
}

func (s *Server) DeleteV1DevicesId(w http.ResponseWriter, r *http.Request, id int) {
	if s.devs == nil {
		writeNotImplemented(w)
		return
	}
	accountID, ok := auth.AccountIDFromContext(r.Context())
	if !ok {
		writeJSONError(w, http.StatusUnauthorized, "unauthorized", "missing account context")
		return
	}
	if err := s.devs.Unlink(r.Context(), accountID, id); errors.Is(err, devices.ErrNotFound) {
		writeJSONError(w, http.StatusNotFound, "not_found", "device not found")
		return
	} else if err != nil {
		writeInternalError(w, s.log, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// ─── WebSocket ───────────────────────────────────────────────────────────────

func (s *Server) GetV1Ws(w http.ResponseWriter, r *http.Request) {
	if s.hub == nil {
		writeNotImplemented(w)
		return
	}
	accountID, ok := auth.AccountIDFromContext(r.Context())
	if !ok {
		writeJSONError(w, http.StatusUnauthorized, "unauthorized", "missing account context")
		return
	}
	conn, err := wsUpgrader.Upgrade(w, r, nil)
	if err != nil {
		s.log.Warn("ws upgrade failed", zap.Error(err))
		return
	}
	client := ws.NewClient(s.hub, accountID, conn, s.log)
	client.Serve() // blocks until connection closes
}

// ─── Helpers ─────────────────────────────────────────────────────────────────

func decodeJSON(w http.ResponseWriter, r *http.Request, v any) bool {
	if err := json.NewDecoder(r.Body).Decode(v); err != nil {
		writeBadRequest(w, "invalid JSON body")
		return false
	}
	return true
}

func writeJSON(w http.ResponseWriter, status int, v any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	json.NewEncoder(w).Encode(v) //nolint:errcheck
}

func writeJSONError(w http.ResponseWriter, status int, code, message string) {
	writeJSON(w, status, ErrorResponse{Code: code, Message: message})
}

func writeNotImplemented(w http.ResponseWriter) {
	writeJSONError(w, http.StatusNotImplemented, "not_implemented", "not implemented")
}

func writeBadRequest(w http.ResponseWriter, msg string) {
	writeJSONError(w, http.StatusBadRequest, "bad_request", msg)
}

func writeInternalError(w http.ResponseWriter, log *zap.Logger, err error) {
	log.Error("internal error", zap.Error(err))
	writeJSONError(w, http.StatusInternalServerError, "internal_error", "an internal error occurred")
}

// ─── Mapping helpers ──────────────────────────────────────────────────────────

func buildUploadRequest(req KeyUploadRequest) *keys.UploadRequest {
	up := &keys.UploadRequest{
		IdentityKey: req.IdentityKey,
		ECSignedPrekey: store.SignedPrekey{
			KeyID:       req.ECSignedPrekey.KeyID,
			ECPublicKey: req.ECSignedPrekey.PublicKey,
			ECSignature: req.ECSignedPrekey.Signature,
		},
		PQSignedPrekey: store.PQSignedPrekey{
			KeyID:        req.PQSignedPrekey.KeyID,
			KEMPublicKey: req.PQSignedPrekey.KEMPublicKey,
			Signature:    req.PQSignedPrekey.Signature,
		},
	}
	for _, k := range req.ECOneTimePrekeys {
		up.ECOneTimePrekeys = append(up.ECOneTimePrekeys, store.ECOneTimePrekey{
			KeyID:       k.KeyID,
			ECPublicKey: k.PublicKey,
		})
	}
	for _, k := range req.PQOneTimePrekeys {
		up.PQOneTimePrekeys = append(up.PQOneTimePrekeys, store.PQOneTimePrekey{
			KeyID:        k.KeyID,
			KEMPublicKey: k.KEMPublicKey,
		})
	}
	return up
}

func bundleToResponse(b *store.PrekeyBundle) PrekeyBundleResponse {
	resp := PrekeyBundleResponse{
		RegistrationID: b.RegistrationID,
		IdentityKey:    b.IdentityKey,
	}
	if b.ECSignedPrekey != nil {
		resp.ECSignedPrekey = EcSignedPrekey{
			KeyID:     b.ECSignedPrekey.KeyID,
			PublicKey: b.ECSignedPrekey.ECPublicKey,
			Signature: b.ECSignedPrekey.ECSignature,
		}
	}
	if b.ECOneTimePrekey != nil {
		resp.ECOneTimePrekey = &EcPrekey{
			KeyID:     b.ECOneTimePrekey.KeyID,
			PublicKey: b.ECOneTimePrekey.ECPublicKey,
		}
	}
	if b.PQPrekey != nil {
		resp.PQPrekey = &PqPrekey{
			KeyID:        b.PQPrekey.KeyID,
			KEMPublicKey: b.PQPrekey.KEMPublicKey,
		}
	}
	return resp
}
