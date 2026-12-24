# times-ojoxux のタスクランナー。
#
# レシピは devShell の中にいることを前提にする（direnv が入れてくれる）。
# エージェントや非対話シェルからは nix develop を前置きする:
#
#     nix develop --command just check
#
# レシピ側で nix develop を呼ぶと、direnv 経由の実行で devShell が入れ子になる。

set dotenv-load := true

port := env_var_or_default("YESOD_PORT", "3000")

# 本番相当ビルドの作業場所。dist-newstyle/ は .gitignore 済み。
prod_dir := "dist-newstyle/prod"

# このタスク一覧を出す
default:
    @just --list --unsorted

# ビルドする
build:
    cabal build

# テストする。引数は hspec の --match に渡る（例: just test PlainText）
test match='':
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -z "{{ match }}" ]; then
        cabal test --test-show-details=direct
    else
        # --test-options は空白で分割されるので、分割しない --test-option を使う
        cabal test --test-show-details=direct --test-option="--match={{ match }}"
    fi

# ビルドとテストを通す。完了と報告する前にこれを通す
check: build test

# フォーマットする（Haskell + JS）。ファイルを書き換える
fmt:
    #!/usr/bin/env bash
    set -euo pipefail
    # src/Settings.hs は CPP（#ifdef）を式の途中で使っており fourmolu がパースできないため除外
    fourmolu --mode inplace $(find app src test -name '*.hs' | grep -v '^src/Settings.hs$')
    # public/static/htmx.min.js はベンダー同梱の圧縮済みライブラリなので対象外
    oxfmt public/static/composer.js public/static/login-art.js

# フォーマットを確認する。書き換えない。CI から呼ぶ
fmt-check:
    #!/usr/bin/env bash
    set -euo pipefail
    fourmolu --mode check $(find app src test -name '*.hs' | grep -v '^src/Settings.hs$')
    # public/static/htmx.min.js はベンダー同梱の圧縮済みライブラリなので対象外
    oxfmt --check public/static/composer.js public/static/login-art.js

# リントを確認する。CI から呼ぶ
lint:
    #!/usr/bin/env bash
    set -euo pipefail
    hlint app src test
    oxlint public/static

# 開発サーバーを起動する
run:
    #!/usr/bin/env bash
    set -euo pipefail
    if [ -z "${SESSION_KEY:-}" ]; then
        echo "SESSION_KEY が無いので一時的に生成する（再起動でログアウトする）" >&2
        SESSION_KEY=$(openssl rand -base64 96 | tr -d '\n')
        export SESSION_KEY
    fi
    echo "http://localhost:{{ port }}"
    cabal run times-ojoxux

# 開発サーバーのポート（既定 3000）で待ち受けているプロセスを落とす
stop:
    #!/usr/bin/env bash
    set -euo pipefail
    pids=$(lsof -nP -iTCP:{{ port }} -sTCP:LISTEN -t || true)
    if [ -z "$pids" ]; then
        echo "{{ port }} 番で待ち受けているプロセスは無い"
        exit 0
    fi
    # 無関係なプロセスを巻き込まないよう、殺す前に見せる
    ps -o pid=,comm= -p $pids
    echo "$pids" | xargs kill

# ファイルの変更を監視して型検査を回す
watch:
    ghcid -c 'cabal repl lib:times-ojoxux'

# dev フラグを外した本番相当ビルド。テンプレートがバイナリに埋め込まれる
prod-build:
    #!/usr/bin/env bash
    set -euo pipefail
    # cabal.project の dev フラグを外すにはプロジェクトファイルごと差し替えるしかない。
    # 詳細は AGENTS.md の「ビルド構成の注意」。
    mkdir -p {{ prod_dir }}
    echo "packages: $PWD" > {{ prod_dir }}/cabal.project
    cp cabal.project.freeze {{ prod_dir }}/
    cabal build --project-dir={{ prod_dir }} all

# --- Workers 版。以下は nix develop .#wasm の中で動かす ---

wasm_cabal := "wasm32-wasi-cabal --project-file=cabal.project.wasm --builddir=dist-newstyle/wasm"

# Workers 版をビルドして worker/generated/ に置く
build-worker:
    #!/usr/bin/env bash
    set -euo pipefail
    {{ wasm_cabal }} build exe:times-ojoxux-worker
    mkdir -p worker/generated
    # list-bin の出力には git のメッセージが混ざることがあるので最後の行を使う
    cp "$({{ wasm_cabal }} list-bin exe:times-ojoxux-worker | tail -n 1)" worker/generated/app.wasm
    "$(wasm32-wasi-ghc --print-libdir)/post-link.mjs" \
        -i worker/generated/app.wasm -o worker/generated/ghc_wasm_jsffi.js

# Workers 版をローカルの D1 で起動する（設定と秘密は .dev.vars）
dev-worker: build-worker
    wrangler d1 migrations apply DB --local
    wrangler dev

# Workers 版をデプロイする（CI の deploy.yml と同じく alchemy deploy を使う）。
# Worker の secret も上書きするので、ローカル用の .env ではなく本番の値を書いた .env.prod を読む
deploy-worker: build-worker
    pnpm exec alchemy deploy --stage prod --env-file .env.prod
