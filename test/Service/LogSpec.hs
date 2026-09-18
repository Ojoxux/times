{-# LANGUAGE OverloadedStrings #-}

module Service.LogSpec (spec) where

import Data.Maybe (isNothing)
import Data.Time (UTCTime (..), fromGregorian)
import Database.Persist.Sql
import Model.Log
import Model.Schema
import qualified Service.Log as Log
import qualified Service.LogMigration as LogMigration
import ServiceTestSupport
import Test.Hspec

spec :: Spec
spec = describe "Service.Log" $ do
    let jstNoon year month day = UTCTime (fromGregorian year month day) (3 * 3600)
        flat = concatMap ldItems . lpDays

    describe "create" $ do
        it "LogEntry だけを作る" $ withTestPool $ \pool -> do
            entryId <- Log.create pool "hello"

            stored <- runSqlPool (get entryId) pool
            postCount <- runSqlPool (count ([] :: [Filter Post])) pool
            (logEntryBody <$> stored) `shouldBe` Just (Just "hello")
            (logEntryReferenceId =<< stored) `shouldSatisfy` isNothing
            (logEntryDeleted <$> stored) `shouldBe` Just False
            (logEntryLegacyPostId =<< stored) `shouldSatisfy` isNothing
            postCount `shouldBe` 0

        it "空のDBでは最初の番号が1になる" $ withTestPool $ \pool -> do
            entryId <- Log.create pool "first"
            entryId `shouldBe` toSqlKey 1

        it "旧Postの移行後は続きの番号を採番する" $ withTestPool $ \pool -> do
            userId <- seedUser pool 1 "me"
            _ <- seedPostAt pool userId "legacy" (jstNoon 2026 9 18)
            _ <- LogMigration.migratePostsToLogEntries pool

            entryId <- Log.create pool "new"

            entryId `shouldBe` toSqlKey 2
            postCount <- runSqlPool (count ([] :: [Filter Post])) pool
            postCount `shouldBe` 1

    describe "timeline" $ do
        it "LogEntry を新しい順に返す" $ withTestPool $ \pool -> do
            _ <- seedLogEntryAt pool (Just "first") Nothing (jstNoon 2026 9 17) False
            _ <- seedLogEntryAt pool (Just "second") Nothing (jstNoon 2026 9 18) False

            page <- Log.timeline pool Nothing 20
            map liBody (flat page) `shouldBe` [Just "second", Just "first"]

        it "参照付きログも独立した一件として返す" $ withTestPool $ \pool -> do
            target <- seedLogEntryAt pool (Just "target") Nothing (jstNoon 2026 9 17) False
            referenced <- seedLogEntryAt pool (Just "continued") (Just target) (jstNoon 2026 9 18) False

            page <- Log.timeline pool Nothing 20
            map liId (flat page) `shouldBe` [referenced, target]
            map liReferenceId (flat page) `shouldBe` [Just target, Nothing]

        it "削除済みログを本文なしで返す" $ withTestPool $ \pool -> do
            _ <- seedLogEntryAt pool Nothing Nothing (jstNoon 2026 9 18) True

            page <- Log.timeline pool Nothing 20
            map (\item -> (liBody item, liDeleted item)) (flat page)
                `shouldBe` [(Nothing, True)]

        it "最も古い日を件数の途中で切らない" $ withTestPool $ \pool -> do
            _ <- seedLogEntryAt pool (Just "one") Nothing (jstNoon 2026 9 18) False
            _ <- seedLogEntryAt pool (Just "two") Nothing (jstNoon 2026 9 18) False
            _ <- seedLogEntryAt pool (Just "three") Nothing (jstNoon 2026 9 18) False

            page <- Log.timeline pool Nothing 2
            length (flat page) `shouldBe` 3

    describe "today" $ do
        it "指定した日以降だけを返す" $ withTestPool $ \pool -> do
            _ <- seedLogEntryAt pool (Just "today") Nothing (jstNoon 2026 9 18) False
            _ <- seedLogEntryAt pool (Just "old") Nothing (jstNoon 2026 9 17) False

            page <- Log.today pool (fromGregorian 2026 9 18)
            map liBody (flat page) `shouldBe` [Just "today"]
            lpNextCursor page `shouldBe` Just (fromGregorian 2026 9 18)

    describe "onDay" $ do
        it "指定した日だけを返す" $ withTestPool $ \pool -> do
            _ <- seedLogEntryAt pool (Just "new") Nothing (jstNoon 2026 9 19) False
            _ <- seedLogEntryAt pool (Just "wanted") Nothing (jstNoon 2026 9 18) False
            _ <- seedLogEntryAt pool (Just "old") Nothing (jstNoon 2026 9 17) False

            page <- Log.onDay pool (fromGregorian 2026 9 18)
            map liBody (flat page) `shouldBe` [Just "wanted"]
