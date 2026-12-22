# Build context is the repository root (see docker-compose.yml) because the server
# depends on ../Shared/FrndstrAPI until the repos are split.

# ---------- Build ----------
FROM swift:6.2-noble AS build
WORKDIR /build

COPY Shared/FrndstrAPI /Shared/FrndstrAPI
COPY server/Package.swift server/Package.resolved ./
RUN swift package resolve

COPY server/Sources ./Sources
# SwiftPM validates all targets, so the test sources must be present too.
COPY server/Tests ./Tests
RUN swift build -c release --product App --static-swift-stdlib \
    && mkdir /staging \
    && cp "$(swift build -c release --show-bin-path)/App" /staging/

# ---------- Run ----------
FROM ubuntu:noble
RUN export DEBIAN_FRONTEND=noninteractive \
    && apt-get -q update \
    && apt-get -q install -y --no-install-recommends ca-certificates tzdata ffmpeg zip libimage-exiftool-perl \
    && rm -rf /var/lib/apt/lists/*

RUN useradd --user-group --create-home --home-dir /app frndstr
# Ubuntu makes home folders private (750). Platforms that run apps as their own user (HexOS: 568)
# must still be able to read the program and the dashboard templates; only frndstr can change them.
RUN chmod 755 /app
WORKDIR /app
COPY --from=build --chown=frndstr:frndstr /staging /app
# Admin dashboard templates.
COPY --chown=frndstr:frndstr server/Resources /app/Resources
RUN mkdir -p /data && chown frndstr:frndstr /data

USER frndstr:frndstr
ENV DATA_DIR=/data
EXPOSE 8080
ENTRYPOINT ["./App"]
CMD ["serve", "--env", "production", "--hostname", "0.0.0.0", "--port", "8080"]
