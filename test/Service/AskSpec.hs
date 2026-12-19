{-# LANGUAGE OverloadedStrings #-}

module Service.AskSpec (spec) where

import Data.Aeson (Value, encode, object, (.=))
import qualified Data.ByteString.Lazy as BL
import Data.IORef (newIORef, readIORef, writeIORef)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as TE
import Database.Persist.Sql
import Model.Schema
import qualified Service.Ask as Ask
import qualified Service.Log as Log
import ServiceTestSupport
import Test.Hspec

spec :: Spec
spec = describe "Service.Ask" $ do
    it "質問と回答を残し、回答は質問を参照する" $ withTestPool $ \pool -> do
        result <- Ask.ask (\_ _ -> pure (Right (answering "答え"))) pool "質問"
        result `shouldBe` Right (toSqlKey 1, toSqlKey 2)
        rows <- map entityVal <$> runSqlPool (selectList [] [Asc LogEntryId]) pool
        map logEntryBody rows `shouldBe` [Just "/ask 質問", Just "答え"]
        map logEntryByAi rows `shouldBe` [False, True]
        map logEntryReferenceId rows `shouldBe` [Nothing, Just (toSqlKey 1)]

    it "失敗したら何も残さない" $ withTestPool $ \pool -> do
        result <- Ask.ask (\_ _ -> pure (Left "枠を使い切った")) pool "質問"
        result `shouldBe` Left "枠を使い切った"
        stored <- runSqlPool (count ([] :: [Filter LogEntry])) pool
        stored `shouldBe` 0

    it "削除した投稿と AI の回答は文脈に渡さない" $ withTestPool $ \pool -> do
        _ <- Log.create pool "残した投稿" Nothing
        erased <- Log.create pool "消した投稿" Nothing
        _ <- Log.erase pool erased
        _ <- Log.createAnswered pool "/ask 前の質問" "前の回答"
        seen <- newIORef ""
        _ <- Ask.ask (\_ input -> writeIORef seen (render input) >> pure (Left "")) pool "質問"
        input <- readIORef seen
        input `shouldSatisfy` T.isInfixOf "残した投稿"
        input `shouldSatisfy` (not . T.isInfixOf "消した投稿")
        input `shouldSatisfy` (not . T.isInfixOf "前の回答")

render :: Value -> Text
render = TE.decodeUtf8 . BL.toStrict . encode

answering :: Text -> Value
answering content =
    object ["choices" .= [object ["message" .= object ["content" .= content], "finish_reason" .= ("stop" :: Text)]]]
