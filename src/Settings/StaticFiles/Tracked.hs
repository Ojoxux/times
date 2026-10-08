{- | 中身のハッシュが変わったら呼び出し側を再コンパイルさせる staticFiles。

  staticFiles はファイルを GHC の依存に記録しないので、差し替えても古い
  ?etag= が残る。cabal に GHC を呼ばせるため、ファイルは extra-source-files
  にも並べる。新しく足したファイルは検知できないので、そのときは
  Settings.StaticFiles を書き換えて再コンパイルさせる。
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
