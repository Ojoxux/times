{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE NoImplicitPrelude #-}
{-# LANGUAGE OverloadedStrings #-}
module TestImport
    ( module TestImport
    , module X
    ) where

import Application           (makeFoundation, makeLogWare)
import ClassyPrelude         as X hiding (delete, deleteBy, Handler)
import Database.Persist      as X hiding (get)
import Database.Persist.Sql  (SqlPersistM, runSqlPersistMPool, rawExecute, rawSql, unSingle)
import Database.Persist.SqlBackend (getEscapedRawName)
import Foundation            as X
import Model.Schema          as X
import Test.Hspec            as X
import Yesod.Default.Config2 (useEnv, loadYamlSettings)
import System.Environment    (setEnv)
import System.Directory      (doesFileExist, removeFile)
import Yesod.Auth            as X
import Yesod.Test            as X
import Yesod.Core.Unsafe     (fakeHandlerGetLogger)

-- Wiping the database
import Database.Persist.Sqlite              (sqlDatabase, mkSqliteConnectionInfo, fkEnabled, createSqlitePoolFromInfo)
import Control.Monad.Logger                 (runLoggingT)
import Lens.Micro                           (set)
import Settings (appDatabaseConf)
import Yesod.Core (messageLoggerSource)

runDB :: SqlPersistM a -> YesodExample App a
runDB query = do
    pool <- fmap appConnPool getTestYesod
    liftIO $ runSqlPersistMPool query pool

runHandler :: Handler a -> YesodExample App a
runHandler handler = do
    app <- getTestYesod
    fakeHandlerGetLogger appLogger app handler

-- | テスト専用のセッション鍵。
--
--   本番では SESSION_KEY を環境変数から与えるが、テストは環境変数に
--   依存させたくない（実行環境によって落ちたり通ったりする）ので、
--   ここで固定値を注入する。
--
--   この鍵は何も保護していない。テストのセッションは各ケースで捨てられる。
testSessionKey :: String
testSessionKey =
    "dGVzdC1vbmx5LXNlc3Npb24ta2V5LW5vdC1hLXNlY3JldC1kby1ub3QtdXNlLWlu\
    \LXByb2R1Y3Rpb24tdGhpcy1pcy1qdXN0LXBhZGRpbmctdG8tOTYtYnl0ZXMtb2s="

withApp :: SpecWith (TestApp App) -> Spec
withApp = before $ do
    setEnv "SESSION_KEY" testSessionKey
    settings <- loadYamlSettings
        ["config/test-settings.yml", "config/settings.yml"]
        []
        useEnv
    -- 前回の実行で残ったテスト DB を削除する。
    --
    -- スキーマを変更した後に古いファイルが残っていると、runMigration が
    -- 安全に適用できない変更（テーブルの DROP など）を検出して
    -- PersistUnsafeMigrationException で落ちる。
    -- 症状はスキーマと無関係なテストの失敗として現れるため原因が分かりにくい。
    let dbPath = unpack (sqlDatabase (appDatabaseConf settings))
    stale <- doesFileExist dbPath
    when stale (removeFile dbPath)

    foundation <- makeFoundation settings
    wipeDB foundation
    logWare <- liftIO $ makeLogWare foundation
    return (foundation, logWare)

-- This function will truncate all of the tables in your database.
-- 'withApp' calls it before each test, creating a clean environment for each
-- spec to run in.
wipeDB :: App -> IO ()
wipeDB app = do
    -- In order to wipe the database, we need to use a connection which has
    -- foreign key checks disabled.  Foreign key checks are enabled or disabled
    -- per connection, so this won't effect queries outside this function.
    --
    -- Aside: foreign key checks are enabled by persistent-sqlite, as of
    -- version 2.6.2, unless they are explicitly disabled in the
    -- SqliteConnectionInfo.

    let logFunc = messageLoggerSource app (appLogger app)

    let dbName = sqlDatabase $ appDatabaseConf $ appSettings app
        connInfo = set fkEnabled False $ mkSqliteConnectionInfo dbName

    pool <- runLoggingT (createSqlitePoolFromInfo connInfo 1) logFunc

    flip runSqlPersistMPool pool $ do
        tables <- getTables
        sqlBackend <- ask
        let queries = map (\t -> "DELETE FROM " ++ (getEscapedRawName t sqlBackend)) tables
        forM_ queries (\q -> rawExecute q [])

getTables :: DB [Text]
getTables = do
    tables <- rawSql "SELECT name FROM sqlite_master WHERE type = 'table';" []
    return (fmap unSingle tables)
