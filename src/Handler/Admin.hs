{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE NoImplicitPrelude #-}

module Handler.Admin where

import Data.Text (strip)
import Import
import qualified Service.Allowlist as Allowlist

getAdminUsersR :: Handler Html
getAdminUsersR = do
    uid <- requireAuthId
    pool <- getsYesod appConnPool
    allowed <- liftIO (Allowlist.listAllowed pool)
    -- 自分自身の行には剥奪ボタンを出さない
    mySelf <- liftIO (Allowlist.loginOf pool uid)
    defaultLayout $ do
        setTitle "招待管理"
        $(widgetFile "admin-users")

{- | 招待の追加と剥奪。

  revoke パラメータの有無で分岐する。1つのルートにまとめているのは、
  剥奪が一覧の各行からのフォーム送信になるため。
-}
postAdminUsersR :: Handler Html
postAdminUsersR = do
    uid <- requireAuthId
    pool <- getsYesod appConnPool
    mySelf <- liftIO (Allowlist.loginOf pool uid)
    mRevoke <- runInputPost (iopt textField "revoke")
    case mRevoke of
        -- 自分自身は剥奪させない。
        --
        -- 剥奪は即座に効くので、自分を消すと管理画面ごと締め出され、
        -- DB を直接触らないと復旧できなくなる。
        -- テンプレート側でもボタンを出さないが、POST を直接投げられる
        -- 可能性があるのでサーバー側でも拒否する。
        Just lgn
            | Just lgn == mySelf ->
                permissionDenied "自分自身の招待は取り消せません"
        Just lgn -> liftIO (Allowlist.revoke pool lgn)
        Nothing -> do
            lgn <- runInputPost (ireq textField "login")
            note <- runInputPost (iopt textField "note")
            let trimmed = strip lgn
            -- 空の login を登録すると、誰も一致しない不能なレコードが残る
            unless (null trimmed)
                $
                -- 第3引数は常に False。管理画面から投稿者権限は付与しない。
                -- 投稿者は自分ひとりで、増やす必要が出たら DB を直接触る。
                liftIO (Allowlist.grant pool trimmed False (strip <$> note))
    redirect AdminUsersR
