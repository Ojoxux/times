{-# LANGUAGE OverloadedStrings #-}

module AuthzPolicySpec (spec) where

import Database.Persist.Sql (toSqlKey)
import Foundation
import Import.NoFoundation (Route (LoginR, StaticRoute))
import Test.Hspec

-- 認可の対応表そのものを検証する。
-- isAuthorized の中に判定を直書きすると、この検証ができない。
spec :: Spec
spec = describe "認可ポリシーの対応表" $ do
    describe "認証不要のルート" $ do
        it "静的ファイルは Open" $
            policyFor (StaticR (StaticRoute [] [])) False `shouldBe` Open
        it "認証ルートは Open" $
            policyFor (AuthR LoginR) False `shouldBe` Open
        it "favicon は Open" $
            policyFor FaviconR False `shouldBe` Open
        it "robots.txt は Open" $
            policyFor RobotsR False `shouldBe` Open

    describe "アプリケーションは所有者だけ" $ do
        it "GET / は Owner" $
            policyFor HomeR False `shouldBe` Owner
        it "POST / は Owner" $
            policyFor HomeR True `shouldBe` Owner
        it "GET /log/:id は Owner" $
            policyFor (LogR (toSqlKey 1)) False `shouldBe` Owner
        it "GET /log/:id/delete は Owner" $
            policyFor (DeleteR (toSqlKey 1)) False `shouldBe` Owner
        it "POST /log/:id/delete は Owner" $
            policyFor (DeleteR (toSqlKey 1)) True `shouldBe` Owner
        it "GET /log/:id/before は Owner" $
            policyFor (LogBeforeR (toSqlKey 1)) False `shouldBe` Owner

    describe "キャッシュポリシー" $ do
        it "Open は Cache-Control を追加しない" $
            cacheControlFor Open `shouldBe` Nothing
        it "Owner は保存を禁止する" $
            cacheControlFor Owner `shouldBe` Just "no-store"
