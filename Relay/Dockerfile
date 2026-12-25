# syntax=docker/dockerfile:1

FROM golang:1.26-alpine AS build
WORKDIR /src
COPY go.mod ./
COPY cmd ./cmd
COPY internal ./internal
ARG VERSION=1.0.0
RUN CGO_ENABLED=0 go build \
    -trimpath \
    -ldflags="-s -w -X main.version=${VERSION}" \
    -o /out/loci-relay \
    ./cmd/loci-relay

FROM scratch
COPY --from=build /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/
COPY --from=build /out/loci-relay /usr/local/bin/loci-relay
USER 65532:65532
EXPOSE 8787
ENV LOCI_RELAY_LISTEN=":8787"
HEALTHCHECK --interval=15s --timeout=3s --start-period=3s --retries=3 \
    CMD ["/usr/local/bin/loci-relay", "health"]
ENTRYPOINT ["/usr/local/bin/loci-relay"]
