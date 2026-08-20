{-# LANGUAGE NoImplicitPrelude #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE TypeFamilies #-}

-- | Handler 間で共有する Widget。
--
--   reactionsWidget は初回のページ描画と htmx の部分更新の両方から使う。
--   別々のテンプレートにすると、片方だけ直して表示がずれる。
module Handler.Widgets
    ( reactionsWidget
    , postWidget
    , timelineChunkWidget
    , archiveWidget
    , formatIso
    , formatJst
    , formatDay
    ) where

import Import
import Data.Time (utcToLocalTime)
import Model.Reaction (ReactionSummary(..))
import Model.Archive (ArchiveMonth(..), ArchiveYear(..), monthCursor, openYear)
import Model.Timeline (DayGroup(..), TimelineItem(..), TimelinePage(..))
import Support.Emoji (Emoji, emojiText)
import Support.Markdown (renderMarkdown)
import Support.Time (jst)

-- | htmx の hx-vals に渡す JSON。
--   絵文字はクエリ文字列ではなく POST 本文で送る。
emojiVals :: Emoji -> Text
emojiVals e = concat ["{\"emoji\": \"", emojiText e, "\"}"]

-- | 機械可読な時刻（<time datetime=...> 用）
formatIso :: UTCTime -> String
formatIso = formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ"

-- | 表示用の時刻。DB は UTC で持つので JST に直す。
--   JST の定義は Support.Time に一元化する（日付の切り分けと同じ基準を使う）。
formatJst :: UTCTime -> String
formatJst = formatTime defaultTimeLocale "%Y-%m-%d %H:%M" . utcToLocalTime jst

reactionsWidget :: PostId -> [ReactionSummary] -> Widget
reactionsWidget postId summaries = $(widgetFile "_reactions")

-- | 日付セパレータの表示。"2026年8月5日" のように 0 埋めしない
formatDay :: Day -> String
formatDay = formatTime defaultTimeLocale "%Y年%-m月%-d日"

-- | canDelete は投稿者本人にだけ削除ボタンを出すためのフラグ。
--   実際の権限判定は policyFor が行うので、これは表示の制御のみ。
postWidget :: Bool -> TimelineItem -> Widget
postWidget canDelete item = $(widgetFile "_post")

-- | タイムラインの1塊。日グループと「もっと読む」ボタン。
--
--   初回のページ描画と htmx の追記の両方から使う。
--   別々のテンプレートにすると、片方だけ直して表示がずれる。
timelineChunkWidget :: Bool -> TimelinePage -> Widget
timelineChunkWidget canDelete page = $(widgetFile "_timeline-chunk")

-- | 年月のツリー。
--
--   開閉は details/summary に任せる。JS を足さずに済み、キーボードでも操作できる。
--   サーバが決めるのは初期状態（いま見ている位置の年を開く）だけ。
--   月のクリックは全画面遷移なので、遷移後にどの年が開いているかを
--   サーバが決められることに意味がある。
archiveWidget :: Maybe Day -> [ArchiveYear] -> Widget
archiveWidget before years = $(widgetFile "_archive")
  where
    opened = openYear before years
