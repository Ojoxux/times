{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE NoImplicitPrelude #-}

module Handler.LoginSpec (spec) where

import qualified Data.ByteString.Char8 as B8
import qualified Data.CaseInsensitive as CI
import qualified Data.Char as C
import Network.Wai.Test (SResponse (..))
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

        -- 以下は Foundation.hs の数行の設定で決まり、気づかず元に戻りやすい。
        it "セッション Cookie に Secure と SameSite が付く" $ do
            get (AuthR LoginR)
            cookie <- setCookieNamed "_SESSION"
            liftIO $ cookie `shouldSatisfy` hasAttribute "secure"
            liftIO $ cookie `shouldSatisfy` hasAttribute "samesite"

        it "CSRF トークンの Cookie に Secure と SameSite が付く" $ do
            get (AuthR LoginR)
            cookie <- setCookieNamed "XSRF-TOKEN"
            liftIO $ cookie `shouldSatisfy` hasAttribute "secure"
            liftIO $ cookie `shouldSatisfy` hasAttribute "samesite"

        it "Strict-Transport-Security が付く" $ do
            get (AuthR LoginR)
            headers <- responseHeaders
            liftIO $ lookup "Strict-Transport-Security" headers `shouldSatisfy` isJust

        it "X-Frame-Options で埋め込みを禁止する" $ do
            get (AuthR LoginR)
            headers <- responseHeaders
            liftIO $ lookup "X-Frame-Options" headers `shouldBe` Just "DENY"

        -- OAuth のコールバックはテストで再現できないので、同じ戻り先
        -- （ultDest）を使うログアウトで確かめる。ログイン成功時も
        -- setCredsRedirect が同じ redirectUltDest を呼ぶ。
        it "Referer の外部 URL を認証後の戻り先にしない" $ do
            request $ do
                setMethod "GET"
                setUrl (AuthR LoginR)
                addRequestHeader ("Referer", "https://evil.example/phish")
            request $ do
                setMethod "POST"
                setUrl (AuthR LogoutR)
                addTokenFromCookie
            headers <- responseHeaders
            liftIO
                $ lookup "Location" headers
                `shouldSatisfy` maybe True (not . ("https://evil.example" `B8.isPrefixOf`))

responseHeaders :: YesodExample App [(CI.CI ByteString, ByteString)]
responseHeaders = withResponse (pure . simpleHeaders)

-- | 名前の一致する Set-Cookie のうち、値が空でない（削除ではない）もの。
setCookieNamed :: ByteString -> YesodExample App ByteString
setCookieNamed name = do
    headers <- responseHeaders
    let prefix = name <> "="
    case [v | (k, v) <- headers, k == "Set-Cookie", prefix `B8.isPrefixOf` v, not ((prefix <> ";") `B8.isPrefixOf` v)] of
        (v : _) -> pure v
        [] -> liftIO (expectationFailure (B8.unpack name <> " の Set-Cookie が無い")) >> pure ""

-- | Set-Cookie の属性名を大文字小文字を無視して探す。
hasAttribute :: ByteString -> ByteString -> Bool
hasAttribute name cookie =
    name `elem` map (B8.map C.toLower . B8.takeWhile (/= '=') . B8.dropWhile (== ' ')) (B8.split ';' cookie)
