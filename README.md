# Marshal Tracker for iPhone

A native iPhone logbook for race marshals. Record shifts offline, estimate regular and overtime pay in BHD, track outstanding payments and sync with Notion.

<img src="Preview/light.png" width="220" alt="Light dashboard"> <img src="Preview/detail.png" width="220" alt="Event details"> <img src="Preview/editor.png" width="220" alt="Overtime editor">

## Install

In LiveContainer, open **Sources → +**, paste the URL below and confirm. Expand **Marshal Tracker** and tap **Install**.

```text
https://raw.githubusercontent.com/Lui35/MarshalTracker/main/app.json
```

### Manual installation

Download [MarshalTracker.ipa](https://github.com/Lui35/MarshalTracker/releases/latest/download/MarshalTracker.ipa) on an iPhone running iOS 17 or later. Import it from the + menu in [LiveContainer](https://github.com/LiveContainer/LiveContainer). The public build is unsigned and requires signing by your sideloading setup. Keep the same data container for updates.

## Plan a shift and record overtime

Save an event before it starts. Gray cards show **Upcoming** or **In progress** until the finish time in Bahrain. The estimated amount stays visible, and completed shifts count toward earnings and expected payments. Open an event and choose **Edit times** to change the date, start or finish, or add 15, 30 or 60 minutes. Check the pay preview and tap **Save changes**.

Changes save on the phone first. The cloud icon opens sync details and a retry button. If you leave the app before an upload finishes, reopen it online to resume. Time edits update the existing Notion date range. Notion recalculates pay and the expected payment month.

## Earnings and payments

In Stats, choose Monthly for a single event year or Yearly to compare years. Touch a bar for its total. Green checkmarks mean paid and orange clocks mean unpaid. The ring measures the share of earnings paid. Tap an expected payment month to see its unpaid events across all event years. The app uses the month of the Notion formula in Bahrain time. The day is not a payment deadline.

## Delete and restore

Open an event, choose Delete event and confirm. A synced event requires an internet connection and moves to Notion Trash. Restore it in Notion and refresh the app. Unsynced events move to Settings → Local Trash on this device. Restoring one puts it back in the sync queue.

## Connect Notion

Open **Set up your Notion table** on Home or **Settings → Table template and setup** for an offline guide with copyable formulas. Offline logging works without a connection. For sync, use a Notion data source with these exact property names.

| Property | Type |
| --- | --- |
| Name | Title |
| Date | Date range with start and end times |
| Paid | Status with Not Paid (default) and Paid options |
| Total Hours | Formula returning hours worked |
| To Pay | Formula returning a number in BHD |
| To Be Paid At | Formula returning the expected payment date |

### Formula template

Add the properties in this order. Copy each expression into the corresponding formula editor.

**Total Hours**

```
dateBetween(dateEnd(prop("Date")), dateStart(prop("Date")), "minutes") / 60
```

**To Pay**

```
if(prop("Total Hours") <= 8, prop("Total Hours") * 2.5, 20 + (prop("Total Hours") - 8) * 5)
```

**To Be Paid At**

```
dateAdd(dateAdd(dateSubtract(prop("Date"), date(prop("Date")), "days"), 2, "months"), 1, "days")
```

A 07:00–17:00 shift on 10 October should show 10 hours, BHD 30.000 and an expected payment in December.

### Database access

1. Create an [internal Notion connection](https://www.notion.so/my-integrations) with read, insert and update content access. Open the event database as a full page and choose **••• → More → Connections**. Select the connection and confirm access to the database only.
2. Copy your data source ID from the database’s Manage data sources menu. Use the data source ID rather than the view ID.
3. In Marshal Tracker → Settings, enter the data source ID and connection secret. Tap **Connect and sync**. This uploads pending events and payment changes. Keep the secret private. Use a separate app data container for each database.

## Working offline

Save events in Bahrain time. Select Ends the next day for overnight shifts. A pending event stays in the local app container until synced. Reopen online, pull down on Home or Events, or tap Sync now. Avoid deleting the app or its data container until all changes have synced. Disconnect removes the secret and retains cached data.

The app treats identical event names and start/end times as one event. Mark a payment in event details. Pending local payment changes take precedence on sync. Make name corrections in Notion, then refresh. Statistics group earnings by event year. Expected payments use all unpaid records with dates from Notion. Offline estimates use BHD 2.500/hour through eight hours and BHD 5.000/hour afterwards. The payment month and final pay come from Notion.

## Development

Open MarshalTracker.xcodeproj in Xcode and select your signing team for a device build. Source files are in App. If regenerating the project, run xcodegen generate. The standalone checks use a mock service and a temporary file.

    mkdir -p .build
    swiftc App/Notion.swift App/Ledger.swift Tests/Check.swift -o .build/check && .build/check

Preview images use fictional events. The release includes no sample records or Notion credentials.
