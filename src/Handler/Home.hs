{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE NoImplicitPrelude #-}

module Handler.Home where

import qualified Data.Text as T
import Database.Persist.Sql (toSqlKey)
import Handler.LogWidgets (archiveWidget, formatEntryId, logChunkWidget, logComposer, logDaysWidget)
import Import
import Model.Archive (ArchiveYear)
import Model.Log (LogPage (..))
import qualified Service.Archive as Archive
import qualified Service.Log as Log
import Support.Command (Command (..), CommandError (..), parseInput)
import Support.Time (jstDay)

{- | 1回に返す最小件数。
  日境界で切り上げるので、実際にはこれ以上返ることがある。
-}
chunkSize :: Int
chunkSize = 20

{- | タイムラインを返す。

  before は「その日より前」を意味するカーソル（指定した日は含まない）。
  Nothing（トップ）は「今日書いた分」だけを返す。過去はサイドバーの
  アーカイブから before 付きで辿る。

  date はアーカイブで特定の日を選んだときの exact な指定で、その日だけを
  返す（before のような「以前」の範囲ではない）。date と before が両方
  付いた場合は date を優先する。

  htmx からの要求には断片だけを返し、通常の要求にはレイアウト込みで返す。
  before の有無で分けてはならない。/?before=2026-08-17 をブラウザで直接
  開いたときに、レイアウトの無い断片が返ってしまう。

  断片用のルートを分けずに HomeR に寄せるのは、返すのが同じタイムラインの
  続きで認可対象のリソースが同一だから。別ルートにすると policyFor に
  同じ判断がもう1行増え、片方だけ書き換えたときに穴が開く。
-}
getHomeR :: Handler Html
getHomeR = do
    _ <- requireAuthId
    pool <- getsYesod appConnPool
    date <- runInputGet (iopt dayField "date")
    before <- runInputGet (iopt dayField "before")
    page <- liftIO $ case (date, before) of
        (Just d, _) -> Log.onDay pool d
        (Nothing, Just _) -> Log.timeline pool before chunkSize
        (Nothing, Nothing) -> do
            d <- jstDay <$> getCurrentTime
            Log.today pool d
    isHtmx <- isJust <$> lookupHeader "HX-Request"

    if isHtmx
        then do
            -- 断片のみ。レイアウトもコンポーザも含めない。
            -- hx-* 属性は htmx が差し込まれた HTML に対しても働き、
            -- CSRF トークンは body の hx-headers から継承されるので、
            -- 断片側で JS を足す必要は無い。
            pc <- widgetToPageContent (logChunkWidget page)
            withUrlRenderer (pageBody pc)
        else do
            -- 集計はここでだけ取る。htmx の追記では断片にサイドバーが
            -- 含まれないので、取っても捨てることになる。
            years <- liftIO (Archive.archive pool)
            timelinePage date before page years "" Nothing

{- | タイムラインを描画する。

  投稿の失敗時にも同じ画面を出すため、getHomeR と postHomeR で共有する。
  失敗時はリダイレクトしない。リダイレクトすると書いた本文が失われる。
-}
timelinePage ::
    Maybe Day ->
    Maybe Day ->
    LogPage ->
    [ArchiveYear] ->
    Text ->
    Maybe Text ->
    Handler Html
timelinePage date before page years draft composerError =
    defaultLayout $ do
        setTitle "times_ojoxux"
        $(widgetFile "log-timeline")

-- | 今日のタイムラインを、入力欄の状態を指定して描画する。
renderToday :: Text -> Maybe Text -> Handler Html
renderToday draft composerError = do
    pool <- getsYesod appConnPool
    day <- jstDay <$> liftIO getCurrentTime
    page <- liftIO (Log.today pool day)
    years <- liftIO (Archive.archive pool)
    timelinePage Nothing Nothing page years draft composerError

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
