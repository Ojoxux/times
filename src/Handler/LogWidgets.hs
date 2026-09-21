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
    , formatEntryId
    , formatReference
    , formatIso
    , formatJst
    , formatDay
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

formatIso :: UTCTime -> String
formatIso = formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ"

formatJst :: UTCTime -> String
formatJst = formatTime defaultTimeLocale "%Y-%m-%d %H:%M" . utcToLocalTime jst

formatDay :: Day -> String
formatDay = formatTime defaultTimeLocale "%Y年%-m月%-d日"

logComposer :: Text -> Maybe Text -> Widget
logComposer draft composerError = $(widgetFile "_log-composer")

logEntryWidget :: LogItem -> Widget
logEntryWidget item = $(widgetFile "_log-entry")

logDaysWidget :: [LogDay] -> Widget
logDaysWidget days = $(widgetFile "_log-days")
