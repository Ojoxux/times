{-# LANGUAGE OverloadedStrings #-}
module Service.PostingSpec (spec) where

import Test.Hspec
import Data.Maybe (fromJust, isNothing)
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
