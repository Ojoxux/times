{-# LANGUAGE OverloadedStrings #-}
module Service.TimelineSpec (spec) where

import Test.Hspec
import Data.Maybe (fromJust)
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
            length items `shouldBe` 1
            tiPostId (head items) `shouldBe` root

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
            tiReplyCount (head items) `shouldBe` 2

        it "リアクション集計を含む" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "hi"
            _   <- Reacting.toggle pool pid uid thumbsUp

            items <- Timeline.timeline pool uid 20
            countFor thumbsUp (tiReactions (head items)) `shouldBe` 1

        it "著者情報を含む" $ withTestPool $ \pool -> do
            uid <- seedUser pool 42 "me"
            _   <- Posting.create pool uid "hi"

            items <- Timeline.timeline pool uid 20
            userLogin (tiAuthor (head items)) `shouldBe` "me"

        -- 論理削除した投稿もタイムラインには残す（返信の文脈を保つため）。
        -- 表示側で「削除された投稿です」に出し分ける。
        it "削除済みも残すが deleted フラグを立てる" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "bye"
            Posting.softDelete pool pid

            items <- Timeline.timeline pool uid 20
            length items `shouldBe` 1
            tiDeleted (head items) `shouldBe` True

        it "limit を守る" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            mapM_ (Posting.create pool uid) ["a", "b", "c"]

            items <- Timeline.timeline pool uid 2
            length items `shouldBe` 2
