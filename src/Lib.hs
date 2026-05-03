module Lib where

import Data.List (find, intercalate, isInfixOf)
import Data.Maybe (catMaybes, listToMaybe)
import System.Directory (createDirectoryIfMissing, doesDirectoryExist, listDirectory)
import System.FilePath ((</>))
import System.Process (readProcess)

data PicoMode
  = PicoBootloader
  | PicoSerial
  | PicoUsbOnly
  deriving (Show, Ord, Eq)

data PicoInfo = PicoInfo
  { serialDevice :: Maybe String
  , vendorName :: String
  , productName :: String
  , usbSerialNumber :: Maybe String
  , picoMode :: PicoMode
  }
  deriving (Show, Ord, Eq)

getSerialDevices :: IO [String]
getSerialDevices = do
  output <- readProcess "sh" ["-c", "ls /dev/cu.* 2>/dev/null"] []
  pure (lines output)

getUsbRegistry :: IO String
getUsbRegistry = readProcess "ioreg" ["-p", "IOUSB", "-l", "-w", "0"] []

getMountedVolumes :: IO [String]
getMountedVolumes = do
  let volumesRoot = "/Volumes"
  exists <- doesDirectoryExist volumesRoot
  if exists then listDirectory volumesRoot else pure []

splitDeviceBlocks :: [String] -> [[String]]
splitDeviceBlocks = filter isUsbDeviceBlock . filter (not . null) . go []
  where
    go acc [] = [reverse acc | not (null acc)]
    go acc (ln : rest)
      | isDeviceHeader ln = reverse acc : go [ln] rest
      | otherwise = go (ln : acc) rest

isDeviceHeader :: String -> Bool
isDeviceHeader ln =
  "+-o " `isInfixOf` ln && "IOUSBHostDevice" `isInfixOf` ln

isUsbDeviceBlock :: [String] -> Bool
isUsbDeviceBlock = any isDeviceHeader

extractQuotedValue :: String -> Maybe String
extractQuotedValue ln =
  case dropWhile (/= '"') (drop 1 (dropWhile (/= '=') ln)) of
    '"' : rest -> Just (takeWhile (/= '"') rest)
    _ -> Nothing

lookupField :: String -> [String] -> Maybe String
lookupField fieldName =
  (>>= extractQuotedValue) . find (isInfixOf fieldName)

getVendorName :: [String] -> Maybe String
getVendorName block =
  lookupField "\"USB Vendor Name\"" block
    <|> lookupField "\"kUSBVendorString\"" block

getProductName :: [String] -> Maybe String
getProductName block =
  lookupField "\"USB Product Name\"" block
    <|> lookupField "\"kUSBProductString\"" block

getSerialNumber :: [String] -> Maybe String
getSerialNumber block =
  lookupField "\"USB Serial Number\"" block
    <|> lookupField "\"kUSBSerialNumberString\"" block

isPicoBlock :: [String] -> Bool
isPicoBlock block =
  any containsAny searchable
  where
    searchable = catMaybes [getVendorName block, getProductName block]
    picoMarkers =
      [ "raspberry pi"
      , "rp2 boot"
      , "micropython"
      , "pico"
      ]
    containsAny val = any (`isInfixOf` lower val) picoMarkers
    lower = map toLowerAscii

serialCandidates :: [String] -> [String]
serialCandidates =
  filter
    ( \dev ->
        any (`isInfixOf` dev)
          [ "usbmodem"
          , "usbserial"
          , "ttyACM"
          ]
    )

bootVolumeCandidates :: [String] -> [String]
bootVolumeCandidates =
  filter
    ( \name ->
        any (`isInfixOf` map toLowerAscii name)
          [ "rpi-rp2"
          , "rp2"
          ]
    )

classifyMode :: String -> Maybe String -> PicoMode
classifyMode productName' maybeSerial
  | "rp2 boot" `isInfixOf` lower productName' = PicoBootloader
  | maybeSerial /= Nothing = PicoSerial
  | otherwise = PicoUsbOnly
  where
    lower = map toLowerAscii

detectPico :: IO (Maybe PicoInfo)
detectPico = do
  serials <- getSerialDevices
  usbRegistry <- getUsbRegistry
  volumes <- getMountedVolumes
  let usbBlocks = splitDeviceBlocks (lines usbRegistry)
      maybeBlock = find isPicoBlock usbBlocks
      maybeSerial = listToMaybe (serialCandidates serials)
      maybeBootVolume = listToMaybe (bootVolumeCandidates volumes)
  pure $
    case maybeBlock of
      Just block -> do
        vendor <- getVendorName block
        productName' <- getProductName block
        let serialNumber = getSerialNumber block
            mode = classifyMode productName' maybeSerial
        pure
          PicoInfo
            { serialDevice = maybeSerial
            , vendorName = vendor
            , productName = productName'
            , usbSerialNumber = serialNumber
            , picoMode = mode
            }
      Nothing ->
        case maybeBootVolume of
          Just volumeName ->
            Just
              PicoInfo
                { serialDevice = Nothing
                , vendorName = "Raspberry Pi"
                , productName = volumeName
                , usbSerialNumber = Nothing
                , picoMode = PicoBootloader
                }
          Nothing -> Nothing

