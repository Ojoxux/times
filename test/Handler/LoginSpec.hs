module Handler.LoginSpec (spec) where

import TestImport

{- | ログイン画面の文言。

  yesod-auth / yesod-auth-oauth2 は既定で英語（"Login via github"）を出す。
  これはライブラリ側の whamlet リテラルで、AuthMessage を通らないため
  renderAuthMessage では変えられない。oauth2GitHubWidget に自前の widget を
  渡すことで文言を差し替えている。

  ボタンの文言は英語のままにしているが、ライブラリの既定文言とは違う
  自前のものなので、「素直に書くと既定に戻る」ことに気づけるよう検証する。
  見た目そのものは対象にしない。タイトルは renderAuthMessage 経由で
  日本語にしている。
-}
spec :: Spec
spec = withApp $ do
    describe "GET /auth/login" $ do
        it "gives a 200" $ do
            get (AuthR LoginR)
            statusIs 200

        it "ログインボタンの文言が自前のものになる" $ do
            get (AuthR LoginR)
            bodyContains "Sign in with GitHub"

        it "タイトルが日本語になる" $ do
            get (AuthR LoginR)
            bodyContains "<title>ログイン</title>"
