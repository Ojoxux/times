{
  description = "times-ojoxux — Yesod で作るクローズドな times サイト";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-utils.url = "github:numtide/flake-utils";
    # Workers 版のビルド用。wasm のツールチェーンは workers-hs のリリースが
    # 固定したものに従う。タグは cabal.project.wasm と package.json に揃える。
    workers-hs.url = "github:Ojoxux/workers-hs/v0.1.16";
    ghc-wasm-meta.follows = "workers-hs/ghc-wasm-meta";
  };

  outputs = { self, nixpkgs, flake-utils, ghc-wasm-meta, ... }:
    flake-utils.lib.eachDefaultSystem (system:
      let
        pkgs = nixpkgs.legacyPackages.${system};

        # GHC 9.10.3 = Stackage LTS 24.54 が使う GHC。
        # 手元の cabal.project.freeze と一致させるためここを固定する。
        ghcVersion = "ghc9103";
        hpkgs = pkgs.haskell.packages.${ghcVersion};
      in
      {
        devShells.default = pkgs.mkShell {
          name = "times-ojoxux";

          nativeBuildInputs = [
            pkgs.pkg-config
          ];

          buildInputs = [
            # ツールチェイン
            pkgs.haskell.compiler.${ghcVersion}
            pkgs.cabal-install
            hpkgs.haskell-language-server
            hpkgs.ghcid

            # Haskell のフォーマッタ・リンタ
            # apply-refact（hlint --refactor の自動適用用）はこの nixpkgs 時点で broken のため見送り
            hpkgs.fourmolu
            hpkgs.hlint

            # JS のフォーマッタ・リンタ（oxlint/oxfmt）を pnpm 経由で入れるため。
            # nixpkgs 経由だと Darwin 向けビルド済みバイナリの反映が遅れることがあり、
            # 実際に oxlint 1.77.0 は aarch64-darwin でビルド不能だった（nixpkgs#551003）。
            # oxc 本体の一次配布は npm なので、そちらに乗る
            pkgs.pnpm

            # タスクランナー（justfile）
            pkgs.just

            # scaffold 生成（yesod init）にのみ使う
            hpkgs.yesod-bin

            # Haskell パッケージが要求するシステムライブラリ
            pkgs.zlib

            # DB の中身を覗く用
            pkgs.sqlite
          ];

          shellHook = ''
            # GHC は LANG が未設定だと UTF-8 のソースを読めずに落ちる。
            # Hamlet テンプレートとコメントに日本語が入るので必須。
            export LANG=C.UTF-8
            export LC_ALL=C.UTF-8

            # cabal が入れるバイナリ（あれば）を拾う
            export PATH="$HOME/.cabal/bin:$PATH"

            # pnpm install が置く oxlint/oxfmt を拾う
            export PATH="$PWD/node_modules/.bin:$PATH"

            echo "times-ojoxux dev shell"
            echo "  ghc      $(ghc --numeric-version)"
            echo "  cabal    $(cabal --numeric-version)"
            echo ""
            echo "  just             タスク一覧"
            echo "  just check       ビルドとテスト"
            echo "  just fmt         フォーマットする"
            echo "  just fmt-check   フォーマットを確認する"
            echo "  just lint        リントを確認する"
            echo "  just run         開発サーバー"
          '';
        };

        # Workers 版のビルド用（GHC 9.12 の wasm 版）。
        devShells.wasm = pkgs.mkShell {
          name = "times-ojoxux-wasm";

          packages = [
            ghc-wasm-meta.packages.${system}.all_9_12
            pkgs.just
            pkgs.pnpm
          ];

          shellHook = ''
            export LANG=C.UTF-8
            export LC_ALL=C.UTF-8
            export PATH="$PWD/node_modules/.bin:$PATH"
          '';
        };
      });
}
