{-# LANGUAGE OverloadedStrings #-}

{- | 入力欄の一行目をコマンドとして解釈する。

  コマンドは許可リストで、`/<番号>`、`/date`、`/delete`、`/theme`、
  `/logout`、`/help` の6つだけ。それ以外の `/` 始まりは本文として扱う。
  `/srv/...` のようなパスをそのまま書けるようにするため。

  一行目が `//` で始まり、`/` を1つ外すとコマンドの形に一致する場合だけ、
  `/` を1つ外して本文にする。無条件に外すと `// TODO` の先頭が黙って
  消えるため、条件を付ける。

  判定するのは一行目だけ。二行目以降には触れない。

  DB を知らないので、番号が実在するかは判定しない。存在確認は Handler が
  Service 経由で行う。`LogEntryId` ではなく `Int64` を返すのは、この層へ
  persistent を持ち込まないため。
-}
module Support.Command
    ( Command (..)
    , CommandError (..)
    , parseInput
    , commandHelp
    ) where

import Data.Char (isDigit)
import Data.Int (Int64)
import Data.Text (Text)
import qualified Data.Text as T
import Data.Time (Day)
import Data.Time.Format.ISO8601 (iso8601ParseM)
import Support.Theme (Theme, parseTheme)
import Text.Read (readMaybe)

data Command
    = -- | 本文と、あれば参照先の番号
      Append Text (Maybe Int64)
    | -- | 指定した JST の日へ移動する。Nothing は引数なし＝最新へ戻る
      Navigate (Maybe Day)
    | -- | 削除の確認を出す
      ConfirmDelete Int64
    | -- | テーマを切り替える。Nothing は引数なし＝トグルを表す
      SetTheme (Maybe Theme)
    | -- | ログアウトする
      Logout
    | -- | コマンドの一覧を出す
      Help
    deriving (Eq, Show)

data CommandError
    = EmptyBody
    | InvalidDate
    | InvalidNumber
    | InvalidTheme
    deriving (Eq, Show)

parseInput :: Text -> Either CommandError Command
parseInput input = case unescape raw of
    Just escaped -> plain escaped
    Nothing -> case command raw of
        Just result -> result
        Nothing -> plain raw
    where
        raw = normalizeLineEndings input

{- | ブラウザの textarea は改行を CRLF にそろえて送ってくる
  （HTML の application/x-www-form-urlencoded シリアライズの仕様）。
  そろえないと一行目の末尾に "\r" が残り、"/136\r" のような
  トークンが数字判定にも通らずコマンドとして認識されない。
-}
normalizeLineEndings :: Text -> Text
normalizeLineEndings = T.replace "\r" "\n" . T.replace "\r\n" "\n"

{- | 一行目が "//" で始まり、"/" を1つ外すとコマンドの形に一致するなら、
  外した後の入力全体を返す。妥当かどうかは問わない。
-}
unescape :: Text -> Maybe Text
unescape raw = do
    rest <- T.stripPrefix "//" (fst (split raw))
    _ <- command (T.cons '/' rest)
    T.stripPrefix "/" raw

-- | コマンドを含まない、ただの本文として扱う。
plain :: Text -> Either CommandError Command
plain raw
    | T.null body = Left EmptyBody
    | otherwise = Right (Append body Nothing)
    where
        body = T.strip raw

{- | コマンドの形に一致すれば Just を返す。

  Just (Left _) は「コマンドではあるが壊れている」を表す。
  Nothing は「そもそもコマンドではない」を表し、本文として扱われる。
-}
command :: Text -> Maybe (Either CommandError Command)
command raw = do
    rest <- T.stripPrefix "/" first
    dispatch (T.break (== ' ') rest)
    where
        (first, others) = split raw

        dispatch (token, argPart)
            | T.null token = Nothing
            | T.all isDigit token = Just (reference token (multiline argPart))
            | token == "date" = Just (navigate (T.strip argPart))
            | token == "delete" = Just (confirmDelete (T.strip argPart))
            | token == "theme" = Just (setTheme (T.strip argPart))
            | token == "logout" = Just (Right Logout)
            | token == "help" = Just (Right Help)
            | otherwise = Nothing

        -- 一行目の残りと二行目以降をつなぐ。内側の改行と空白は保つ。
        multiline argPart = T.strip (T.intercalate "\n" (argPart : others))

        reference token body
            | T.null body = Left EmptyBody
            | otherwise = case number token of
                Nothing -> Left InvalidNumber
                Just n -> Right (Append body (Just n))

        navigate arg
            | T.null arg = Right (Navigate Nothing)
            | otherwise = case iso8601ParseM (T.unpack arg) of
                Nothing -> Left InvalidDate
                Just day -> Right (Navigate (Just day))

        confirmDelete arg = case number arg of
            Nothing -> Left InvalidNumber
            Just n -> Right (ConfirmDelete n)

        setTheme arg
            | T.null arg = Right (SetTheme Nothing)
            | otherwise = case parseTheme arg of
                Nothing -> Left InvalidTheme
                Just t -> Right (SetTheme (Just t))

-- | 一行目と、それ以降の行に分ける。
split :: Text -> (Text, [Text])
split raw = case T.lines raw of
    [] -> ("", [])
    (l : ls) -> (l, ls)

number :: Text -> Maybe Int64
number t
    | T.null t = Nothing
    | T.all isDigit t = readMaybe (T.unpack t)
    | otherwise = Nothing

{- | `/help` が返す一覧の文言。

  コマンドを足したら、モジュール冒頭 Haddock の許可リストと合わせて
  ここも直す。
-}
commandHelp :: Text
commandHelp =
    T.intercalate
        "\n"
        [ "/<番号> 本文 — その番号への返信として投稿する"
        , "/date YYYY-MM-DD — その日のログへ移動する"
        , "/date — 最新のログへ戻る"
        , "/delete <番号> — 削除の確認画面を出す"
        , "/theme dark|light — テーマを変える（引数なしでトグル）"
        , "/logout — ログアウトする"
        , "/help — この一覧を出す"
        , "本文を / で始めたいときは // と書く"
        ]
