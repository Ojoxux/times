{-# LANGUAGE OverloadedStrings #-}
module Support.GitHubProfileSpec (spec) where

import Test.Hspec
import Data.Text (Text)
import Support.GitHubProfile

-- 実際に GitHub が返した userResponse を元にした固定データ。
-- トークンなどの秘密は含まない。フィールドは実物どおりの並びと型。
realResponse :: Text
realResponse =
    "{\"login\":\"Ojoxux\",\"id\":75930540,\
    \\"node_id\":\"MDQ6VXNlcjc1OTMwNTQw\",\
    \\"avatar_url\":\"https://avatars.githubusercontent.com/u/75930540?v=4\",\
    \\"gravatar_id\":\"\",\"type\":\"User\",\"site_admin\":false,\
    \\"name\":\"Jou Okuyama\",\"company\":\"@hatena\",\"blog\":\"\",\
    \\"email\":null,\"hireable\":null,\"bio\":null,\
    \\"public_repos\":82,\"followers\":33,\"following\":45}"

spec :: Spec
spec = describe "Support.GitHubProfile" $ do

    it "実際の GitHub レスポンスをパースできる" $
        case parseGitHubProfile realResponse of
            Left e  -> expectationFailure ("パース失敗: " ++ e)
            Right p -> do
                ghpId        p `shouldBe` 75930540
                ghpLogin     p `shouldBe` "Ojoxux"
                ghpName      p `shouldBe` Just "Jou Okuyama"
                ghpAvatarUrl p `shouldBe`
                    Just "https://avatars.githubusercontent.com/u/75930540?v=4"

    -- name は設定していないアカウントでは null になる
    it "name が null でもパースできる" $
        case parseGitHubProfile "{\"login\":\"x\",\"id\":1,\"name\":null}" of
            Left e  -> expectationFailure ("パース失敗: " ++ e)
            Right p -> ghpName p `shouldBe` Nothing

    it "name フィールドが無くてもパースできる" $
        case parseGitHubProfile "{\"login\":\"x\",\"id\":1}" of
            Left e  -> expectationFailure ("パース失敗: " ++ e)
            Right p -> do
                ghpId    p `shouldBe` 1
                ghpName  p `shouldBe` Nothing

    -- id は同一性の根拠なので、欠けていたら通してはいけない
    it "id が無ければ失敗する" $
        parseGitHubProfile "{\"login\":\"x\"}" `shouldSatisfy` isLeft

    it "login が無ければ失敗する" $
        parseGitHubProfile "{\"id\":1}" `shouldSatisfy` isLeft

    it "JSON でなければ失敗する" $
        parseGitHubProfile "not json" `shouldSatisfy` isLeft
  where
    isLeft (Left _) = True
    isLeft _        = False
