# Builder with locked client dependencies. The source checkout is mounted
# read-only at run time, after networking has been disabled.
FROM rust:1.100.1-slim-bookworm@sha256:47145dcd375f5f2a29b245a79009b5a341c6001cf42e9bff5f5e5ab9f4abf16a AS rust
FROM node:26.13.1-bookworm-slim@sha256:0042e17d232a87a2cd485be1da7900fca4d10a4ad11b29e9285da1d2e54798c9 AS node
FROM golang:1.27.5-bookworm@sha256:d545147393d9f53226bb60624f0f53a6173493c9d3eb456ec800e15b9152036e AS go
FROM mcr.microsoft.com/dotnet/sdk:10.0.403-noble@sha256:212fe4cb74627d5adf9817a4088906ae3edff1bd853bb27565d4b46731efe61e

ARG TARGETARCH
ENV DEBIAN_FRONTEND=noninteractive \
    DOTNET_CLI_TELEMETRY_OPTOUT=1 \
    DOTNET_NOLOGO=1 \
    CARGO_HOME=/usr/local/cargo \
    RUSTUP_HOME=/usr/local/rustup \
    GOTOOLCHAIN=local \
    BLOOD_TOOLCHAIN=local \
    BLOOD_PKG_CACHE=/opt/blood-packages \
    PATH=/opt/blood:/usr/local/cargo/bin:/usr/local/go/bin:/usr/lib/llvm-18/bin:$PATH

RUN apt-get update -q && apt-get install -y --no-install-recommends \
    build-essential ca-certificates clang-18 cmake curl git libssl-dev openssl pkg-config \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /opt/inputs
COPY .github/actions/toolchain/SHA256SUMS workspace.blood package.lock ./
RUN set -eu; case "$TARGETARCH" in arm64) arch=arm64;; amd64) arch=x86_64;; *) exit 1;; esac; \
    version=$(sed -n 's/^ *toolchain: "\([0-9.]*\)"$/\1/p' workspace.blood); \
    file="blood-$version-linux-$arch.tar.gz"; \
    curl -fsSL --retry 3 "https://github.com/anomalyco/blood/releases/download/v$version/$file" -o "$file"; \
    awk -v file="$file" '$2 == file' SHA256SUMS | sha256sum -c -; \
    mkdir /opt/blood; tar -xzf "$file" -C /opt/blood; rm "$file"; blood --version
COPY tds/package.blood tds/
COPY mssql/package.blood mssql/
COPY mssql.sql/package.blood mssql.sql/
RUN cp package.lock original.lock && blood pkg fetch && cmp original.lock package.lock

COPY --from=go /usr/local/go /usr/local/go
COPY benchmarks/clients/go/go.mod benchmarks/clients/go/go.sum go/
RUN cd go && go mod download && go mod verify

COPY benchmarks/clients/dotnet/row-dotnet.csproj benchmarks/clients/dotnet/packages.lock.json dotnet/
RUN cd dotnet && dotnet restore --locked-mode

COPY --from=node /usr/local /usr/local
COPY benchmarks/clients/node/package.json benchmarks/clients/node/package-lock.json node/
RUN cd node && npm ci --no-audit --no-fund --ignore-scripts && rm -rf node_modules

COPY --from=rust /usr/local/rustup /usr/local/rustup
COPY --from=rust /usr/local/cargo/bin /usr/local/cargo/bin
COPY benchmarks/clients/rust/Cargo.toml benchmarks/clients/rust/Cargo.lock rust/
RUN cd rust && mkdir src && touch src/main.rs && cargo fetch --locked --target "$(rustc -vV | sed -n 's/^host: //p')"

WORKDIR /repo/tools
ENTRYPOINT ["blood", "run", "--frozen", "--offline", "--db", "/tmp/blood-checks", "--", "compare"]
CMD ["--reports", "/reports"]
