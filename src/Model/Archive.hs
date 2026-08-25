{- | アーカイブ（年月日ツリー）の DTO と集計。

  この層は DB を知らない（Database.Persist を import しない）。
  既存データからの計算のみ行う。

  入力は JST に直した日付の列。UTC からの変換は Support.Time が持ち、
  ここには持ち込まない。
-}
module Model.Archive
    ( ArchiveMonth (..)
    , ArchiveYear (..)
    , ArchiveDay (..)
    , buildArchive
    , monthCursor
    , dayCursor
    , openYear
    , openMonth
    ) where

import Data.List (sortBy)
import qualified Data.List.NonEmpty as NE
import Data.Maybe (listToMaybe)
import Data.Ord (Down (..), comparing)
import Data.Time
    ( Day
    , MonthOfYear
    , Year
    , addDays
    , addGregorianMonthsClip
    , fromGregorian
    , toGregorian
    )

data ArchiveDay = ArchiveDay
    { adDay :: Day
    , adCount :: Int
    }
    deriving (Eq, Show)

data ArchiveMonth = ArchiveMonth
    { amYear :: Year
    , amMonth :: MonthOfYear
    , amCount :: Int
    , amDays :: [ArchiveDay]
    }
    deriving (Eq, Show)

data ArchiveYear = ArchiveYear
    { ayYear :: Year
    , ayCount :: Int
    -- ^ その年の合計。月の合計と一致する
    , ayMonths :: [ArchiveMonth]
    }
    deriving (Eq, Show)

{- | JST の日付の列を、年月日ごとの件数に畳む。年・月・日ともに新しい順。

  入力の順序は仮定しない。rawSql の返す順序は保証されないため、
  ここで降順に整えてから畳む。
  Data.List.NonEmpty.groupBy を使うのは、グループの先頭を取るのに
  部分関数が要らないため。
-}
buildArchive :: [Day] -> [ArchiveYear]
buildArchive days = map toYear (NE.groupBy sameYear sorted)
    where
        sorted = sortBy (comparing Down) days

        yearOf d = let (y, _, _) = toGregorian d in y
        monthOf d = let (y, m, _) = toGregorian d in (y, m)

        sameYear a b = yearOf a == yearOf b
        sameMonth a b = monthOf a == monthOf b
        sameDay a b = a == b

        toYear g =
            let ds = NE.toList g
             in ArchiveYear
                    { ayYear = yearOf (NE.head g)
                    , ayCount = length ds
                    , ayMonths = map toMonth (NE.groupBy sameMonth ds)
                    }

        toMonth g =
            let (y, m) = monthOf (NE.head g)
                ds = NE.toList g
             in ArchiveMonth
                    { amYear = y
                    , amMonth = m
                    , amCount = length ds
                    , amDays = map toDay (NE.groupBy sameDay ds)
                    }

        toDay g =
            ArchiveDay
                { adDay = NE.head g
                , adCount = length (NE.toList g)
                }

{- | その月のリンク先。翌月の1日。

  ?before=<この値> は「この月から下」を意味する。before は排他的な
  上限なので、その月自体を含めるには翌月の頭を渡す必要がある。
-}
monthCursor :: ArchiveMonth -> Day
monthCursor m = addGregorianMonthsClip 1 (fromGregorian (amYear m) (amMonth m) 1)

-- | その日のリンク先。翌日。monthCursor と同じ理屈。
dayCursor :: ArchiveDay -> Day
dayCursor d = addDays 1 (adDay d)

{- | ツリーで開いておく年。

  before は排他的な上限なので、1日引いた日が「実際に見えている位置」に
  あたる。?before=2026-01-01 は 2025年12月を見ている状態で、
  before の年をそのまま使うと 2026 を開いてしまう。
-}
openYear :: Maybe Day -> [ArchiveYear] -> Maybe Year
openYear Nothing years = ayYear <$> listToMaybe years
openYear (Just d) _ = let (y, _, _) = toGregorian (addDays (-1) d) in Just y

{- | ツリーで開いておく月。details の open 判定に使う。

  月リンクの aria-current（monthCursor とのちょうど一致）より広い基準。
  もっと読むで月の途中まで進んだ状態でも、その月を開いたままにするため。
  openYear と同じ「1日引いた日が実際に見えている位置」という理屈。
-}
openMonth :: Maybe Day -> Maybe (Year, MonthOfYear)
openMonth Nothing = Nothing
openMonth (Just b) = let (y, m, _) = toGregorian (addDays (-1) b) in Just (y, m)
