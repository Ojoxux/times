{-# LANGUAGE OverloadedStrings #-}

module Handler.HomeSpec (spec) where

import TestImport

-- GitHub OAuth しか認証手段が無いため、ログイン済みの検証はここでは行えない。
-- タイムラインの中身は Service.TimelineSpec が Web アプリを起動せずに検証する。
-- ここでは「認可が既定拒否のまま保たれているか」だけを見る。
spec :: Spec
spec = withApp $ do
    describe "GET /" $ do
        it "未ログインなら通さない" $ do
            get HomeR
            statusIs 303

        -- before はクエリ文字列なのでルートは HomeR のまま。
        -- 断片用のルートを足していたら、ここに同じ検証がもう1本要る。
        it "before を付けても未ログインなら通さない" $ do
            get ((HomeR, [("before", "2026-08-17")]) :: (Route App, [(Text, Text)]))
            statusIs 303

        -- 不正な日付は dayField が弾く。500 で落ちないこと。
        it "不正な before でも 500 にしない" $ do
            get ((HomeR, [("before", "not-a-date")]) :: (Route App, [(Text, Text)]))
            statusIs 303

        it "date を付けても未ログインなら通さない" $ do
            get ((HomeR, [("date", "2026-08-17")]) :: (Route App, [(Text, Text)]))
            statusIs 303

        -- 不正な日付は dayField が弾く。500 で落ちないこと。
        it "不正な date でも 500 にしない" $ do
            get ((HomeR, [("date", "not-a-date")]) :: (Route App, [(Text, Text)]))
            statusIs 303

    describe "GET /delete/:id" $ do
        it "未ログインなら通さない" $ do
            get ("/delete/1" :: Text)
            statusIs 303

    describe "旧Post系ルート" $ do
        it "/post/:id を公開しない" $ do
            get ("/post/1" :: Text)
            statusIs 404

        it "/preview を公開しない" $ do
            post ("/preview" :: Text)
            statusIs 404
