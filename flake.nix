{
  description = "times-ojoxux — Yesod で作るクローズドな times サイト";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-utils.url = "github:numtide/flake-utils";
  };

  outputs = { self, nixpkgs, flake-utils }:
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

            echo "times-ojoxux dev shell"
            echo "  ghc      $(ghc --numeric-version)"
            echo "  cabal    $(cabal --numeric-version)"
            echo ""
            echo "  just         タスク一覧"
            echo "  just check   ビルドとテスト"
            echo "  just run     開発サーバー"
          '';
        };
      });
}
