{-# LANGUAGE NoImplicitPrelude #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE TypeFamilies #-}
module Handler.Reaction where

import Import
import Handler.Widgets (reactionsWidget)
import Support.Emoji (parseEmoji)
import qualified Service.Reacting as Reacting

-- | リアクションをトグルし、更新後のボタン群だけを返す。
--
--   htmx が hx-swap="outerHTML" で該当要素を差し替えるので、
--   defaultLayout を通さず HTML 断片だけを返す。
--   ページ全体を返すと <html> ごと差し込まれて壊れる。
--
--   タイムラインの初回描画と同じ reactionsWidget を使う。別のテンプレートに
--   すると、片方だけ直したときに表示がずれる。
--
--   絵文字は parseEmoji を通す。Emoji 型の値は検証済みのものしか
--   存在しないので、Service 側での再検証は不要になる。
postReactR :: PostId -> Handler Html
postReactR postId = do
    uid   <- requireAuthId
    raw   <- runInputPost (ireq textField "emoji")
    emoji <- maybe (invalidArgs ["不正な絵文字です"]) pure (parseEmoji raw)

    pool      <- getsYesod appConnPool
    summaries <- liftIO (Reacting.toggle pool postId uid emoji)

    pc <- widgetToPageContent (reactionsWidget postId summaries)
    withUrlRenderer (pageBody pc)
