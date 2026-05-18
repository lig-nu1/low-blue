# OfflineChat

OfflineChat is an iPhone chat prototype that works without internet by using Apple's
MultipeerConnectivity framework. Nearby iPhones discover each other over peer-to-peer
Wi-Fi and Bluetooth, then exchange text, photos, videos, and audio files directly.

## What it supports

- Offline discovery of nearby iPhones
- Text messages
- Photo and video sending from the photo library
- Audio recording and sending as `.m4a`
- Generic file sending through the iOS file picker
- Local saving of received attachments
- Russian-first UI strings

## Important limits

- The real range depends on the device, train/plane cabin, interference, and whether
  Wi-Fi and Bluetooth are enabled. Expect Bluetooth-style short range in many cases;
  peer-to-peer Wi-Fi can reach farther, but 100 meters is not guaranteed.
- In airplane mode, users usually need to manually turn Wi-Fi and/or Bluetooth back on.
- iOS local network permission must be accepted on first launch.
- To run on a real iPhone, open the project in Xcode on macOS and set your Apple
  Developer Team in Signing & Capabilities.

## Run on iPhone

1. Open `OfflineChat.xcodeproj` in Xcode.
2. Select the `OfflineChat` target.
3. In Signing & Capabilities, choose your team.
4. Connect two iPhones, enable Wi-Fi and Bluetooth on both.
5. Build and run the app on both phones.
6. Accept Local Network, Photo Library, and Microphone permissions when prompted.

