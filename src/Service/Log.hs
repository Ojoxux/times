-- | 追記型ログの作成と取得。
module Service.Log
    ( create
    , find
    , erase
    , recent
    , onDay
    , dayOf
    , olderThan
    ) where

import Data.Text (Text)
import Data.Time (Day, addDays, getCurrentTime)
import Database.Persist.Sql

import Model.Log (LogDay, LogItem (..), groupByDay)
import Model.Schema
import Support.Time (dayStartUtc, jstDay)

-- | 新しいログを末尾へ追加する。参照先があれば一緒に保存する。
create :: ConnectionPool -> Text -> Maybe LogEntryId -> IO LogEntryId
create pool body referenceId = do
    now <- getCurrentTime
    runSqlPool (insert $ LogEntry (Just body) referenceId now False) pool

{- | 直近 limit 件を投稿番号で取り、古い順に並べ直して返す。

  DB からは新しい順（番号の大きい順）に取る。古い順に LIMIT を掛けると
  先頭の limit 件（最も古い側）が返ってしまう。取ってから反転する。

  並び順は投稿番号で決める。created_at は ISO8601 の文字列として
  保存され、末尾の 0 が削られて桁数が変わるため、文字列比較では
  「.8Z」が「.80001Z」より後ろに来る。秒未満で並んだ2件の順序が
  まれに入れ替わる。投稿番号は追記順そのもので、再利用もされない。
-}
recent :: ConnectionPool -> Int -> IO [LogDay]
recent pool limit = runSqlPool go pool
    where
        go = do
            rows <-
                selectList
                    []
                    [Desc LogEntryId, LimitTo limit]
            pure (groupByDay (map toItem (reverse rows)))

{- | 指定した JST の日だけを古い順に返す。件数は絞らない。

  日の判定は created_at の範囲で行うが、同じ日の中の並び順は
  recent と同じ理由で投稿番号を使う。
-}
onDay :: ConnectionPool -> Day -> IO [LogDay]
onDay pool day = runSqlPool go pool
    where
        start = dayStartUtc day
        end = dayStartUtc (addDays 1 day)
        go = do
            rows <-
                selectList
                    [LogEntryCreatedAt >=. start, LogEntryCreatedAt <. end]
                    [Asc LogEntryId]
            pure (groupByDay (map toItem rows))

{- | 番号の行がある JST の日を、その日のログと一緒に返す。パーマリンクの画面に使う。

  最新画面は直近 recent 件しか描かないので、古い行を見せるにはこちらを使う。
  削除済みの行も含める。対象が無ければ Nothing を返す。
-}
dayOf :: ConnectionPool -> LogEntryId -> IO (Maybe (Day, [LogDay]))
dayOf pool entryId = do
    found <- find pool entryId
    case found of
        Nothing -> pure Nothing
        Just item -> do
            let day = jstDay (liCreatedAt item)
            days <- onDay pool day
            pure (Just (day, days))

{- | cursor より古い投稿を最大 limit 件、古い順に返す。

  recent と同じ形（新しい順に取ってから反転する）に、cursor による
  フィルタが増えるだけ。
-}
olderThan :: ConnectionPool -> LogEntryId -> Int -> IO [LogDay]
olderThan pool cursor limit = runSqlPool go pool
    where
        go = do
            rows <-
                selectList
                    [LogEntryId <. cursor]
                    [Desc LogEntryId, LimitTo limit]
            pure (groupByDay (map toItem (reverse rows)))

-- | 番号から1件取り出す。参照先と cursor の存在確認に使う。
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
