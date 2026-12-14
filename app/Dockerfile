FROM --platform=$BUILDPLATFORM golang:1.27.5-alpine AS build
ARG TARGETOS
ARG TARGETARCH
ARG VERSION=0.0.0-dev
WORKDIR /src
COPY go.mod main.go ./
# Demo releases: each one has its own colour, and 1.2.0 ships the simulated bug.
RUN case "$VERSION" in \
      1.0.*) COLOUR=blue;  BUG=false ;; \
      1.1.*) COLOUR=green; BUG=false ;; \
      1.2.*) COLOUR=red;   BUG=true  ;; \
      *)     COLOUR=grey;  BUG=false ;; \
    esac && \
    CGO_ENABLED=0 GOOS=$TARGETOS GOARCH=$TARGETARCH go build -trimpath \
      -ldflags "-s -w -X main.version=$VERSION -X main.colour=$COLOUR -X main.checkoutBug=$BUG" \
      -o /out/one-release .

FROM gcr.io/distroless/static-debian12:nonroot
COPY --from=build /out/one-release /one-release
EXPOSE 8080
ENTRYPOINT ["/one-release"]
