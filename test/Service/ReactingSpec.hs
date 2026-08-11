{-# LANGUAGE OverloadedStrings #-}
module Service.ReactingSpec (spec) where

import Test.Hspec
import Data.Maybe (fromJust)
import Model.Reaction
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
