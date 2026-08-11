{-# LANGUAGE OverloadedStrings #-}
module Service.ReactingSpec (spec) where

import Test.Hspec
import Data.Maybe (fromJust)
import Model.Reaction
import Model.Timeline (countFor, reactedByMe)
import ServiceTestSupport
import Support.Emoji
import qualified Service.Posting as Posting
import qualified Service.Reacting as Reacting

spec :: Spec
spec = describe "Service.Reacting" $ do

    describe "summarize" $ do

        it "リアクションがなければ全て 0" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "hi"
            summaries <- Reacting.summarize pool pid uid
            map rsCount summaries `shouldBe` replicate 6 0

        -- View は常に6個のボタンを並べるので、0件の絵文字も含めて
        -- Service が完全な形で返す。View 側で穴埋めさせない。
        it "常に固定6種を全て含む" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "hi"
            summaries <- Reacting.summarize pool pid uid
            length summaries `shouldBe` 6

        it "allEmoji と同じ順序で返す" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "hi"
            summaries <- Reacting.summarize pool pid uid
            map rsEmoji summaries `shouldBe` allEmoji

    -- UNIQUE (post_id, user_id, emoji) が DB 側にあるので、
    -- 実装にバグがあっても二重登録は入らない。ここでは挙動を固定する。
    describe "toggle" $ do

        let thumbsUp = fromJust (parseEmoji "\128077")
            tada     = fromJust (parseEmoji "\127881")

        it "初回は付与される" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "hi"
            summaries <- Reacting.toggle pool pid uid thumbsUp
            countFor thumbsUp summaries `shouldBe` 1

        it "2回目で外れる" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "hi"
            _ <- Reacting.toggle pool pid uid thumbsUp
            summaries <- Reacting.toggle pool pid uid thumbsUp
            countFor thumbsUp summaries `shouldBe` 0

        it "3回目でまた付く" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "hi"
            _ <- Reacting.toggle pool pid uid thumbsUp
            _ <- Reacting.toggle pool pid uid thumbsUp
            summaries <- Reacting.toggle pool pid uid thumbsUp
            countFor thumbsUp summaries `shouldBe` 1

        it "同じ人が複数種類つけられる" $ withTestPool $ \pool -> do
            uid <- seedUser pool 1 "me"
            pid <- Posting.create pool uid "hi"
            _ <- Reacting.toggle pool pid uid thumbsUp
            summaries <- Reacting.toggle pool pid uid tada
            countFor thumbsUp summaries `shouldBe` 1
            countFor tada     summaries `shouldBe` 1

        it "別の人の同じ絵文字は加算される" $ withTestPool $ \pool -> do
            u1  <- seedUser pool 1 "me"
            u2  <- seedUser pool 2 "friend"
            pid <- Posting.create pool u1 "hi"
            _ <- Reacting.toggle pool pid u1 thumbsUp
            summaries <- Reacting.toggle pool pid u2 thumbsUp
            countFor thumbsUp summaries `shouldBe` 2

        it "自分が外しても他人の分は残る" $ withTestPool $ \pool -> do
            u1  <- seedUser pool 1 "me"
            u2  <- seedUser pool 2 "friend"
            pid <- Posting.create pool u1 "hi"
            _ <- Reacting.toggle pool pid u1 thumbsUp
            _ <- Reacting.toggle pool pid u2 thumbsUp
            summaries <- Reacting.toggle pool pid u1 thumbsUp   -- u1 が外す
            countFor thumbsUp summaries `shouldBe` 1

        it "reactedByMe は閲覧者ごとに変わる" $ withTestPool $ \pool -> do
            u1  <- seedUser pool 1 "me"
            u2  <- seedUser pool 2 "friend"
            pid <- Posting.create pool u1 "hi"
            _ <- Reacting.toggle pool pid u1 thumbsUp

            forU1 <- Reacting.summarize pool pid u1
            forU2 <- Reacting.summarize pool pid u2

            reactedByMe thumbsUp forU1 `shouldBe` True
            reactedByMe thumbsUp forU2 `shouldBe` False