renderPicoInfo :: PicoInfo -> [String]
renderPicoInfo info =
  [ "Detected Raspberry Pi Pico-compatible device:"
  , "  Mode: " ++ renderMode (picoMode info)
  , "  USB vendor: " ++ vendorName info
  , "  USB product: " ++ productName info
  ]
    ++ optionalLine "  Serial device: " (serialDevice info)
    ++ optionalLine "  USB serial: " (usbSerialNumber info)
    ++ modeHint (picoMode info)
  where
    optionalLine prefix = maybe [] (\val -> [prefix ++ val])
    modeHint PicoBootloader =
      [ "  Ready to flash UF2 files over the mounted RPI-RP2 volume." ]
    modeHint PicoSerial =
      [ "  USB serial is available for runtime communication." ]
    modeHint PicoUsbOnly =
      [ "  USB device is present, but no serial port was detected." ]

renderMode :: PicoMode -> String
renderMode PicoBootloader = "BOOTSEL / mass-storage"
renderMode PicoSerial = "USB serial"
renderMode PicoUsbOnly = "USB device only"

run :: IO ()
run = do
  maybePico <- detectPico
  case maybePico of
    Just picoInfo -> mapM_ putStrLn (renderPicoInfo picoInfo)
    Nothing ->
      putStrLn $
        intercalate
          "\n"
          [ "No Raspberry Pi Pico-compatible device was detected."
          , "Expected one of:"
          , "  - BOOTSEL mode: RP2 Boot / RPI-RP2"
          , "  - serial mode: a /dev/cu.usbmodem* device"
          ]

toLowerAscii :: Char -> Char
toLowerAscii c
  | 'A' <= c && c <= 'Z' = toEnum (fromEnum c + 32)
  | otherwise = c

infixr 3 <|>

(<|>) :: Maybe a -> Maybe a -> Maybe a
Nothing <|> rhs = rhs
lhs <|> _ = lhs

data BlinkStep
  = ToggleLed
  | DelayUs Int
  deriving (Show, Eq)

blinkLoop :: [BlinkStep]
blinkLoop =
  cycle
    [ ToggleLed
    , DelayUs 200000
    ]

writeBlinkHsProject :: FilePath -> FilePath -> IO ()
writeBlinkHsProject outDir sdkPath = do
  createDirectoryIfMissing True outDir
  writeFile (outDir </> "CMakeLists.txt") (renderBlinkHsCMake sdkPath)
  writeFile (outDir </> "main.c") renderBlinkHsMainC

renderBlinkHsCMake :: FilePath -> String
renderBlinkHsCMake sdkPath =
  unlines
    [ "cmake_minimum_required(VERSION 3.21)"
    , ""
    , "if (NOT PICO_SDK_PATH AND DEFINED ENV{PICO_SDK_PATH})"
    , "  set(PICO_SDK_PATH $ENV{PICO_SDK_PATH})"
    , "endif()"
    , ""
    , "include(${PICO_SDK_PATH}/external/pico_sdk_import.cmake)"
    , ""
    , "project(blink_hs C CXX ASM)"
    , ""
    , "set(CMAKE_C_STANDARD 11)"
    , "set(CMAKE_CXX_STANDARD 17)"
    , ""
    , "pico_sdk_init()"
    , ""
    , "add_executable(blink_hs"
    , "  main.c"
    , ")"
    , ""
    , "target_link_libraries(blink_hs"
    , "  pico_stdlib"
    , "  pico_cyw43_arch_none"
    , ")"
    , ""
    , "pico_enable_stdio_uart(blink_hs 0)"
    , "pico_enable_stdio_usb(blink_hs 0)"
    , ""
    , "target_compile_definitions(blink_hs PRIVATE"
    , "  PICO_DEFAULT_LED_PIN=CYW43_WL_GPIO_LED_PIN"
    , ")"
    , ""
    , "if (PICO_CYW43_SUPPORTED)"
    , "  target_compile_definitions(blink_hs PRIVATE"
    , "    BLINK_USE_CYW43=1"
    , "  )"
    , "endif()"
    , ""
    , "target_include_directories(blink_hs PRIVATE"
    , "  " <> sdkPath <> "/src/rp2_common/pico_cyw43_arch/include"
    , "  " <> sdkPath <> "/lib/cyw43-driver/src"
    , ")"
    , ""
    , "pico_add_extra_outputs(blink_hs)"
    ]

renderBlinkHsMainC :: String
renderBlinkHsMainC =
  unlines $
    [ "#include <stdbool.h>"
    , "#include \"pico/cyw43_arch.h\""
    , "#include \"pico/stdlib.h\""
    , ""
    , "int main(void) {"
    , "#if BLINK_USE_CYW43"
    , "    if (cyw43_arch_init()) {"
    , "        return 1;"
    , "    }"
    , "    bool led_on = false;"
    , "#else"
    , "    const uint led_pin = PICO_DEFAULT_LED_PIN;"
    , ""
    , "    gpio_init(led_pin);"
    , "    gpio_set_dir(led_pin, GPIO_OUT);"
    , "#endif"
    , ""
    , "    while (true) {"
    ]
      ++ map ("        " ++) (concatMap renderBlinkStep (take 2 blinkLoop))
      ++ [ "    }"
         , "}"
         ]

renderBlinkStep :: BlinkStep -> [String]
renderBlinkStep ToggleLed =
  [ "#if BLINK_USE_CYW43"
  , "led_on = !led_on;"
  , "cyw43_arch_gpio_put(CYW43_WL_GPIO_LED_PIN, led_on);"
  , "#else"
  , "gpio_xor_mask(1u << PICO_DEFAULT_LED_PIN);"
  , "#endif"
  ]
renderBlinkStep (DelayUs micros) =
  [ "sleep_ms(" <> show (micros `div` 1000) <> ");" ]
