{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE NoImplicitPrelude #-}

-- | Cloudflare Workers 版の入口。ネイティブ版の Application.appMain に当たる。
module Main (main) where

import Application ()
import qualified Cloudflare.Workers.AI as AI
import qualified Cloudflare.Workers.D1 as D1
import qualified Cloudflare.Workers.Env as Env
import Database.Persist.D1 (createD1Pool)
import Import
import Network.HTTP.Client.Cloudflare (newFetchManager)
import Network.Wai.Handler.Cloudflare (runCloudflareWith)
import Network.Wai.Middleware.AcceptOverride (acceptOverride)
import Network.Wai.Middleware.Autohead (autohead)
import Network.Wai.Middleware.MethodOverride (methodOverride)
import System.Log.FastLogger (defaultBufSize, newStdoutLoggerSet)
import Yesod.Cloudflare.Session (SessionKeys (..), cloudflareSessionBackend)
import Yesod.Cloudflare.Static (assetsStatic)

foreign export javascript "workerMain" main :: IO ()

main :: IO ()
main = runCloudflareWith $ \env -> do
    -- Worker の vars と secrets は環境変数として見える。
    settings <- loadYamlSettings [] [configSettingsYmlValue] useEnv
    pool <- D1.d1 env "DB" >>= createD1Pool
    ai <- AI.ai env "AI"
    let runModel model input = first AI.aiMessage <$> try (AI.run ai model input)
    manager <- newFetchManager
    logger <- newStdoutLoggerSet defaultBufSize >>= makeYesodLogger
    current <- Env.var env "SESSION_KEY"
    old <- Env.lookupVar env "SESSION_KEY_OLD"
    session <- cloudflareSessionBackend (SessionKeys current (maybeToList old)) 120
    -- ネイティブ版の defaultMiddlewaresNoLogging から gzip を除いたもの（圧縮は Workers がする）。
    acceptOverride
        . autohead
        . methodOverride
        <$> toWaiAppPlain
            App
                { appSettings = settings
                , appStatic = assetsStatic
                , appConnPool = pool
                , appHttpManager = manager
                , appRunModel = Just runModel
                , appLogger = logger
                , appSessionBackend = session
                }
