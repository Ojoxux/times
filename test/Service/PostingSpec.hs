{-# LANGUAGE OverloadedStrings #-}
module Service.PostingSpec (spec) where

import Test.Hspec
import Data.Maybe (isNothing)
import Database.Persist.Sql (runSqlPool, get)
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
