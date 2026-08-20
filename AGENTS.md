# times_ojoxux

自分の思ったことを呟くための、クローズドな times サイト。

- **投稿者は自分ひとり。** 閲覧者は招待した少人数
- 閲覧者は投稿できないが、リアクションは付けられる（読み専の人が唯一参加できるチャネル）
- 副次的な目的として **Yesod / Haskell による Web 開発の習得**を置いている。そのため「最短で動くもの」より「型安全な Web 開発の勘所」を優先する

## 環境

**ツールチェインは Nix flake の devShell が供給する。**

```bash
nix develop --command bash -c 'cabal build 2>&1' | tail -20
nix develop --command bash -c 'cabal test  2>&1' | tail -20
```

**`cabal` を直接叩かないこと。** devShell の外では別の GHC を拾う可能性がある。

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
- **`cabal.project` で `dev` フラグを既定にしている。** テンプレート（`.hamlet` / `.lucius`）は実行時に読み込まれるので、保存してブラウザをリロードすれば反映される。再ビルドは不要
- **本番ビルドでは `dev` を外す。** テンプレートがバイナリに埋め込まれる

> `dev` を外した状態でテンプレートを編集すると、`cabal build` が "Up to date" と判断して**変更がバイナリに入らない**。`widgetFileNoReload` が `addDependentFile` を登録しないため。実測で確認済み。

**`dev` はコマンドラインからは外せない。** `cabal.project` の `package times-ojoxux / flags: +dev` と衝突し、`--flags=-dev` も `--constraint='times-ojoxux -dev'` も依存解決に失敗する（Cabal-7107）。フラグ指定はプロジェクトファイル側でしか効かない。

本番と同じ構成でビルドを確認したいときは、`packages:` だけを書いた別のプロジェクトディレクトリを用意する。`cabal.project.freeze` を一緒に置かないと依存が固定されず、無関係な箇所（`yesod-static` など）でコンパイルエラーになる。

```bash
D=$(mktemp -d)
echo "packages: $PWD" > "$D/cabal.project"
cp cabal.project.freeze "$D/"
nix develop --command bash -c "cabal build --project-dir='$D' all"
```

デプロイ時に本番ビルドになるのは同じ理屈で、`Dockerfile` が `cabal.project` を `packages: .` で上書きして `flags: +dev` ごと捨てているため。

### ローカルで起動して見る

`SESSION_KEY` が無いと `envClientSessionBackend` が起動時に落ちる。

```bash
SESSION_KEY=$(openssl rand -base64 96 | tr -d '\n')
nix develop --command bash -c "SESSION_KEY='$SESSION_KEY' cabal run times-ojoxux"
```

- ポートは既定 3000（`config/settings.yml`）。 `http://localhost:3000`
- `GITHUB_OAUTH_CLIENT_ID` / `GITHUB_OAUTH_CLIENT_SECRET` を渡さないとログインできないが、ログイン画面自体（`/auth/login`）は見える
- `dev` フラグが既定で有効なので、テンプレートの変更はプロセスを再起動せずリロードだけで反映される。`.hs` を変更した場合は再起動が要る
- 起動しっぱなしのプロセスが残りやすい。`lsof -nP -iTCP:3000 -sTCP:LISTEN` で確認し、不要なら `kill`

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

## 崩してはいけない不変条件

- **`Emoji` 型のコンストラクタは非公開。** `parseEmoji` が唯一の生成手段。「`Emoji` の値が存在する時点で検証済み」を型で保証しているので、Service や Handler で再検証しない
- **同一性の根拠は GitHub の数値 ID (`githubId`)。** `login` は改名可能で、空いた旧 login を第三者が取得すると成りすませる
- **スレッドは深さ1段固定。** 返信への返信は親の `parentId` を引き継ぐ。`Service/Posting.hs` が `Post` を生成する唯一の入口
- **HTML を生成してよいのは `Support/Markdown.hs` のみ。** サニタイズは `sanitizeBalance`（`sanitize` だと閉じられていないタグが後続のページ構造を飲み込む）
- **認可は `Foundation.hs` の `policyFor` に一元化する。** 既定拒否のホワイトリストで、網羅パターンマッチによりルート追加時にコンパイラが漏れを検出する
- **設定は全て環境変数から読む。** セッション鍵をファイルに置かない（コンテナで再起動のたびに全員ログアウトする）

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
nix develop --command bash -c 'cabal build 2>&1' | tail -20
nix develop --command bash -c 'cabal test  2>&1' | tail -20
```

マージ後は `git checkout main && git pull` し、ローカルブランチを消して `git remote prune origin` する。

**一人プロジェクトなので、他の開発者向けの雛形を置かない。** `.env.example` やボイラープレートを慣習で増やさない。設定項目の説明は正典1箇所にまとめる。

## デプロイ

https://times.ojoxux.com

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
  sudo docker tag times-ojoxux:amd64 times-ojoxux:latest
  cd /srv/times && sudo docker compose up -d
'
```

`Dockerfile` は `cabal.project` を `packages: .` で上書きするので、`dev` フラグが外れて**常に本番ビルド**（`-O2` + テンプレート埋め込み）になる。

`ssh times` は `~/.ssh/config` の定義で、`ProxyCommand cloudflared access ssh --hostname ssh.ojoxux.com` を通る。締め出されたときの逃げ道は Oracle のシリアルコンソール。

DB は毎日 09:00 JST に systemd timer が R2 へ退避する。毎回 **R2 から取り戻して `integrity_check` と post 件数の一致まで確認**し、通った場合のみ古い世代を消す。成否は GitHub Actions のデッドマンズスイッチ（`.github/workflows/backup-heartbeat.yml`）が監視する。

**このファイルに秘密情報を書かない。** トークン・鍵・オリジン IP はサーバー上の `/srv/times/.env` と `/etc/times-backup.env`（いずれも 600）にだけ置く。

## ドキュメント

設計文書と運用手順は `docs/` にあるが、**機密扱いで `.gitignore` 済み**。git にコミットしない。**この Mac にしか無い**ので、失われても困らないよう要点はこのファイル側に書く。

- `docs/superpowers/specs/2026-08-11-times-design.md` — 設計判断とその理由
- `docs/superpowers/plans/2026-08-11-times-implementation.md` — 実装計画
- `docs/deploy.md` — デプロイの詳細な runbook（サーバー上の配置、環境変数の作り方、復元手順）
