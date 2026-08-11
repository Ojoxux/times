-- | リアクションの集計結果。DB の行ではなく View 向けの形。
--   この層は DB を知らない（Database.Persist を import しない）。
module Model.Reaction
    ( ReactionSummary(..)
    ) where

import Support.Emoji (Emoji)

data ReactionSummary = ReactionSummary
    { rsEmoji       :: Emoji
    , rsCount       :: Int
    , rsReactedByMe :: Bool   -- ^ 閲覧者自身が押しているか
    }
    deriving (Eq, Show)
