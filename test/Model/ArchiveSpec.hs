{-# LANGUAGE OverloadedStrings #-}

module Model.ArchiveSpec (spec) where

import Data.Time (fromGregorian)
import Model.Archive
import Test.Hspec

spec :: Spec
spec = describe "Model.Archive" $ do
    describe "buildArchive" $ do
        it "空の入力では空を返す" $
            buildArchive [] `shouldSatisfy` null

        it "同じ年月をまとめて数える" $ do
            let days =
                    [ fromGregorian 2026 6 10
                    , fromGregorian 2026 6 21
                    , fromGregorian 2026 6 28
                    ]
            map (\y -> (ayYear y, ayCount y)) (buildArchive days)
                `shouldBe` [(2026, 3)]
            map (\m -> (amMonth m, amCount m)) (concatMap ayMonths (buildArchive days))
                `shouldBe` [(6, 3)]

        it "年の合計は月の合計と一致する" $ do
            let days =
                    [ fromGregorian 2026 6 10
                    , fromGregorian 2026 5 3
                    , fromGregorian 2026 5 9
                    ]
            case buildArchive days of
                [y] -> ayCount y `shouldBe` sum (map amCount (ayMonths y))
                other -> expectationFailure ("年が1つのはず: " ++ show other)

        it "年も月も新しい順に並べる" $ do
            let days =
                    [ fromGregorian 2025 11 1
                    , fromGregorian 2026 4 1
                    , fromGregorian 2026 8 1
                    ]
                years = buildArchive days
            map ayYear years `shouldBe` [2026, 2025]
            map (map amMonth . ayMonths) years `shouldBe` [[8, 4], [11]]

        -- rawSql の返す順序は保証されないので、入力の順序に依存してはならない
        it "入力が順不同でも正しく畳む" $ do
            let days =
                    [ fromGregorian 2026 4 1
                    , fromGregorian 2026 8 1
                    , fromGregorian 2025 11 1
                    ]
            map ayYear (buildArchive days) `shouldBe` [2026, 2025]

        it "同じ月が別の年にあれば分ける" $ do
            let days = [fromGregorian 2026 6 1, fromGregorian 2025 6 1]
            map (\y -> (ayYear y, map amMonth (ayMonths y))) (buildArchive days)
                `shouldBe` [(2026, [6]), (2025, [6])]

        it "同じ日はまとめて数える" $ do
            let days =
                    [ fromGregorian 2026 8 17
                    , fromGregorian 2026 8 17
                    , fromGregorian 2026 8 17
                    ]
            map
                (\d -> (adDay d, adCount d))
                (concatMap amDays (concatMap ayMonths (buildArchive days)))
                `shouldBe` [(fromGregorian 2026 8 17, 3)]

        it "日も新しい順に並べる" $ do
            let days =
                    [ fromGregorian 2026 8 10
                    , fromGregorian 2026 8 17
                    ]
            map adDay (concatMap amDays (concatMap ayMonths (buildArchive days)))
                `shouldBe` [fromGregorian 2026 8 17, fromGregorian 2026 8 10]

        it "月をまたぐ日は別の月にまとめる" $ do
            let days = [fromGregorian 2026 8 1, fromGregorian 2026 7 31]
            map (\m -> (amMonth m, map adDay (amDays m))) (concatMap ayMonths (buildArchive days))
                `shouldBe` [(8, [fromGregorian 2026 8 1]), (7, [fromGregorian 2026 7 31])]

    -- リンク先であり、現在位置の判定にも使う。
    -- 「その月より前」ではなく「その月から下」を見せたいので翌月1日になる。
    describe "monthCursor" $ do
        it "翌月の1日を返す" $
            monthCursor (ArchiveMonth 2026 6 1 []) `shouldBe` fromGregorian 2026 7 1

        it "12月は翌年の1月1日を返す" $
            monthCursor (ArchiveMonth 2026 12 1 []) `shouldBe` fromGregorian 2027 1 1

    -- monthCursor と同じ理屈で「翌日」を返す
    describe "dayCursor" $ do
        it "翌日を返す" $
            dayCursor (ArchiveDay (fromGregorian 2026 6 17) 1) `shouldBe` fromGregorian 2026 6 18

        it "月末は翌月の1日を返す" $
            dayCursor (ArchiveDay (fromGregorian 2026 6 30) 1) `shouldBe` fromGregorian 2026 7 1

    describe "openYear" $ do
        let years =
                [ ArchiveYear 2026 3 [ArchiveMonth 2026 6 3 []]
                , ArchiveYear 2025 1 [ArchiveMonth 2025 11 1 []]
                ]

        it "before が無ければ最も新しい年を開く" $
            openYear Nothing years `shouldBe` Just 2026

        it "投稿が無ければ開く年も無い" $
            openYear Nothing [] `shouldBe` Nothing

        it "before の1日前が属する年を開く" $
            openYear (Just (fromGregorian 2026 7 1)) years `shouldBe` Just 2026

        -- before は排他的な上限なので、?before=2026-01-01 は
        -- 2025年12月を見ている状態。before の年をそのまま使うと 2026 を開く
        it "1月1日を渡すと前年を開く" $
            openYear (Just (fromGregorian 2026 1 1)) years `shouldBe` Just 2025

    describe "openMonth" $ do
        it "before が無ければ何も開かない" $
            openMonth Nothing `shouldBe` Nothing

        it "before の1日前が属する年月を開く" $
            openMonth (Just (fromGregorian 2026 7 1)) `shouldBe` Just (2026, 6)

        -- aria-current の判定（monthCursor とのちょうど一致）と違い、
        -- もっと読むで月の途中まで進んだ状態でも同じ月のままになる
        it "月の途中の before でも同じ月になる" $
            openMonth (Just (fromGregorian 2026 6 15)) `shouldBe` Just (2026, 6)

        it "1月1日を渡すと前年12月になる" $
            openMonth (Just (fromGregorian 2026 1 1)) `shouldBe` Just (2025, 12)
