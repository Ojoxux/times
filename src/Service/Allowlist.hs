{-# LANGUAGE OverloadedStrings #-}

-- | 許可リストの判定と githubId の焼き付け。
--
--   Transaction Script として実装する。状態を持たず、手続きの集合とする。
--   ConnectionPool を受け取り IO を返すので、Yesod の Handler モナドに
--   依存せず、Web アプリを起動せずテストできる。
module Service.Allowlist
    ( Authorized(..)
    , authorize
    ) where

import Data.Text (Text)
import Database.Persist.Sql

import Model.Schema

-- | 認可が通った結果。Handler はこれを見て投稿権限を判断する
data Authorized = Authorized
    { allowedUserId :: AllowedUserId
    , isAuthor      :: Bool
    }
    deriving (Eq, Show)

-- | GitHub からのコールバックで得た (githubId, login) を照合する。
authorize :: ConnectionPool -> Int -> Text -> IO (Maybe Authorized)
authorize pool _ghId lgn = runSqlPool go pool
  where
    go = do
        byLogin <- getBy (UniqueAllowedLogin lgn)
        pure $ case byLogin of
            Nothing           -> Nothing
            Just (Entity k v) -> Just (Authorized k (allowedUserIsAuthor v))
