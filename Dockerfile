# syntax=docker/dockerfile:1
# SonusLibri for Docker: the engine behind its web interface, with FFmpeg and whisper.cpp inside.
#
#   docker build -t sonuslibri .
#
# People building their own can put another FFmpeg in (one with libfdk_aac, for HE-AAC):
# FFMPEG_IMAGE names an image with ffmpeg and ffprobe in /usr/local/bin, which then come
# first on the PATH.
ARG FFMPEG_IMAGE=debian:trixie-slim
# whisper.cpp at a tag that has been tried with this program; a newer one is a change to test.
ARG WHISPER_TAG=v1.9.6

FROM swift:6.2 AS build
WORKDIR /src
COPY Package.swift ./
# The server's packages at the versions kept in the repository, never newer ones.
COPY linux/Package.resolved ./Package.resolved
COPY Sources ./Sources
COPY Tests ./Tests
RUN --mount=type=cache,target=/src/.build,sharing=locked \
    swift build -c release --force-resolved-versions --product sonuslibri --static-swift-stdlib \
    && install -D .build/release/sonuslibri /out/sonuslibri

FROM debian:trixie-slim AS whisper
ARG WHISPER_TAG
RUN apt-get update -qq \
    && apt-get install -y -qq --no-install-recommends build-essential cmake git ca-certificates \
    && apt-get clean
# Built for any processor of the kind, not the one that happens to build it (an x86-64 one
# needs AVX2, which everything since 2013 has).
RUN git clone --depth 1 --branch "${WHISPER_TAG}" https://github.com/ggml-org/whisper.cpp /whisper \
    && cmake -S /whisper -B /whisper/build -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_NATIVE=OFF \
       -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_SERVER=OFF \
    && cmake --build /whisper/build --target whisper-cli -j "$(nproc)" \
    && install -D /whisper/build/bin/whisper-cli /out/whisper-cli

FROM ${FFMPEG_IMAGE} AS ffmpeg

FROM debian:trixie-slim
RUN apt-get update -qq \
    && apt-get install -y -qq --no-install-recommends ffmpeg libcurl4t64 libxml2 libgomp1 ca-certificates gosu tzdata \
    && apt-get clean \
    && find /var/lib/apt/lists -type f -delete
COPY --from=build /out/sonuslibri /usr/local/bin/sonuslibri
COPY --from=whisper /out/whisper-cli /usr/local/bin/whisper-cli
# An FFmpeg of the builder's own, when FFMPEG_IMAGE has one.
RUN --mount=type=bind,from=ffmpeg,source=/,target=/ffmpeg-own \
    for tool in ffmpeg ffprobe; do \
        if [ -x "/ffmpeg-own/usr/local/bin/$tool" ]; then cp "/ffmpeg-own/usr/local/bin/$tool" "/usr/local/bin/$tool"; fi; \
    done
COPY docker/entrypoint.sh /usr/local/bin/entrypoint.sh
# The license, and the notices of the software by others inside, beside Debian's own.
COPY LICENSE THIRD-PARTY-NOTICES.md /usr/share/doc/sonuslibri/
RUN chmod 755 /usr/local/bin/entrypoint.sh && mkdir -p /config /library /audiobooks /music /models /input

# The account the program runs as (Unraid's own: nobody, users).
ENV PUID=99 PGID=100 SONUSLIBRI_DATA=/config SONUSLIBRI_MODELS=/models HOME=/config
VOLUME ["/config", "/library", "/audiobooks", "/music", "/models", "/input"]
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
    CMD bash -c 'exec 3<>/dev/tcp/127.0.0.1/8080 && printf "GET /api/about HTTP/1.0\r\nHost: localhost\r\n\r\n" >&3 && head -1 <&3 | grep -q " 200 "'
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["sonuslibri", "serve", "--listen", "0.0.0.0", "--port", "8080", "--config", "/config", "--library", "/library", \
     "--audiobooks", "/audiobooks", "--music", "/music", "--source", "/input"]
