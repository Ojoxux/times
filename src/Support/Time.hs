-- | JST の日付解釈。
--
--   DB は UTC で持ち、「どの日の投稿か」の解釈だけをアプリ側で行う。
--   個人 times なので閲覧者のタイムゾーンは考慮せず JST 固定にする。
--   JST はサマータイムを持たないため、固定オフセットで表せる。
module Support.Time
    ( jst
    , jstDay
    , dayStartUtc
    ) where

import Data.Time
    ( Day
    , LocalTime(..)
    , TimeZone
    , UTCTime
    , hoursToTimeZone
    , localDay
    , localTimeToUTC
    , midnight
    , utcToLocalTime
    )

-- | 日本標準時
jst :: TimeZone
jst = hoursToTimeZone 9

-- | その時刻が JST でどの日に属するか
jstDay :: UTCTime -> Day
jstDay = localDay . utcToLocalTime jst

-- | JST のその日の 00:00 にあたる UTC 時刻。
--   SQL の範囲比較の境界に使う（下限は含む、上限は含まない）
dayStartUtc :: Day -> UTCTime
dayStartUtc d = localTimeToUTC jst (LocalTime d midnight)
