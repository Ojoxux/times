{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE ScopedTypeVariables #-}

-- | Markdown を安全な HTML に変換する。
--   本プロジェクトで HTML を生成してよい唯一の場所。
--
--   サニタイズは意図的に2段構えにしている:
--     1. commonmark でパースする（raw HTML を無効化する設定は commonmark
--        本体には存在しないため、実質的にここは素通りする可能性がある）
--     2. その結果をさらに xss-sanitize に通す
--   将来パーサの設定を変えたときに、片方が抜けても穴が開かない構造にするため。
module Support.Markdown
    ( renderMarkdown
    , renderMarkdownText
    ) where

import Commonmark (commonmarkWith, defaultSyntaxSpec, renderHtml)
import qualified Commonmark
import Commonmark.Extensions (gfmExtensions)
import Data.Functor.Identity (runIdentity)
import Data.Text (Text)
import qualified Data.Text.Lazy as TL
import Text.Blaze.Html (Html, preEscapedToHtml)
import Text.HTML.SanitizeXSS (sanitize)

-- | View に埋め込む形
renderMarkdown :: Text -> Html
renderMarkdown = preEscapedToHtml . renderMarkdownText

-- | テスト用。サニタイズ済み HTML を Text で返す
renderMarkdownText :: Text -> Text
renderMarkdownText src = sanitize (parseToHtml src)
  where
    parseToHtml :: Text -> Text
    parseToHtml t =
        case runIdentity
                 (commonmarkWith
                      (gfmExtensions <> defaultSyntaxSpec)
                      "post"
                      t) of
            Left _ -> ""
            Right (html :: Commonmark.Html ()) ->
                TL.toStrict (renderHtml html)
