{-# LANGUAGE OverloadedStrings #-}

{- | タイムラインとスレッドの組み立て。

  DB の行から View 向けの DTO（Model.Timeline）を作る。
  タイムライン1件の表示に必要な「投稿 + 著者 + リアクション集計 + 返信件数」は
  どのテーブルにも対応しないので、ここで複数テーブルから組み立てる。
-}
module Service.Timeline
    ( timeline
    , today
    , onDay
    , thread
    , item
    ) where

import Control.Monad.IO.Class (MonadIO)
import Data.Maybe (fromMaybe, isJust)
import Data.Time (Day, addDays)
import Database.Persist.Sql

import Model.Schema
import Model.Timeline (ThreadView (..), TimelineItem (..), TimelinePage (..), groupByDay)
import Service.Reacting (summarizeDB)
import Support.Time (dayStartUtc, jstDay)

{- | ルート投稿を新しい順に、JST の日ごとにまとめて取る。返信は含まない。

  before は「その日より前」を意味し、指定した日自体は含まない。
  Nothing なら最新から。

  minItems は「1回に何日分返すか」を決めるための目安であり、返す単位は日。
  最も古い日は必ず全件含めるため、実際の件数は minItems を超えうる。
  件数ちょうどで切ると塊の境界が日の途中に落ち、同じ日付セパレータが
  2つの塊にまたがって重複表示される。

  件数から入るのは、日付だけで1日ずつ遡ると投稿の無い日で空振りするため。
  この方式なら次に投稿がある日まで一気に進む。
-}
timeline :: ConnectionPool -> UserId -> Maybe Day -> Int -> IO TimelinePage
timeline pool viewer before minItems = runSqlPool go pool
    where
        -- カーソルより前、の上限（含まない）
        upper = maybe [] (\d -> [PostCreatedAt <. dayStartUtc d]) before
        roots = (PostParentId ==. Nothing) : upper

        go = do
            -- まず件数で当たりを付け、どの日まで遡るかを決める
            probe <- selectList roots [Desc PostCreatedAt, LimitTo minItems]
            case reverse probe of
                [] -> pure (TimelinePage [] Nothing)
                (Entity _ oldest : _) -> do
                    let d = jstDay (postCreatedAt oldest)
                        start = dayStartUtc d
                    -- probe では d が途中で切れている可能性があるので取り直す
                    rows <-
                        selectList
                            ((PostCreatedAt >=. start) : roots)
                            [Desc PostCreatedAt]
                    items <- mapM (toItem viewer) rows
                    older <- count [PostParentId ==. Nothing, PostCreatedAt <. start]
                    pure
                        TimelinePage
                            { tpGroups = groupByDay items
                            , tpNextCursor = if older > 0 then Just d else Nothing
                            }

{- | 指定した日（JST）のルート投稿だけを新しい順に取る。返信は含まない。

  トップは「今日書いた分」だけを見せ、過去はサイドバーのアーカイブから
  辿る設計にするための入口。上限を置かないのは、未来の投稿が
  存在しないため。

  tpNextCursor はここでも「その日より前に投稿があるか」を意味する。
  今日の投稿が0件でも、過去に投稿があれば返す。トップが行き止まりに
  ならないようにするため（末尾の「これより前の投稿を見る」の表示可否に使う）。
-}
today :: ConnectionPool -> UserId -> Day -> IO TimelinePage
today pool viewer d = runSqlPool go pool
    where
        start = dayStartUtc d

        go = do
            rows <-
                selectList
                    [PostParentId ==. Nothing, PostCreatedAt >=. start]
                    [Desc PostCreatedAt]
            items <- mapM (toItem viewer) rows
            older <- count [PostParentId ==. Nothing, PostCreatedAt <. start]
            pure
                TimelinePage
                    { tpGroups = groupByDay items
                    , tpNextCursor = if older > 0 then Just d else Nothing
                    }

{- | 指定した日（JST）のルート投稿だけを新しい順に取る。返信は含まない。

  today と違い、過去の任意の日を扱うため上限（その日の終わり）が要る。
  上限を置かないと、指定日より後の投稿まで含んでしまう。

  tpNextCursor は today と同じ約束（「この日より前に投稿があるか」）を守り、
  before=d でそのまま既存のページングに接続できるようにする。
-}
onDay :: ConnectionPool -> UserId -> Day -> IO TimelinePage
onDay pool viewer d = runSqlPool go pool
    where
        start = dayStartUtc d
        end = dayStartUtc (addDays 1 d)

        go = do
            rows <-
                selectList
                    [PostParentId ==. Nothing, PostCreatedAt >=. start, PostCreatedAt <. end]
                    [Desc PostCreatedAt]
            items <- mapM (toItem viewer) rows
            older <- count [PostParentId ==. Nothing, PostCreatedAt <. start]
            pure
                TimelinePage
                    { tpGroups = groupByDay items
                    , tpNextCursor = if older > 0 then Just d else Nothing
                    }

{- | 指定した投稿を含むスレッドを取る。

  返信 ID を渡された場合はそのルートに読み替える。返信の URL を
  直接開いてもスレッド全体が見えるようにするため。
  返信は古い順（会話の流れ）。タイムラインの新しい順とは逆になる。
-}
thread :: ConnectionPool -> UserId -> PostId -> IO (Maybe ThreadView)
thread pool viewer pid = runSqlPool go pool
    where
        go = do
            mPost <- get pid
            case mPost of
                Nothing -> pure Nothing
                Just p -> do
                    let rootId = fromMaybe pid (postParentId p)
                    mRoot <- get rootId
                    case mRoot of
                        Nothing -> pure Nothing
                        Just root -> do
                            rootItem <- toItem viewer (Entity rootId root)
                            replyRows <-
                                selectList
                                    [PostParentId ==. Just rootId]
                                    [Asc PostCreatedAt]
                            replyItems <- mapM (toItem viewer) replyRows
                            pure (Just (ThreadView rootItem replyItems))

{- | 投稿1件を描画用に取る。

  編集のキャンセルと保存後に、投稿アイテムの断片を描き直すために使う。
  返信も対象（スレッド内でも編集できるようにするため）。
-}
item :: ConnectionPool -> UserId -> PostId -> IO (Maybe TimelineItem)
item pool viewer pid = runSqlPool go pool
    where
        go = do
            mPost <- get pid
            case mPost of
                Nothing -> pure Nothing
                Just p -> Just <$> toItem viewer (Entity pid p)

{- | Post の行を TimelineItem に組み立てる。
  著者・リアクション集計・返信件数をここで揃える。
-}
toItem ::
    (MonadIO m) =>
    UserId -> Entity Post -> SqlPersistT m TimelineItem
toItem viewer (Entity pid p) = do
    mAuthor <- get (postAuthorId p)
    replyCount <- count [PostParentId ==. Just pid]
    summaries <- summarizeDB pid viewer
    pure
        TimelineItem
            { tiPostId = pid
            , tiBody = postBody p
            , tiAuthor = fromMaybe placeholderUser mAuthor
            , tiCreatedAt = postCreatedAt p
            , tiEdited = postUpdatedAt p /= postCreatedAt p
            , tiDeleted = isJust (postDeletedAt p)
            , tiReactions = summaries
            , tiReplyCount = replyCount
            }
    where
        -- 著者が見つからないのは FK 制約上ありえないが、
        -- 落とさずに表示だけ壊す方を選ぶ
        placeholderUser = User 0 "(unknown)" Nothing Nothing (postCreatedAt p)
