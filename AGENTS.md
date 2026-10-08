# times_ojoxux

自分の思ったことを呟くための、クローズドな times サイト。

- 利用者は自分ひとり
- GitHub OAuth と GitHub の数値 ID で本人を確認する
- 副次的な目的として **Yesod / Haskell による Web 開発の習得**を置いている。そのため「最短で動くもの」より「型安全な Web 開発の勘所」を優先する

## 環境

**ツールチェインは Nix flake の devShell が供給する。日常のコマンドは `justfile` にまとめてある。**

```bash
nix develop --command just 2>&1 | tail -20          # タスク一覧
nix develop --command just check 2>&1 | tail -20    # ビルドとテスト
```

**`cabal` を直接叩かないこと。`nix develop --command` を必ず前置きすること。** devShell の外では別の GHC を拾う可能性がある。

**レシピは devShell の中にいる前提で書いてあり、自分で `nix develop` を呼ばない。** 呼ぶと direnv 経由の実行で devShell が入れ子になる。人間は direnv が効いているので `just check` だけで足りる。

**コマンドの実体は `justfile` を正典にする。** このファイルには呼び名と、そう作ってある理由だけを書く。

| | |
|---|---|
| GHC | 9.10.3（Stackage LTS 24.54 と一致） |
| cabal | 3.16.1.0 |
| 依存の固定 | `cabal.project.freeze`（LTS 24.54 由来） |
| DB | SQLite（ローカル）。persistent で抽象化 |

`LANG=C.UTF-8` は devShell が設定する。**未設定だと GHC が日本語を含むソースを読めずに落ちる。**

### ビルド構成の注意

- **`package.yaml` は存在しない。`times-ojoxux.cabal` を直接編集する。** hpack を実行すると手編集が消える
- 新しいモジュールを足したら `.cabal` の `exposed-modules` / `other-modules` に登録する
- `-Wall` 有効。**警告0を維持する**
- **`cabal.project` で `dev` フラグを既定にしている。** `.lucius` は実行時に読み込まれるので、保存してブラウザをリロードすれば反映される
- **`.hamlet` は `dev` を有効にしても実行時には読み込まれない。編集したら再ビルドが要る**
- **本番ビルドでは `dev` を外す。** `.lucius` もバイナリに埋め込まれる

> **`dev` を有効にしても `.hamlet` はリロードされない。** `widgetFileReload` が言語ごとに持つ「埋め込む関数」と「リロードする関数」のうち、hamlet だけ**両方に同じコンパイル時の関数が入っている**（yesod-1.6.2.3 の `Yesod/Default/Util.hs`、`defaultTemplateLanguages`）。リロードされるのは cassius / julius / lucius だけ。
>
> ```haskell
> [ TemplateLanguage False "hamlet"  whamletFile' whamletFile'      -- ← 同じ
> , TemplateLanguage True  "lucius"  luciusFile   luciusFileReload
> ]
> ```
>
> hamlet 側を `hamletFileReload` に差し替えることもできない。`$maybe` `$forall` `$with` `$case` と属性の条件分岐を**サポートしていない**（shakespeare の `contentFromString` が `error` を投げる）。`default-layout.hamlet` はどれも使っている。

> **`.hamlet` を編集しても `cabal build` は "Up to date" と言って何もしない。** cabal の up-to-date 判定が `.hs` しか見ないため。`.hamlet` を反映させるには、それを splice している `src/Foundation.hs` の**中身**を変える必要がある（`touch` では足りない。cabal が内容のハッシュで判定するため）。実測で確認済み。
>
> `.lucius` でも同じく "Up to date" になるが、そちらは実行時に読み込まれるので実害が無い。

**`dev` はコマンドラインからは外せない。** `cabal.project` の `package times-ojoxux / flags: +dev` と衝突し、`--flags=-dev` も `--constraint='times-ojoxux -dev'` も依存解決に失敗する（Cabal-7107）。フラグ指定はプロジェクトファイル側でしか効かない。

