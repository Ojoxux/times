{-# LANGUAGE OverloadedStrings #-}

module Service.AllowlistSpec (spec) where

import Data.Maybe (isJust)
import Database.Persist.Sql (entityVal, get, getBy, runSqlPool)
import Model.Schema
import qualified Service.Allowlist as Allowlist
import ServiceTestSupport
import Test.Hspec

spec :: Spec
spec = describe "Service.Allowlist" $ do
    describe "authorizeOwner" $ do
        it "未登録の login を拒否する" $ withTestPool $ \pool -> do
            accepted <- Allowlist.authorizeOwner pool 1001 "stranger"
            accepted `shouldBe` False

        it "isAuthor が False の行を拒否する" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "reader" Nothing False

            accepted <- Allowlist.authorizeOwner pool 1001 "reader"

            accepted `shouldBe` False

        it "所有者ではない行へ未確定 githubId を焼き付けない" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "reader" Nothing False

            _ <- Allowlist.authorizeOwner pool 1001 "reader"
            stored <- runSqlPool (getBy (UniqueAllowedLogin "reader")) pool

            (allowedUserGithubId . entityVal <$> stored) `shouldBe` Just Nothing

        it "isAuthor が True の行を受理する" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "me" Nothing True

            accepted <- Allowlist.authorizeOwner pool 1001 "me"

            accepted `shouldBe` True

        it "所有者の初回ログインで githubId を焼き付ける" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "me" Nothing True

            _ <- Allowlist.authorizeOwner pool 1001 "me"
            stored <- runSqlPool (getBy (UniqueAllowedLogin "me")) pool

            (allowedUserGithubId . entityVal <$> stored) `shouldBe` Just (Just 1001)

        it "所有者が改名しても githubId が一致すれば受理する" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "me" (Just 1001) True

            accepted <- Allowlist.authorizeOwner pool 1001 "renamed"

            accepted `shouldBe` True

        it "所有者の改名後の login を保存する" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "me" (Just 1001) True

            _ <- Allowlist.authorizeOwner pool 1001 "renamed"
            stored <- runSqlPool (getBy (UniqueAllowedLogin "renamed")) pool

            stored `shouldSatisfy` isJust

        it "焼き付け済みの旧 login を別の githubId が使っても拒否する" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "me" (Just 1001) True

            accepted <- Allowlist.authorizeOwner pool 9999 "me"

            accepted `shouldBe` False

        it "所有者ではない行の githubId が一致したら login の照合へ進めない" $ withTestPool $ \pool -> do
            _ <- seedAllowed pool "reader" (Just 1001) False
            _ <- seedAllowed pool "me" Nothing True

            accepted <- Allowlist.authorizeOwner pool 1001 "me"
            owner <- runSqlPool (getBy (UniqueAllowedLogin "me")) pool

            accepted `shouldBe` False
            (allowedUserGithubId . entityVal <$> owner) `shouldBe` Just Nothing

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
            _ <- Allowlist.upsertUser pool 1001 "alice-renamed" Nothing Nothing

            stored <- runSqlPool (get uid) pool
            (userLogin <$> stored) `shouldBe` Just "alice-renamed"

        it "アバターを更新する" $ withTestPool $ \pool -> do
            uid <- Allowlist.upsertUser pool 1001 "alice" Nothing Nothing
            _ <- Allowlist.upsertUser pool 1001 "alice" Nothing (Just "https://x/a.png")

            stored <- runSqlPool (get uid) pool
            (userAvatarUrl =<< stored) `shouldBe` Just "https://x/a.png"
