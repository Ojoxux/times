{-# LANGUAGE OverloadedStrings #-}

-- | 投稿・返信・削除。
--
--   Post を生成する唯一の入口。スレッドの深さ1段固定はここでのみ担保される。
--   DB 制約ではなくアプリケーション層で保証するため、この経路を迂回して
--   Post を作らないこと。
module Service.Posting
    ( create
    ) where

import Data.Text (Text)
import Data.Time (getCurrentTime)
import Database.Persist.Sql

import Model.Schema

-- | ルート投稿を作る
create :: ConnectionPool -> UserId -> Text -> IO PostId
create pool authorId body = do
    now <- getCurrentTime
    runSqlPool (insert (Post authorId Nothing body now now Nothing)) pool