本番と同じ構成でビルドを確認したいときは `just prod-build` を使う。`packages:` だけを書いた別のプロジェクトディレクトリを `dist-newstyle/prod/` に作り、そちらでビルドする。`cabal.project.freeze` を一緒に置かないと依存が固定されず、無関係な箇所（`yesod-static` など）でコンパイルエラーになる。

```bash
nix develop --command just prod-build 2>&1 | tail -20
```

**作業ディレクトリは固定してある。** `mktemp -d` で毎回作り直すと `-O2` のビルド成果が残らず、毎回ゼロからコンパイルすることになる。`dist-newstyle/` は `.gitignore` 済みなので、そのままキャッシュとして置ける。

デプロイ時に本番ビルドになるのは同じ理屈で、`Dockerfile` が `cabal.project` を `packages: .` で上書きして `flags: +dev` ごと捨てているため。

### ローカルで起動して見る

```bash
nix develop --command just run
```

- **`SESSION_KEY` が無いと `envClientSessionBackend` が起動時に落ちる。** `just run` は `.env` にあればそれを使い、無ければその場で生成する。生成した場合は再起動のたびにログインが飛ぶので、使い続けるなら `.env` に置く
- ポートは既定 3000（`config/settings.yml` の `_env:YESOD_PORT:3000`）。 `http://localhost:3000`
- `GITHUB_OAUTH_CLIENT_ID` / `GITHUB_OAUTH_CLIENT_SECRET` を渡さないとログインできないが、ログイン画面自体（`/auth/login`）は見える
- `.lucius` の変更はプロセスを再起動せずブラウザのリロードだけで反映される。**`.hamlet` と `.hs` は再ビルドと再起動が要る**（理由は「ビルド構成の注意」）
- 起動しっぱなしのプロセスが残りやすい。`lsof -nP -iTCP:3000 -sTCP:LISTEN` で確認し、不要なら `kill`
- `dev` フラグが既定で有効なので、テンプレートの変更はプロセスを再起動せずリロードだけで反映される。`.hs` を変更した場合は再起動が要る
- 起動しっぱなしのプロセスが残りやすい。`just stop` で落とす。無関係なプロセスを巻き込まないよう、対象を表示してから `kill` する

### Workers 版を起動して見る

```bash
nix develop .#wasm --command pnpm install
nix develop .#wasm --command just dev-worker   # http://localhost:8787
```

- ビルドは wasm 用の devShell（GHC 9.12）と `cabal.project.wasm` で行う。workers-wai をコミット固定で取り込んでいる
- 設定と秘密は `.dev.vars`（gitignore 済み）。`SESSION_KEY`、`GITHUB_OAUTH_CLIENT_ID`、`GITHUB_OAUTH_CLIENT_SECRET`、`YESOD_APPROOT=http://localhost:8787`
- DB はローカルの D1（`.wrangler/`）。表は `migrations/` から作る

## アーキテクチャ

**レイヤードアーキテクチャ + Service Layer。** Yesod の慣習から導出したものではない。「Yesod 的にはこう書く」より優先する。

```
Handler ──→ Service ──→ Model/Schema ──→ DB
   │           │
   │           └──→ Support（純粋関数）
   ├──→ Model（DTO を読むだけ）
   └──→ templates
```

**逆流を禁止する。**

| 層 | 責務 | 禁則 |
|---|---|---|
| `src/Model/` | 貧血 DTO。read-only | **DB アクセス禁止。`Database.Persist` を import しない**（`Model/Schema.hs` は例外＝テーブル宣言のみ） |
| `src/Service/` | DB アクセス＋ビジネスロジック。Transaction Script | 状態を持たない。インスタンス化しない |
| `src/Handler/` | HTTP 入出力のみ | **SQL を直接書かない。必ず Service を経由する** |
| `src/Support/` | 純粋関数（層に属さない） | DB を知らない |
| `templates/` | 描画のみ | |

Service は `ConnectionPool` を受け取り `IO` を返す。Yesod の `Handler` モナドに依存しないので、**Web アプリを起動せずテストできる。**

**Workers 版の DB（D1）にはトランザクションが無い。** `runSqlPool` で囲んでも途中で失敗した分は巻き戻らない。一人用なので「読んでから書く」処理の競合は受け入れているが、原子性が要る処理を足すときは注意する。

