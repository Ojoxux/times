{-# LANGUAGE OverloadedStrings #-}

-- | タイムラインとスレッドの組み立て。
--
--   DB の行から View 向けの DTO（Model.Timeline）を作る。
--   タイムライン1件の表示に必要な「投稿 + 著者 + リアクション集計 + 返信件数」は
--   どのテーブルにも対応しないので、ここで複数テーブルから組み立てる。
module Service.Timeline
    ( timeline
    ) where

import Control.Monad.IO.Class (MonadIO)
import Data.Maybe (isJust)
import Database.Persist.Sql

import Model.Schema
import Model.Timeline (TimelineItem(..))
import Service.Reacting (summarizeDB)

-- | ルート投稿を新しい順に取る。返信は含まない
timeline :: ConnectionPool -> UserId -> Int -> IO [TimelineItem]
timeline pool viewer limit = runSqlPool go pool
  where
    go = do
        rows <- selectList
                    [PostParentId ==. Nothing]
                    [Desc PostCreatedAt, LimitTo limit]
        mapM (toItem viewer) rows

-- | Post の行を TimelineItem に組み立てる。
--   著者・リアクション集計・返信件数をここで揃える。
toItem
    :: (MonadIO m)
    => UserId -> Entity Post -> SqlPersistT m TimelineItem
toItem viewer (Entity pid p) = do
    mAuthor    <- get (postAuthorId p)
    replyCount <- count [PostParentId ==. Just pid]
    summaries  <- summarizeDB pid viewer
    pure TimelineItem
        { tiPostId     = pid
        , tiBody       = postBody p
        , tiAuthor     = maybe placeholderUser id mAuthor
        , tiCreatedAt  = postCreatedAt p
        , tiDeleted    = isJust (postDeletedAt p)
        , tiReactions  = summaries
        , tiReplyCount = replyCount
        }
  where
    -- 著者が見つからないのは FK 制約上ありえないが、
    -- 落とさずに表示だけ壊す方を選ぶ
    placeholderUser = User 0 "(unknown)" Nothing Nothing (postCreatedAt p)
