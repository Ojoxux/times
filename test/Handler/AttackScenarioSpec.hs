{-# LANGUAGE LambdaCase #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE NoImplicitPrelude #-}

{- | 外部の攻撃者から見た不正アクセスのシナリオ。

  各ケースは「攻撃が失敗すること」を期待値にしている。
  落ちたケースは、その攻撃が現在のコードで成立することを意味する。
-}
module Handler.AttackScenarioSpec (spec) where

import qualified Data.ByteString.Char8 as B8
import qualified Data.CaseInsensitive as CI
import qualified Data.Char as C
import Network.Wai.Test (SResponse (..))
import TestImport

spec :: Spec
spec = withApp $ do
    describe "http で送られたセッション Cookie を盗聴する" $ do
        it "セッション Cookie に Secure が付く" $ do
            get (AuthR LoginR)
            cookie <- sessionSetCookie
            liftIO $ cookie `shouldSatisfy` hasAttribute "secure"

        it "セッション Cookie に SameSite が付く" $ do
            get (AuthR LoginR)
            cookie <- sessionSetCookie
            liftIO $ cookie `shouldSatisfy` hasAttribute "samesite"

        it "HSTS でブラウザに http を使わせない" $ do
            get (AuthR LoginR)
            headers <- responseHeaders
            liftIO $ lookup "Strict-Transport-Security" headers `shouldSatisfy` isJust

    describe "ログイン画面の Referer を使って外部サイトへ戻させる" $ do
        -- OAuth のコールバックはテストで再現できないので、同じ戻り先
        -- （ultDest）を使うログアウトで確かめる。ログイン成功時も
        -- setCredsRedirect が同じ redirectUltDest を呼ぶ。
        it "攻撃者のページから来ても外部サイトへリダイレクトしない" $ do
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

    describe "iframe に埋め込んで削除ボタンを押させる" $ do
        it "他サイトからの埋め込みを禁止する" $ do
            get (AuthR LoginR)
            headers <- responseHeaders
            let xfo = lookup "X-Frame-Options" headers
                csp = lookup "Content-Security-Policy" headers
            liftIO $ (isJust xfo || maybe False ("frame-ancestors" `B8.isInfixOf`) csp) `shouldBe` True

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