## 崩してはいけない不変条件

- **同一性の根拠は GitHub の数値 ID (`githubId`)。** `login` は改名可能で、空いた旧 login を第三者が取得すると成りすませる
- **本文の表示用 HTML を生成してよいのは `Support/PlainText.hs` のみ。** 通常文字列は必ずエスケープし、`http://` / `https://` だけをリンクにする
- **`LogEntryId` は表示番号と permalink の番号になる。** 新規行は `Service.Log.create` だけから作る
- **削除済み `LogEntry` に本文を残さない。** `body = Nothing`, `deleted = True` とする
- **認可は `Foundation.hs` の `policyFor` に一元化する。** 既定拒否のホワイトリストで、網羅パターンマッチによりルート追加時にコンパイラが漏れを検出する
- **設定は全て環境変数から読む。** セッション鍵をファイルに置かない（コンテナで再起動のたびに全員ログアウトする）

旧 `Post` / `Reaction`（スレッドとリアクションのあった投稿型）は `LogEntry` へ移行済みで、コードとスキーマから外した。移行前の元データは、外した時点の本番 SQLite ファイルのアーカイブにだけ残っている。

## テスト

`hspec` + `yesod-test`。Service 層は `test/ServiceTestSupport.hs` の `withTestPool` で in-memory SQLite を使う（プールサイズは必ず 1）。

**認可のテストを最優先する。** 機能の不具合は自分が困るだけだが、認可の不具合は他人に読まれる。

## 進め方

**1 PR = 1 つのまとまり。`main` に直接コミットしない。**

```
ブランチを切る → 実装 → build と test を通す → Draft PR → レビュー待ち → マージ
```

| | |
|---|---|
| ブランチ名 | `<type>/<slug>`。例 `feat/admin`、`fix/template-reload`、`style/lucide-icons` |
| コミット | Conventional Commits、日本語。**件名1行**に留める |
| PR | **Draft で作る** |
| マージ | merge commit。squash しない（レビュー単位のコミットを残す） |

**背景・理由・トレードオフ・実測値は、コミットではなく PR 本文に書く。** 同じ説明を2箇所に置くと片方が腐る。読む場所は PR なので、そちらを正典にする。PR 本文には事実だけを書き、成果を誇張しない。

**PR を作ったら止まる。** 本人の明示的な承認なしにマージしない。Draft にするのはそのため。

完了と報告する前に、必ず次を通す。**警告0を維持する。**

```bash
nix develop --command just check 2>&1 | tail -20
```

マージ後は `git checkout main && git pull` し、ローカルブランチを消して `git remote prune origin` する。

**一人プロジェクトなので、他の開発者向けの雛形を置かない。** `.env.example` やボイラープレートを慣習で増やさない。設定項目の説明は正典1箇所にまとめる。

## デプロイ

https://times.ojoxux.com

本番は Cloudflare Workers（2026-10-09 に VM から切り替えた）。静的ファイルは Static Assets、DB は D1。

- デプロイは手元から `nix develop .#wasm --command just deploy-worker`
- secret は `SESSION_KEY`、`GITHUB_OAUTH_CLIENT_ID`、`GITHUB_OAUTH_CLIENT_SECRET`（`wrangler secret put`）
- 入り口は times.ojoxux.com のカスタムドメインだけ。workers.dev とプレビューの URL は止めてある
- スキーマを変えたら `migrations/` に SQL を足し、`wrangler d1 migrations apply DB --remote`
- バックアップは D1 の Time Travel（無料プランで 7 日、有料で 30 日）。旧 Post を含む切り替え前のデータは R2 の `archive/final-20261008.sqlite3.gz`
- main へのマージで立つ release の issue は Close as not planned で閉じる。今の main を VM にデプロイすると起動しない

### VM（切り戻し用、撤去予定）

`times` コンテナとバックアップの timer は止めてある。`cloudflared` は SSH のために動かしている。

```
ブラウザ ──HTTPS──> Cloudflare ──QUIC(outbound)──> cloudflared ──> times:3000
                                                  （Oracle Cloud 東京 / Always Free）
```

