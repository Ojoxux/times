{-# LANGUAGE NoImplicitPrelude #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE TypeFamilies #-}
module Handler.Post where

import Import
import Data.Text (strip)
import Handler.Widgets (postWidget)
import Model.Timeline (ThreadView(..), TimelineItem(..))
import qualified Service.Allowlist as Allowlist
import qualified Service.Posting as Posting
import qualified Service.Timeline as Timeline

-- | スレッドを表示する。
--
--   返信の ID を渡されてもルートのスレッドを返す（Service 側で読み替える）。
--   返信の URL を直接開いても会話全体が見えるようにするため。
getPostR :: PostId -> Handler Html
getPostR pid = do
    uid  <- requireAuthId
    pool <- getsYesod appConnPool
    mTv  <- liftIO (Timeline.thread pool uid pid)
    tv   <- maybe notFound pure mTv
    canPost <- liftIO (Allowlist.isAuthorUser pool uid)
    defaultLayout $ do
        setTitle "スレッド"
        $(widgetFile "thread")

-- | 返信を作る。
--
--   深さ1段固定は Service.Posting.reply が担保する。
--   ここでは本文の検証だけを行う。
postReplyR :: PostId -> Handler Html
postReplyR pid = do
    uid  <- requireAuthId
    body <- runInputPost (ireq textField "body")

    let trimmed = strip body
    when (null trimmed) (redirect (PostR pid))

    pool <- getsYesod appConnPool
    _    <- liftIO (Posting.reply pool uid pid trimmed)
    redirect (PostR pid)

-- | 投稿を論理削除する。
--
--   レコードは残す。返信がぶら下がった親を物理削除すると孤児が出るため。
postDeleteR :: PostId -> Handler Html
postDeleteR pid = do
    _    <- requireAuthId
    pool <- getsYesod appConnPool
    liftIO (Posting.softDelete pool pid)
    redirect HomeR
