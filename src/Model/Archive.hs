-- | アーカイブ（年月ツリー）の DTO と集計。
--
--   この層は DB を知らない（Database.Persist を import しない）。
--   既存データからの計算のみ行う。
--
--   入力は JST に直した日付の列。UTC からの変換は Support.Time が持ち、
--   ここには持ち込まない。
module Model.Archive
    ( ArchiveMonth(..)
    , ArchiveYear(..)
    , buildArchive
    , monthCursor
    , openYear
    ) where

import qualified Data.List.NonEmpty as NE
import Data.List (sortBy)
import Data.Maybe (listToMaybe)
import Data.Ord (Down(..), comparing)
import Data.Time
    ( Day
    , MonthOfYear
    , Year
    , addDays
    , addGregorianMonthsClip
    , fromGregorian
    , toGregorian
    )

data ArchiveMonth = ArchiveMonth
    { amYear  :: Year
    , amMonth :: MonthOfYear
    , amCount :: Int
    }
    deriving (Eq, Show)

data ArchiveYear = ArchiveYear
    { ayYear   :: Year
    , ayCount  :: Int              -- ^ その年の合計。月の合計と一致する
    , ayMonths :: [ArchiveMonth]
    }
    deriving (Eq, Show)

-- | JST の日付の列を、年月ごとの件数に畳む。年・月ともに新しい順。
--
--   入力の順序は仮定しない。rawSql の返す順序は保証されないため、
--   ここで降順に整えてから畳む。
--   Data.List.NonEmpty.groupBy を使うのは、グループの先頭を取るのに
--   部分関数が要らないため。
buildArchive :: [Day] -> [ArchiveYear]
buildArchive days = map toYear (NE.groupBy sameYear sorted)
  where
    sorted = sortBy (comparing Down) days

    yearOf  d = let (y, _, _) = toGregorian d in y
    monthOf d = let (y, m, _) = toGregorian d in (y, m)

    sameYear  a b = yearOf a  == yearOf b
    sameMonth a b = monthOf a == monthOf b

    toYear g =
        let ds = NE.toList g
        in ArchiveYear
            { ayYear   = yearOf (NE.head g)
            , ayCount  = length ds
            , ayMonths = map toMonth (NE.groupBy sameMonth ds)
            }

    toMonth g =
        let (y, m) = monthOf (NE.head g)
        in ArchiveMonth
            { amYear  = y
            , amMonth = m
            , amCount = length (NE.toList g)
            }

-- | その月のリンク先。翌月の1日。
--
--   ?before=<この値> は「この月から下」を意味する。before は排他的な
--   上限なので、その月自体を含めるには翌月の頭を渡す必要がある。
monthCursor :: ArchiveMonth -> Day
monthCursor m = addGregorianMonthsClip 1 (fromGregorian (amYear m) (amMonth m) 1)

-- | ツリーで開いておく年。
--
--   before は排他的な上限なので、1日引いた日が「実際に見えている位置」に
--   あたる。?before=2026-01-01 は 2025年12月を見ている状態で、
--   before の年をそのまま使うと 2026 を開いてしまう。
openYear :: Maybe Day -> [ArchiveYear] -> Maybe Year
openYear Nothing  years = ayYear <$> listToMaybe years
openYear (Just d) _     = let (y, _, _) = toGregorian (addDays (-1) d) in Just y
