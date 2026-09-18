{-# LANGUAGE OverloadedStrings #-}

{- | Service 層のテスト用ヘルパ。
  Web アプリを起動せず、一時 SQLite プールだけで Service をテストする。
-}
module ServiceTestSupport
    ( withTestPool
    , withFileTestPool
    , seedUser
    , seedAllowed
    , seedLogEntryAt
    , seedPostAt
    ) where

import Control.Exception (bracket)
import Control.Monad.IO.Class (liftIO)
import Control.Monad.Logger (runNoLoggingT)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (UTCTime, getCurrentTime)

-- ConnectionPool / runSqlPool も Database.Persist.Sqlite が再エクスポートする
import Database.Persist.Sqlite
import Model.Schema
import System.Directory (getTemporaryDirectory, removeFile)
import System.IO (hClose, openTempFile)

{- | テストごとに新しい in-memory DB を用意し、マイグレーションを適用する。

  プールサイズを 1 にするのは必須。SQLite の ":memory:" は
  接続ごとに別の DB になるため、2 以上にすると
  「書いたはずのデータが読めない」という不可解な失敗が起きる。
-}
withTestPool :: (ConnectionPool -> IO a) -> IO a
withTestPool action =
    runNoLoggingT $ withSqlitePool ":memory:" 1 $ \pool -> liftIO $ do
        runSqlPool (runMigration migrateAll) pool
        action pool

{- | 例外で接続が破棄された後にもロールバック結果を検査するためのファイル DB。

  in-memory SQLite は唯一の接続が破棄されると DB 自体も消えるため、
  例外後の状態を検証するテストだけこちらを使う。
-}
withFileTestPool :: (ConnectionPool -> IO a) -> IO a
withFileTestPool action = bracket createDatabase removeFile $ \path ->
    runNoLoggingT $ withSqlitePool (T.pack path) 1 $ \pool -> liftIO $ do
        runSqlPool (runMigration migrateAll) pool
        action pool
    where
        createDatabase = do
            temporaryDirectory <- getTemporaryDirectory
            (path, handle) <- openTempFile temporaryDirectory "times-log-migration.sqlite3"
            hClose handle
            pure path

seedUser :: ConnectionPool -> Int -> Text -> IO UserId
seedUser pool ghId lgn = do
    now <- getCurrentTime
    runSqlPool (insert (User ghId lgn Nothing Nothing now)) pool

seedAllowed :: ConnectionPool -> Text -> Maybe Int -> Bool -> IO AllowedUserId
seedAllowed pool lgn ghId author = do
    now <- getCurrentTime
    runSqlPool (insert (AllowedUser lgn ghId author Nothing now)) pool

seedLogEntryAt ::
    ConnectionPool ->
    Maybe Text ->
    Maybe LogEntryId ->
    UTCTime ->
    Bool ->
    IO LogEntryId
seedLogEntryAt pool body referenceId createdAt deleted =
    runSqlPool
        (insert $ LogEntry body referenceId createdAt deleted Nothing)
        pool

{- | 時刻を指定してルート投稿を作る。

  Service.Posting.create は getCurrentTime を内部で呼ぶため、
  日境界の検証ができない。テストからのみ使うこと。
  本番コードが Post を作る入口は Service.Posting だけに保つ。
-}
seedPostAt :: ConnectionPool -> UserId -> Text -> UTCTime -> IO PostId
seedPostAt pool authorId body at =
    runSqlPool (insert (Post authorId Nothing body at at Nothing)) pool
