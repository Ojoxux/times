{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE NoImplicitPrelude #-}

-- | LogEntry を表示するための Widget。
module Handler.LogWidgets
    ( logComposer
    , logEntryWidget
    , logDaysWidget
    , logBeforeFragment
    , logAppendFragment
    , needsTrailingBoundary
    , logDomId
    , entryIdText
    , formatEntryId
    , formatReference
    , formatIso
    , formatJst
    , formatDayChange
    ) where

import qualified Data.List as List
import Data.Time (utcToLocalTime)
import Database.Persist.Sql (fromSqlKey)
import Import
import Model.Log (LogDay (..), LogItem (..), groupByDay)
import Support.PlainText (renderPlainText)
import Support.Time (jst)

formatEntryId :: LogEntryId -> String
formatEntryId entryId = "#" <> show (fromSqlKey entryId)

formatReference :: LogEntryId -> String
formatReference entryId = "-> " <> formatEntryId entryId

logDomId :: LogEntryId -> Text
logDomId entryId = "log-" <> tshow (fromSqlKey entryId)

-- | data 属性や JS 側での URL 組み立てに使う、生の数値表現。
entryIdText :: LogEntryId -> Text
entryIdText entryId = tshow (fromSqlKey entryId)

formatIso :: UTCTime -> String
formatIso = formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ"

formatJst :: UTCTime -> String
formatJst = formatTime defaultTimeLocale "%H:%M:%S" . utcToLocalTime jst

formatDayChange :: Day -> String
formatDayChange = formatTime defaultTimeLocale "%a %b %-d %Y"

{- | 入力欄にプレースホルダやヒントは置かない方針。
コマンドの一覧を画面には出さない（/help は廃止した）。
-}
logComposer :: Text -> Maybe Text -> Widget
logComposer draft composerError = $(widgetFile "_log-composer")

logEntryWidget :: LogItem -> Widget
logEntryWidget item = $(widgetFile "_log-entry")

logDaysWidget :: [LogDay] -> Widget
logDaysWidget days = $(widgetFile "_log-days")
    where
        withBoundary :: [LogDay] -> [(Bool, LogDay)]
        withBoundary = zip (False : repeat True)

{- | 継ぎ足す断片の末尾（最も新しい日）と、現在表示中の最古の日が
  違う場合だけ、継ぎ目に Day changed を挟む必要がある。

  同じ日なら、その日の投稿が地続きに分かれて取得されただけなので
  何も挟まない。
-}
needsTrailingBoundary :: [LogDay] -> Day -> Bool
needsTrailingBoundary [] _ = False
needsTrailingBoundary days currentOldestDay = ldDay (List.last days) /= currentOldestDay

{- | GET /log/:id/before が返す断片。

  logDaysWidget をそのまま使い、末尾に継ぎ目の Day changed を
  必要なときだけ足す。
-}
logBeforeFragment :: [LogDay] -> Day -> Widget
logBeforeFragment fetchedDays currentOldestDay = $(widgetFile "_log-before-fragment")
    where
        showTrailingBoundary = needsTrailingBoundary fetchedDays currentOldestDay

-- | POST / が返す新しい行。表示済みの末尾と JST の日付が違えば境界を足す。
logAppendFragment :: [LogItem] -> Maybe Text -> Widget
logAppendFragment items previousDay = $(widgetFile "_log-append-fragment")
    where
        days = groupByDay items
        -- 各日の直前に表示されている日。先頭だけは画面の末尾の日になる。
        previousDays = previousDay : map (Just . tshow . ldDay) days
        withLeadingBoundary = [(maybe False (/= tshow (ldDay day)) previous, day) | (previous, day) <- zip previousDays days]
