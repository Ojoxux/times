{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE ScopedTypeVariables #-}

module Support.MarkdownToPlainText
    ( markdownToPlainText
    ) where

import Commonmark (commonmarkWith, defaultSyntaxSpec, renderHtml)
import qualified Commonmark
import Commonmark.Extensions (gfmExtensions, hardLineBreaksSpec)
import Data.Functor.Identity (runIdentity)
import Data.List (intersperse)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Lazy as TL
import Text.HTML.TagSoup (Tag (..), fromAttrib)
import Text.HTML.TagSoup.Tree (TagTree (..), parseTree)

markdownToPlainText :: Text -> Either Text Text
markdownToPlainText source = do
    html <- markdownToHtmlText (normalizeLineEndings source)
    let plain = normalizeOutput $ renderTrees False $ parseTree html
    if not (T.null $ T.strip source) && T.null (T.strip plain)
        then Left "Markdownの変換結果が空です"
        else Right plain

{- | 旧 Post の Markdown を、構造を読める HTML へ解析する。

  これは移行処理の中間表現であり、画面には出さない。未サニタイズのため、
  戻り値を View へ直接渡してはならない。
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

data Fragment
    = Plain Text
    | SoftBreak
    | PreservedBreak

renderTrees :: Bool -> [TagTree Text] -> [Fragment]
renderTrees inPre = foldMap (renderTree inPre)

renderTree :: Bool -> TagTree Text -> [Fragment]
renderTree inPre (TagLeaf (TagText text))
    | inPre = intersperse PreservedBreak $ map Plain $ T.splitOn "\n" text
    | otherwise = [Plain $ T.filter (/= '\n') text]
renderTree _ (TagLeaf _) = []
renderTree inPre (TagBranch name attributes children)
    | name `elem` ["script", "style"] = []
    | name == "br" = [SoftBreak]
    | name == "a" =
        [Plain $ withUrl (fragmentsText $ renderTrees False children) (fromAttrib "href" openTag)]
    | name == "img" = [Plain $ withUrl (fromAttrib "alt" openTag) (fromAttrib "src" openTag)]
    | name == "pre" = renderTrees True children <> [SoftBreak]
    | name `elem` blockTags = renderTrees False children <> [SoftBreak]
    | otherwise = renderTrees inPre children
    where
        openTag = TagOpen name attributes

blockTags :: [Text]
blockTags =
    [ "address"
    , "article"
    , "aside"
    , "blockquote"
    , "div"
    , "dl"
    , "dt"
    , "dd"
    , "figcaption"
    , "figure"
    , "footer"
    , "h1"
    , "h2"
    , "h3"
    , "h4"
    , "h5"
    , "h6"
    , "header"
    , "li"
    , "main"
    , "nav"
    , "ol"
    , "p"
    , "section"
    , "table"
    , "tr"
    , "ul"
    ]

withUrl :: Text -> Text -> Text
withUrl label url
    | T.null url = label
    | T.null label = url
    | otherwise = label <> " (" <> url <> ")"

normalizeLineEndings :: Text -> Text
normalizeLineEndings = T.replace "\r" "\n" . T.replace "\r\n" "\n"

fragmentsText :: [Fragment] -> Text
fragmentsText = T.intercalate "\n" . fragmentsToLines

normalizeOutput :: [Fragment] -> Text
normalizeOutput = T.intercalate "\n" . trimEmptyLines . map T.stripEnd . fragmentsToLines

fragmentsToLines :: [Fragment] -> [Text]
fragmentsToLines fragments = reverse $ finish $ foldl step ([], "") fragments
    where
        step (linesSoFar, current) (Plain text) = (linesSoFar, current <> text)
        step state@(_, current) SoftBreak
            | T.null current = state
        step (linesSoFar, current) SoftBreak = (current : linesSoFar, "")
        step (linesSoFar, current) PreservedBreak = (current : linesSoFar, "")

        finish (linesSoFar, current) = current : linesSoFar

trimEmptyLines :: [Text] -> [Text]
trimEmptyLines = reverse . dropWhile T.null . reverse . dropWhile T.null
