{-# LANGUAGE NoImplicitPrelude #-}
{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE TypeFamilies #-}
module Handler.Preview where

import Import
import Support.Markdown (renderMarkdown)

-- | 入力中の Markdown を描画して HTML 断片を返す。
--
--   本番の表示と同じ Support.Markdown を通すので、プレビューと投稿後の
--   見た目が必ず一致する。クライアント側に Markdown 実装を置くと、
--   サニタイズ結果がずれて「プレビューでは見えたのに投稿すると消える」
--   といった食い違いが起きる。
postPreviewR :: Handler Html
postPreviewR = do
    body <- runInputPost (ireq textField "body")
    pure (renderMarkdown body)
