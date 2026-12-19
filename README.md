# Marshal Tracker for iPhone

A native iPhone logbook for race marshals. Record shifts offline, estimate regular and overtime pay in BHD, track outstanding payments and sync with Notion.

<img src="Preview/light.png" width="220" alt="Light dashboard"> <img src="Preview/dark.png" width="220" alt="Dark dashboard"> <img src="Preview/stats.png" width="220" alt="Earnings statistics">

## Install

In LiveContainer, open **Sources → +**, paste the URL below and confirm. Expand **Marshal Tracker** and tap **Install**.

```text
https://raw.githubusercontent.com/Lui35/MarshalTracker/main/app.json
```

### Manual installation

Download [MarshalTracker.ipa](https://github.com/Lui35/MarshalTracker/releases/latest/download/MarshalTracker.ipa) on an iPhone running iOS 17 or later. Import it from the + menu in [LiveContainer](https://github.com/LiveContainer/LiveContainer). The public build is unsigned and requires signing by your sideloading setup. Keep the same data container for updates.

## Connect Notion

Offline logging works without a connection. For sync, use a Notion data source with these exact property names.

| Property | Type |
| --- | --- |
| Name | Title |
| Date | Date range with start and end times |
| Paid | Status with Paid and Not Paid options |
| To Pay | Formula returning a number in BHD |
| To Be Paid At | Formula returning the expected payment date |

1. Create an [internal Notion connection](https://www.notion.so/my-integrations) with read, insert and update content access. Grant it access to your event database.
2. Copy your data source ID from the database’s Manage data sources menu. Use the data source ID rather than the view ID.
3. In Marshal Tracker → Settings, enter the data source ID and connection secret. Tap **Connect and sync**. This uploads pending events and payment changes. Keep the secret private. Use a separate app data container for each database.

## Working offline

Save events in Bahrain time. Select Ends the next day for overnight shifts. A pending event stays in the local app container until synced. Reopen online, pull down on Home or Events, or tap Sync now. Avoid deleting the app or its data container until all changes have synced. Disconnect removes the secret and retains cached data.

The app treats identical event names and start/end times as one event. Mark a payment in event details. Pending local payment changes take precedence on sync. Make name or time corrections to synced events in Notion, then refresh. Statistics group earnings by event year. Expected payments use all unpaid records with dates from Notion. Offline estimates use BHD 2.500/hour through eight hours and BHD 5.000/hour afterwards. The payment date and final pay come from Notion.

## Development

Open MarshalTracker.xcodeproj in Xcode and select your signing team for a device build. Source files are in App. If regenerating the project, run xcodegen generate. The standalone checks use a mock service and a temporary file.

    mkdir -p .build
    swiftc App/Notion.swift App/Ledger.swift Tests/Check.swift -o .build/check && .build/check

Preview images use fictional events. The release includes no sample records or Notion credentials.
