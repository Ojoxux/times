{-# LANGUAGE NoImplicitPrelude #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE QuasiQuotes #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE TypeFamilies #-}
module Handler.Home where

import Import

-- ブランチ 15 (feat/timeline-ui) でタイムライン表示に置き換える。
-- ここでは scaffold のサンプルを外した後もビルドが通る状態を保つための最小実装。
getHomeR :: Handler Html
getHomeR = defaultLayout $ do
    setTitle "times"
    [whamlet|<p>準備中|]

-- ブランチ 17 (feat/composer) で投稿処理に置き換える。
postHomeR :: Handler Html
postHomeR = redirect HomeR
