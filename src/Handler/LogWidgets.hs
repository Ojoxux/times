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
    , logDomId
    , formatEntryId
    , formatReference
    , formatIso
    , formatJst
    , formatDay
    , formatDayChange
    ) where

import Data.Time (utcToLocalTime)
import Database.Persist.Sql (fromSqlKey)
import Import
import Model.Log (LogDay (..), LogItem (..))
import Support.PlainText (renderPlainText)
import Support.Time (jst)

formatEntryId :: LogEntryId -> String
formatEntryId entryId = "#" <> show (fromSqlKey entryId)

formatReference :: LogEntryId -> String
formatReference entryId = "-> " <> formatEntryId entryId

logDomId :: LogEntryId -> Text
logDomId entryId = "log-" <> tshow (fromSqlKey entryId)

formatIso :: UTCTime -> String
formatIso = formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ"

formatJst :: UTCTime -> String
formatJst = formatTime defaultTimeLocale "%H:%M:%S" . utcToLocalTime jst

formatDay :: Day -> String
formatDay = formatTime defaultTimeLocale "%Y年%-m月%-d日"

formatDayChange :: Day -> String
formatDayChange = formatTime defaultTimeLocale "%a %b %-d %Y"

{- | 入力欄にプレースホルダやヒントは置かない方針。
コマンドの一覧を画面には出さない（/help は廃止した）。
-}
logComposer :: Text -> Maybe Text -> Widget
logComposer draft composerError = $(widgetFile "_log-composer")

logEntryWidget :: Maybe LogEntryId -> LogItem -> Widget
logEntryWidget targetId item = $(widgetFile "_log-entry")
    where
        isTarget = Just (liId item) == targetId

logDaysWidget :: Maybe LogEntryId -> [LogDay] -> Widget
logDaysWidget targetId days = $(widgetFile "_log-days")
    where
        withBoundary :: [LogDay] -> [(Bool, LogDay)]
        withBoundary = zip (False : repeat True)
