{-# LANGUAGE OverloadedStrings #-}
module Service.TimelineSpec (spec) where

import Test.Hspec
import Data.Maybe (fromJust, isNothing)
import Database.Persist.Sql (toSqlKey)
import Model.Schema (userLogin)
import Model.Timeline
import ServiceTestSupport
import Support.Emoji
import qualified Service.Posting as Posting
import qualified Service.Reacting as Reacting
import qualified Service.Timeline as Timeline

spec :: Spec
spec = describe "Service.Timeline" $ do

    let thumbsUp = fromJust (parseEmoji "\128077")

    describe "timeline" $ do

        it "投稿がなければ空" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            items <- Timeline.timeline pool uid 20
            items `shouldSatisfy` null

        -- 返信はスレッド内でのみ表示する。タイムラインに独立して出さない。
        it "返信をルートとして混ぜない" $ withTestPool $ \pool -> do
            uid  <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            _    <- Posting.reply pool uid root "reply"

            items <- Timeline.timeline pool uid 20
            map tiPostId items `shouldBe` [root]

        it "新しい順に並べる" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            _   <- Posting.create pool uid "first"
            _   <- Posting.create pool uid "second"

            items <- Timeline.timeline pool uid 20
            map tiBody items `shouldBe` ["second", "first"]

        it "返信件数を数える" $ withTestPool $ \pool -> do
            uid  <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            _    <- Posting.reply pool uid root "r1"
            _    <- Posting.reply pool uid root "r2"

            items <- Timeline.timeline pool uid 20
            map tiReplyCount items `shouldBe` [2]

        it "リアクション集計を含む" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "hi"
            _   <- Reacting.toggle pool pid uid thumbsUp

            items <- Timeline.timeline pool uid 20
            map (countFor thumbsUp . tiReactions) items `shouldBe` [1]

        it "著者情報を含む" $ withTestPool $ \pool -> do
            uid <- seedUser pool 42 "me"
            _   <- Posting.create pool uid "hi"

            items <- Timeline.timeline pool uid 20
            map (userLogin . tiAuthor) items `shouldBe` ["me"]

        -- 論理削除した投稿もタイムラインには残す（返信の文脈を保つため）。
        -- 表示側で「削除された投稿です」に出し分ける。
        it "削除済みも残すが deleted フラグを立てる" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "bye"
            Posting.softDelete pool pid

            items <- Timeline.timeline pool uid 20
            map tiDeleted items `shouldBe` [True]

        it "limit を守る" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            mapM_ (Posting.create pool uid) ["a", "b", "c"]

            items <- Timeline.timeline pool uid 2
            length items `shouldBe` 2

    describe "thread" $ do

        it "ルートと返信を返す" $ withTestPool $ \pool -> do
            uid  <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            _    <- Posting.reply pool uid root "r1"
            _    <- Posting.reply pool uid root "r2"

            tv <- Timeline.thread pool uid root
            (tiBody . tvRoot <$> tv) `shouldBe` Just "root"
            (length . tvReplies <$> tv) `shouldBe` Just 2

        -- タイムラインは新しい順だが、スレッド内は会話の流れなので古い順。
        it "返信は古い順" $ withTestPool $ \pool -> do
            uid  <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            _    <- Posting.reply pool uid root "first"
            _    <- Posting.reply pool uid root "second"

            tv <- Timeline.thread pool uid root
            (map tiBody . tvReplies <$> tv) `shouldBe` Just ["first", "second"]

        -- 返信の URL を直接開いてもスレッド全体が見えるようにする。
        it "返信 ID を渡してもルートのスレッドを返す" $ withTestPool $ \pool -> do
            uid  <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"
            rid  <- fromJust <$> Posting.reply pool uid root "reply"

            tv <- Timeline.thread pool uid rid
            (tiPostId . tvRoot <$> tv) `shouldBe` Just root

        it "返信がなければ空リスト" $ withTestPool $ \pool -> do
            uid  <- seedUser pool 1 "me"
            root <- Posting.create pool uid "root"

            tv <- Timeline.thread pool uid root
            (null . tvReplies <$> tv) `shouldBe` Just True

        it "存在しない投稿は Nothing" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            tv <- Timeline.thread pool uid (toSqlKey 9999)
            tv `shouldSatisfy` isNothing
