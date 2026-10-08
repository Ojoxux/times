# times-ojoxux のコンテナイメージ。
#
# 2 段構成にしている。GHC とパッケージのソースは 2GB を超えるので、
# 実行時イメージに残すとデプロイのたびにその分を転送することになる。
#
# ビルド:
#   docker build -t times-ojoxux .
#   docker build --platform linux/amd64 -t times-ojoxux:amd64 .

# ---------------------------------------------------------------- builder
# flake.nix と同じ GHC 9.10.3。cabal.project.freeze はこのバージョン前提。
FROM haskell:9.10.3-slim-bookworm AS builder

RUN apt-get update && apt-get install -y --no-install-recommends \
        zlib1g-dev \
        pkg-config \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /build

# 依存関係だけを先に入れて、ソース変更でこの層が壊れないようにする。
# .cabal と freeze だけをコピーするのはそのため。
COPY times-ojoxux.cabal cabal.project.freeze ./
RUN echo 'packages: .' > cabal.project
# ターゲットは lib で、exe ではない。exe の依存には自ライブラリ times-ojoxux が
# 含まれるので、exe を指定するとまだ COPY していないソースをビルドしようとして
# 失敗する（Cabal-7554: can't find source for Application in src）。
# lib の依存は全て外部パッケージで、exe が要求するものと差分がないことを確認済み。
RUN cabal update && cabal build --only-dependencies lib:times-ojoxux

COPY . .
# リポジトリの cabal.project は dev フラグを立てている（テンプレートを実行時
# 読み込みにするため）。本番はテンプレートを埋め込み -O2 で焼きたいので上書きする。
RUN echo 'packages: .' > cabal.project
RUN cabal build exe:times-ojoxux \
    && cp "$(cabal list-bin exe:times-ojoxux)" /build/times-ojoxux \
    && strip /build/times-ojoxux

# ---------------------------------------------------------------- runtime
FROM debian:bookworm-slim

# ca-certificates は GitHub OAuth の HTTPS 通信に要る。
# libgmp10 / zlib1g / libnuma1 は GHC が生成したバイナリの動的リンク先。
RUN apt-get update && apt-get install -y --no-install-recommends \
        ca-certificates \
        libgmp10 \
        zlib1g \
        libnuma1 \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

COPY --from=builder /build/times-ojoxux /app/times-ojoxux
# config/settings.yml は実行時に loadYamlSettings が読む（コンパイル時の
# 埋め込みとは別。環境変数の展開が実行時に行われる）。
COPY config/ /app/config/
COPY public/static/ /app/public/static/

ENV YESOD_PORT=3000
ENV YESOD_SQLITE_DATABASE=/data/times-ojoxux.sqlite3

EXPOSE 3000
CMD ["/app/times-ojoxux"]
