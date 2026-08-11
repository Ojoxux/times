{-# LANGUAGE OverloadedStrings #-}
module Service.AllowlistSpec (spec) where

import Test.Hspec
import Data.Maybe (isJust, isNothing)
import Database.Persist.Sql (runSqlPool, getBy, entityVal, get)
import Model.Schema
import ServiceTestSupport
import qualified Service.Allowlist as Allowlist

spec :: Spec
spec = describe "Service.Allowlist" $ do

    describe "authorize の基本" $ do

        it "未登録の login を拒否する" $ withTestPool $ \pool -> do
            result <- Allowlist.authorize pool 1001 "stranger"
            result `shouldSatisfy` isNothing

        it "登録済みの login を受理する" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "alice" Nothing False
            result <- Allowlist.authorize pool 1001 "alice"
            result `shouldSatisfy` isJust

        it "isAuthor を正しく返す" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "me"     Nothing True
            _ <- seedAllowed pool "reader" Nothing False

            author <- Allowlist.authorize pool 1 "me"
            reader <- Allowlist.authorize pool 2 "reader"

            (Allowlist.isAuthor <$> author) `shouldBe` Just True
            (Allowlist.isAuthor <$> reader) `shouldBe` Just False

    -- GitHub の login は改名可能。login を同一性の根拠にすると
    -- (1) 改名で本人が締め出される
    -- (2) 空いた旧 login を第三者が取得すると閲覧できてしまう
    -- そのため githubId を鍵にし、初回ログインで焼き付ける。
    describe "githubId の焼き付け" $ do

        it "初回ログインで githubId を焼き付ける" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "alice" Nothing False
            _ <- Allowlist.authorize pool 1001 "alice"

            stored <- runSqlPool (getBy (UniqueAllowedLogin "alice")) pool
            (allowedUserGithubId . entityVal <$> stored) `shouldBe` Just (Just 1001)

        it "改名後も githubId が一致すれば受理する" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "alice" Nothing False
            _ <- Allowlist.authorize pool 1001 "alice"          -- 焼き付け
            result <- Allowlist.authorize pool 1001 "alice-renamed"
            result `shouldSatisfy` isJust

        it "改名を検知して login を更新する" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "alice" Nothing False
            _ <- Allowlist.authorize pool 1001 "alice"
            _ <- Allowlist.authorize pool 1001 "alice-renamed"

            byNew <- runSqlPool (getBy (UniqueAllowedLogin "alice-renamed")) pool
            byNew `shouldSatisfy` isJust

        -- ★ 最重要: 成りすまし防止
        it "焼き付け済みの login を第三者が取得しても拒否する" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "alice" Nothing False
            _ <- Allowlist.authorize pool 1001 "alice"          -- 本人が焼き付け済み
            -- alice が改名し、別人 (githubId 9999) が "alice" を取得した
            result <- Allowlist.authorize pool 9999 "alice"
            result `shouldSatisfy` isNothing

        it "未焼き付けなら別の githubId でも受理する（初回ログイン）" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "bob" Nothing False
            result <- Allowlist.authorize pool 5555 "bob"
            result `shouldSatisfy` isJust

    describe "招待と剥奪" $ do

        it "grant で招待できる" $ withTestPool $ \pool -> do
            Allowlist.grant pool "carol" False (Just "同僚")
            result <- Allowlist.authorize pool 3001 "carol"
            result `shouldSatisfy` isJust

        -- 管理画面からは投稿者権限を付与できない設計。
        -- 投稿者は自分だけで、増やすなら DB を直接触る。
        it "grant した相手は投稿権限を持たない" $ withTestPool $ \pool -> do
            Allowlist.grant pool "carol" False Nothing
            result <- Allowlist.authorize pool 3001 "carol"
            (Allowlist.isAuthor <$> result) `shouldBe` Just False

        it "revoke 後は拒否する" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "alice" Nothing False
            _ <- Allowlist.authorize pool 1001 "alice"

            Allowlist.revoke pool "alice"

            result <- Allowlist.authorize pool 1001 "alice"
            result `shouldSatisfy` isNothing

        it "listAllowed で一覧を取れる" $ withTestPool $ \pool -> do
            Allowlist.grant pool "alice" False Nothing
            Allowlist.grant pool "bob"   False Nothing
            xs <- Allowlist.listAllowed pool
            length xs `shouldBe` 2

    -- ログイン時に User レコードを作る/更新する。
    -- login・name・avatar は GitHub 側で変わりうるので毎回上書きする。
    describe "upsertUser" $ do

        it "初回はユーザーを作る" $ withTestPool $ \pool -> do
            uid <- Allowlist.upsertUser pool 1001 "alice" (Just "Alice") Nothing
            stored <- runSqlPool (get uid) pool
            (userLogin <$> stored) `shouldBe` Just "alice"

        it "2回目は同じ UserId を返す" $ withTestPool $ \pool -> do
            uid1 <- Allowlist.upsertUser pool 1001 "alice" Nothing Nothing
            uid2 <- Allowlist.upsertUser pool 1001 "alice" Nothing Nothing
            uid1 `shouldBe` uid2

        it "改名を反映する" $ withTestPool $ \pool -> do
            uid <- Allowlist.upsertUser pool 1001 "alice" Nothing Nothing
            _   <- Allowlist.upsertUser pool 1001 "alice-renamed" Nothing Nothing

            stored <- runSqlPool (get uid) pool
            (userLogin <$> stored) `shouldBe` Just "alice-renamed"

        it "アバターを更新する" $ withTestPool $ \pool -> do
            uid <- Allowlist.upsertUser pool 1001 "alice" Nothing Nothing
            _   <- Allowlist.upsertUser pool 1001 "alice" Nothing (Just "https://x/a.png")

            stored <- runSqlPool (get uid) pool
            (userAvatarUrl =<< stored) `shouldBe` Just "https://x/a.png"
