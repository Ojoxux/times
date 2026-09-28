{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE NoImplicitPrelude #-}

{- | セッション Cookie と応答ヘッダの安全性。

  どれも Foundation.hs の数行の設定で決まり、scaffold との差分整理や
  yesod の更新で気づかず元に戻りやすい。未ログインで確かめられる
  ログイン画面とログアウトで検証する。
-}
module Handler.SecurityHeadersSpec (spec) where

import qualified Data.ByteString.Char8 as B8
import qualified Data.CaseInsensitive as CI
import qualified Data.Char as C
import Network.Wai.Test (SResponse (..))
import TestImport

spec :: Spec
spec = withApp $ do
    describe "セッション Cookie" $ do
        it "Secure が付く" $ do
            get (AuthR LoginR)
            cookie <- sessionSetCookie
            liftIO $ cookie `shouldSatisfy` hasAttribute "secure"

        it "SameSite が付く" $ do
            get (AuthR LoginR)
            cookie <- sessionSetCookie
            liftIO $ cookie `shouldSatisfy` hasAttribute "samesite"

    describe "応答ヘッダ" $ do
        it "Strict-Transport-Security が付く" $ do
            get (AuthR LoginR)
            headers <- responseHeaders
            liftIO $ lookup "Strict-Transport-Security" headers `shouldSatisfy` isJust

        it "X-Frame-Options で埋め込みを禁止する" $ do
            get (AuthR LoginR)
            headers <- responseHeaders
            liftIO $ lookup "X-Frame-Options" headers `shouldBe` Just "DENY"

    describe "認証後の戻り先" $ do
        -- OAuth のコールバックはテストで再現できないので、同じ戻り先
        -- （ultDest）を使うログアウトで確かめる。ログイン成功時も
        -- setCredsRedirect が同じ redirectUltDest を呼ぶ。
        it "Referer の外部 URL へリダイレクトしない" $ do
            request $ do
                setMethod "GET"
                setUrl (AuthR LoginR)
                addRequestHeader ("Referer", "https://evil.example/phish")
            request $ do
                setMethod "POST"
                setUrl (AuthR LogoutR)
                addTokenFromCookie
            headers <- responseHeaders
            liftIO $ lookup "Location" headers `shouldSatisfy` \case
                Just loc -> not ("https://evil.example" `B8.isPrefixOf` loc)
                Nothing -> True

responseHeaders :: YesodExample App [(CI.CI ByteString, ByteString)]
responseHeaders = withResponse (pure . simpleHeaders)

sessionSetCookie :: YesodExample App ByteString
sessionSetCookie = do
    headers <- responseHeaders
    case [v | (k, v) <- headers, k == "Set-Cookie", "_SESSION=" `B8.isPrefixOf` v] of
        (v : _) -> pure v
        [] -> liftIO (expectationFailure "_SESSION の Set-Cookie が無い") >> pure ""

-- | Set-Cookie の属性名を大文字小文字を無視して探す。
hasAttribute :: ByteString -> ByteString -> Bool
hasAttribute name cookie =
    name `elem` map (B8.map C.toLower . B8.takeWhile (/= '=') . B8.dropWhile (== ' ')) (B8.split ';' cookie)
