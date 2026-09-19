{-# LANGUAGE OverloadedStrings #-}

{- | 表示テーマ（dark / light）。

  以前はヘッダーのボタンと localStorage で切り替えていたが、クライアント側の
  状態だとサーバーが描画時点のテーマを知らず、ちらつき防止のインライン
  スクリプトが要った。セッションに置けばサーバーが `data-theme` を
  確定させて描けるため、その手当てが不要になる。

  DB を知らないので永続化はしない。セッションへの読み書きは Handler が行う。
-}
module Support.Theme
    ( Theme (..)
    , defaultTheme
    , parseTheme
    , themeName
    , toggleTheme
    , themeSessionKey
    ) where

import Data.Text (Text)

data Theme = Dark | Light
    deriving (Eq, Show)

-- | 初期値はダーク。以前の localStorage 未設定時の既定と合わせる。
defaultTheme :: Theme
defaultTheme = Dark

-- | "dark" / "light" のみ受ける。それ以外は不正な入力として扱う。
parseTheme :: Text -> Maybe Theme
parseTheme "dark" = Just Dark
parseTheme "light" = Just Light
parseTheme _ = Nothing

themeName :: Theme -> Text
themeName Dark = "dark"
themeName Light = "light"

toggleTheme :: Theme -> Theme
toggleTheme Dark = Light
toggleTheme Light = Dark

-- | セッションに置くキー。
themeSessionKey :: Text
themeSessionKey = "theme"
