FROM golang:1.27.5-bookworm AS build
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/rush-fracture-backend ./cmd && mkdir /out/data

# one static binary, and nothing else to keep up to date: no shell, no
# packages, no root.
FROM scratch
COPY --from=build /out/rush-fracture-backend /
COPY --from=build --chown=10001:10001 /out/data /data
ENV SERVER_ADDRESS=:8080 DATABASE_PATH=/data/rush-fracture.db
VOLUME /data
USER 10001:10001
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=5s CMD ["/rush-fracture-backend", "-health"]
ENTRYPOINT ["/rush-fracture-backend"]
