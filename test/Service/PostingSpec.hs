{-# LANGUAGE OverloadedStrings #-}
module Service.PostingSpec (spec) where

import Test.Hspec
import Data.Maybe (fromJust, isJust, isNothing)
import Database.Persist.Sql (runSqlPool, get, toSqlKey)
import Model.Schema
import ServiceTestSupport
import qualified Service.Posting as Posting

spec :: Spec
spec = describe "Service.Posting" $ do

    describe "create" $ do

        it "ルート投稿は parentId が Nothing" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "hello"
            stored <- runSqlPool (get pid) pool
            (postParentId =<< stored) `shouldSatisfy` isNothing

        it "本文を保存する" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "hello world"
            stored <- runSqlPool (get pid) pool
            (postBody <$> stored) `shouldBe` Just "hello world"

        it "作成直後は deletedAt が Nothing" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "hello"
            stored <- runSqlPool (get pid) pool
            (postDeletedAt =<< stored) `shouldSatisfy` isNothing

    -- スレッドは深さ1段固定（Slack と同じモデル）。
    -- 返信への返信は、親の parentId を引き継いで常にルートにぶら下げる。
    -- DB 制約ではなくここで担保するので、テストで固定する。
    describe "reply" $ do

        it "ルートへの返信は parentId にルートを持つ" $ withTestPool $ \pool -> do
            uid  <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            rid  <- fromJust <$> Posting.reply pool uid root "reply"

            stored <- runSqlPool (get rid) pool
            (postParentId =<< stored) `shouldBe` Just root

        it "返信への返信はルートにぶら下がる" $ withTestPool $ \pool -> do
            uid  <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            rid1 <- fromJust <$> Posting.reply pool uid root "reply 1"
            rid2 <- fromJust <$> Posting.reply pool uid rid1 "reply to reply"

            stored <- runSqlPool (get rid2) pool
            -- rid1 ではなく root にぶら下がる
            (postParentId =<< stored) `shouldBe` Just root

        it "3段目もルートにぶら下がる" $ withTestPool $ \pool -> do
            uid  <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            r1   <- fromJust <$> Posting.reply pool uid root "1"
            r2   <- fromJust <$> Posting.reply pool uid r1   "2"
            r3   <- fromJust <$> Posting.reply pool uid r2   "3"

            stored <- runSqlPool (get r3) pool
            (postParentId =<< stored) `shouldBe` Just root

        it "存在しない投稿への返信は Nothing" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            result <- Posting.reply pool uid (toSqlKey 9999) "orphan"
            result `shouldSatisfy` isNothing

    -- 返信がぶら下がった親を物理削除すると孤児レコードが生じる。
    -- deletedAt を立てて「削除された投稿です」と表示し、文脈を保つ。
    describe "softDelete" $ do

        it "deletedAt を立てる" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "bye"
            Posting.softDelete pool pid

            stored <- runSqlPool (get pid) pool
            (postDeletedAt =<< stored) `shouldSatisfy` isJust

        it "レコード自体は残る（返信の孤児化を防ぐ）" $ withTestPool $ \pool -> do
            uid  <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            _    <- Posting.reply pool uid root "reply"
            Posting.softDelete pool root

            stored <- runSqlPool (get root) pool
            stored `shouldSatisfy` isJust

        it "返信も残る" $ withTestPool $ \pool -> do
            uid  <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            rid  <- fromJust <$> Posting.reply pool uid root "reply"
            Posting.softDelete pool root

            stored <- runSqlPool (get rid) pool
            stored `shouldSatisfy` isJust

        it "本文は消さない" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "secret"
            Posting.softDelete pool pid

            stored <- runSqlPool (get pid) pool
            (postBody <$> stored) `shouldBe` Just "secret"

    describe "edit" $ do

        it "本文を書き換える" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "まちがい"

            r      <- Posting.edit pool uid pid "なおした"
            stored <- runSqlPool (get pid) pool
            r `shouldBe` Posting.Edited
            (postBody <$> stored) `shouldBe` Just "なおした"

        -- 未編集は createdAt と updatedAt が等しい。編集で updatedAt だけ進む
        it "updatedAt が createdAt より後になる" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "まちがい"

            _      <- Posting.edit pool uid pid "なおした"
            stored <- runSqlPool (get pid) pool
            let after = fromJust stored
            postUpdatedAt after `shouldSatisfy` (> postCreatedAt after)

        it "投稿時刻は変わらない" $ withTestPool $ \pool -> do
            uid    <- seedUser pool 1 "me"
            pid    <- Posting.create pool uid "まちがい"
            before <- runSqlPool (get pid) pool

            _     <- Posting.edit pool uid pid "なおした"
            after <- runSqlPool (get pid) pool
            (postCreatedAt <$> after) `shouldBe` (postCreatedAt <$> before)

        -- 投稿者は1人だが、その前提に依存しないよう所有者を確認する
        it "他人の投稿は編集できない" $ withTestPool $ \pool -> do
            mine   <- seedUser pool 1 "me"
            theirs <- seedUser pool 2 "other"
            pid    <- Posting.create pool theirs "ひとのもの"

            r      <- Posting.edit pool mine pid "書き換え"
            stored <- runSqlPool (get pid) pool
            r `shouldBe` Posting.NotOwner
            (postBody <$> stored) `shouldBe` Just "ひとのもの"

        -- 表示されないものを編集できると、消したはずの内容が復活したように見える
        it "削除済みは編集できない" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "きえた"
            Posting.softDelete pool pid

            r      <- Posting.edit pool uid pid "書き換え"
            stored <- runSqlPool (get pid) pool
            r `shouldBe` Posting.AlreadyDeleted
            (postBody <$> stored) `shouldBe` Just "きえた"

        it "存在しない投稿は NotFound" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            r   <- Posting.edit pool uid (toSqlKey 9999) "書き換え"
            r `shouldBe` Posting.NotFound

        it "返信も編集できる" $ withTestPool $ \pool -> do
            uid  <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            rid  <- fromJust <$> Posting.reply pool uid root "まちがい"

            r      <- Posting.edit pool uid rid "なおした"
            stored <- runSqlPool (get rid) pool
            r `shouldBe` Posting.Edited
            (postBody <$> stored) `shouldBe` Just "なおした"
