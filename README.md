# Trading Manager Export 1.0.3

Free, standalone World of Warcraft: Forever addon for capturing completed auction sale invoices from the mailbox. The Lua and TOC source is included in full. There are no paid features, in-game ads, donation prompts, accounts or network uploads. The addon is independent of Blizzard Entertainment.

## Installation

Download the source archive for the tagged version and put the inner TradingManagerExport folder in the Forever client's Interface/AddOns folder. This version targets interface 16001. Enable **Trading Manager Export** in the game and log in or reload.

## Capture and export

1. Open a mailbox before collecting sale proceeds. Use the minimap menu's **Export inbox sales** or type /tminbox. The addon checks the loaded inbox on request and summarizes captured, incomplete and unreadable entries. Version 1.0.3 additionally counts unavailable item names, quantities and gross amounts separately. If a sale is incomplete during bulk capture, open its letter and retry manually.
2. If a sale was missed, open its letter and use **Export open sale** or /tmexport before collecting it. The addon leaves mail, attachments and auctions for you to handle.
3. Choose **Reload UI**, type /reload or log out to save the capture list to disk.
4. Keep your local SavedVariables file private. The companion Python converter reads it without executing Lua. The C# source for the separate Windows converter is also included.

The saved list is append-only during normal use and 1.0.2 adds a persistent export ID. Updated converters include the export ID and row position so Trading Manager 1.1 can recognize overlapping snapshots. Capturing the same letter again creates a new row and can therefore create a second imported sale. Avoid capturing the same letter twice.

## Convert to CSV

Run the following with Python 3, replacing the input placeholder with the path to your own SavedVariables file.

```text
python export_sales_csv.py <saved-variables-file> sales.csv
```

The converter writes a new UTF-8 snapshot and leaves any existing output intact. Keep the saved list and CSV private. Gross, auction fee, deposit and attached money are separate fields. Missing values and zero are distinct. Captured time records when the addon read the invoice.

The 1.0.2 addon export and conversion were exercised on Forever with the resulting CSV imported into the isolated Trading Manager 1.1 Beta. The package uses only the game's mailbox and interface APIs through user-initiated actions, with no mail collection, deletion, sending or auction posting.

[Blizzard UI Add-On Development Policy](https://us.forums.blizzard.com/en/wow/t/ui-add-on-development-policy/24534)
