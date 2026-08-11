{-# LANGUAGE NoImplicitPrelude #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE TypeFamilies #-}
module Handler.Admin where

import Import

-- 中身は feat/admin で実装する。
getAdminUsersR :: Handler Html
getAdminUsersR = notFound

postAdminUsersR :: Handler Html
postAdminUsersR = notFound
