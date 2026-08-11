-- | タイムラインとスレッドの DTO。
--
--   この層は DB を知らない（Database.Persist を import しない）。
--   既存データからの計算のみ行う。
--
--   DB の行型と View が必要とする形は一致しない。タイムライン1件の表示には
--   「投稿本文 + 著者 + リアクション集計 + 自分が押したか + 返信件数」が要るが、
--   これはどのテーブルにも対応しない。Service が複数テーブルから組み立てる。
module Model.Timeline
    ( TimelineItem(..)
    , ThreadView(..)
    , reactedByMe
    , totalReactions
    , countFor
    ) where

import Data.Text (Text)
import Data.Time (UTCTime)
import Model.Reaction (ReactionSummary(..))
import Model.Schema (User, PostId)
import Support.Emoji (Emoji)

-- | タイムライン1件が必要とする情報
data TimelineItem = TimelineItem
    { tiPostId     :: PostId
    , tiBody       :: Text            -- ^ Markdown 原文
    , tiAuthor     :: User
    , tiCreatedAt  :: UTCTime
    , tiDeleted    :: Bool
    , tiReactions  :: [ReactionSummary]
    , tiReplyCount :: Int
    }
    deriving (Show)

-- | スレッド表示。スレッドは深さ1段固定なので replies はフラットなリスト
data ThreadView = ThreadView
    { tvRoot    :: TimelineItem
    , tvReplies :: [TimelineItem]
    }
    deriving (Show)

-- | 閲覧者がその絵文字を押しているか
reactedByMe :: Emoji -> [ReactionSummary] -> Bool
reactedByMe e = any (\r -> rsEmoji r == e && rsReactedByMe r)

-- | 全絵文字の合計件数
totalReactions :: [ReactionSummary] -> Int
totalReactions = sum . map rsCount

-- | 指定した絵文字の件数。集計になければ 0
countFor :: Emoji -> [ReactionSummary] -> Int
countFor e rs = sum [rsCount r | r <- rs, rsEmoji r == e]
