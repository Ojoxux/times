{-# LANGUAGE OverloadedStrings #-}

module Model.LogSpec (spec) where

import Data.Time (DiffTime, UTCTime (..), fromGregorian)
import Database.Persist.Sql (toSqlKey)
import Model.Log
import Test.Hspec

spec :: Spec
spec = do
    describe "Model.Log.groupByDay" groupByDaySpec
    describe "Model.Log.oldestId" oldestIdSpec

groupByDaySpec :: Spec
groupByDaySpec = do
    it "空の入力では空を返す" $
        groupByDay [] `shouldBe` []

    it "JST の同じ日を一つにまとめる" $ do
        let items =
                [ at 1 2026 9 17 (16 * 3600)
                , at 2 2026 9 18 (2 * 3600)
                ]
        map ldDay (groupByDay items) `shouldBe` [fromGregorian 2026 9 18]
        concatMap ldItems (groupByDay items) `shouldBe` items

    it "日が変わるとグループを分ける" $ do
        let items =
                [ at 2 2026 9 18 (2 * 3600)
                , at 1 2026 9 17 (2 * 3600)
                ]
        map ldDay (groupByDay items)
            `shouldBe` [fromGregorian 2026 9 18, fromGregorian 2026 9 17]

    it "入力順を保つ" $ do
        let items =
                [ at 2 2026 9 18 (2 * 3600)
                , at 1 2026 9 18 0
                ]
        concatMap ldItems (groupByDay items) `shouldBe` items

oldestIdSpec :: Spec
oldestIdSpec = do
    it "先頭グループの先頭項目を返す" $ do
        let items =
                [ at 1 2026 9 17 0
                , at 2 2026 9 18 0
                ]
        oldestId (groupByDay items) `shouldBe` Just (toSqlKey 1)

    it "空なら Nothing を返す" $
        oldestId [] `shouldBe` Nothing

at :: Int -> Integer -> Int -> Int -> DiffTime -> LogItem
at entryId year month day seconds =
    LogItem
        { liId = toSqlKey (fromIntegral entryId)
        , liBody = Just "body"
        , liReferenceId = Nothing
        , liCreatedAt = UTCTime (fromGregorian year month day) seconds
        , liDeleted = False
        , liByAi = False
        }
