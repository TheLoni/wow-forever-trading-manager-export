# Trading Manager Export 1.1.0

A free World of Warcraft: Forever addon for manually reading auction mail. It uses the mailbox UI APIs and stores the capture locally.

## Install and capture

Copy the `TradingManagerExport` folder into Forever's `Interface/AddOns` directory. Enable Trading Manager Export. This release targets interface 16001.

1. Open a mailbox before collecting any money or attachments. Click the round coin by the minimap and choose **Export inbox**, or type `/tminbox`.
2. The addon captures complete successful sales and purchases. If relevant rows are incomplete, one scrollable review window lists their current inbox positions, subjects and reasons. Open those letters and retry with **Export open letter** or `/tmexport`.
3. Drag the minimap coin with the left mouse button to reposition it. A click opens the menu. The position is saved when the UI reloads or logs out.
4. Use **Reload UI** or `/reload` to flush the SavedVariables file. Verify the capture before collecting mail manually.

The addon reads mail. It does not collect attachments or money, delete or send mail, or send data to a service. Ordinary and expired auction mail are skipped. The summary identifies letters that were not yet loaded by the client.

Only one inbox batch is allowed per mailbox visit. Identical invoices in separate slots are distinct. WoW does not provide a persistent mail identifier here, so opening the mailbox again can recapture letters left inside. Keep that in mind when purchases are stored in the inbox.

## Data compatibility

Schema 3 remains in use. The original export ID and append-only sales list are preserved. Purchases are added to a separate append-only list in the same file with item name, Item ID, total quantity, and total amount paid in copper. The amount comes from the buyer invoice bid field, and all readable attachment stacks must match the invoice quantity and item identity. The sales converter reads the original sales list. Purchase import into the desktop application is a separate release.

## Forever acceptance

- Capture a complete unopened sale whose invoice name is missing and verify its name, quantity, fee and gross. An ambiguous subject should be left for manual retry.
- Capture a known unopened purchase, ideally with more than one stack. Compare total quantity and amount paid with the letter.
- Export a mixed inbox. Check that eligible captures are saved, expired or ordinary mail is not reported as incomplete, and only one review window appears when relevant letters are skipped. Retry an incomplete letter without collecting it.
- Drag the coin, click it to open the menu, then reload. Check the position and confirm the existing sales reader still opens the mixed file.

## Save to CSV for Excel

The data file is under _forever_/WTF/Account/<account>/SavedVariables/TradingManagerExport.lua. Keep the saved file and CSV private. Schema 3 also retains one older prototype capture separately as legacy_capture when present. The CSV converter uses the current sales list on schema 3 and leaves the legacy capture intact.

With Python 3 installed, run the companion utility with the input SavedVariables file and a new CSV path:

```powershell
python .\export_sales_csv.py 'C:\path\to\SavedVariables\TradingManagerExport.lua' '.\sales.csv'
```

Open the UTF-8 CSV in Excel. The CSV is a snapshot of the saved list. Repeated conversion produces overlapping snapshots, so use the latest full file. No existing output is overwritten. The CSV is independent of Trading Manager and is not an application import file.

Independent addon, unaffiliated with Blizzard Entertainment. See the [Blizzard addon policy](https://eu.forums.blizzard.com/en/wow/t/wow-user-interface-add-on-development-policy/1642).
