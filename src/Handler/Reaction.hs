{-# LANGUAGE NoImplicitPrelude #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE TypeFamilies #-}
module Handler.Reaction where

import Import

-- 中身は feat/reaction-ui で実装する。
postReactR :: PostId -> Handler Html
postReactR _ = notFound
