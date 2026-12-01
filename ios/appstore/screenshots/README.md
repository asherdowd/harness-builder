# App Store screenshots

Uploaded to App Store Connect by hand. Kept here so the set is versioned with the release.

| Folder | Device | Size | Notes |
| --- | --- | --- | --- |
| `ipad-13/` | iPad Pro 13-inch simulator | 2064 x 2752, no alpha | Accepted for the 13" iPad slot |
| `iphone-6.9/` | iPhone 6.9" simulator (Pro Max class) | 1320 x 2868, no alpha | To be added |

Capture with Cmd-S in the Simulator, after
`xcrun simctl status_bar booted override --time 9:41 --batteryState charged --batteryLevel 100`.
Strip the alpha channel before upload (App Store Connect rejects it).
