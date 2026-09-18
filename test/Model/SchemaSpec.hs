{-# LANGUAGE OverloadedStrings #-}

module Model.SchemaSpec (spec) where

import Data.Time (UTCTime)
import Database.Persist.Sql (get, insert, insert_, runSqlPool, toSqlKey)
import Model.Schema
import ServiceTestSupport (seedPostAt, seedUser, withTestPool)
import Test.Hspec

spec :: Spec
spec = describe "Model.Schema LogEntry" $ do
    it "最初の ID は 1" $ withTestPool $ \pool -> do
        entryId <- runSqlPool (insert $ LogEntry (Just "first") Nothing at False Nothing) pool
        entryId `shouldBe` toSqlKey 1

    it "body = Nothing の削除行を保存できる" $ withTestPool $ \pool -> do
        entryId <- runSqlPool (insert $ LogEntry Nothing Nothing at True Nothing) pool
        stored <- runSqlPool (get entryId) pool
        (logEntryBody =<< stored) `shouldBe` Nothing
        (logEntryDeleted <$> stored) `shouldBe` Just True

    it "同じテーブルの行を referenceId で参照できる" $ withTestPool $ \pool -> do
        root <- runSqlPool (insert $ LogEntry (Just "root") Nothing at False Nothing) pool
        reply <- runSqlPool (insert $ LogEntry (Just "reply") (Just root) at False Nothing) pool
        stored <- runSqlPool (get reply) pool
        (logEntryReferenceId =<< stored) `shouldBe` Just root

    it "legacyPostId = Nothing の行を複数保存できる" $ withTestPool $ \pool ->
        runSqlPool
            ( do
                insert_ $ LogEntry (Just "one") Nothing at False Nothing
                insert_ $ LogEntry (Just "two") Nothing at False Nothing
            )
            pool

    it "同じ legacyPostId を 2 回保存できない" $ withTestPool $ \pool -> do
        userId <- seedUser pool 1 "me"
        postId <- seedPostAt pool userId "legacy" at
        let entry = LogEntry (Just "legacy") Nothing at False (Just postId)
        runSqlPool (insert_ entry) pool
        runSqlPool (insert_ entry) pool `shouldThrow` anyException

at :: UTCTime
at = read "2026-09-18 00:00:00 UTC"
