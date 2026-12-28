# Garage's release, from its own source with no line changed, built against glibc in place of
# musl: for its memory allocator.
FROM rust:1.100.1-slim-bookworm@sha256:47145dcd375f5f2a29b245a79009b5a341c6001cf42e9bff5f5e5ab9f4abf16a AS source
# These move together: the tag, its commit, the sum of all its files (as git archives them, below)
# and RUST, which is nix/compile.nix's there.
ARG GARAGE_VERSION=v2.6.0
ARG GARAGE_COMMIT=9a4a1a2bdb0641f859f4458ff1e19f00a378e25c
ARG GARAGE_SHA256=cf6528564bffdbcdd31026d22f99979ff769a2fbde76c5221050301d1b02dc95
ARG RUST=1.95.0
# Debian's packages as they were then. apt checks their signatures as always.
ARG DEBIAN_AT=20261228T023028Z
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
COPY VERSION /VERSION
WORKDIR /src
# hadolint ignore=DL3008  # their versions are DEBIAN_AT's
RUN rm -f /etc/apt/sources.list.d/debian.sources; \
    url=http://snapshot.debian.org/archive; \
    printf 'deb [check-valid-until=no] %s\n' \
        "$url/debian/$DEBIAN_AT bookworm main" \
        "$url/debian-security/$DEBIAN_AT bookworm-security main" > /etc/apt/sources.list; \
    apt-get update; \
    apt-get install -y --no-install-recommends ca-certificates git make pkg-config protobuf-compiler; \
    rm -rf /var/lib/apt/lists/*; \
    rustup toolchain install "$RUST" --profile minimal --no-self-update; \
    git init -q; \
    git fetch -q --depth 1 https://github.com/deuxfleurs-org/garage.git "$GARAGE_COMMIT"; \
    git checkout -q FETCH_HEAD; \
    test "$(git rev-parse HEAD)" = "$GARAGE_COMMIT"; \
    git -c tar.umask=0022 archive --format=tar HEAD -o /src.tar; \
    echo "$GARAGE_SHA256  /src.tar" | sha256sum -c --strict; \
    rm /src.tar; \
    grep -qxF "version = \"${GARAGE_VERSION#v}\"" src/garage/Cargo.toml; \
    test "$(cut -d . -f 1-3 /VERSION)" = "${GARAGE_VERSION#v}"; \
    grep -qF "rust-bin.stable.\"$RUST\"" nix/compile.nix
# The web interface has a source of its own: the version that Garage's nix/webadmin.nix names.
ARG WEBADMIN_VERSION=0.2.2
ARG WEBADMIN_COMMIT=52271f4e25055ad410f25b4406e43eac75b046c7
ARG WEBADMIN_SHA256=ea36f2024b12f96d27d6bd0711d25e3865345cbfc7804bd39734b7e4fc89a135
RUN grep -qF "version = \"$WEBADMIN_VERSION\"" nix/webadmin.nix
WORKDIR /webadmin
RUN git init -q; \
    git fetch -q --depth 1 https://git.deuxfleurs.fr/Deuxfleurs/garage-webadmin.git "$WEBADMIN_COMMIT"; \
    git checkout -q FETCH_HEAD; \
    test "$(git rev-parse HEAD)" = "$WEBADMIN_COMMIT"; \
    git -c tar.umask=0022 archive --format=tar HEAD -o /webadmin.tar; \
    echo "$WEBADMIN_SHA256  /webadmin.tar" | sha256sum -c --strict; \
    rm /webadmin.tar; \
    echo "Unchanged: https://git.deuxfleurs.fr/Deuxfleurs/garage-webadmin/src/commit/$WEBADMIN_COMMIT" > SOURCE
WORKDIR /src

FROM node:24.24.0-bookworm-slim@sha256:57701ab7c5e907b8a28c043c4ae5dad66156fc2016bc05602f07d688cf2c0202 AS webadmin
COPY --from=source /webadmin /webadmin
WORKDIR /webadmin
RUN npm ci --ignore-scripts && npm run build:integrated

FROM source AS build
SHELL ["/bin/bash", "-euo", "pipefail", "-c"]
COPY --from=webadmin /webadmin/dist /webadmin/dist
ENV GARAGE_WEBADMIN_DIST=/webadmin/dist
# Smaller and faster than the source's own profile, for a longer build. Without its symbols a
# backtrace has no names; a panic still says its file and line.
ENV CARGO_PROFILE_RELEASE_LTO=fat \
    CARGO_PROFILE_RELEASE_CODEGEN_UNITS=1 \
    CARGO_PROFILE_RELEASE_STRIP=symbols
RUN export RUSTUP_TOOLCHAIN="$RUST" GIT_VERSION="$GARAGE_VERSION"; \
    cargo build --release --locked -p garage --no-default-features \
        --features bundled-libs,lmdb,sqlite,metrics,webadmin; \
    git diff --exit-code; \
    install -D -m 0755 target/release/garage /out/garage; \
    rm -rf target; \
    # The AGPL asks for both of whoever passes it on.
    install -D -m 0644 -t /out/doc LICENSE; \
    echo "Garage $GARAGE_VERSION, unchanged: https://git.deuxfleurs.fr/Deuxfleurs/garage/src/commit/$GARAGE_COMMIT" > /out/doc/SOURCE; \
    # The oldest glibc that it runs on, as README.md says.
    needs=$(objdump -T /out/garage | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -n 1); \
    echo "it needs $needs"; \
    test "$(printf '%s\n' "$needs" GLIBC_2.35 | sort -V | tail -n 1)" = GLIBC_2.35

FROM gcr.io/distroless/base-nossl-debian12:nonroot@sha256:be40c00dfabd86576d92666e87e406714d5618342de1a0c213ad232de255172e
COPY --from=webadmin /webadmin/LICENSE /webadmin/SOURCE /usr/share/doc/garage-webadmin/
COPY --from=build /lib/x86_64-linux-gnu/libgcc_s.so.1 /lib/x86_64-linux-gnu/libgcc_s.so.1
COPY --from=build /out/garage /garage
COPY --from=build /out/doc /usr/share/doc/garage
LABEL org.opencontainers.image.source=https://github.com/botworkz/garage-glibc
LABEL org.opencontainers.image.licenses=AGPL-3.0
# With this image's own libraries: it doesn't start if one is missing.
RUN ["/garage", "--version"]
ENV RUST_LOG=garage=info
CMD ["/garage", "server"]
