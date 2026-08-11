{-# LANGUAGE NoImplicitPrelude #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE TypeFamilies #-}
module Handler.Post where

import Import

-- 中身は feat/thread-ui で実装する。
-- ここではルートと認可を先に確定させるための雛形。
getPostR :: PostId -> Handler Html
getPostR _ = notFound

postReplyR :: PostId -> Handler Html
postReplyR _ = notFound

postDeleteR :: PostId -> Handler Html
postDeleteR _ = notFound
