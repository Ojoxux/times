{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE NoImplicitPrelude #-}

{- | Handler 間で共有する Widget。

  reactionsWidget は初回のページ描画と htmx の部分更新の両方から使う。
  別々のテンプレートにすると、片方だけ直して表示がずれる。
-}
module Handler.Widgets
    ( reactionsWidget
    , postWidget
    , timelineDaysWidget
    , timelineChunkWidget
    , archiveWidget
    , Composer (..)
    , composerWidget
    , newPostComposer
    , editComposerWidget
    , formatIso
    , formatJst
    , formatDay
    , formatDayOfMonth
    ) where

import Data.Time (addDays, utcToLocalTime)
import Import
import Model.Archive
    ( ArchiveDay (..)
    , ArchiveMonth (..)
    , ArchiveYear (..)
    , monthCursor
    , openMonth
    , openYear
    )
import Model.Reaction (ReactionSummary (..))
import Model.Timeline (DayGroup (..), TimelineItem (..), TimelinePage (..))
import Support.Emoji (Emoji, emojiText)
import Support.PlainText (renderPlainText)
import Support.Time (jst)

{- | htmx の hx-vals に渡す JSON。
  絵文字はクエリ文字列ではなく POST 本文で送る。
-}
emojiVals :: Emoji -> Text
emojiVals e = concat ["{\"emoji\": \"", emojiText e, "\"}"]

-- | 機械可読な時刻（<time datetime=...> 用）
formatIso :: UTCTime -> String
formatIso = formatTime defaultTimeLocale "%Y-%m-%dT%H:%M:%SZ"

{- | 表示用の時刻。DB は UTC で持つので JST に直す。
  JST の定義は Support.Time に一元化する（日付の切り分けと同じ基準を使う）。
-}
formatJst :: UTCTime -> String
formatJst = formatTime defaultTimeLocale "%Y-%m-%d %H:%M" . utcToLocalTime jst

reactionsWidget :: PostId -> [ReactionSummary] -> Widget
reactionsWidget postId summaries = $(widgetFile "_reactions")

-- | 日付セパレータの表示。"2026年8月5日" のように 0 埋めしない
formatDay :: Day -> String
formatDay = formatTime defaultTimeLocale "%Y年%-m月%-d日"

-- | アーカイブの日ツリーでの表示。"17日" のように 0 埋めしない
formatDayOfMonth :: Day -> String
formatDayOfMonth = formatTime defaultTimeLocale "%-d日"

{- | isAuthor は投稿者本人にだけ編集・削除を出すためのフラグ。
  実際の権限判定は policyFor が行うので、これは表示の制御のみ。
-}
postWidget :: Bool -> TimelineItem -> Widget
postWidget isAuthor item = $(widgetFile "_post")

{- | 日グループだけを描く。「もっと読む」は含まない。

  トップ（今日だけ、ボタン無し）と過去（塊＋ボタン）の両方から使う。
-}
timelineDaysWidget :: Bool -> TimelinePage -> Widget
timelineDaysWidget isAuthor page = $(widgetFile "_timeline-days")

{- | タイムラインの1塊。日グループと「もっと読む」ボタン。

  初回のページ描画と htmx の追記の両方から使う。
  別々のテンプレートにすると、片方だけ直して表示がずれる。
-}
timelineChunkWidget :: Bool -> TimelinePage -> Widget
timelineChunkWidget isAuthor page = $(widgetFile "_timeline-chunk")

{- | 年月のツリー。

  開閉は details/summary に任せる。JS を足さずに済み、キーボードでも操作できる。
  サーバが決めるのは初期状態（いま見ている位置の年を開く）だけ。
  月のクリックは全画面遷移なので、遷移後にどの年が開いているかを
  サーバが決められることに意味がある。

  date は「日を選んで見ている」ときの exact な位置、before はページング中の
  カーソル。両方渡すのは、日リンクの aria-current が date とのちょうど一致を、
  月リンクの aria-current が before とのちょうど一致を見るため
  （片方に寄せると他方の判定が失われる）。
-}
archiveWidget :: Maybe Day -> Maybe Day -> [ArchiveYear] -> Widget
archiveWidget date before years = $(widgetFile "_archive")
    where
        -- before は「その日より前」を表す排他的カーソルなので、
        -- date をその位置に合わせるには翌日にする必要がある
        -- （Model.Archive の openYear/openMonth と同じ理屈。dayCursor は
        -- ArchiveDay を受け取る関数なので、生の Day である date には使えない）
        openAt = case date of
            Just d -> Just (addDays 1 d)
            Nothing -> before
        opened = openYear openAt years
        openedMonth = openMonth openAt

{- | コンポーザの見た目を決める値。

  引数を並べると呼び出し側で順序を間違えても型が通ってしまうので、
  レコードにして名前で対応させる。
-}
data Composer = Composer
    { cAction :: Route App
    -- ^ 送信先
    , cBody :: Text
    -- ^ 初期本文。新規なら空
    , cSubmit :: Text
    -- ^ 送信ボタンの文言
    , cInline :: Maybe PostId
    {- ^ Just pid ならインライン編集。送信も取消も htmx で行い、
    closest .post を outerHTML で差し替える。
    Nothing なら通常のフォーム送信（新規投稿。POST 後に全画面遷移する）。
    -}
    }

{- | Markdown のエディタ。新規投稿と編集の両方から使う。

  1ページに複数置かれうる（タイムラインの上部と、編集中の投稿の中）。
  そのため id を持たせず、プレビューの宛先も相対セレクタで指す。
-}
composerWidget :: Composer -> Widget
composerWidget composer = $(widgetFile "_composer")

-- | タイムライン上部の新規投稿フォーム
newPostComposer :: Widget
newPostComposer =
    composerWidget
        Composer
            { cAction = HomeR
            , cBody = ""
            , cSubmit = "投稿"
            , cInline = Nothing
            }

{- | 編集フォームの断片。投稿アイテムと同じ器に入れて差し替える。

  レコードの構築はテンプレート側に書かない。hamlet の ^{...} は波括弧の
  対応で範囲を決めるため、レコード構文の {} を中に置くと解釈が壊れうる。
-}
editComposerWidget :: PostId -> Text -> Widget
editComposerWidget pid body = $(widgetFile "_post-edit")
    where
        composer =
            Composer
                { cAction = EditR pid
                , cBody = body
                , cSubmit = "保存"
                , cInline = Just pid
                }
