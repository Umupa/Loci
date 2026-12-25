BINARY  := loci-relay
VERSION ?= 1.0.0
LDFLAGS := -s -w -X main.version=$(VERSION)

.PHONY: all build test race bench keygen cross docker clean

all: build

build:
	CGO_ENABLED=0 go build -trimpath -ldflags="$(LDFLAGS)" -o bin/$(BINARY) ./cmd/loci-relay

test:
	go test -v ./...

race:
	go test -v -race ./...

bench:
	go test -run='^$$' -bench=. -benchmem -benchtime=2s ./...

keygen: build
	@./bin/$(BINARY) keygen

cross:
	mkdir -p dist
	GOOS=linux  GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags="$(LDFLAGS)" -o dist/$(BINARY)-linux-amd64  ./cmd/loci-relay
	GOOS=linux  GOARCH=arm64 CGO_ENABLED=0 go build -trimpath -ldflags="$(LDFLAGS)" -o dist/$(BINARY)-linux-arm64  ./cmd/loci-relay
	GOOS=darwin GOARCH=arm64 CGO_ENABLED=0 go build -trimpath -ldflags="$(LDFLAGS)" -o dist/$(BINARY)-darwin-arm64 ./cmd/loci-relay

docker:
	docker build --build-arg VERSION=$(VERSION) -t $(BINARY):latest .

clean:
	rm -rf bin dist
