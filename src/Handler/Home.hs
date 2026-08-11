{-# LANGUAGE NoImplicitPrelude #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE TypeFamilies #-}
module Handler.Home where

import Import
import Handler.Widgets (postWidget)
import qualified Service.Allowlist as Allowlist
import qualified Service.Timeline as Timeline

-- | タイムラインの表示件数。
--   ページングは入れていないので、当面はこの固定値で足りる。
timelineLimit :: Int
timelineLimit = 50

getHomeR :: Handler Html
getHomeR = do
    uid     <- requireAuthId
    pool    <- getsYesod appConnPool
    items   <- liftIO (Timeline.timeline pool uid timelineLimit)
    canPost <- liftIO (Allowlist.isAuthorUser pool uid)
    defaultLayout $ do
        setTitle "times"
        $(widgetFile "timeline")

-- | feat/composer で投稿フォームに置き換える。
composerWidget :: Widget
composerWidget = mempty

-- | feat/composer で投稿処理に置き換える。
postHomeR :: Handler Html
postHomeR = redirect HomeR
