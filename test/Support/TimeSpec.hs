{-# LANGUAGE OverloadedStrings #-}

module Support.TimeSpec (spec) where

import Data.Time (UTCTime (..), fromGregorian)
import Support.Time
import Test.Hspec

-- JST は UTC より 9 時間先行する。したがって JST のある日の 00:00 は
-- UTC では前日の 15:00 にあたる。この境界を跨ぐ投稿が前日に落ちないことを検証する。
spec :: Spec
spec = describe "Support.Time" $ do
    describe "jstDay" $ do
        it "JST の 0 時直後はその日に属する" $
            jstDay (UTCTime (fromGregorian 2026 8 16) (15 * 3600 + 60))
                `shouldBe` fromGregorian 2026 8 17

        it "JST の 0 時直前は前日に属する" $
            jstDay (UTCTime (fromGregorian 2026 8 16) (15 * 3600 - 60))
                `shouldBe` fromGregorian 2026 8 16

        it "UTC の日付が変わっても JST の日は変わらない" $
            jstDay (UTCTime (fromGregorian 2026 8 17) 0)
                `shouldBe` fromGregorian 2026 8 17

    describe "dayStartUtc" $ do
        it "JST の日の始まりは UTC では前日 15:00" $
            dayStartUtc (fromGregorian 2026 8 17)
                `shouldBe` UTCTime (fromGregorian 2026 8 16) (15 * 3600)

        it "jstDay と往復する" $
            jstDay (dayStartUtc (fromGregorian 2026 8 17))
                `shouldBe` fromGregorian 2026 8 17
