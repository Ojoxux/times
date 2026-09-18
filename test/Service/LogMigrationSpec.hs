{-# LANGUAGE OverloadedStrings #-}

module Service.LogMigrationSpec (spec) where

import Control.Exception (try)
import Data.Maybe (fromJust)
import Data.Text (Text)
import Data.Time (NominalDiffTime, UTCTime, addUTCTime)
import Database.Persist.Sql
import Model.Schema
import Service.LogMigration
import ServiceTestSupport
import Test.Hspec

spec :: Spec
spec = describe "Service.LogMigration" $ do
    describe "本文と削除状態" $ do
        it "Post が 0 件なら空の report を返す" $ withTestPool $ \pool -> do
            report <- migratePostsToLogEntries pool
            report
                `shouldBe` LogMigrationReport 0 0 0 0 0 Nothing Nothing

        it "createdAt 順、同時刻では PostId 順に ID を割り当てる" $ withTestPool $ \pool -> do
            userId <- seedUser pool 1 "me"
            later <- seedPost pool userId Nothing "later" (at 10) Nothing
            firstAtSameTime <- seedPost pool userId Nothing "first" (at 0) Nothing
            secondAtSameTime <- seedPost pool userId Nothing "second" (at 0) Nothing

            report <- migratePostsToLogEntries pool

            entryIdFor pool firstAtSameTime `shouldReturn` toSqlKey 1
            entryIdFor pool secondAtSameTime `shouldReturn` toSqlKey 2
            entryIdFor pool later `shouldReturn` toSqlKey 3
            firstEntryId report `shouldBe` Just (toSqlKey 1)
            lastEntryId report `shouldBe` Just (toSqlKey 3)

        it "Markdown をプレーンテキストへ変換し、createdAt を保つ" $ withTestPool $ \pool -> do
            userId <- seedUser pool 1 "me"
            postId <- seedPost pool userId Nothing "# **hello**" (at 3) Nothing
            _ <- migratePostsToLogEntries pool

            entry <- entryFor pool postId
            logEntryBody entry `shouldBe` Just "hello"
            logEntryCreatedAt entry `shouldBe` at 3
            logEntryDeleted entry `shouldBe` False

        it "削除済み投稿では本文を保存しない" $ withTestPool $ \pool -> do
            userId <- seedUser pool 1 "me"
            _ <- seedPost pool userId Nothing "secret" (at 0) (Just $ at 1)
            report <- migratePostsToLogEntries pool
            entries <- runSqlPool (selectList [] []) pool

            map (logEntryBody . entityVal) entries `shouldBe` [Nothing]
            map (logEntryDeleted . entityVal) entries `shouldBe` [True]
            deletedEntryCount report `shouldBe` 1

        it "再実行しても件数と ID が変わらない" $ withTestPool $ \pool -> do
            userId <- seedUser pool 1 "me"
            postId <- seedPost pool userId Nothing "body" (at 0) Nothing
            first <- migratePostsToLogEntries pool
            firstId <- entryIdFor pool postId
            second <- migratePostsToLogEntries pool
            secondId <- entryIdFor pool postId

            firstId `shouldBe` secondId
            insertedEntryCount first `shouldBe` 1
            insertedEntryCount second `shouldBe` 0
            legacyEntryCount second `shouldBe` 1

        it "再実行時に編集内容を同じ ID へ同期する" $ withTestPool $ \pool -> do
            userId <- seedUser pool 1 "me"
            postId <- seedPost pool userId Nothing "before" (at 0) Nothing
            _ <- migratePostsToLogEntries pool
            originalId <- entryIdFor pool postId
            runSqlPool (update postId [PostBody =. "**after**"]) pool

            _ <- migratePostsToLogEntries pool
            entryIdFor pool postId `shouldReturn` originalId
            logEntryBody <$> entryFor pool postId `shouldReturn` Just "after"

        it "再実行時に論理削除を同じ ID へ同期する" $ withTestPool $ \pool -> do
            userId <- seedUser pool 1 "me"
            postId <- seedPost pool userId Nothing "secret" (at 0) Nothing
            _ <- migratePostsToLogEntries pool
            originalId <- entryIdFor pool postId
            runSqlPool (update postId [PostDeletedAt =. Just (at 2)]) pool

            _ <- migratePostsToLogEntries pool
            entryIdFor pool postId `shouldReturn` originalId
            entry <- entryFor pool postId
            logEntryBody entry `shouldBe` Nothing
            logEntryDeleted entry `shouldBe` True

        it "初回移行後に増えた投稿だけを末尾へ追加する" $ withTestPool $ \pool -> do
            userId <- seedUser pool 1 "me"
            firstPost <- seedPost pool userId Nothing "first" (at 0) Nothing
            _ <- migratePostsToLogEntries pool
            secondPost <- seedPost pool userId Nothing "second" (at 1) Nothing

            report <- migratePostsToLogEntries pool

            entryIdFor pool firstPost `shouldReturn` toSqlKey 1
            entryIdFor pool secondPost `shouldReturn` toSqlKey 2
            insertedEntryCount report `shouldBe` 1

        it "移行済み範囲より前の後着投稿を拒否する" $ withTestPool $ \pool -> do
            userId <- seedUser pool 1 "me"
            _ <- seedPost pool userId Nothing "current" (at 10) Nothing
            _ <- migratePostsToLogEntries pool
            latePost <- seedPost pool userId Nothing "late" (at 0) Nothing

            migratePostsToLogEntries pool `shouldThrow` (== LateLegacyPost latePost)

        it "変換後に空になる本文があれば全件をロールバックする" $ withFileTestPool $ \pool -> do
            userId <- seedUser pool 1 "me"
            _ <- seedPost pool userId Nothing "good" (at 0) Nothing
            badPost <- seedPost pool userId Nothing "<script>hidden</script>" (at 1) Nothing

            result <- try $ migratePostsToLogEntries pool
            result `shouldBe` Left (MarkdownConversionFailed badPost "Markdownの変換結果が空です")
            countEntries pool `shouldReturn` 0

    describe "参照関係と全件検証" $ do
        it "root は参照を持たず、返信は親の新 ID を参照する" $ withTestPool $ \pool -> do
            userId <- seedUser pool 1 "me"
            root <- seedPost pool userId Nothing "root" (at 0) Nothing
            reply <- seedPost pool userId (Just root) "reply" (at 1) Nothing

            report <- migratePostsToLogEntries pool
            rootEntry <- entryFor pool root
            replyEntry <- entryFor pool reply

            logEntryReferenceId rootEntry `shouldBe` Nothing
            logEntryReferenceId replyEntry `shouldBe` Just (toSqlKey 1)
            referencedEntryCount report `shouldBe` 1

        it "複数の返信が同じ root を参照できる" $ withTestPool $ \pool -> do
            userId <- seedUser pool 1 "me"
            root <- seedPost pool userId Nothing "root" (at 0) Nothing
            firstReply <- seedPost pool userId (Just root) "one" (at 1) Nothing
            secondReply <- seedPost pool userId (Just root) "two" (at 2) Nothing
            _ <- migratePostsToLogEntries pool

            logEntryReferenceId <$> entryFor pool firstReply `shouldReturn` Just (toSqlKey 1)
            logEntryReferenceId <$> entryFor pool secondReply `shouldReturn` Just (toSqlKey 1)

        it "再実行時に参照先を同期する" $ withTestPool $ \pool -> do
            userId <- seedUser pool 1 "me"
            firstRoot <- seedPost pool userId Nothing "one" (at 0) Nothing
            secondRoot <- seedPost pool userId Nothing "two" (at 1) Nothing
            reply <- seedPost pool userId (Just firstRoot) "reply" (at 2) Nothing
            _ <- migratePostsToLogEntries pool
            runSqlPool (update reply [PostParentId =. Just secondRoot]) pool

            _ <- migratePostsToLogEntries pool
            logEntryReferenceId <$> entryFor pool reply `shouldReturn` Just (toSqlKey 2)

        it "未来の ID を参照する結果を拒否する" $ withTestPool $ \pool -> do
            userId <- seedUser pool 1 "me"
            earlier <- seedPost pool userId Nothing "earlier" (at 0) Nothing
            later <- seedPost pool userId Nothing "later" (at 1) Nothing
            runSqlPool (update earlier [PostParentId =. Just later]) pool

            migratePostsToLogEntries pool
                `shouldThrow` (== InvalidReference earlier (toSqlKey 1) (toSqlKey 2))

        it "欠番のある LogEntry ID を拒否する" $ withTestPool $ \pool -> do
            runSqlPool
                ( do
                    insertKey (toSqlKey 2) $ LogEntry (Just "gap") Nothing (at 0) False Nothing
                )
                pool

            migratePostsToLogEntries pool
                `shouldThrow` (== ValidationFailed "LogEntry IDs are not consecutive from 1")

        it "削除行に本文が残っていれば拒否する" $ withTestPool $ \pool -> do
            runSqlPool (insert_ $ LogEntry (Just "secret") Nothing (at 0) True Nothing) pool
            migratePostsToLogEntries pool
                `shouldThrow` (== ValidationFailed "deleted LogEntry retains a body")

        it "非削除行の本文が Nothing なら拒否する" $ withTestPool $ \pool -> do
            runSqlPool (insert_ $ LogEntry Nothing Nothing (at 0) False Nothing) pool
            migratePostsToLogEntries pool
                `shouldThrow` (== ValidationFailed "non-deleted LogEntry has no body")

seedPost :: ConnectionPool -> UserId -> Maybe PostId -> Text -> UTCTime -> Maybe UTCTime -> IO PostId
seedPost pool userId parentId body createdAt deletedAt =
    runSqlPool (insert $ Post userId parentId body createdAt createdAt deletedAt) pool

entryFor :: ConnectionPool -> PostId -> IO LogEntry
entryFor pool postId = do
    result <- runSqlPool (getBy $ UniqueLegacyPostId $ Just postId) pool
    pure $ entityVal $ fromJust result

entryIdFor :: ConnectionPool -> PostId -> IO LogEntryId
entryIdFor pool postId = do
    result <- runSqlPool (getBy $ UniqueLegacyPostId $ Just postId) pool
    pure $ entityKey $ fromJust result

countEntries :: ConnectionPool -> IO Int
countEntries pool = runSqlPool (count ([] :: [Filter LogEntry])) pool

at :: NominalDiffTime -> UTCTime
at seconds = addUTCTime seconds $ read "2026-09-18 00:00:00 UTC"
