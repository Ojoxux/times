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
    , logChunkWidget
    , archiveWidget
    , formatEntryId
    , formatReference
    , formatIso
    , formatJst
    , formatDay
    , formatDayOfMonth
    ) where

import Data.Time (addDays, utcToLocalTime)
import Database.Persist.Sql (fromSqlKey)
import Import
import Model.Archive
    ( ArchiveDay (..)
    , ArchiveMonth (..)
    , ArchiveYear (..)
    , monthCursor
    , openMonth
    , openYear
    )
import Model.Log (LogDay (..), LogItem (..), LogPage (..))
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

formatDayOfMonth :: Day -> String
formatDayOfMonth = formatTime defaultTimeLocale "%-d日"

logComposer :: Text -> Maybe Text -> Widget
logComposer draft composerError = $(widgetFile "_log-composer")

logEntryWidget :: LogItem -> Widget
logEntryWidget item = $(widgetFile "_log-entry")

logDaysWidget :: LogPage -> Widget
logDaysWidget page = $(widgetFile "_log-days")

logChunkWidget :: LogPage -> Widget
logChunkWidget page = $(widgetFile "_log-chunk")

archiveWidget :: Maybe Day -> Maybe Day -> [ArchiveYear] -> Widget
archiveWidget date before years = $(widgetFile "_archive")
    where
        openAt = case date of
            Just day -> Just (addDays 1 day)
            Nothing -> before
        opened = openYear openAt years
        openedMonth = openMonth openAt
