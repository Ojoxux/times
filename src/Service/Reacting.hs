{-# LANGUAGE OverloadedStrings #-}

-- | リアクションのトグルと集計。
--
--   Emoji 型は Support.Emoji で検証済みのものしか存在しないため、
--   ここで絵文字の妥当性を再検証しない。
module Service.Reacting
    ( toggle
    , summarize
    , summarizeDB
    ) where

import Control.Monad.IO.Class (MonadIO)
import Data.Time (getCurrentTime)
import Database.Persist.Sql

import Model.Reaction (ReactionSummary(..))
import Model.Schema
import Support.Emoji (Emoji, allEmoji, emojiText)

-- | 押されていれば外し、なければ付ける。
--
--   更新後の集計を返すので、Handler はこれをそのまま View に渡せる。
--   DB 側に UNIQUE (post_id, user_id, emoji) があるので、
--   実装にバグがあっても不正な重複は入らない。
toggle :: ConnectionPool -> PostId -> UserId -> Emoji -> IO [ReactionSummary]
toggle pool pid uid emoji = do
    now <- getCurrentTime
    runSqlPool (go now) pool
  where
    go now = do
        existing <- getBy (UniqueReaction pid uid (emojiText emoji))
        case existing of
            Just (Entity k _) -> delete k
            Nothing           -> insert_ (Reaction pid uid (emojiText emoji) now)
        summarizeDB pid uid

-- | 指定した投稿の集計を取る。閲覧者視点の reactedByMe を含む
summarize :: ConnectionPool -> PostId -> UserId -> IO [ReactionSummary]
summarize pool pid uid = runSqlPool (summarizeDB pid uid) pool

-- | 固定6種を必ず全て含む集計を作る。
--
--   0 件の絵文字も含めるのは、View が常に6個のボタンを並べるため。
--   Service.Timeline からも使うので公開している（集計ロジックを二重に持たない）。
--   SqlPersistT は persistent が用意する ReaderT SqlBackend の型シノニム。
--   mtl を直接依存に足さずに済む。
summarizeDB
    :: (MonadIO m)
    => PostId -> UserId -> SqlPersistT m [ReactionSummary]
summarizeDB pid uid = do
    rows <- selectList [ReactionPostId ==. pid] []
    let reactions = map entityVal rows
    pure
        [ ReactionSummary
            { rsEmoji       = e
            , rsCount       = length (matching e)
            , rsReactedByMe = any (\r -> reactionUserId r == uid) (matching e)
            }
        | e <- allEmoji
        , let matching x = filter (\r -> reactionEmoji r == emojiText x) reactions
        ]
