{-# LANGUAGE OverloadedStrings #-}

module Service.AuthzSpec (spec) where

import Database.Persist.Sql (deleteBy, runSqlPool)
import Model.Schema (Unique (UniqueAllowedLogin))
import qualified Service.Allowlist as Allowlist
import ServiceTestSupport
import Test.Hspec

spec :: Spec
spec = describe "UserId からの権限判定" $ do
    it "isAuthor が True かつ githubId が一致すれば所有者" $ withTestPool $ \pool -> do
        _ <- seedAllowed pool "me" (Just 1001) True
        uid <- seedUser pool 1001 "me"

        Allowlist.isOwner pool uid `shouldReturn` True

    it "isAuthor が False なら所有者ではない" $ withTestPool $ \pool -> do
        _ <- seedAllowed pool "reader" (Just 1001) False
        uid <- seedUser pool 1001 "reader"

        Allowlist.isOwner pool uid `shouldReturn` False

    it "許可リストに行がなければ所有者ではない" $ withTestPool $ \pool -> do
        uid <- seedUser pool 1001 "stranger"

        Allowlist.isOwner pool uid `shouldReturn` False

    it "login が一致しても githubId が未確定なら所有者ではない" $ withTestPool $ \pool -> do
        _ <- seedAllowed pool "me" Nothing True
        uid <- seedUser pool 1001 "me"

        Allowlist.isOwner pool uid `shouldReturn` False

    -- セッションは暗号化 Cookie で自己完結しているので、
    -- 毎リクエストで DB を引かないと所有者行の削除が期限切れまで効かない。
    it "所有者行を削除すると既存の UserId も拒否する" $ withTestPool $ \pool -> do
        _ <- seedAllowed pool "me" (Just 1001) True
        uid <- seedUser pool 1001 "me"
        Allowlist.isOwner pool uid `shouldReturn` True

        runSqlPool (deleteBy (UniqueAllowedLogin "me")) pool

        Allowlist.isOwner pool uid `shouldReturn` False
