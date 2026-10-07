{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE TemplateHaskell #-}
{-# LANGUAGE NoImplicitPrelude #-}

module Settings.StaticFiles where

import Settings (appStaticDir, compileTimeAppSettings)
import Settings.StaticFiles.Tracked (staticFilesTracked)

-- public/static/img/login-art.jpg なら @{StaticR img_login_art_jpg}。
-- Lucide のアイコンは currentColor を継承させるため Hamlet に埋め込み、
-- 原本の SVG とライセンスは public/static/icons/lucide に置く。
staticFilesTracked (appStaticDir compileTimeAppSettings)
