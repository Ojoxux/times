{-# LANGUAGE OverloadedStrings #-}
module ServiceTestSupportSpec (spec) where

import Test.Hspec
import Database.Persist.Sql (runSqlPool, get)
import Data.Maybe (isJust)
import ServiceTestSupport

spec :: Spec
spec = describe "ServiceTestSupport" $ do

    it "マイグレーション済みのプールを返す" $ withTestPool $ \pool -> do
        uid <- seedUser pool 1 "alice"
        stored <- runSqlPool (get uid) pool
        stored `shouldSatisfy` isJust

    -- テスト間で DB が漏れると、実行順序によって落ちたり通ったりする
    -- 不安定なテストになる。分離を明示的に固定する。
    it "テストごとに DB が分離される" $ do
        withTestPool $ \pool -> do
            _ <- seedUser pool 1 "alice"
            pure ()
        withTestPool $ \pool -> do
            uid <- seedUser pool 1 "alice"   -- 同じ githubId で衝突しない
            stored <- runSqlPool (get uid) pool
            stored `shouldSatisfy` isJust
