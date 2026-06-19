package api

import "net/http"

// ServerInterface is the contract that the handler struct must satisfy.
// It mirrors the paths defined in openapi.yaml; oapi-codegen would generate
// this automatically — run `make generate` once the tool is installed.
type ServerInterface interface {
	// Health (ops)
	GetHealthz(w http.ResponseWriter, r *http.Request)

	// Accounts (public)
	PostV1AccountsRegister(w http.ResponseWriter, r *http.Request)
	PostV1AccountsVerify(w http.ResponseWriter, r *http.Request)
	// Auth (public)
	PostV1AuthRefresh(w http.ResponseWriter, r *http.Request)

	// Accounts (authenticated)
	DeleteV1Accounts(w http.ResponseWriter, r *http.Request)
	GetV1AccountsMe(w http.ResponseWriter, r *http.Request)

	// Discovery (authenticated — private contact lookup)
	GetV1AccountsLookup(w http.ResponseWriter, r *http.Request)
	PostV1AccountsLookupBatch(w http.ResponseWriter, r *http.Request)

	// Keys (authenticated)
	PutV1Keys(w http.ResponseWriter, r *http.Request)
	GetV1KeysCount(w http.ResponseWriter, r *http.Request)
	GetV1KeysUserId(w http.ResponseWriter, r *http.Request, userID string)

	// Messages (authenticated)
	PostV1MessagesRecipientId(w http.ResponseWriter, r *http.Request, recipientID string)
	GetV1Messages(w http.ResponseWriter, r *http.Request, params GetMessagesParams)
	PostV1Receipts(w http.ResponseWriter, r *http.Request)

	// Devices (authenticated)
	GetV1Devices(w http.ResponseWriter, r *http.Request)
	PostV1Devices(w http.ResponseWriter, r *http.Request)
	DeleteV1DevicesId(w http.ResponseWriter, r *http.Request, id int)

	// WebSocket (authenticated)
	GetV1Ws(w http.ResponseWriter, r *http.Request)
}
