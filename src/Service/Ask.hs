{-# LANGUAGE OverloadedStrings #-}

-- | `/ask`。過去の投稿を文脈にして AI に質問し、質問と回答をログに残す。
module Service.Ask
    ( RunModel
    , contextSize
    , ask
    ) where

import Data.Aeson (Value)
import Data.Text (Text)
import Data.Time (getCurrentTime)
import Database.Persist.Sql (ConnectionPool)

import Model.Log (LogItem (..))
import Model.Schema (LogEntryId)
import qualified Service.Log as Log
import Support.AskPrompt (PastPost (..), askInput, askModel, parseAnswer)

{- | モデル名と入力を渡して出力を得る。失敗は理由の文字列で返す。

  実行環境ごとに用意する。テストでは差し替える。
-}
type RunModel = Text -> Value -> IO (Either Text Value)

-- | 文脈として渡す投稿の件数。
contextSize :: Int
contextSize = 100

{- | 質問し、成功したら (質問, 回答) の番号を返す。

  保存は回答を受け取ってからにする。失敗したときに質問だけが残ると、
  入力欄に残した本文の再送で質問が二重になる。
-}
ask :: RunModel -> ConnectionPool -> Text -> IO (Either Text (LogEntryId, LogEntryId))
ask runModel pool question = do
    now <- getCurrentTime
    items <- Log.recentOwn pool contextSize
    let posts = [PastPost (liCreatedAt item) body | item <- items, Just body <- [liBody item]]
    output <- runModel askModel (askInput now posts question)
    case output >>= parseAnswer of
        Left reason -> pure (Left reason)
        Right answer -> Right <$> Log.createAnswered pool ("/ask " <> question) answer
