{-# LANGUAGE NoImplicitPrelude #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE TypeFamilies #-}
module Handler.Home where

import Import
import Data.Text (strip)
import Handler.Widgets (postWidget)
import Model.Timeline (DayGroup(..), TimelinePage(..))
import qualified Service.Allowlist as Allowlist
import qualified Service.Posting as Posting
import qualified Service.Timeline as Timeline

-- | 1回に返す最小件数。
--   日境界で切り上げるので、実際にはこれ以上返ることがある。
chunkSize :: Int
chunkSize = 20

getHomeR :: Handler Html
getHomeR = do
    uid     <- requireAuthId
    pool    <- getsYesod appConnPool
    page    <- liftIO (Timeline.timeline pool uid Nothing chunkSize)
    let items = concatMap dgItems (tpGroups page)
    canPost <- liftIO (Allowlist.isAuthorUser pool uid)
    defaultLayout $ do
        setTitle "times_ojoxux"
        $(widgetFile "timeline")

composerWidget :: Widget
composerWidget = $(widgetFile "_composer")

-- | 新しい投稿を作る。
--
--   本文の検証は Handler の責務とする。Service は「誰が呼んだか」も
--   「入力が妥当か」も判断せず、渡されたものを保存する。
postHomeR :: Handler Html
postHomeR = do
    uid  <- requireAuthId
    body <- runInputPost (ireq textField "body")

    -- 空白だけの投稿を弾く。strip してから判定しないと
    -- 改行やスペースだけの投稿が通ってしまう。
    let trimmed = strip body
    when (null trimmed) (redirect HomeR)

    pool <- getsYesod appConnPool
    _    <- liftIO (Posting.create pool uid trimmed)
    redirect HomeR
