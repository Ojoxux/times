{-# LANGUAGE OverloadedStrings #-}

module Support.CommandSpec (spec) where

import Data.Time (fromGregorian)
import Support.Command
import Support.Theme (Theme (..))
import Test.Hspec

spec :: Spec
spec = describe "Support.Command" $ do
    describe "本文として扱う" $ do
        it "先頭がスラッシュでなければそのまま本文にする" $
            parseInput "Haskell書く" `shouldBe` Right (Append "Haskell書く" Nothing)

        it "パスはコマンドにしない" $
            parseInput "/srv/times/compose.yaml を上書きする"
                `shouldBe` Right (Append "/srv/times/compose.yaml を上書きする" Nothing)

        it "スラッシュの直後が空白ならコマンドにしない" $
            parseInput "/ TODO" `shouldBe` Right (Append "/ TODO" Nothing)

        it "数字以外が混じる番号はコマンドにしない" $
            parseInput "/136abc" `shouldBe` Right (Append "/136abc" Nothing)

        it "未知のコマンド名は本文にする" $
            parseInput "/dalete 136" `shouldBe` Right (Append "/dalete 136" Nothing)

        it "二行目以降のコマンドには触らない" $
            parseInput "メモ\n/date 2026-09-18"
                `shouldBe` Right (Append "メモ\n/date 2026-09-18" Nothing)

        it "本文内の改行と空白を保つ" $
            parseInput "一行目\n  字下げ\n\n空行のあと"
                `shouldBe` Right (Append "一行目\n  字下げ\n\n空行のあと" Nothing)

        it "前後の空白を除く" $
            parseInput "  書く  \n" `shouldBe` Right (Append "書く" Nothing)

    describe "エスケープ" $ do
        it "コマンドの形に一致するならスラッシュを1つ外す" $
            parseInput "//date 2026-09-18"
                `shouldBe` Right (Append "/date 2026-09-18" Nothing)

        it "delete もエスケープできる" $
            parseInput "//delete 136" `shouldBe` Right (Append "/delete 136" Nothing)

        it "参照もエスケープできる" $
            parseInput "//136 本文" `shouldBe` Right (Append "/136 本文" Nothing)

        it "theme もエスケープできる" $
            parseInput "//theme" `shouldBe` Right (Append "/theme" Nothing)

        it "logout もエスケープできる" $
            parseInput "//logout" `shouldBe` Right (Append "/logout" Nothing)

        it "妥当でなくてもコマンドの形ならエスケープする" $
            parseInput "//date こわれた日付"
                `shouldBe` Right (Append "/date こわれた日付" Nothing)

        it "コマンドの形でなければスラッシュを残す" $
            parseInput "// TODO: あとで直す"
                `shouldBe` Right (Append "// TODO: あとで直す" Nothing)

    describe "参照" $ do
        it "番号を外して本文だけを残す" $
            parseInput "/136 Workersでも動いた"
                `shouldBe` Right (Append "Workersでも動いた" (Just 136))

        it "二行目以降も本文に含める" $
            parseInput "/136 Workersでも動いた\nただし起動に時間がかかる"
                `shouldBe` Right (Append "Workersでも動いた\nただし起動に時間がかかる" (Just 136))

        it "本文が無ければ拒否する" $
            parseInput "/136" `shouldBe` Left EmptyBody

        it "空白だけの本文を拒否する" $
            parseInput "/136   " `shouldBe` Left EmptyBody

    describe "日付移動" $ do
        it "JST の日を返す" $
            parseInput "/date 2026-09-18"
                `shouldBe` Right (Navigate (Just (fromGregorian 2026 9 18)))

        it "壊れた日付を拒否する" $
            parseInput "/date 2026-13-45" `shouldBe` Left InvalidDate

        it "引数が無ければ最新へ戻る" $
            parseInput "/date" `shouldBe` Right (Navigate Nothing)

    describe "削除" $ do
        it "番号を返す" $
            parseInput "/delete 136" `shouldBe` Right (ConfirmDelete 136)

        it "数字でない番号を拒否する" $
            parseInput "/delete abc" `shouldBe` Left InvalidNumber

        it "引数が無ければ拒否する" $
            parseInput "/delete" `shouldBe` Left InvalidNumber

    describe "テーマ" $ do
        it "引数が無ければトグルする" $
            parseInput "/theme" `shouldBe` Right (SetTheme Nothing)

        it "dark を指定できる" $
            parseInput "/theme dark" `shouldBe` Right (SetTheme (Just Dark))

        it "light を指定できる" $
            parseInput "/theme light" `shouldBe` Right (SetTheme (Just Light))

        it "未知のテーマ名を拒否する" $
            parseInput "/theme sepia" `shouldBe` Left InvalidTheme

    describe "ログアウト" $ do
        it "コマンドを返す" $
            parseInput "/logout" `shouldBe` Right Logout

    describe "ヘルプ" $ do
        it "コマンドを返す" $
            parseInput "/help" `shouldBe` Right Help

    describe "空入力" $ do
        it "空文字を拒否する" $
            parseInput "" `shouldBe` Left EmptyBody

        it "空白だけを拒否する" $
            parseInput "   \n  " `shouldBe` Left EmptyBody

    describe "CRLF" $ do
        it "二行目以降がある参照を CRLF でも解釈する" $
            parseInput "/136 Workersでも動いた\r\nただし起動に時間がかかる"
                `shouldBe` Right (Append "Workersでも動いた\nただし起動に時間がかかる" (Just 136))

        it "本文が二行目から始まる参照を CRLF でも解釈する" $
            parseInput "/136\r\n本文" `shouldBe` Right (Append "本文" (Just 136))

        it "CRLF の日付移動を解釈する" $
            parseInput "/date 2026-09-18\r\n"
                `shouldBe` Right (Navigate (Just (fromGregorian 2026 9 18)))

        it "本文の CRLF を LF へそろえる" $
            parseInput "一行目\r\n二行目" `shouldBe` Right (Append "一行目\n二行目" Nothing)

        it "エスケープを CRLF でも判定する" $
            parseInput "//date 2026-09-18\r\nメモ"
                `shouldBe` Right (Append "/date 2026-09-18\nメモ" Nothing)
