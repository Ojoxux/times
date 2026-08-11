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
    , formatIso
    , formatJst
    ) where

import Import
import Data.Time (UTCTime, addUTCTime, defaultTimeLocale, formatTime)
import Model.Reaction (ReactionSummary(..))
import Model.Timeline (TimelineItem(..))
import Support.Emoji (Emoji, emojiText)
import Support.Markdown (renderMarkdown)

-- | htmx の hx-vals に渡す JSON。
--   絵文字はクエリ文字列ではなく POST 本文で送る。
emojiVals :: Emoji -> Text
emojiVals e = concat ["{\"emoji\": \"", emojiText e, "\"}"]

-- | 機械可読な時刻（<time datetime=...> 用）
formatIso :: UTCTime -> String
formatIso = formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ"

-- | 表示用の時刻。DB は UTC で持つので JST に直す。
--   個人 times なので閲覧者のタイムゾーンは考慮せず JST 固定にする。
formatJst :: UTCTime -> String
formatJst = formatTime defaultTimeLocale "%Y-%m-%d %H:%M" . addUTCTime (9 * 3600)

reactionsWidget :: PostId -> [ReactionSummary] -> Widget
reactionsWidget postId summaries = $(widgetFile "_reactions")

-- | canDelete は投稿者本人にだけ削除ボタンを出すためのフラグ。
--   実際の権限判定は policyFor が行うので、これは表示の制御のみ。
postWidget :: Bool -> TimelineItem -> Widget
postWidget canDelete item = $(widgetFile "_post")
