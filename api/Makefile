.PHONY: build run test test-unit test-integration lint generate tidy docker-up docker-down

BIN = bin/server

build:
	go build -o $(BIN) ./cmd/server

run:
	go run ./cmd/server

test:
	go test -race ./...

test-unit:
	go test -race -short ./...

test-integration:
	go test -race -run Integration ./...

lint:
	golangci-lint run ./...

generate:
	go generate ./...

tidy:
	go mod tidy

docker-up:
	docker compose -f ../docker-compose.yml up --build

docker-down:
	docker compose -f ../docker-compose.yml down -v
