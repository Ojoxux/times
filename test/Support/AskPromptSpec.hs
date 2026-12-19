{-# LANGUAGE OverloadedStrings #-}

module Support.AskPromptSpec (spec) where

import Data.Aeson (Value, encode, object, (.=))
import qualified Data.ByteString.Lazy as BL
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Data.Time (UTCTime)
import Support.AskPrompt
import Test.Hspec

spec :: Spec
spec = describe "Support.AskPrompt" $ do
    describe "askInput" $ do
        it "投稿を JST の時刻つきで古い順に渡し、最後に質問を置く" $ do
            let body = rendered [PastPost at "ひとつめ", PastPost at "ふたつめ"] "質問だよ"
            body `shouldSatisfy` inOrder ["[2026-09-18 09:00] ひとつめ", "ふたつめ", "質問だよ"]

        it "上限を超える分は古い投稿から落とす" $ do
            let body = rendered [PastPost at "古い投稿", PastPost at (T.replicate 39950 "あ"), PastPost at "新しい投稿"] "q"
            body `shouldSatisfy` T.isInfixOf "新しい投稿"
            body `shouldSatisfy` (not . T.isInfixOf "古い投稿")

    describe "parseAnswer" $ do
        it "本文を取り出して前後の空白を除く" $
            parseAnswer (completion (Just " 答え\n") "stop") `shouldBe` Right "答え"

        it "打ち切られた回答には印を付ける" $
            parseAnswer (completion (Just "途中") "length")
                `shouldBe` Right "途中\n（長いため途中で打ち切り）"

        it "回答が空なら失敗にする" $ do
            parseAnswer (completion Nothing "length") `shouldBe` Left "回答が空だった"
            parseAnswer (completion (Just " ") "stop") `shouldBe` Left "回答が空だった"

        it "形が違えば失敗にする" $
            parseAnswer (object ["response" .= ("x" :: Text)])
                `shouldBe` Left "応答の形式が想定と違う"

rendered :: [PastPost] -> Text -> Text
rendered posts = TE.decodeUtf8 . BL.toStrict . encode . askInput at posts

inOrder :: [Text] -> Text -> Bool
inOrder [] _ = True
inOrder (n : ns) t = case T.breakOn n t of
    (_, rest) -> not (T.null rest) && inOrder ns (T.drop (T.length n) rest)

completion :: Maybe Text -> Text -> Value
completion content finish =
    object
        [ "choices"
            .= [ object
                    [ "message" .= object ["content" .= content, "reasoning" .= ("内緒" :: Text)]
                    , "finish_reason" .= finish
                    ]
               ]
        ]

at :: UTCTime
at = read "2026-09-18 00:00:00 UTC"