**インターネットから届くポートは1つも無い。** cloudflared が Cloudflare へ外向きに接続し、その経路でリクエストが返る。SSH も同じトンネルを通し、22 番は OCI の Security List とホストの iptables の2層で塞いである。

ホストは `VM.Standard.E2.1.Micro`（**x86_64**, 1 GB）。ARM Mac から作るので **`--platform linux/amd64` が必須**。エミュレーションでビルドに約 21 分かかる。

イメージはレジストリを経由せず、手元でビルドして SSH で送り込む。

```bash
docker build --platform linux/amd64 -t times-ojoxux:amd64 .

docker save times-ojoxux:amd64 | gzip -1 | ssh times 'gunzip | sudo docker load'

ssh times '
  sudo docker tag times-ojoxux:amd64 ghcr.io/ojoxux/times_ojoxux:latest
  cd /srv/times && sudo docker compose up -d
'
```

**上記は緊急時の手動デプロイ手順。通常は自動化されている。**

main にマージされると `release.yml` が `build-test.yml` の成功を確認してから
GHCR にイメージを push し、`release` ラベル付きの issue を立てる。
その issue を **Close as completed** で閉じると `deploy.yml` が起動し、
`cloudflared access ssh`（Cloudflare Access のサービストークン認証）で
VM に入って該当タグを `docker compose pull && up -d` する。
**Close as not planned** で閉じた場合はそのリリースを見送る（何もしない）。

デプロイに使う SSH 鍵と Access サービストークンは、個人ログイン用の
Access ポリシーとは別のポリシーとして追加してある（GitHub Secrets:
`DEPLOY_SSH_PRIVATE_KEY`, `DEPLOY_SSH_HOST`, `DEPLOY_SSH_USER`,
`CF_ACCESS_CLIENT_ID`, `CF_ACCESS_CLIENT_SECRET`）。

`Dockerfile` は `cabal.project` を `packages: .` で上書きするので、`dev` フラグが外れて**常に本番ビルド**（`-O2` + テンプレート埋め込み）になる。

`ssh times` は `~/.ssh/config` の定義で、`ProxyCommand cloudflared access ssh --hostname ssh.ojoxux.com` を通る。

**トンネルの手前に Cloudflare Access を掛けてある。** GitHub でログインし、かつ GitHub が返すメールアドレスがポリシーに一致する場合だけ sshd に到達できる。ホストの 22 番は cloudflared コンテナからしか入れないので、Access を通らない相手は sshd に触れることすらできない。

トークンが切れると `ssh times` が `failed to find Access application` で失敗する。次で入り直す。有効期間は1か月。

```bash
cloudflared access login https://ssh.ojoxux.com
```

**照合されるのは GitHub の primary email。** コミットに使っているアドレスとは別のことがある。ポリシーに入れる値を間違えると `That account does not have access.` で弾かれるので、`Insights & Logs → Access` の認証ログで実際に渡された値を確認する。

ポリシーは3層で成り立っている。**どれか1つでも欠けると穴が開く。**

| 層 | 場所 | 役割 |
|---|---|---|
| Include: Emails | ポリシー | 誰が入れるか。ここを `Everyone` にすると GitHub アカウントを持つ全員が通る |
| 利用する IdP を github のみに限定 | アプリの Authentication → Identity | どの手段で証明するか。`Accept all available identity providers` が ON だと One-time PIN でも入れる |
| Require: Login Methods = github | ポリシー | 上の設定を将来変えたときの歯止め |

Zero Trust ダッシュボードでの場所（2026 年 8 月時点、構成は変わる）。

- IdP の登録 — `Integrations → Identity providers`
- アプリとポリシー — `Access controls → Applications`
- 認証ログ — `Insights & Logs → Access`

**切り戻しはダッシュボードから Access アプリケーションを削除するだけ。** ホスト側は何も変えていないので、削除すれば認証なしの状態に戻る。ブラウザだけで完結し、SSH は要らない。

> **シリアルコンソールは現状、逃げ道として機能しない。** `ubuntu` と `root` のパスワードがいずれもロック（`passwd -S` が `L`）で、コンソールに繋いでもログインプロンプトを通れない。Ubuntu のクラウドイメージは鍵認証前提でパスワードを設定しないため、この状態が既定。ホスト自体が壊れた場合の逃げ道が無いということなので、いずれ手当てする。

