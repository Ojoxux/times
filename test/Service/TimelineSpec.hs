{-# LANGUAGE OverloadedStrings #-}

module Service.TimelineSpec (spec) where

import Data.Maybe (fromJust, isNothing)
import Data.Time (UTCTime (..), fromGregorian)
import Database.Persist.Sql (toSqlKey)
import Model.Schema (userLogin)
import Model.Timeline
import qualified Service.Posting as Posting
import qualified Service.Reacting as Reacting
import qualified Service.Timeline as Timeline
import ServiceTestSupport
import Support.Emoji
import Test.Hspec

spec :: Spec
spec = describe "Service.Timeline" $ do
    let thumbsUp = fromJust (parseEmoji "\128077")

        -- 中身と並び順だけを見る検証は日のまとまりに関心が無いので、平坦化してから確認する
        flat page = concatMap dgItems (tpGroups page)

        -- JST 正午。UTC と JST で日付が一致するので、テストの意図が読みやすい
        jstNoon y m d = UTCTime (fromGregorian y m d) (3 * 3600)

    describe "timeline" $ do
        it "投稿がなければ空" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            page <- Timeline.timeline pool uid Nothing 20
            tpGroups page `shouldSatisfy` null
            tpNextCursor page `shouldSatisfy` isNothing

        -- 返信はスレッド内でのみ表示する。タイムラインに独立して出さない。
        it "返信をルートとして混ぜない" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            _ <- Posting.reply pool uid root "reply"

            page <- Timeline.timeline pool uid Nothing 20
            map tiPostId (flat page) `shouldBe` [root]

        it "新しい順に並べる" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- Posting.create pool uid "first"
            _ <- Posting.create pool uid "second"

            page <- Timeline.timeline pool uid Nothing 20
            map tiBody (flat page) `shouldBe` ["second", "first"]

        it "返信件数を数える" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            _ <- Posting.reply pool uid root "r1"
            _ <- Posting.reply pool uid root "r2"

            page <- Timeline.timeline pool uid Nothing 20
            map tiReplyCount (flat page) `shouldBe` [2]

        it "リアクション集計を含む" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "hi"
            _ <- Reacting.toggle pool pid uid thumbsUp

            page <- Timeline.timeline pool uid Nothing 20
            map (countFor thumbsUp . tiReactions) (flat page) `shouldBe` [1]

        it "著者情報を含む" $ withTestPool $ \pool -> do
            uid <- seedUser pool 42 "me"
            _ <- Posting.create pool uid "hi"

            page <- Timeline.timeline pool uid Nothing 20
            map (userLogin . tiAuthor) (flat page) `shouldBe` ["me"]

        -- 論理削除した投稿もタイムラインには残す（返信の文脈を保つため）。
        -- 表示側で「削除された投稿です」に出し分ける。
        it "削除済みも残すが deleted フラグを立てる" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "bye"
            Posting.softDelete pool pid

            page <- Timeline.timeline pool uid Nothing 20
            map tiDeleted (flat page) `shouldBe` [True]

        it "日ごとにグループを分ける" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- seedPostAt pool uid "8/17" (jstNoon 2026 8 17)
            _ <- seedPostAt pool uid "8/16" (jstNoon 2026 8 16)

            page <- Timeline.timeline pool uid Nothing 20
            map dgDay (tpGroups page)
                `shouldBe` [fromGregorian 2026 8 17, fromGregorian 2026 8 16]

        it "before で指定した日は含まない" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- seedPostAt pool uid "8/17" (jstNoon 2026 8 17)
            _ <- seedPostAt pool uid "8/16" (jstNoon 2026 8 16)

            page <- Timeline.timeline pool uid (Just (fromGregorian 2026 8 17)) 20
            map tiBody (flat page) `shouldBe` ["8/16"]

        -- 件数ちょうどで切ると塊の境界が日の途中に落ち、
        -- 同じ日付セパレータが2つの塊にまたがって重複表示される。
        -- そのため最も古い日は必ず全件返す。件数は「何日分返すか」の目安でしかない。
        it "最も古い日を件数で途中まで切らない" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- seedPostAt pool uid "8/16 朝" (UTCTime (fromGregorian 2026 8 16) (1 * 3600))
            _ <- seedPostAt pool uid "8/16 昼" (UTCTime (fromGregorian 2026 8 16) (3 * 3600))
            _ <- seedPostAt pool uid "8/16 夜" (UTCTime (fromGregorian 2026 8 16) (5 * 3600))

            page <- Timeline.timeline pool uid Nothing 2
            map (length . dgItems) (tpGroups page) `shouldBe` [3]

        -- 日付だけで1日ずつ遡ると、書かなかった日の分だけ空振りする
        it "投稿の無い日を飛ばして次に投稿がある日まで進む" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- seedPostAt pool uid "8/20" (jstNoon 2026 8 20)
            _ <- seedPostAt pool uid "8/10" (jstNoon 2026 8 10)

            first <- Timeline.timeline pool uid Nothing 1
            second <- Timeline.timeline pool uid (tpNextCursor first) 1
            map tiBody (flat second) `shouldBe` ["8/10"]

        it "さらに古い投稿があればカーソルを返す" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- seedPostAt pool uid "8/17" (jstNoon 2026 8 17)
            _ <- seedPostAt pool uid "8/16" (jstNoon 2026 8 16)

            page <- Timeline.timeline pool uid Nothing 1
            tpNextCursor page `shouldBe` Just (fromGregorian 2026 8 17)

        it "終端ではカーソルを返さない" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- seedPostAt pool uid "唯一" (jstNoon 2026 8 17)

            page <- Timeline.timeline pool uid Nothing 20
            tpNextCursor page `shouldSatisfy` isNothing

        -- UTC では 8/16 だが JST では 8/17 の投稿
        it "JST の 0 時直後の投稿をその日に入れる" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <-
                seedPostAt
                    pool
                    uid
                    "深夜"
                    (UTCTime (fromGregorian 2026 8 16) (15 * 3600 + 60))

            page <- Timeline.timeline pool uid Nothing 20
            map dgDay (tpGroups page) `shouldBe` [fromGregorian 2026 8 17]

        it "カーソルを辿ると重複も取りこぼしも無い" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- seedPostAt pool uid "8/18" (jstNoon 2026 8 18)
            _ <- seedPostAt pool uid "8/17" (jstNoon 2026 8 17)
            _ <- seedPostAt pool uid "8/16" (jstNoon 2026 8 16)

            p1 <- Timeline.timeline pool uid Nothing 1
            p2 <- Timeline.timeline pool uid (tpNextCursor p1) 1
            p3 <- Timeline.timeline pool uid (tpNextCursor p2) 1

            map tiBody (flat p1 ++ flat p2 ++ flat p3)
                `shouldBe` ["8/18", "8/17", "8/16"]
            tpNextCursor p3 `shouldSatisfy` isNothing

        -- Posting.create は createdAt と updatedAt に同じ値を入れるので、
        -- 未編集は必ず等しくなる
        it "未編集なら編集済みフラグが立たない" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- Posting.create pool uid "hi"

            page <- Timeline.timeline pool uid Nothing 20
            map tiEdited (flat page) `shouldBe` [False]

    describe "today" $ do
        it "指定した日の投稿だけを返す" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- seedPostAt pool uid "8/17" (jstNoon 2026 8 17)
            _ <- seedPostAt pool uid "8/16" (jstNoon 2026 8 16)

            page <- Timeline.today pool uid (fromGregorian 2026 8 17)
            map tiBody (flat page) `shouldBe` ["8/17"]

        it "返信をルートとして混ぜない" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            root <- seedPostAt pool uid "root" (jstNoon 2026 8 17)
            _ <- Posting.reply pool uid root "reply"

            page <- Timeline.today pool uid (fromGregorian 2026 8 17)
            map tiPostId (flat page) `shouldBe` [root]

        it "その日より前に投稿があればカーソルを返す" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- seedPostAt pool uid "8/17" (jstNoon 2026 8 17)
            _ <- seedPostAt pool uid "8/16" (jstNoon 2026 8 16)

            page <- Timeline.today pool uid (fromGregorian 2026 8 17)
            tpNextCursor page `shouldBe` Just (fromGregorian 2026 8 17)

        it "それより前に投稿が無ければカーソルを返さない" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- seedPostAt pool uid "8/17" (jstNoon 2026 8 17)

            page <- Timeline.today pool uid (fromGregorian 2026 8 17)
            tpNextCursor page `shouldSatisfy` isNothing

        -- 今日の投稿が0件でも、過去に投稿があればトップが行き止まりに
        -- ならないようにする。
        it "指定した日が空でも前に投稿があればカーソルを返す" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- seedPostAt pool uid "8/16" (jstNoon 2026 8 16)

            page <- Timeline.today pool uid (fromGregorian 2026 8 17)
            tpGroups page `shouldSatisfy` null
            tpNextCursor page `shouldBe` Just (fromGregorian 2026 8 17)

    describe "onDay" $ do
        it "指定した日の投稿だけを返す" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- seedPostAt pool uid "8/18" (jstNoon 2026 8 18)
            _ <- seedPostAt pool uid "8/17" (jstNoon 2026 8 17)
            _ <- seedPostAt pool uid "8/16" (jstNoon 2026 8 16)

            page <- Timeline.onDay pool uid (fromGregorian 2026 8 17)
            map tiBody (flat page) `shouldBe` ["8/17"]

        it "返信をルートとして混ぜない" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            root <- seedPostAt pool uid "root" (jstNoon 2026 8 17)
            _ <- Posting.reply pool uid root "reply"

            page <- Timeline.onDay pool uid (fromGregorian 2026 8 17)
            map tiPostId (flat page) `shouldBe` [root]

        it "その日より前に投稿があればカーソルを返す" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- seedPostAt pool uid "8/17" (jstNoon 2026 8 17)
            _ <- seedPostAt pool uid "8/16" (jstNoon 2026 8 16)

            page <- Timeline.onDay pool uid (fromGregorian 2026 8 17)
            tpNextCursor page `shouldBe` Just (fromGregorian 2026 8 17)

        it "それより前に投稿が無ければカーソルを返さない" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- seedPostAt pool uid "8/17" (jstNoon 2026 8 17)

            page <- Timeline.onDay pool uid (fromGregorian 2026 8 17)
            tpNextCursor page `shouldSatisfy` isNothing

        it "指定した日が空でも前に投稿があればカーソルを返す" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _ <- seedPostAt pool uid "8/16" (jstNoon 2026 8 16)

            page <- Timeline.onDay pool uid (fromGregorian 2026 8 17)
            tpGroups page `shouldSatisfy` null
            tpNextCursor page `shouldBe` Just (fromGregorian 2026 8 17)

    describe "thread" $ do
        it "ルートと返信を返す" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            _ <- Posting.reply pool uid root "r1"
            _ <- Posting.reply pool uid root "r2"

            tv <- Timeline.thread pool uid root
            (tiBody . tvRoot <$> tv) `shouldBe` Just "root"
            (length . tvReplies <$> tv) `shouldBe` Just 2

        -- タイムラインは新しい順だが、スレッド内は会話の流れなので古い順。
        it "返信は古い順" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            _ <- Posting.reply pool uid root "first"
            _ <- Posting.reply pool uid root "second"

            tv <- Timeline.thread pool uid root
            (map tiBody . tvReplies <$> tv) `shouldBe` Just ["first", "second"]

        -- 返信の URL を直接開いてもスレッド全体が見えるようにする。
        it "返信 ID を渡してもルートのスレッドを返す" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            rid <- fromJust <$> Posting.reply pool uid root "reply"

            tv <- Timeline.thread pool uid rid
            (tiPostId . tvRoot <$> tv) `shouldBe` Just root

        it "返信がなければ空リスト" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"

            tv <- Timeline.thread pool uid root
            (null . tvReplies <$> tv) `shouldBe` Just True

        it "存在しない投稿は Nothing" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            tv <- Timeline.thread pool uid (toSqlKey 9999)
            tv `shouldSatisfy` isNothing

    describe "item" $ do
        it "存在する投稿を返す" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "hi"

            mi <- Timeline.item pool uid pid
            (tiBody <$> mi) `shouldBe` Just "hi"

        it "存在しない投稿は Nothing" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            mi <- Timeline.item pool uid (toSqlKey 9999)
            mi `shouldSatisfy` isNothing

        -- 返信も投稿アイテムとして描けないと、スレッド内で編集できない
        it "返信も返す" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            rid <- fromJust <$> Posting.reply pool uid root "reply"

            mi <- Timeline.item pool uid rid
            (tiBody <$> mi) `shouldBe` Just "reply"
