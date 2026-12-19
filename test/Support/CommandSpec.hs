{-# LANGUAGE OverloadedStrings #-}

module Support.CommandSpec (spec) where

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

        it "廃止した date は本文にする" $
            parseInput "/date 2026-09-18"
                `shouldBe` Right (Append "/date 2026-09-18" Nothing)

        it "二行目以降のコマンドには触らない" $
            parseInput "メモ\n/delete 136"
                `shouldBe` Right (Append "メモ\n/delete 136" Nothing)

        it "本文内の改行と空白を保つ" $
            parseInput "一行目\n  字下げ\n\n空行のあと"
                `shouldBe` Right (Append "一行目\n  字下げ\n\n空行のあと" Nothing)

        it "前後の空白を除く" $
            parseInput "  書く  \n" `shouldBe` Right (Append "書く" Nothing)

    describe "ask" $ do
        it "質問を取り出す" $
            parseInput "/ask 何してた？" `shouldBe` Right (Ask "何してた？")

        it "二行目以降も質問に含める" $
            parseInput "/ask\r\n一行目\r\n二行目" `shouldBe` Right (Ask "一行目\n二行目")

        it "質問が無ければ本文なしにする" $
            parseInput "/ask " `shouldBe` Left EmptyBody

        it "続けて書いた語はコマンドにしない" $
            parseInput "/asking" `shouldBe` Right (Append "/asking" Nothing)

    describe "エスケープ" $ do
        it "ask もエスケープできる" $
            parseInput "//ask 質問" `shouldBe` Right (Append "/ask 質問" Nothing)

        it "コマンドの形に一致するならスラッシュを1つ外す" $
            parseInput "//theme dark"
                `shouldBe` Right (Append "/theme dark" Nothing)

        it "delete もエスケープできる" $
            parseInput "//delete 136" `shouldBe` Right (Append "/delete 136" Nothing)

        it "参照もエスケープできる" $
            parseInput "//136 本文" `shouldBe` Right (Append "/136 本文" Nothing)

        it "theme もエスケープできる" $
            parseInput "//theme" `shouldBe` Right (Append "/theme" Nothing)

        it "logout もエスケープできる" $
            parseInput "//logout" `shouldBe` Right (Append "/logout" Nothing)

        it "妥当でなくてもコマンドの形ならエスケープする" $
            parseInput "//delete abc"
                `shouldBe` Right (Append "/delete abc" Nothing)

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

    describe "削除" $ do
        it "番号を返す" $
            parseInput "/delete 136" `shouldBe` Right (Delete 136)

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

        it "CRLF の削除を解釈する" $
            parseInput "/delete 136\r\n" `shouldBe` Right (Delete 136)

        it "本文の CRLF を LF へそろえる" $
            parseInput "一行目\r\n二行目" `shouldBe` Right (Append "一行目\n二行目" Nothing)

        it "エスケープを CRLF でも判定する" $
            parseInput "//delete 136\r\nメモ"
                `shouldBe` Right (Append "/delete 136\nメモ" Nothing)
