{- | 追記型ログの表示用 DTO。

  この層は DB を知らない。Service が LogEntry の行を表示に必要な形へ変換し、
  ここでは日付ごとのグループ化だけを行う。
-}
module Model.Log
    ( LogItem (..)
    , LogDay (..)
    , groupByDay
    , oldestId
    ) where

import qualified Data.List.NonEmpty as NE
import Data.Text (Text)
import Data.Time (Day, UTCTime)
import Model.Schema (LogEntryId)
import Support.Time (jstDay)

data LogItem = LogItem
    { liId :: LogEntryId
    , liBody :: Maybe Text
    , liReferenceId :: Maybe LogEntryId
    , liCreatedAt :: UTCTime
    , liDeleted :: Bool
    , liByAi :: Bool
    }
    deriving (Eq, Show)

data LogDay = LogDay
    { ldDay :: Day
    , ldItems :: [LogItem]
    }
    deriving (Eq, Show)

-- | 入力順を保ったまま、JST の日付が同じ連続した項目をまとめる。
groupByDay :: [LogItem] -> [LogDay]
groupByDay = map toDay . NE.groupBy sameDay
    where
        sameDay a b = jstDay (liCreatedAt a) == jstDay (liCreatedAt b)
        toDay items =
            LogDay
                { ldDay = jstDay (liCreatedAt (NE.head items))
                , ldItems = NE.toList items
                }

-- | 表示中で一番古い投稿の番号。先頭グループの先頭項目が最古になる。
oldestId :: [LogDay] -> Maybe LogEntryId
oldestId [] = Nothing
oldestId (d : _) = case ldItems d of
    [] -> Nothing
    (item : _) -> Just (liId item)
