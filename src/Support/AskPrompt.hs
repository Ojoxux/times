{-# LANGUAGE OverloadedStrings #-}

{- | `/ask` でモデルへ渡す入力を組み立て、出力から回答を取り出す。

  Workers AI の gpt-oss-120b の形に合わせてある。モデルを替えるときは
  入出力の形も確かめる（モデルごとに違う）。
-}
module Support.AskPrompt
    ( PastPost (..)
    , askModel
    , askInput
    , parseAnswer
    ) where

import Data.Aeson (Value, object, withObject, (.:), (.:?), (.=))
import Data.Aeson.Types (Parser, parseEither)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (UTCTime, defaultTimeLocale, formatTime, utcToLocalTime)
import Support.Time (jst)

-- | 文脈として渡す投稿。
data PastPost = PastPost
    { ppCreatedAt :: UTCTime
    , ppBody :: Text
    }
    deriving (Eq, Show)

askModel :: Text
askModel = "@cf/openai/gpt-oss-120b"

-- | 文脈の上限（文字数）。長い投稿が続いても、モデルの入力の上限に収める。
contextLimit :: Int
contextLimit = 40000

{- | モデルへの入力。posts は古い順。

  上限を超える分は古い投稿から落とす。
-}
askInput :: UTCTime -> [PastPost] -> Text -> Value
askInput now posts question =
    object
        [ "messages" .= [message "system" system, message "user" user]
        , -- 思考の分も含む上限。省くと 256 で打ち切られる
          "max_tokens" .= (4096 :: Int)
        , "reasoning_effort" .= ("low" :: Text)
        ]
    where
        message :: Text -> Text -> Value
        message role content = object ["role" .= role, "content" .= content]

        system =
            T.unlines
                [ "あなたは、ひとり用のつぶやきサイトに住むアシスタントです。"
                , "利用者の過去の投稿を踏まえて、質問に日本語で簡潔に答えてください。"
                , "投稿から読み取れないことは、推測で補わずに分からないと言ってください。"
                , "表示はプレーンテキストです。Markdown の記法と絵文字は使わないでください。"
                ]

        user =
            T.intercalate
                "\n"
                [ "現在の日時: " <> stamp now
                , ""
                , "過去の投稿（古い順）:"
                , if null kept then "（なし）" else T.intercalate "\n" kept
                , ""
                , "質問:"
                , question
                ]

        kept = reverse (takeWithin contextLimit (map line (reverse posts)))
        line post = "[" <> stamp (ppCreatedAt post) <> "] " <> ppBody post
        stamp = T.pack . formatTime defaultTimeLocale "%Y-%m-%d %H:%M" . utcToLocalTime jst

-- | 文字数の合計が上限に収まる間だけ、先頭から取る。
takeWithin :: Int -> [Text] -> [Text]
takeWithin _ [] = []
takeWithin rest (t : ts)
    | T.length t > rest = []
    | otherwise = t : takeWithin (rest - T.length t) ts

{- | モデルの出力から回答を取り出す。

  思考だけで上限に達すると content が空になる。空の投稿は作らず、失敗にする。
-}
parseAnswer :: Value -> Either Text Text
parseAnswer output = case parseEither completion output of
    Left _ -> Left "応答の形式が想定と違う"
    Right (content, finish)
        | T.null answer -> Left "回答が空だった"
        | finish == Just "length" -> Right (answer <> "\n（長いため途中で打ち切り）")
        | otherwise -> Right answer
        where
            answer = maybe "" T.strip content
    where
        completion :: Value -> Parser (Maybe Text, Maybe Text)
        completion = withObject "completion" $ \o -> do
            choices <- o .: "choices"
            case choices of
                [] -> fail "choices is empty"
                (choice : _) -> do
                    msg <- choice .: "message"
                    (,) <$> msg .:? "content" <*> choice .:? "finish_reason"
