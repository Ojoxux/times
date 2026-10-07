{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE NoImplicitPrelude #-}

module Handler.HomeSpec (spec) where

import qualified Data.CaseInsensitive as CI
import Network.Wai.Test (SResponse (..))
import TestImport

-- GitHub OAuth しか認証手段が無いため、ログイン済みの検証はここでは行えない。
-- タイムラインの中身は Service.TimelineSpec が Web アプリを起動せずに検証する。
-- ここでは「認可が既定拒否のまま保たれているか」だけを見る。
spec :: Spec
spec = withApp $ do
    describe "GET /" $ do
        it "未ログインなら通さず、レスポンスを保存させない" $ do
            get HomeR
            statusIs 303
            headers <- responseHeaders
            liftIO $ lookup "Cache-Control" headers `shouldBe` Just "no-store"

        -- before は廃止した。過去へ移動する導線は /date に一本化する。
        it "before を付けても未ログインなら通さない" $ do
            get ((HomeR, [("before", "2026-08-17")]) :: (Route App, [(Text, Text)]))
            statusIs 303

        it "date を付けても未ログインなら通さない" $ do
            get ((HomeR, [("date", "2026-08-17")]) :: (Route App, [(Text, Text)]))
            statusIs 303

        -- 不正な日付は dayField が弾く。500 で落ちないこと。
        it "不正な date でも 500 にしない" $ do
            get ((HomeR, [("date", "not-a-date")]) :: (Route App, [(Text, Text)]))
            statusIs 303

    describe "GET /log/:id" $ do
        it "未ログインなら通さない" $ do
            get ("/log/1" :: Text)
            statusIs 303

    describe "GET /log/:id/delete" $ do
        it "未ログインなら通さない" $ do
            get ("/log/1/delete" :: Text)
            statusIs 303

        it "旧URLは公開しない" $ do
            get ("/delete/1" :: Text)
            statusIs 404

    describe "GET /log/:id/before" $ do
        it "未ログインなら通さない" $ do
            get ("/log/1/before" :: Text)
            statusIs 303

    describe "旧Post系ルート" $ do
        it "/post/:id を公開しない" $ do
            get ("/post/1" :: Text)
            statusIs 404

        it "/preview を公開しない" $ do
            post ("/preview" :: Text)
            statusIs 404

responseHeaders :: YesodExample App [(CI.CI ByteString, ByteString)]
responseHeaders = withResponse (pure . simpleHeaders)
