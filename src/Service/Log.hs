-- | 追記型ログの作成と取得。
module Service.Log
    ( create
    , createAnswered
    , find
    , erase
    , recent
    , recentOwn
    , olderThan
    ) where

import Data.Text (Text)
import Data.Time (getCurrentTime)
import Database.Persist.Sql

import Model.Log (LogDay, LogItem (..), groupByDay)
import Model.Schema

-- | 新しいログを末尾へ追加する。参照先があれば一緒に保存する。
create :: ConnectionPool -> Text -> Maybe LogEntryId -> IO LogEntryId
create pool body referenceId = do
    now <- getCurrentTime
    runSqlPool (insert $ LogEntry (Just body) referenceId now False False) pool

{- | 質問と、それを参照する AI の回答を続けて追加する。

  日付の境目で分かれないよう、時刻は同じにする。
-}
createAnswered :: ConnectionPool -> Text -> Text -> IO (LogEntryId, LogEntryId)
createAnswered pool question answer = do
    now <- getCurrentTime
    flip runSqlPool pool $ do
        questionId <- insert $ LogEntry (Just question) Nothing now False False
        answerId <- insert $ LogEntry (Just answer) (Just questionId) now False True
        pure (questionId, answerId)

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

-- | 削除済みと AI の回答を除いた直近 limit 件を、古い順に返す。
recentOwn :: ConnectionPool -> Int -> IO [LogItem]
recentOwn pool limit = runSqlPool go pool
    where
        go = do
            rows <-
                selectList
                    [LogEntryDeleted ==. False, LogEntryByAi ==. False]
                    [Desc LogEntryId, LimitTo limit]
            pure (map toItem (reverse rows))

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

  その行を参照する AI の回答も消す。質問の内容を引き写していることがあるため。
  D1 にはトランザクションが無いので、途中で失敗しても質問が残って
  やり直せるよう、回答を先に消す。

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
                    updateWhere
                        [LogEntryReferenceId ==. Just entryId, LogEntryByAi ==. True]
                        [LogEntryBody =. Nothing, LogEntryDeleted =. True]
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
        , liByAi = logEntryByAi entry
        }
