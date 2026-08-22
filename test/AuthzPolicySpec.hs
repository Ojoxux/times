{-# LANGUAGE OverloadedStrings #-}
module AuthzPolicySpec (spec) where

import Test.Hspec
import Database.Persist.Sql (toSqlKey)
import Foundation

-- 認可の対応表そのものを検証する。
-- isAuthorized の中に判定を直書きすると、この検証ができない。
spec :: Spec
spec = describe "認可ポリシーの対応表" $ do

    let somePost = toSqlKey 1

    describe "投稿系は Author のみ" $ do
        it "POST / は Author" $
            policyFor HomeR True `shouldBe` Author
        it "返信は Author" $
            policyFor (ReplyR somePost) True `shouldBe` Author
        it "削除は Author" $
            policyFor (DeleteR somePost) True `shouldBe` Author
        it "プレビューは Author" $
            policyFor PreviewR True `shouldBe` Author
        it "編集は Author" $
            policyFor (EditR somePost) True `shouldBe` Author
        it "編集フォームの取得も Author" $
            policyFor (EditR somePost) False `shouldBe` Author
        it "管理画面は Author" $
            policyFor AdminUsersR False `shouldBe` Author

    describe "閲覧系は Viewer" $ do
        it "GET / は Viewer" $
            policyFor HomeR False `shouldBe` Viewer

        -- ページネーションの追記は before クエリ付きの GET / なので、
        -- ルートは HomeR のまま。断片用のルートを足すと、この判定が
        -- policyFor にもう1箇所増えて、片方だけ書き換えたときに穴が開く。
        it "追記の要求も GET / なので Viewer のまま" $
            policyFor HomeR False `shouldBe` Viewer
        it "スレッド表示は Viewer" $
            policyFor (PostR somePost) False `shouldBe` Viewer
        it "リアクションは Viewer（閲覧者も押せる）" $
            policyFor (ReactR somePost) True `shouldBe` Viewer
        -- 投稿1件を描くだけなので、タイムラインと同じ権限
        it "投稿アイテムの断片は Viewer" $
            policyFor (ItemR somePost) False `shouldBe` Viewer

    -- Open は認証の入口と静的ファイルだけ。
    -- ここに本文系のルートが混ざると全世界に公開される。
    describe "Open は認証の入口のみ" $ do
        it "GET / を Open にしていない" $
            policyFor HomeR False `shouldNotBe` Open
        it "スレッド表示を Open にしていない" $
            policyFor (PostR somePost) False `shouldNotBe` Open
        it "管理画面を Open にしていない" $
            policyFor AdminUsersR False `shouldNotBe` Open
        it "リアクションを Open にしていない" $
            policyFor (ReactR somePost) True `shouldNotBe` Open
        it "編集を Open にしていない" $
            policyFor (EditR somePost) True `shouldNotBe` Open
        it "投稿アイテムの断片を Open にしていない" $
            policyFor (ItemR somePost) False `shouldNotBe` Open

    describe "同一ルートで GET と POST の権限が分かれる" $
        it "HomeR は読みが Viewer、書きが Author" $ do
            policyFor HomeR False `shouldBe` Viewer
            policyFor HomeR True  `shouldBe` Author
