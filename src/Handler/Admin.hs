{-# LANGUAGE NoImplicitPrelude #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE TypeFamilies #-}
module Handler.Admin where

import Import
import Data.Text (strip)
import qualified Service.Allowlist as Allowlist

getAdminUsersR :: Handler Html
getAdminUsersR = do
    pool    <- getsYesod appConnPool
    allowed <- liftIO (Allowlist.listAllowed pool)
    defaultLayout $ do
        setTitle "招待管理"
        $(widgetFile "admin-users")

-- | 招待の追加と剥奪。
--
--   revoke パラメータの有無で分岐する。1つのルートにまとめているのは、
--   剥奪が一覧の各行からのフォーム送信になるため。
postAdminUsersR :: Handler Html
postAdminUsersR = do
    pool    <- getsYesod appConnPool
    mRevoke <- runInputPost (iopt textField "revoke")
    case mRevoke of
        Just lgn -> liftIO (Allowlist.revoke pool lgn)
        Nothing  -> do
            lgn  <- runInputPost (ireq textField "login")
            note <- runInputPost (iopt textField "note")
            let trimmed = strip lgn
            -- 空の login を登録すると、誰も一致しない不能なレコードが残る
            unless (null trimmed) $
                -- 第3引数は常に False。管理画面から投稿者権限は付与しない。
                -- 投稿者は自分ひとりで、増やす必要が出たら DB を直接触る。
                liftIO (Allowlist.grant pool trimmed False (strip <$> note))
    redirect AdminUsersR
