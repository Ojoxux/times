{- | 依存を記録する staticFiles。

  staticFiles はファイルの中身のハッシュを URL（@?etag=…@）に埋め込むが、
  そのファイルを GHC に依存として知らせない。そのため、ファイルを差し替えても
  呼び出し側のモジュールが再コンパイルされず、古いハッシュの URL が残る。
  ここでファイルごとに addDependentFile してから staticFiles を呼び、
  差し替えたら再コンパイルされるようにする。

  GHC がこの依存を見るのは cabal が GHC を呼んだときだけなので、
  times-ojoxux.cabal の extra-source-files にも同じファイルを並べてある。
  public/static に新しい種類（拡張子）のファイルを足したら、そちらにも足す。

  workers-wai の Yesod.Cloudflare.Static.staticFilesTracked と同じもの。
  あちらは wasm 専用のパッケージにあり、ネイティブと共有するコードから
  import できないので、ここに置く。

  Template Haskell の段階制約で、splice の中で使う関数は別のモジュールに
  置く必要がある。そのため Settings.StaticFiles と分けている。
-}
module Settings.StaticFiles.Tracked
    ( staticFilesTracked
    ) where

import Control.Monad (filterM, forM)
import Language.Haskell.TH (Dec, Q, runIO)
import Language.Haskell.TH.Syntax (addDependentFile)
import System.Directory (doesDirectoryExist, doesFileExist, listDirectory)
import Yesod.Static (staticFiles)

staticFilesTracked :: FilePath -> Q [Dec]
staticFilesTracked dir = do
    files <- runIO (listFiles dir)
    mapM_ addDependentFile files
    staticFiles dir

-- | staticFiles と同じく、ドットで始まる名前と tmp を除いた全ファイル。
listFiles :: FilePath -> IO [FilePath]
listFiles dir = do
    names <- filter visible <$> listDirectory dir
    let paths = map (\n -> dir ++ "/" ++ n) names
    files <- filterM doesFileExist paths
    dirs <- filterM doesDirectoryExist paths
    nested <- forM dirs listFiles
    pure (files ++ concat nested)
    where
        visible ('.' : _) = False
        visible "tmp" = False
        visible _ = True
