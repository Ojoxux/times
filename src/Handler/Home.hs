{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE NoImplicitPrelude #-}

module Handler.Home where

import Data.Text (strip)
import Data.Time (getCurrentTime)
import Handler.Widgets (archiveWidget, newPostComposer, timelineChunkWidget, timelineDaysWidget)
import Import
import Model.Timeline (TimelinePage (..))
import qualified Service.Allowlist as Allowlist
import qualified Service.Archive as Archive
import qualified Service.Posting as Posting
import qualified Service.Timeline as Timeline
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
    uid <- requireAuthId
    pool <- getsYesod appConnPool
    date <- runInputGet (iopt dayField "date")
    before <- runInputGet (iopt dayField "before")
    page <- liftIO $ case (date, before) of
        (Just d, _) -> Timeline.onDay pool uid d
        (Nothing, Just _) -> Timeline.timeline pool uid before chunkSize
        (Nothing, Nothing) -> do
            d <- jstDay <$> getCurrentTime
            Timeline.today pool uid d
    canPost <- liftIO (Allowlist.isAuthorUser pool uid)
    isHtmx <- isJust <$> lookupHeader "HX-Request"

    if isHtmx
        then do
            -- 断片のみ。レイアウトもコンポーザも含めない。
            -- hx-* 属性は htmx が差し込まれた HTML に対しても働き、
            -- CSRF トークンは body の hx-headers から継承されるので、
            -- 断片側で JS を足す必要は無い。
            pc <- widgetToPageContent (timelineChunkWidget canPost page)
            withUrlRenderer (pageBody pc)
        else do
            -- 集計はここでだけ取る。htmx の追記では断片にサイドバーが
            -- 含まれないので、取っても捨てることになる。
            years <- liftIO (Archive.archive pool)
            defaultLayout $ do
                setTitle "times_ojoxux"
                $(widgetFile "timeline")

{- | 新しい投稿を作る。

  本文の検証は Handler の責務とする。Service は「誰が呼んだか」も
  「入力が妥当か」も判断せず、渡されたものを保存する。
-}
postHomeR :: Handler Html
postHomeR = do
    uid <- requireAuthId
    body <- runInputPost (ireq textField "body")

    -- 空白だけの投稿を弾く。strip してから判定しないと
    -- 改行やスペースだけの投稿が通ってしまう。
    let trimmed = strip body
    when (null trimmed) (redirect HomeR)

    pool <- getsYesod appConnPool
    _ <- liftIO (Posting.create pool uid trimmed)
    redirect HomeR
