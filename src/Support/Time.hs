{- | JST の日付解釈。

  DB は UTC で持ち、「どの日の投稿か」の解釈だけをアプリ側で行う。
  個人 times なので利用者のタイムゾーンは考慮せず JST 固定にする。
  JST はサマータイムを持たないため、固定オフセットで表せる。
-}
module Support.Time
    ( jst
    , jstDay
    ) where

import Data.Time
    ( Day
    , TimeZone
    , UTCTime
    , hoursToTimeZone
    , localDay
    , utcToLocalTime
    )

-- | 日本標準時
jst :: TimeZone
jst = hoursToTimeZone 9

-- | その時刻が JST でどの日に属するか
jstDay :: UTCTime -> Day
jstDay = localDay . utcToLocalTime jst
