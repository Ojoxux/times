{-# LANGUAGE OverloadedStrings #-}

{- | プレーンテキストの本文を安全な HTML に変換する。

  本文表示用の HTML を生成してよい唯一の場所。

  通常の文字列は blaze-html の 'toHtml' に渡して必ずエスケープする。
  @http://@ と @https://@ で始まる URL だけをリンクにし、それ以外の
  スキームや相対 URL は入力どおりの文字列として扱う。

  改行は HTML 中にもそのまま残す。表示側の @white-space: pre-wrap@ と
  組み合わせることで、タグを生成せずに入力時の改行を保つ。
-}
module Support.PlainText
    ( renderPlainText
    , renderPlainTextText
    ) where

import Control.Applicative ((<|>))
import Data.Char (isSpace)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Lazy as TL
import Text.Blaze.Html (Html, (!))
import Text.Blaze.Html.Renderer.Text (renderHtml)
import qualified Text.Blaze.Html5 as H
import qualified Text.Blaze.Html5.Attributes as A

-- | View に埋め込む形。
renderPlainText :: Text -> Html
renderPlainText = foldMap renderSegment . segments

-- | テスト用。エスケープ済み HTML を Text で返す。
renderPlainTextText :: Text -> Text
renderPlainTextText = TL.toStrict . renderHtml . renderPlainText

data Segment
    = Plain Text
    | Link Text

renderSegment :: Segment -> Html
renderSegment (Plain text) = H.toHtml text
renderSegment (Link url) = H.a ! A.href (H.toValue url) $ H.toHtml url

segments :: Text -> [Segment]
segments input =
    case findUrlStart input of
        Nothing -> plain input
        Just (before, fromUrl) ->
            let (candidate, afterCandidate) = takeUrlCandidate fromUrl
                (url, trailing) = stripTrailingPunctuation candidate
             in if validUrl url
                    then plain before <> [Link url] <> segments (trailing <> afterCandidate)
                    else plain (before <> candidate) <> segments afterCandidate

plain :: Text -> [Segment]
plain text
    | T.null text = []
    | otherwise = [Plain text]

findUrlStart :: Text -> Maybe (Text, Text)
findUrlStart = go []
    where
        go consumed remaining
            | "https://" `T.isPrefixOf` remaining = found consumed remaining
            | "http://" `T.isPrefixOf` remaining = found consumed remaining
            | otherwise = case T.uncons remaining of
                Nothing -> Nothing
                Just (character, rest) -> go (character : consumed) rest

        found consumed remaining = Just (T.pack $ reverse consumed, remaining)

takeUrlCandidate :: Text -> (Text, Text)
takeUrlCandidate = go []
    where
        go consumed remaining = case T.uncons remaining of
            Nothing -> done consumed ""
            Just (character, rest)
                | isSpace character -> done consumed remaining
                | character `elem` hardBoundaries -> done consumed remaining
                | isUnmatchedClosing character consumed -> done consumed remaining
                | otherwise -> go (character : consumed) rest

        done consumed remaining = (T.pack $ reverse consumed, remaining)

hardBoundaries :: [Char]
hardBoundaries = ['\'', '"', '、', '。', '！', '？', '；', '：', '「', '」', '『', '』', '【', '】', '〈', '〉', '《', '》']

isUnmatchedClosing :: Char -> [Char] -> Bool
isUnmatchedClosing closing consumed = case matchingOpening closing of
    Nothing -> False
    Just opening -> count closing consumed >= count opening consumed
    where
        count character = length . filter (== character)

validUrl :: Text -> Bool
validUrl url =
    case T.stripPrefix "https://" url <|> T.stripPrefix "http://" url of
        Nothing -> False
        Just rest -> not (T.null rest)

stripTrailingPunctuation :: Text -> (Text, Text)
stripTrailingPunctuation = go ""
    where
        go trailing candidate = case T.unsnoc candidate of
            Just (rest, character)
                | shouldStrip character candidate -> go (T.cons character trailing) rest
            _ -> (candidate, trailing)

shouldStrip :: Char -> Text -> Bool
shouldStrip character candidate
    | character `elem` simpleTrailingPunctuation = True
    | Just opening <- matchingOpening character =
        T.count (T.singleton character) candidate
            > T.count (T.singleton opening) candidate
    | otherwise = False

simpleTrailingPunctuation :: [Char]
simpleTrailingPunctuation = ['.', ',', '!', '?', ';', ':', '\'', '"', '、', '。', '！', '？', '；', '：', '」', '』', '】', '〉', '》']

matchingOpening :: Char -> Maybe Char
matchingOpening ')' = Just '('
matchingOpening ']' = Just '['
matchingOpening '}' = Just '{'
matchingOpening '）' = Just '（'
matchingOpening '］' = Just '［'
matchingOpening '｝' = Just '｛'
matchingOpening _ = Nothing
