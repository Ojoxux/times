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
    , DayGroup(..)
    , TimelinePage(..)
    , groupByDay
    , reactedByMe
    , totalReactions
    , countFor
    ) where

import qualified Data.List.NonEmpty as NE
import Data.Text (Text)
import Data.Time (Day, UTCTime)
import Model.Reaction (ReactionSummary(..))
import Model.Schema (User, PostId)
import Support.Emoji (Emoji)
import Support.Time (jstDay)

-- | タイムライン1件が必要とする情報
data TimelineItem = TimelineItem
    { tiPostId     :: PostId
    , tiBody       :: Text            -- ^ Markdown 原文
    , tiAuthor     :: User
    , tiCreatedAt  :: UTCTime
    , tiEdited     :: Bool            -- ^ createdAt と updatedAt が異なる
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

-- | 日ごとのまとまり。日付セパレータ1つ分に対応する
data DayGroup = DayGroup
    { dgDay   :: Day
    , dgItems :: [TimelineItem]
    }
    deriving (Show)

-- | タイムラインの1ページ分。
--
--   tpNextCursor はさらに古い投稿を取るためのカーソルで、
--   Nothing なら終端（これより古いルート投稿は無い）。
data TimelinePage = TimelinePage
    { tpGroups     :: [DayGroup]
    , tpNextCursor :: Maybe Day
    }
    deriving (Show)

-- | 新しい順に並んだ投稿を JST の日ごとにまとめる。
--
--   入力が日付降順であることを前提とし、並べ替えはしない。
--   Data.List.NonEmpty.groupBy を使うのは、空リストを返さないことが
--   型で分かり、グループの先頭を取るのに部分関数が要らないため。
groupByDay :: [TimelineItem] -> [DayGroup]
groupByDay = map toGroup . NE.groupBy sameDay
  where
    sameDay a b = jstDay (tiCreatedAt a) == jstDay (tiCreatedAt b)
    toGroup g   = DayGroup (jstDay (tiCreatedAt (NE.head g))) (NE.toList g)

-- | 閲覧者がその絵文字を押しているか
reactedByMe :: Emoji -> [ReactionSummary] -> Bool
reactedByMe e = any (\r -> rsEmoji r == e && rsReactedByMe r)

-- | 全絵文字の合計件数
totalReactions :: [ReactionSummary] -> Int
totalReactions = sum . map rsCount

-- | 指定した絵文字の件数。集計になければ 0
countFor :: Emoji -> [ReactionSummary] -> Int
countFor e rs = sum [rsCount r | r <- rs, rsEmoji r == e]
