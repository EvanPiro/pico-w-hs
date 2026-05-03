module Main where

import Lib
import System.Environment (getArgs)

main :: IO ()
main = do
  args <- getArgs
  case args of
    ["--emit-blink-hs", outDir, sdkPath] -> writeBlinkHsProject outDir sdkPath
    _ -> run
  