DB は毎日 09:00 JST に systemd timer が R2 へ退避する。毎回 **R2 から取り戻して `integrity_check` と log_entry 件数の一致まで確認**し、通った場合のみ古い世代を消す。成否は GitHub Actions のデッドマンズスイッチ（`.github/workflows/backup-heartbeat.yml`）が監視する。

**このファイルに秘密情報を書かない。** トークン・鍵・オリジン IP はサーバー上の `/srv/times/.env` と `/etc/times-backup.env`（いずれも 600）にだけ置く。

### Workers への切り替え（2026-10-09 実施）

`wrangler` は `nix develop .#wasm` の中で動かす。VM は切り戻し用に残し、落ち着いてから撤去する。

1. D1 を作り、表を作る。秘密を入れる
   ```bash
   wrangler d1 create times-ojoxux        # 出た ID を wrangler.toml の database_id に入れてコミット
   wrangler d1 migrations apply DB --remote
   wrangler secret put SESSION_KEY        # 32 バイト以上。openssl rand -base64 48 などで新しく作る
   wrangler secret put GITHUB_OAUTH_CLIENT_ID
   wrangler secret put GITHUB_OAUTH_CLIENT_SECRET
   just deploy-worker
   ```
2. VM への書き込みを止め、監視も止める。`cloudflared` は SSH も通しているので止めない
   ```bash
   ssh times 'cd /srv/times && sudo docker compose stop times && sudo systemctl disable --now times-backup.timer'
   gh workflow disable backup-heartbeat.yml
   ```
3. 最後の SQLite を取り、D1 へ流し込む。この SQLite が旧 Post を含む元データのアーカイブになるので、R2 にも置く。日次バックアップの `times/` の下に置くと古い世代として消されるので、`archive/` に置く
   ```bash
   ssh times 'sudo sqlite3 /srv/times/data/times-ojoxux.sqlite3 ".backup /tmp/final.sqlite3"'
   ssh times 'sudo bash -c "set -a; . /etc/times-backup.env; gzip -c /tmp/final.sqlite3 > /tmp/final.sqlite3.gz \
     && rclone copyto /tmp/final.sqlite3.gz r2:\$R2_BUCKET/archive/final-$(date -u +%Y%m%d).sqlite3.gz"'
   ssh times 'sudo cat /tmp/final.sqlite3' > final.sqlite3
   deploy/export-for-d1.sh final.sqlite3 > export.sql
   wrangler d1 execute DB --remote --file export.sql
   ```
   `user` / `allowed_user` / `log_entry` の件数と最大 ID を、SQLite と D1 で照合する。
4. ダッシュボードで、トンネルの公開ホスト名 times.ojoxux.com を消し、Worker のカスタムドメインに times.ojoxux.com を足す。OAuth の callback URL は同じドメインなので変えない
5. ログイン、投稿、削除を確かめる

切り戻しは、カスタムドメインを外してトンネルの公開ホスト名を戻し、`docker compose start times`。手順 2 で止めたものも `sudo systemctl enable --now times-backup.timer` と `gh workflow enable backup-heartbeat.yml` で戻す。切り替え後に Workers で書いたログは VM に戻らない。

切り替え後は、main へのマージで立つ release の issue を Close as not planned で閉じる（VM のデプロイと release の流れは撤去するまで残る）。D1 のバックアップは Time Travel に任せる（無料プランで 7 日、有料で 30 日）。

## ドキュメント

設計文書と運用手順は `docs/` にあるが、**機密扱いで `.gitignore` 済み**。git にコミットしない。**この Mac にしか無い**ので、失われても困らないよう要点はこのファイル側に書く。

- `docs/superpowers/specs/2026-08-11-times-design.md` — 設計判断とその理由
- `docs/superpowers/plans/2026-08-11-times-implementation.md` — 実装計画
- `docs/deploy.md` — デプロイの詳細な runbook（サーバー上の配置、環境変数の作り方、復元手順）
