{-# LANGUAGE OverloadedStrings #-}

module Handler.LogWidgetsSpec (spec) where

import Data.Time (UTCTime (..), fromGregorian)
import Database.Persist.Sql (toSqlKey)
import Handler.LogWidgets (entryIdText, formatDayChange, formatJst, logDomId, needsTrailingBoundary)
import Model.Log (LogDay (..), LogItem (..))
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

    it "投稿番号の生の数値表現を作る" $
        entryIdText (toSqlKey 136) `shouldBe` "136"

    describe "needsTrailingBoundary" $ do
        it "断片が空なら境界を出さない" $
            needsTrailingBoundary [] (fromGregorian 2026 9 18) `shouldBe` False

        it "断片の末尾と現在表示中の日が同じなら境界を出さない" $
            needsTrailingBoundary [oneDay 2026 9 18] (fromGregorian 2026 9 18)
                `shouldBe` False

        it "断片の末尾と現在表示中の日が違えば境界を出す" $
            needsTrailingBoundary [oneDay 2026 9 17] (fromGregorian 2026 9 18)
                `shouldBe` True

oneDay :: Integer -> Int -> Int -> LogDay
oneDay year month day =
    LogDay
        { ldDay = fromGregorian year month day
        , ldItems =
            [ LogItem
                { liId = toSqlKey 1
                , liBody = Just "body"
                , liReferenceId = Nothing
                , liCreatedAt = UTCTime (fromGregorian year month day) 0
                , liDeleted = False
                , liByAi = False
                }
            ]
        }
