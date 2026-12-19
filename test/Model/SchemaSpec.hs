{-# LANGUAGE OverloadedStrings #-}

module Model.SchemaSpec (spec) where

import Data.Time (UTCTime)
import Database.Persist.Sql (get, insert, runSqlPool, toSqlKey)
import Model.Schema
import ServiceTestSupport (withTestPool)
import Test.Hspec

spec :: Spec
spec = describe "Model.Schema LogEntry" $ do
    it "最初の ID は 1" $ withTestPool $ \pool -> do
        entryId <- runSqlPool (insert $ LogEntry (Just "first") Nothing at False False) pool
        entryId `shouldBe` toSqlKey 1

    it "body = Nothing の削除行を保存できる" $ withTestPool $ \pool -> do
        entryId <- runSqlPool (insert $ LogEntry Nothing Nothing at True False) pool
        stored <- runSqlPool (get entryId) pool
        (logEntryBody =<< stored) `shouldBe` Nothing
        (logEntryDeleted <$> stored) `shouldBe` Just True

    it "同じテーブルの行を referenceId で参照できる" $ withTestPool $ \pool -> do
        root <- runSqlPool (insert $ LogEntry (Just "root") Nothing at False False) pool
        reply <- runSqlPool (insert $ LogEntry (Just "reply") (Just root) at False False) pool
        stored <- runSqlPool (get reply) pool
        (logEntryReferenceId =<< stored) `shouldBe` Just root

at :: UTCTime
at = read "2026-09-18 00:00:00 UTC"
