-- | 追記型ログの作成と取得。
module Service.Log
    ( create
    , find
    , erase
    , timeline
    , today
    , onDay
    ) where

import Data.Text (Text)
import Data.Time (Day, addDays, getCurrentTime)
import Database.Persist.Sql

import Model.Log (LogItem (..), LogPage (..), groupByDay)
import Model.Schema
import Support.Time (dayStartUtc, jstDay)

-- | 新しいログを末尾へ追加する。参照先があれば一緒に保存する。
create :: ConnectionPool -> Text -> Maybe LogEntryId -> IO LogEntryId
create pool body referenceId = do
    now <- getCurrentTime
    runSqlPool (insert $ LogEntry (Just body) referenceId now False Nothing) pool

-- | カーソルより前のログを新しい順で返す。
timeline :: ConnectionPool -> Maybe Day -> Int -> IO LogPage
timeline pool before minItems = runSqlPool go pool
    where
        upper = maybe [] (\day -> [LogEntryCreatedAt <. dayStartUtc day]) before

        go = do
            probe <-
                selectList
                    upper
                    [Desc LogEntryCreatedAt, Desc LogEntryId, LimitTo minItems]
            case reverse probe of
                [] -> pure $ LogPage [] Nothing
                Entity _ oldest : _ -> do
                    let day = jstDay (logEntryCreatedAt oldest)
                        start = dayStartUtc day
                    rows <-
                        selectList
                            ((LogEntryCreatedAt >=. start) : upper)
                            [Desc LogEntryCreatedAt, Desc LogEntryId]
                    older <- count [LogEntryCreatedAt <. start]
                    pure
                        LogPage
                            { lpDays = groupByDay (map toItem rows)
                            , lpNextCursor = if older > 0 then Just day else Nothing
                            }

-- | 指定した JST の日以降に作られたログを新しい順で返す。
today :: ConnectionPool -> Day -> IO LogPage
today pool day = runSqlPool go pool
    where
        start = dayStartUtc day
        go = do
            rows <-
                selectList
                    [LogEntryCreatedAt >=. start]
                    [Desc LogEntryCreatedAt, Desc LogEntryId]
            older <- count [LogEntryCreatedAt <. start]
            pure
                LogPage
                    { lpDays = groupByDay (map toItem rows)
                    , lpNextCursor = if older > 0 then Just day else Nothing
                    }

-- | 指定した JST の日だけのログを新しい順で返す。
onDay :: ConnectionPool -> Day -> IO LogPage
onDay pool day = runSqlPool go pool
    where
        start = dayStartUtc day
        end = dayStartUtc (addDays 1 day)
        go = do
            rows <-
                selectList
                    [LogEntryCreatedAt >=. start, LogEntryCreatedAt <. end]
                    [Desc LogEntryCreatedAt, Desc LogEntryId]
            older <- count [LogEntryCreatedAt <. start]
            pure
                LogPage
                    { lpDays = groupByDay (map toItem rows)
                    , lpNextCursor = if older > 0 then Just day else Nothing
                    }

-- | 番号から1件取り出す。削除の確認画面と参照先の存在確認に使う。
find :: ConnectionPool -> LogEntryId -> IO (Maybe LogItem)
find pool entryId = runSqlPool go pool
    where
        go = do
            row <- get entryId
            pure (toItem . Entity entryId <$> row)

{- | 本文を物理削除する。番号・時刻・参照先は残す。

  body = Nothing と deleted = True を1つの UPDATE で同時に変える。
  片方だけが立った状態を外へ見せない（設計書の不変条件）。

  対象が無ければ False を返す。既に削除済みの場合は True を返す。
-}
erase :: ConnectionPool -> LogEntryId -> IO Bool
erase pool entryId = runSqlPool go pool
    where
        go = do
            row <- get entryId
            case row of
                Nothing -> pure False
                Just _ -> do
                    update entryId [LogEntryBody =. Nothing, LogEntryDeleted =. True]
                    pure True

toItem :: Entity LogEntry -> LogItem
toItem (Entity entryId entry) =
    LogItem
        { liId = entryId
        , liBody = logEntryBody entry
        , liReferenceId = logEntryReferenceId entry
        , liCreatedAt = logEntryCreatedAt entry
        , liDeleted = logEntryDeleted entry
        }
