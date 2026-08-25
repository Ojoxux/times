{-# LANGUAGE OverloadedStrings #-}

{- | 投稿・返信・削除。

  Post を生成する唯一の入口。スレッドの深さ1段固定はここでのみ担保される。
  DB 制約ではなくアプリケーション層で保証するため、この経路を迂回して
  Post を作らないこと。
-}
module Service.Posting
    ( create
    , reply
    , softDelete
    , edit
    , EditOutcome (..)
    ) where

import Data.Maybe (isJust)
import Data.Text (Text)
import Data.Time (getCurrentTime)
import Database.Persist.Sql

import Model.Schema

-- | ルート投稿を作る
create :: ConnectionPool -> UserId -> Text -> IO PostId
create pool authorId body = do
    now <- getCurrentTime
    runSqlPool (insert (Post authorId Nothing body now now Nothing)) pool

{- | 返信を作る。

  target が既に返信だった場合、その親を引き継ぐ。これによりスレッドの
  深さは常に1に保たれる（Slack と同じ挙動）。
  target が存在しない場合は Nothing。
-}
reply :: ConnectionPool -> UserId -> PostId -> Text -> IO (Maybe PostId)
reply pool authorId target body = do
    now <- getCurrentTime
    runSqlPool (go now) pool
    where
        go now = do
            mTarget <- get target
            case mTarget of
                Nothing -> pure Nothing
                Just t -> do
                    -- target が返信ならその親を、ルートなら target 自身を親にする
                    let root = maybe target id (postParentId t)
                    Just <$> insert (Post authorId (Just root) body now now Nothing)

{- | 論理削除。レコードは残す。

  返信がぶら下がった親を物理削除すると孤児レコードが生じるため、
  deletedAt を立てるだけにして「削除された投稿です」と表示し、
  スレッドの文脈を保つ。本文も消さない。
-}
softDelete :: ConnectionPool -> PostId -> IO ()
softDelete pool pid = do
    now <- getCurrentTime
    runSqlPool (update pid [PostDeletedAt =. Just now]) pool

{- | 編集の結果。

  Bool ではなく列挙にするのは、失敗の理由をテストで検証できるようにするため。
  Handler は Edited 以外をすべて notFound に潰し、理由をクライアントに出さない。
-}
data EditOutcome
    = Edited
    | NotFound
    | NotOwner
    | AlreadyDeleted
    deriving (Eq, Show)

{- | 本文を書き換える。

  所有者を確認するのは、「投稿者は1人だから安全」という前提に
  依存しないため。削除済みは書き換えない（表示されないものを編集できると、
  消したはずの内容が復活したように見える）。
  createdAt は変えず、updatedAt に現在時刻を入れる。
-}
edit :: ConnectionPool -> UserId -> PostId -> Text -> IO EditOutcome
edit pool editor pid body = do
    now <- getCurrentTime
    runSqlPool (go now) pool
    where
        go now = do
            mPost <- get pid
            case mPost of
                Nothing -> pure NotFound
                Just p
                    | postAuthorId p /= editor -> pure NotOwner
                    | isJust (postDeletedAt p) -> pure AlreadyDeleted
                    | otherwise -> do
                        update pid [PostBody =. body, PostUpdatedAt =. now]
                        pure Edited
