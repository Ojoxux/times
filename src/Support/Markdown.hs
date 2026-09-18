{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE ScopedTypeVariables #-}

{- | Markdown を安全な HTML に変換する。
  本プロジェクトで HTML を生成してよい唯一の場所。

  【サニタイズの実態 — 設計文書 §7.3 からの変更】
  当初は「commonmark で raw HTML を無効化 → xss-sanitize」の2段構えを想定
  していたが、commonmark 0.2.x に raw HTML を無効化する設定は存在せず、
  実測で <script> / onerror / <iframe> がそのまま素通りすることを確認した。
  したがって防御は xss-sanitize の1段のみである。

  【hardLineBreaksSpec】
  素の CommonMark は段落内の単一改行を無視する（行末2スペースか
  バックスラッシュが要る）。投稿欄はチャットに近い書き味なので、
  textarea で押した改行はそのまま <br> にする。

  sanitize ではなく sanitizeBalance を使うのは、閉じられていないタグを
  閉じるため。投稿は <div class="post-body"> の中に埋め込まれるので、
  <div>foo のような入力を通すと後続のタイムライン全体を飲み込んでしまう。
-}
module Support.Markdown
    ( renderMarkdown
    , renderMarkdownText
    , markdownToHtmlText
    ) where

import Commonmark (commonmarkWith, defaultSyntaxSpec, renderHtml)
import qualified Commonmark
import Commonmark.Extensions (gfmExtensions, hardLineBreaksSpec)
import Data.Functor.Identity (runIdentity)
import Data.Text (Text)
import qualified Data.Text.Lazy as TL
import Text.Blaze.Html (Html, preEscapedToHtml)
import Text.HTML.SanitizeXSS (sanitizeBalance)

-- | View に埋め込む形
renderMarkdown :: Text -> Html
renderMarkdown = preEscapedToHtml . renderMarkdownText

-- | テスト用。サニタイズ済み HTML を Text で返す
renderMarkdownText :: Text -> Text
renderMarkdownText = either (const "") sanitizeBalance . markdownToHtmlText

{- | 既存と同じ CommonMark 設定で HTML まで解析する。

  結果は未サニタイズなので View へ直接渡してはならない。
  プレーンテキスト移行では TagSoup で構造を読むために使う。
-}
markdownToHtmlText :: Text -> Either Text Text
markdownToHtmlText source =
    case runIdentity
        ( commonmarkWith
            (hardLineBreaksSpec <> gfmExtensions <> defaultSyntaxSpec)
            "post"
            source
        ) of
        Left _ -> Left "Markdownを解析できません"
        Right (html :: Commonmark.Html ()) -> Right $ TL.toStrict $ renderHtml html
