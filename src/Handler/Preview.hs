{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TypeFamilies #-}
{-# LANGUAGE NoImplicitPrelude #-}

module Handler.Preview where

import Import
import Support.PlainText (renderPlainText)

{- | 入力中のプレーンテキストを描画して HTML 断片を返す。

  本番の表示と同じ Support.PlainText を通すので、プレビューと投稿後の
  見た目が必ず一致する。
-}
postPreviewR :: Handler Html
postPreviewR = do
    body <- runInputPost (ireq textField "body")
    pure (renderPlainText body)
