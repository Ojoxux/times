{-# LANGUAGE OverloadedStrings #-}

{- | 固定6種の絵文字。コンストラクタは公開しない。
  'parseEmoji' を通った値だけが 'Emoji' として存在できる。
-}
module Support.Emoji
    ( Emoji -- 型のみ公開。コンストラクタは隠す
    , emojiText
    , allEmoji
    , parseEmoji
    ) where

import Data.Text (Text)

newtype Emoji = Emoji Text
    deriving (Eq, Ord, Show)

-- | 表示・DB 保存用にテキストを取り出す
emojiText :: Emoji -> Text
emojiText (Emoji t) = t

-- | 受理する6種。表示順もこの順序に従う
allEmoji :: [Emoji]
allEmoji =
    map
        Emoji
        [ "\128077" -- 👍
        , "\127881" -- 🎉
        , "\128064" -- 👀
        , "\128514" -- 😂
        , "\128591" -- 🙏
        , "\128293" -- 🔥
        ]

-- | 唯一の 'Emoji' 生成手段
parseEmoji :: Text -> Maybe Emoji
parseEmoji t
    | Emoji t `elem` allEmoji = Just (Emoji t)
    | otherwise = Nothing
