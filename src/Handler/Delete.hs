{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE NoImplicitPrelude #-}

{- | 物理削除の確認と確定。

  取り消せない操作なので、コマンドを入力しただけでは削除しない。
  対象の番号と現在の本文を出し、明示的な確定操作を要求する。
-}
module Handler.Delete where

import Handler.LogWidgets (formatEntryId, formatIso, formatJst)
import Import
import Model.Log (LogItem (..))
import qualified Service.Log as Log
import Support.PlainText (renderPlainText)

-- | 削除の確認画面を出す。ここでは何も変更しない。
getDeleteR :: LogEntryId -> Handler Html
getDeleteR entryId = do
    _ <- requireAuthId
    pool <- getsYesod appConnPool
    found <- liftIO (Log.find pool entryId)
    case found of
        Nothing -> notFound
        Just item -> defaultLayout $ do
            setTitle "削除の確認"
            $(widgetFile "delete-confirm")

-- | 確定を受けて本文を消す。
postDeleteR :: LogEntryId -> Handler Html
postDeleteR entryId = do
    _ <- requireAuthId
    pool <- getsYesod appConnPool
    erased <- liftIO (Log.erase pool entryId)
    if erased
        then redirect HomeR
        else notFound
