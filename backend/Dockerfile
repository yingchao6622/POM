FROM golang:1.23-alpine AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY cmd ./cmd
COPY internal ./internal
RUN CGO_ENABLED=0 go build -tags timetzdata -trimpath -ldflags="-s -w" -o /pom ./cmd/server && mkdir -p /data /tmp-root && chmod 0755 /data && chmod 1777 /tmp-root

FROM scratch
COPY --from=build /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/ca-certificates.crt
COPY --from=build --chown=10001:10001 /data /srv/data
COPY --from=build --chown=10001:10001 /tmp-root /tmp
COPY --from=build /pom /pom
ENV TMPDIR=/tmp
WORKDIR /srv
USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["/pom"]
