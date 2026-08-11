{-# LANGUAGE OverloadedStrings #-}

-- | GitHub OAuth のコールバックで受け取るプロフィール情報。
--
--   yesod-auth-oauth2 は credsExtra に
--     ("accessToken", ...) と ("userResponse", <JSON文字列>)
--   の2つだけを入れてくる（実測で確認）。個別のキーには分かれていないため、
--   userResponse の JSON をここでパースする。
module Support.GitHubProfile
    ( GitHubProfile(..)
    , parseGitHubProfile
    ) where

import Data.Aeson (FromJSON(..), (.:), (.:?), withObject, eitherDecodeStrict)
import Data.Text (Text)
import Data.Text.Encoding (encodeUtf8)

data GitHubProfile = GitHubProfile
    { ghpId        :: Int         -- ^ 数値 ID。同一性の根拠にする
    , ghpLogin     :: Text        -- ^ 表示・招待の照合用。改名されうる
    , ghpName      :: Maybe Text  -- ^ 表示名。設定していなければ null
    , ghpAvatarUrl :: Maybe Text
    }
    deriving (Eq, Show)

instance FromJSON GitHubProfile where
    parseJSON = withObject "GitHubProfile" $ \o -> GitHubProfile
        <$> o .:  "id"
        <*> o .:  "login"
        <*> o .:? "name"
        <*> o .:? "avatar_url"

-- | credsExtra の "userResponse" に入っている JSON 文字列をパースする
parseGitHubProfile :: Text -> Either String GitHubProfile
parseGitHubProfile = eitherDecodeStrict . encodeUtf8
