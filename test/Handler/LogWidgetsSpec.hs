{-# LANGUAGE OverloadedStrings #-}

module Handler.LogWidgetsSpec (spec) where

import Data.Time (UTCTime (..), fromGregorian)
import Database.Persist.Sql (toSqlKey)
import Handler.LogWidgets (formatDayChange, formatJst, logDomId)
import Test.Hspec

spec :: Spec
spec = describe "Handler.LogWidgets" $ do
    it "投稿の時刻を JST の秒単位で表示する" $
        formatJst (UTCTime (fromGregorian 2026 9 17) (15 * 3600 + 3 * 60 + 7))
            `shouldBe` "00:03:07"

    it "日付変更行を英語の短縮名で表示する" $
        formatDayChange (fromGregorian 2026 9 18)
            `shouldBe` "Fri Sep 18 2026"

    it "投稿番号から DOM id を作る" $
        logDomId (toSqlKey 136) `shouldBe` "log-136"
