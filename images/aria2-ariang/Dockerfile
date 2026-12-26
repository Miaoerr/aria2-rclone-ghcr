# syntax=docker/dockerfile:1

# Floating supported stable branch: every CI build pulls its newest patch release.
ARG ALPINE_VERSION=3.23

FROM alpine:${ALPINE_VERSION} AS ariang-fetch
ARG ARIANG_VERSION=latest
RUN --mount=type=secret,id=github_token \
    apk add --no-cache ca-certificates curl jq unzip \
    && mkdir -p /out/aria-ng \
    && json=/tmp/ariang-release.json \
    && curl -fsSL --retry 3 --retry-delay 2 -H 'Accept: application/vnd.github+json' \
         -H "Authorization: Bearer $(cat /run/secrets/github_token)" \
         -o "$json" https://api.github.com/repos/mayswind/AriaNg/releases/latest \
    && version="$(jq -er '.tag_name | select(test("^[0-9]+\\.[0-9]+\\.[0-9]+$"))' "$json")" \
    && asset="AriaNg-${version}.zip" \
    && url="$(jq -er --arg n "$asset" '.assets[] | select(.name == $n) | .browser_download_url' "$json")" \
    && digest="$(jq -er --arg n "$asset" '.assets[] | select(.name == $n) | .digest' "$json")" \
    && case "$digest" in sha256:*) expected="${digest#sha256:}" ;; *) echo "missing sha256 digest" >&2; exit 1 ;; esac \
    && printf '%s\n' "$expected" | grep -Eq '^[0-9a-f]{64}$' \
    && curl -fsSL --retry 3 --retry-delay 2 -o /tmp/ariang.zip "$url" \
    && echo "${expected}  /tmp/ariang.zip" | sha256sum -c - \
    && unzip -q /tmp/ariang.zip -d /out/aria-ng \
    && test -s /out/aria-ng/index.html \
    && printf '%s\n' "$version" > /out/ariang.version \
    && rm -f "$json" /tmp/ariang.zip

FROM alpine:${ALPINE_VERSION}

# Set by GitHub Actions to the hash of image sources + workflow. It lets the
# publisher distinguish a real change from an unchanged scheduled rebuild.
ARG SOURCE_FINGERPRINT=unknown
LABEL org.opencontainers.image.title="aria2 + AriaNg minimal image" \
      org.opencontainers.image.description="aria2c and Caddy from Alpine, official AriaNg latest stable release" \
      org.opencontainers.image.licenses="GPL-2.0-or-later AND MIT AND Apache-2.0" \
      org.opencontainers.image.source-fingerprint="${SOURCE_FINGERPRINT}"

RUN apk add --no-cache aria2 caddy ca-certificates tzdata \
    && mkdir -p /aria2/conf

COPY --from=ariang-fetch /out/aria-ng/ /srv/aria-ng/
COPY --from=ariang-fetch /out/ariang.version /etc/ariang-version
COPY aria2.conf.template /usr/local/share/aria2/aria2.conf.template
COPY Caddyfile /etc/caddy/Caddyfile
COPY entrypoint.sh /usr/local/bin/entrypoint.sh

RUN chmod 0644 /usr/local/share/aria2/aria2.conf.template /etc/caddy/Caddyfile /etc/ariang-version \
    && chmod 0755 /usr/local/bin/entrypoint.sh

EXPOSE 8080

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD wget -q -O /dev/null http://127.0.0.1:8080/ || exit 1

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
