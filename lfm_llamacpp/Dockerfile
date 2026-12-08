# LFM2.5 Local Chat (llama.cpp) - Home Assistant app
#
# Base image: the official llama.cpp server image. It contains all CPU variants
# of the ggml backend and picks the best one for the host CPU when it starts
# (AVX2, AVX, SSE4.2, ...), so it also runs on old CPUs without AVX2.
#
# "server" is a rolling tag, and Home Assistant pulls it again at every build,
# so a rebuild always brings the newest llama.cpp (LFM2.5 needs a recent one).
# To pin a specific llama.cpp build, use a build tag such as "server-b1234"
# (tag list: https://github.com/ggml-org/llama.cpp/pkgs/container/llama.cpp).
#
# The base image is written out explicitly because Supervisor 2026.04.0 and
# newer no longer passes BUILD_FROM to the build.
FROM ghcr.io/ggml-org/llama.cpp:server

USER root

# Kept word for word the same as in the Qwen3.5 app of this family, so Docker
# can reuse that layer when both apps are built from the same base image.
RUN apt-get update \
    && apt-get install -y --no-install-recommends jq curl ca-certificates \
    && rm -rf /var/lib/apt/lists/*

LABEL org.opencontainers.image.title="LFM2.5 Local Chat (llama.cpp)" \
      org.opencontainers.image.description="Liquid AI LFM2.5-1.2B-Instruct served locally by llama.cpp"

COPY run.sh /run.sh
RUN chmod a+x /run.sh

# The base image defines its own ENTRYPOINT. Reset it and run /run.sh instead.
ENTRYPOINT []
CMD ["/run.sh"]

# Home Assistant shows an app as "Starting" until Docker reports a health
# status. It treats "HEALTHCHECK NONE" as a health check that never reports,
# which leaves the app on "Starting" forever, so define a real one: healthy as
# soon as llama-server answers /health (it also answers while the model is
# unloaded after the idle timeout). The first start downloads the model, so
# failures during the long start period are not counted.
HEALTHCHECK --interval=15s --timeout=5s --start-period=60m --retries=3 \
  CMD curl -fsS -o /dev/null http://127.0.0.1:8081/health || exit 1
