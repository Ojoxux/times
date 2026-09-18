-- | 追記型ログの作成と取得。
module Service.Log
    ( create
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

-- | 参照を持たない新しいログを末尾へ追加する。
create :: ConnectionPool -> Text -> IO LogEntryId
create pool body = do
    now <- getCurrentTime
    runSqlPool (insert $ LogEntry (Just body) Nothing now False Nothing) pool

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

toItem :: Entity LogEntry -> LogItem
toItem (Entity entryId entry) =
    LogItem
        { liId = entryId
        , liBody = logEntryBody entry
        , liReferenceId = logEntryReferenceId entry
        , liCreatedAt = logEntryCreatedAt entry
        , liDeleted = logEntryDeleted entry
        }
