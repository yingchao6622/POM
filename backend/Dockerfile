FROM golang:1.23-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY cmd ./cmd
COPY internal ./internal
RUN CGO_ENABLED=0 go build -tags timetzdata -trimpath -ldflags="-s -w" -o /pom ./cmd/server

FROM alpine:3.21
RUN apk add --no-cache ca-certificates tzdata && mkdir -p /srv/data /tmp && chmod 1777 /tmp
COPY --from=build /pom /pom
ENV TMPDIR=/tmp
WORKDIR /srv
EXPOSE 8080
ENTRYPOINT ["/pom"]
