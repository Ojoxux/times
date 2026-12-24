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

`dev` を外したネイティブのビルド（テンプレートを埋め込む）を確認したいときは `just prod-build` を使う。`packages:` だけを書いた別のプロジェクトディレクトリを `dist-newstyle/prod/` に作り、そちらでビルドする。`cabal.project.freeze` を一緒に置かないと依存が固定されず、無関係な箇所（`yesod-static` など）でコンパイルエラーになる。

```bash
nix develop --command just prod-build 2>&1 | tail -20
```

**作業ディレクトリは固定してある。** `mktemp -d` で毎回作り直すと `-O2` のビルド成果が残らず、毎回ゼロからコンパイルすることになる。`dist-newstyle/` は `.gitignore` 済みなので、そのままキャッシュとして置ける。

本番（Workers）は `cabal.project.wasm` でビルドする。こちらも `dev` フラグは付かない。本番と同じものを確かめるなら `nix develop .#wasm --command just build-worker`。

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

- ビルドは wasm 用の devShell（GHC 9.12）と `cabal.project.wasm` で行う。workers-hs はリリースのタグで取り込んでいる。タグは `cabal.project.wasm`（`import:`）、`package.json`（JS のランタイム）、`flake.nix`（wasm のツールチェーン）の 3 か所にあり、更新するときは揃えて変える
- 設定と秘密は `.dev.vars`（gitignore 済み）。`SESSION_KEY`、`GITHUB_OAUTH_CLIENT_ID`、`GITHUB_OAUTH_CLIENT_SECRET`、`YESOD_APPROOT=http://localhost:8787`
- `/ask` は Workers AI の binding（`env.AI`）で呼ぶ。ローカルでも Cloudflare 側で動くので `wrangler login` が要り、無料枠（1 日 10,000 Neurons）を使う。ネイティブ版では使えない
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
- **`LogEntryId` は表示番号と `/#log-N` の番号になる。** 新規行は `Service.Log` の `create` と `createAnswered` だけから作る
- **削除済み `LogEntry` に本文を残さない。** `body = Nothing`, `deleted = True` とする。`/ask` の質問を消したら、参照している AI の回答も消す
- **投稿を AI に渡すのは `/ask` を打ったときだけ。** 渡すのは直近の自分の投稿で、削除済みと AI の回答（`byAi`）は除く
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

- **本番の構成（Worker、D1、binding、secret、カスタムドメイン、Observability）は `alchemy.run.ts` を正典にする。** `wrangler.toml` は `just dev-worker` 用で、本番には効かない。binding を足すときは両方に書く（`app/worker.hs` は起動時に全ての binding を引くので、1 つ欠けると全リクエストが 500 になる）
- main で Build & Test が通ると `release` の issue が立つ（`release.yml`）。**Close as completed** で閉じるとデプロイ（`deploy.yml`。`alchemy deploy` が新しい `migrations/` の適用と Worker の更新をまとめて行う）、**Close as not planned** で見送る
- GitHub の Secrets は `CLOUDFLARE_API_TOKEN`、`CLOUDFLARE_ACCOUNT_ID`、`SESSION_KEY`、`OAUTH_CLIENT_ID`、`OAUTH_CLIENT_SECRET`（`GITHUB_` で始まる名前は GitHub が許さない）
- `CLOUDFLARE_API_TOKEN` の権限: Account = Workers Scripts: Edit、D1: Edit、KV Storage: Edit、Secrets Store: Read + Edit、Account Settings: Read、Zone `ojoxux.com` = DNS: Edit、Zone: Read。Secrets Store は CI で state の認証トークンを読むのに要る（Read だけでは足りない）
- Worker の secret は `SESSION_KEY`、`GITHUB_OAUTH_CLIENT_ID`、`GITHUB_OAUTH_CLIENT_SECRET`。**デプロイのたびに渡した値で上書きされる**ので、変えるときは GitHub の Secrets を変えてデプロイする
- 緊急時は手元から `nix develop .#wasm --command just deploy-worker`。`.env.prod`（gitignore 済み）を読むので、上の 3 つの secret の本番の値を全部書いておく。欠けた項目は環境変数で補われ、`.env` のローカル用の値が本番に入りうる
- 入り口は times.ojoxux.com のカスタムドメインだけ。workers.dev とプレビューの URL は止めてある
- スキーマを変えたら `migrations/` に SQL を足す。デプロイのときに適用される。適用履歴は Alchemy の `__alchemy_migrations` 表にあるので、**`wrangler d1 migrations apply DB --remote` は使わない**
- バックアップは D1 の Time Travel（無料プランで 7 日、有料で 30 日）。旧 Post を含む切り替え前のデータは R2 の `archive/final-20261008.sqlite3.gz`

**このファイルに秘密情報を書かない。** 秘密は Workers の secret、GitHub の Secrets、手元の `.env` / `.env.prod` / `.dev.vars`（gitignore 済み）にだけ置く。

以前は Oracle Cloud の VM 上の Docker で動かしていた（2026-10 にやめた）。

## ドキュメント

設計文書と運用手順は `docs/` にあるが、**機密扱いで `.gitignore` 済み**。git にコミットしない。**この Mac にしか無い**ので、失われても困らないよう要点はこのファイル側に書く。

- `docs/superpowers/specs/2026-08-11-times-design.md` — 設計判断とその理由
- `docs/superpowers/plans/2026-08-11-times-implementation.md` — 実装計画
- `docs/deploy.md` — VM で動かしていた頃の runbook（今は使わない）
- `docs/superpowers/specs/2026-10-05-workers-migration-design.md` — Workers への移行の設計判断
