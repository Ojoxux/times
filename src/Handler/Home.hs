{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE NoImplicitPrelude #-}

module Handler.Home where

import qualified Data.Text as T
import Database.Persist.Sql (toSqlKey)
import Handler.LogWidgets (entryIdText, formatDay, formatEntryId, logBeforeFragment, logComposer, logDaysWidget, logDomId)
import Import
import Model.Log (LogDay, LogItem (..), oldestId)
import qualified Service.Log as Log
import Support.Command (Command (..), CommandError (..), parseInput)
import Support.Theme (themeName, themeSessionKey, toggleTheme)
import Support.Time (jstDay)

{- | 初期画面で取る件数。

  日境界で切らずにちょうどこの件数を取る。足りない分は無限スクロールで辿る。

  IRC 行は単一行なら約30px。100件で約3000pxになり、変更前のカード型
  20件（実測3288px）と同程度のページ長になるため100件とする。

  DB 側は制約にならないことは確認済み。2万件に対して n=1000 でも
  取得時間は計測下限を下回った（主キーの降順 + LIMIT なので当然）。
-}
initialLimit :: Int
initialLimit = 100

-- | 「もっと読む」1回あたりの取得件数。initialLimit と同じ考え方で決める。
olderChunkLimit :: Int
olderChunkLimit = 50

{- | 直近 initialLimit 件のログを古い順に返す。

  過去分は getLogBeforeR が断片で返すので、ここは常にレイアウト込みで返す。
-}
getHomeR :: Handler Html
getHomeR = do
    _ <- requireAuthId
    pool <- getsYesod appConnPool
    days <- liftIO (Log.recent pool initialLimit)
    timelinePage Nothing Nothing days "" Nothing

{- | 投稿番号のパーマリンク。

  対象と同じ JST の日のログを通常画面で描画し、対象行を印付けする。
  スクロールと一時的な強調はブラウザー側がこの印を使って行う。
-}
getLogR :: LogEntryId -> Handler Html
getLogR entryId = do
    _ <- requireAuthId
    pool <- getsYesod appConnPool
    found <- liftIO (Log.dayOf pool entryId)
    case found of
        Nothing -> notFound
        Just (day, days) -> timelinePage (Just day) (Just entryId) days "" Nothing

{- | 無限スクロールで過去分を取得する。

  cursor は現在表示中の最古の投稿番号。cursor 自身の日付と、取得した
  断片の末尾の日付を比べて、継ぎ目に Day changed を挟むかを決める。

  htmx が差し込むので、レイアウトは通さず断片だけを返す。
-}
getLogBeforeR :: LogEntryId -> Handler Html
getLogBeforeR cursor = do
    _ <- requireAuthId
    pool <- getsYesod appConnPool
    found <- liftIO (Log.find pool cursor)
    case found of
        Nothing -> notFound
        Just cursorItem -> do
            limit <- fromMaybe olderChunkLimit <$> runInputGet (iopt intField "limit")
            older <- liftIO (Log.olderThan pool cursor limit)
            let currentOldestDay = jstDay (liCreatedAt cursorItem)
            pc <- widgetToPageContent (logBeforeFragment older currentOldestDay)
            withUrlRenderer (pageBody pc)

{- | ログを描画する。

  投稿の失敗時にも同じ画面を出すため、getHomeR と postHomeR で共有する。
  失敗時はリダイレクトしない。リダイレクトすると書いた本文が失われる。
-}
timelinePage :: Maybe Day -> Maybe LogEntryId -> [LogDay] -> Text -> Maybe Text -> Handler Html
timelinePage date targetId days draft composerError = do
    -- 認証成功のフラッシュは、画面上部の通知ではなくログ末尾の通知行にする。
    -- 体裁は Day changed と同じで、発言の列には載せない（発言ではないため）。
    -- getMessage は読み出すと消えるため、defaultLayout 側では重複表示されない。
    timelineMessage <- getMessage
    let oldestCursorText = entryIdText <$> oldestId days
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
        Right (Delete n) -> do
            -- 確認は挟まない。消しすぎても書き直せば済むので、
            -- 確認画面へ移る手間のほうを重く見る。
            -- 戻り先はパーマリンクにする。最新画面は直近 initialLimit 件しか
            -- 描かないので、それより古い行を消すと /#log-N では行が見つからない。
            let entryId = toSqlKey n
            erased <- liftIO (Log.erase pool entryId)
            if erased
                then redirect (LogR entryId)
                else renderToday raw (Just (missing entryId))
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
        messageFor InvalidNumber = "番号は数字で指定する"
        messageFor InvalidTheme = "テーマは dark か light を指定する"

-- | 最新画面の作成した行へ移動する。fragment はサーバーへ送られない。
redirectToEntry :: LogEntryId -> Handler Html
redirectToEntry entryId = do
    render <- getUrlRender
    redirect (render HomeR <> "#" <> logDomId entryId)
