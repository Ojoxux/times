{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE NoImplicitPrelude #-}

module Handler.Home where

import qualified Data.Text as T
import Database.Persist.Sql (toSqlKey)
import Handler.LogWidgets (formatDay, formatEntryId, logComposer, logDaysWidget, logDomId)
import Import
import Model.Log (LogDay, LogItem (..))
import qualified Service.Log as Log
import Support.Command (Command (..), CommandError (..), commandHelp, parseInput)
import Support.Theme (themeName, themeSessionKey, toggleTheme)
import Support.Time (jstDay)

{- | 初期画面で取る件数。

  日境界で切らずにちょうどこの件数を取る。足りない分は /date で辿る。

  IRC 行は単一行なら約30px。100件で約3000pxになり、変更前のカード型
  20件（実測3288px）と同程度のページ長になるため100件とする。

  DB 側は制約にならないことは確認済み。2万件に対して n=1000 でも
  取得時間は計測下限を下回った（主キーの降順 + LIMIT なので当然）。
-}
initialLimit :: Int
initialLimit = 100

{- | ログを返す。

  date が付いていればその日だけを、無ければ直近 initialLimit 件を
  古い順に返す。

  before とカーソルは廃止した。過去へ移動する導線は /date に一本化する
  （設計書「日付への移動」）。htmx の断片追記も併せて廃止したので、
  ここは常にレイアウト込みで返す。
-}
getHomeR :: Handler Html
getHomeR = do
    _ <- requireAuthId
    pool <- getsYesod appConnPool
    date <- runInputGet (iopt dayField "date")
    days <- liftIO $ case date of
        Just d -> Log.onDay pool d
        Nothing -> Log.recent pool initialLimit
    timelinePage date Nothing days "" Nothing

{- | 投稿番号のパーマリンク。

  対象と同じ JST の日のログを通常画面で描画し、対象行を印付けする。
  スクロールと一時的な強調はブラウザー側がこの印を使って行う。
-}
getLogR :: LogEntryId -> Handler Html
getLogR entryId = do
    _ <- requireAuthId
    pool <- getsYesod appConnPool
    found <- liftIO (Log.find pool entryId)
    case found of
        Nothing -> notFound
        Just item -> do
            let day = jstDay (liCreatedAt item)
            days <- liftIO (Log.onDay pool day)
            timelinePage (Just day) (Just entryId) days "" Nothing

{- | ログを描画する。

  投稿の失敗時にも同じ画面を出すため、getHomeR と postHomeR で共有する。
  失敗時はリダイレクトしない。リダイレクトすると書いた本文が失われる。
-}
timelinePage :: Maybe Day -> Maybe LogEntryId -> [LogDay] -> Text -> Maybe Text -> Handler Html
timelinePage date targetId days draft composerError = do
    -- 認証成功のフラッシュは、画面上部の通知ではなくログ末尾の system 行にする。
    -- getMessage は読み出すと消えるため、defaultLayout 側では重複表示されない。
    timelineMessage <- getMessage
    defaultLayout $ do
        setTitle "times_ojoxux"
        $(widgetFile "log-timeline")

-- | 最新のログを、入力欄の状態を指定して描画する。
renderToday :: Text -> Maybe Text -> Handler Html
renderToday draft composerError = do
    pool <- getsYesod appConnPool
    days <- liftIO (Log.recent pool initialLimit)
    timelinePage Nothing Nothing days draft composerError

{- | 入力欄の内容を解釈して実行する。

  書式の検証は Support.Command が行う。番号が実在するかは DB の問いなので
  ここで Service 経由で確かめる。Handler から SQL は書かない。
-}
postHomeR :: Handler Html
postHomeR = do
    _ <- requireAuthId
    raw <- runInputPost (ireq textField "body")
    pool <- getsYesod appConnPool

    case parseInput raw of
        Left err -> renderToday raw (Just (messageFor err))
        Right (Navigate (Just day)) ->
            redirect ((HomeR, [("date", toPathPiece day)]) :: (Route App, [(Text, Text)]))
        Right (Navigate Nothing) ->
            redirect HomeR
        Right (SetTheme mt) -> do
            current <- currentTheme
            let next = fromMaybe (toggleTheme current) mt
            setSession themeSessionKey (themeName next)
            redirect HomeR
        Right Logout ->
            -- clearCreds はログインセッション（credsKey）だけを消す。
            -- テーマなど他のセッション値は残るので、失われるのはログインだけ。
            -- clearCreds は必ず例外でリダイレクトして抜けるため後続には
            -- 来ないが、型を Handler Html に合わせるため redirect を続ける。
            clearCreds True >> redirect HomeR
        Right Help -> do
            setMessage (toHtml commandHelp)
            redirect HomeR
        Right (ConfirmDelete n) -> do
            let entryId = toSqlKey n
            found <- liftIO (Log.find pool entryId)
            case found of
                Nothing -> renderToday raw (Just (missing entryId))
                Just _ -> redirect (DeleteR entryId)
        Right (Append body Nothing) -> do
            entryId <- liftIO (Log.create pool body Nothing)
            redirectToEntry entryId
        Right (Append body (Just n)) -> do
            let entryId = toSqlKey n
            found <- liftIO (Log.find pool entryId)
            case found of
                Nothing -> renderToday raw (Just (missing entryId))
                Just _ -> do
                    createdId <- liftIO (Log.create pool body (Just entryId))
                    redirectToEntry createdId
    where
        missing entryId = T.pack (formatEntryId entryId) <> " は存在しません"

        messageFor EmptyBody = "本文がありません"
        messageFor InvalidDate = "日付は YYYY-MM-DD で指定する"
        messageFor InvalidNumber = "番号は数字で指定する"
        messageFor InvalidTheme = "テーマは dark か light を指定する"

-- | 最新画面の作成した行へ移動する。fragment はサーバーへ送られない。
redirectToEntry :: LogEntryId -> Handler Html
redirectToEntry entryId = do
    render <- getUrlRender
    redirect (render HomeR <> "#" <> logDomId entryId)
