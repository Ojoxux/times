module Handler.LoginSpec (spec) where

import TestImport

-- | ログイン画面の文言。
--
--   yesod-auth / yesod-auth-oauth2 は既定で英語を出す。しかも
--   "Login via github" はライブラリ側の whamlet リテラルで、
--   AuthMessage を通らないため renderAuthMessage では変えられない。
--   oauth2GitHubWidget に自前の widget を渡すことで日本語にしている。
--
--   どちらも「素直に書くと英語に戻る」ので、戻ったことに気づけるよう
--   検証する。見た目そのものは対象にしない。
spec :: Spec
spec = withApp $ do
    describe "GET /auth/login" $ do
        it "gives a 200" $ do
            get (AuthR LoginR)
            statusIs 200

        it "ログインボタンが日本語で出る" $ do
            get (AuthR LoginR)
            bodyContains "GitHub でログイン"

        it "タイトルが日本語になる" $ do
            get (AuthR LoginR)
            bodyContains "<title>ログイン</title>"
