{-# LANGUAGE OverloadedStrings #-}

module AuthzPolicySpec (spec) where

import Database.Persist.Sql (toSqlKey)
import Foundation
import Import.NoFoundation (Route (LoginR, StaticRoute))
import Model.Schema (PostId)
import Test.Hspec

-- 認可の対応表そのものを検証する。
-- isAuthorized の中に判定を直書きすると、この検証ができない。
spec :: Spec
spec = describe "認可ポリシーの対応表" $ do
    let somePost :: PostId
        somePost = toSqlKey 1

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
        it "スレッド表示は Owner" $
            policyFor (PostR somePost) False `shouldBe` Owner
        it "返信は Owner" $
            policyFor (ReplyR somePost) True `shouldBe` Owner
        it "削除は Owner" $
            policyFor (DeleteR somePost) True `shouldBe` Owner
        it "リアクションは Owner" $
            policyFor (ReactR somePost) True `shouldBe` Owner
        it "編集フォームは Owner" $
            policyFor (EditR somePost) False `shouldBe` Owner
        it "編集は Owner" $
            policyFor (EditR somePost) True `shouldBe` Owner
        it "投稿アイテムの断片は Owner" $
            policyFor (ItemR somePost) False `shouldBe` Owner
        it "プレビューは Owner" $
            policyFor PreviewR True `shouldBe` Owner
        it "管理画面は Owner" $
            policyFor AdminUsersR False `shouldBe` Owner
