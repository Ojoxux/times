{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE NoImplicitPrelude #-}

module Handler.Home where

import qualified Data.Text as T
import Database.Persist.Sql (toSqlKey)
import Handler.LogWidgets (formatDay, formatEntryId, logComposer, logDaysWidget)
import Import
import Model.Log (LogDay)
import qualified Service.Log as Log
import Support.Command (Command (..), CommandError (..), parseInput)

{- | 初期画面で取る件数。暫定値。

  日境界で切らずにちょうどこの件数を取る。足りない分は /date で辿る。

  何件が適切かは1行の高さで決まる。今はカード型で1件 135px あるが、
  IRC 形式の行へ変える PR でここが 1/4 ほどに縮む。捨てる予定の
  レイアウトを測って決めても意味がないので、その PR で実測して決める。

  DB 側は制約にならないことは確認済み。2万件に対して n=1000 でも
  取得時間は計測下限を下回った（主キーの降順 + LIMIT なので当然）。
-}
initialLimit :: Int
initialLimit = 20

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
    timelinePage date days "" Nothing

{- | ログを描画する。

  投稿の失敗時にも同じ画面を出すため、getHomeR と postHomeR で共有する。
  失敗時はリダイレクトしない。リダイレクトすると書いた本文が失われる。
-}
timelinePage :: Maybe Day -> [LogDay] -> Text -> Maybe Text -> Handler Html
timelinePage date days draft composerError =
    defaultLayout $ do
        setTitle "times_ojoxux"
        $(widgetFile "log-timeline")

-- | 最新のログを、入力欄の状態を指定して描画する。
renderToday :: Text -> Maybe Text -> Handler Html
renderToday draft composerError = do
    pool <- getsYesod appConnPool
    days <- liftIO (Log.recent pool initialLimit)
    timelinePage Nothing days draft composerError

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
        Right (Navigate day) ->
            redirect ((HomeR, [("date", toPathPiece day)]) :: (Route App, [(Text, Text)]))
        Right (ConfirmDelete n) -> do
            let entryId = toSqlKey n
            found <- liftIO (Log.find pool entryId)
            case found of
                Nothing -> renderToday raw (Just (missing entryId))
                Just _ -> redirect (DeleteR entryId)
        Right (Append body Nothing) -> do
            _ <- liftIO (Log.create pool body Nothing)
            redirect HomeR
        Right (Append body (Just n)) -> do
            let entryId = toSqlKey n
            found <- liftIO (Log.find pool entryId)
            case found of
                Nothing -> renderToday raw (Just (missing entryId))
                Just _ -> do
                    _ <- liftIO (Log.create pool body (Just entryId))
                    redirect HomeR
    where
        missing entryId = T.pack (formatEntryId entryId) <> " は存在しません"

        messageFor EmptyBody = "本文がありません"
        messageFor InvalidDate = "日付は YYYY-MM-DD で指定する"
        messageFor InvalidNumber = "番号は数字で指定する"
