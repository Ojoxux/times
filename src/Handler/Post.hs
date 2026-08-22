{-# LANGUAGE NoImplicitPrelude #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE TypeFamilies #-}
module Handler.Post where

import Import
import Data.Text (strip)
import Handler.Widgets (editComposerWidget, postWidget)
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

-- | 投稿アイテム1件の断片を返す。
--
--   編集のキャンセルと保存後に、サーバが描いたものを取り直して差し戻す。
--   クライアントに元の HTML を保持させるより、表示のずれが起きない。
renderItem :: PostId -> Handler Html
renderItem pid = do
    uid  <- requireAuthId
    pool <- getsYesod appConnPool
    mIt  <- liftIO (Timeline.item pool uid pid)
    it   <- maybe notFound pure mIt
    isAuthor <- liftIO (Allowlist.isAuthorUser pool uid)
    pc <- widgetToPageContent (postWidget isAuthor it)
    withUrlRenderer (pageBody pc)

getItemR :: PostId -> Handler Html
getItemR = renderItem

-- | 編集フォームを返す。投稿アイテムと差し替わる
getEditR :: PostId -> Handler Html
getEditR pid = do
    uid  <- requireAuthId
    pool <- getsYesod appConnPool
    mIt  <- liftIO (Timeline.item pool uid pid)
    it   <- maybe notFound pure mIt
    -- 削除済みは編集させない。表示側でもボタンを出していないが、
    -- URL を直接叩かれる経路を塞ぐ
    when (tiDeleted it) notFound
    pc <- widgetToPageContent (editComposerWidget pid (tiBody it))
    withUrlRenderer (pageBody pc)

-- | 本文を保存し、更新後の投稿アイテムを返す。
--
--   本文の検証は Handler の責務とする（postHomeR / postReplyR と同じ）。
--   Service は入力の妥当性を判断しない。
--
--   失敗時は 2xx 以外を返すので htmx は差し替えを行わず、編集フォームが残る。
--   利用者から見ると「保存を押しても何も起きない」ので無言の失敗になるが、
--   投稿者1人の times で空本文の保存は誤操作に近いため、この段階では許容する。
postEditR :: PostId -> Handler Html
postEditR pid = do
    uid  <- requireAuthId
    body <- runInputPost (ireq textField "body")

    let trimmed = strip body
    when (null trimmed) (invalidArgs ["本文が空です"])

    pool <- getsYesod appConnPool
    r    <- liftIO (Posting.edit pool uid pid trimmed)
    -- 失敗の理由はクライアントに出さない
    when (r /= Posting.Edited) notFound
    renderItem pid
