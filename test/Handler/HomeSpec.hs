{-# LANGUAGE OverloadedStrings #-}

module Handler.HomeSpec (spec) where

import TestImport

-- GitHub OAuth しか認証手段が無いため、ログイン済みの検証はここでは行えない。
-- ログの中身は Service.LogSpec が Web アプリを起動せずに検証する。
-- ここでは「認可が既定拒否のまま保たれているか」だけを見る。
spec :: Spec
spec = withApp $ do
    describe "GET /" $ do
        it "未ログインなら通さない" $ do
            get HomeR
            statusIs 303

        -- before クエリは廃止した。過去分は /log/:id/before が返す。
        it "before を付けても未ログインなら通さない" $ do
            get ((HomeR, [("before", "2026-08-17")]) :: (Route App, [(Text, Text)]))
            statusIs 303

    describe "GET /log/:id" $ do
        it "パーマリンクを公開しない" $ do
            get ("/log/1" :: Text)
            statusIs 404

    describe "削除の確認画面" $ do
        it "/log/:id/delete を公開しない" $ do
            get ("/log/1/delete" :: Text)
            statusIs 404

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
