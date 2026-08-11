{-# LANGUAGE OverloadedStrings #-}

-- | タイムラインとスレッドの組み立て。
--
--   DB の行から View 向けの DTO（Model.Timeline）を作る。
--   タイムライン1件の表示に必要な「投稿 + 著者 + リアクション集計 + 返信件数」は
--   どのテーブルにも対応しないので、ここで複数テーブルから組み立てる。
module Service.Timeline
    ( timeline
    , thread
    ) where

import Control.Monad.IO.Class (MonadIO)
import Data.Maybe (fromMaybe, isJust)
import Database.Persist.Sql

import Model.Schema
import Model.Timeline (TimelineItem(..), ThreadView(..))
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

-- | 指定した投稿を含むスレッドを取る。
--
--   返信 ID を渡された場合はそのルートに読み替える。返信の URL を
--   直接開いてもスレッド全体が見えるようにするため。
--   返信は古い順（会話の流れ）。タイムラインの新しい順とは逆になる。
thread :: ConnectionPool -> UserId -> PostId -> IO (Maybe ThreadView)
thread pool viewer pid = runSqlPool go pool
  where
    go = do
        mPost <- get pid
        case mPost of
            Nothing -> pure Nothing
            Just p  -> do
                let rootId = fromMaybe pid (postParentId p)
                mRoot <- get rootId
                case mRoot of
                    Nothing   -> pure Nothing
                    Just root -> do
                        rootItem  <- toItem viewer (Entity rootId root)
                        replyRows <- selectList
                                        [PostParentId ==. Just rootId]
                                        [Asc PostCreatedAt]
                        replyItems <- mapM (toItem viewer) replyRows
                        pure (Just (ThreadView rootItem replyItems))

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
