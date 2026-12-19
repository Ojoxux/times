{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE NoImplicitPrelude #-}

module Handler.Home where

import qualified Data.Text as T
import Database.Persist.Sql (toSqlKey)
import Handler.LogWidgets (entryIdText, formatEntryId, logAppendFragment, logBeforeFragment, logComposer, logDaysWidget, logDomId)
import Import
import Model.Log (LogDay, LogItem (..), oldestId)
import qualified Service.Ask as Ask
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
    timelinePage days "" Nothing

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
timelinePage :: [LogDay] -> Text -> Maybe Text -> Handler Html
timelinePage days draft composerError = do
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
    htmx <- isHtmxRequest
    if htmx
        then do
            addHeader "HX-Retarget" "#composer-error"
            addHeader "HX-Reswap" "innerHTML"
            withUrlRenderer
                [hamlet|$maybe message <- composerError
    <p .composer-error>#{message}
|]
        else do
            pool <- getsYesod appConnPool
            days <- liftIO (Log.recent pool initialLimit)
            timelinePage days draft composerError

{- | 入力欄の内容を解釈して実行する。

  書式の検証は Support.Command が行う。番号が実在するかは DB の問いなので
  ここで Service 経由で確かめる。Handler から SQL は書かない。
-}
postHomeR :: Handler Html
postHomeR = do
    _ <- requireAuthId
    raw <- fromMaybe "" <$> lookupPostParam "body"
    pool <- getsYesod appConnPool

    case parseInput raw of
        Left err -> renderToday raw (Just (messageFor err))
        Right (SetTheme mt) -> do
            current <- currentTheme
            let next = fromMaybe (toggleTheme current) mt
            setSession themeSessionKey (themeName next)
            redirectForRequest HomeR
        Right Logout ->
            -- clearCreds はログインセッション（credsKey）だけを消す。
            -- テーマなど他のセッション値は残るので、失われるのはログインだけ。
            clearCreds False >> redirectForRequest HomeR
        Right (Delete n) -> do
            -- 確認は挟まない。消しすぎても書き直せば済むので、
            -- 確認画面へ移る手間のほうを重く見る。
            -- 戻り先は最新画面の末尾。消すのはたいてい直近の行で、入力欄の
            -- 近くに見えている。消した行へ移すと、最新画面に描かれていない
            -- 古い行で行き先を失う。
            let entryId = toSqlKey n
            erased <- liftIO (Log.erase pool entryId)
            if erased
                then redirectForRequest HomeR
                else renderToday raw (Just (missing entryId))
        Right (Ask question) -> do
            runModel <- getsYesod appRunModel
            case runModel of
                Nothing -> renderToday raw (Just "この環境では /ask を使えない")
                Just run -> do
                    result <- liftIO (Ask.ask run pool question)
                    case result of
                        Left reason -> renderToday raw (Just ("AI の回答を得られなかった: " <> reason))
                        Right (questionId, answerId) -> respondWithEntries [questionId] answerId
        Right (Append body Nothing) -> do
            entryId <- liftIO (Log.create pool body Nothing)
            respondWithEntry entryId
        Right (Append body (Just n)) -> do
            let entryId = toSqlKey n
            found <- liftIO (Log.find pool entryId)
            case found of
                Nothing -> renderToday raw (Just (missing entryId))
                Just _ -> do
                    createdId <- liftIO (Log.create pool body (Just entryId))
                    respondWithEntry createdId
    where
        missing entryId = T.pack (formatEntryId entryId) <> " は存在しません"

        messageFor EmptyBody = "本文がありません"
        messageFor InvalidNumber = "番号は数字で指定する"
        messageFor InvalidTheme = "テーマは dark か light を指定する"

respondWithEntry :: LogEntryId -> Handler Html
respondWithEntry = respondWithEntries []

-- | 追加した行を番号順に返す。画面は最後の行へ移る。
respondWithEntries :: [LogEntryId] -> LogEntryId -> Handler Html
respondWithEntries earlier entryId = do
    htmx <- isHtmxRequest
    if htmx
        then do
            pool <- getsYesod appConnPool
            items <- forM (earlier <> [entryId]) $ \i ->
                liftIO (Log.find pool i) >>= maybe notFound pure
            previousDay <- lookupPostParam "last-day"
            addHeader "X-Log-Id" (logDomId entryId)
            pc <- widgetToPageContent (logAppendFragment items previousDay)
            withUrlRenderer (pageBody pc)
        else redirectToEntry entryId

-- | 最新画面の作成した行へ移動する。fragment はサーバーへ送られない。
redirectToEntry :: LogEntryId -> Handler Html
redirectToEntry entryId = do
    render <- getUrlRender
    redirect (render HomeR <> "#" <> logDomId entryId)
