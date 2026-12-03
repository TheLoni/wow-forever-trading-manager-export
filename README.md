# Trading Manager Export

A prototype for World of Warcraft: Forever that captures one opened auction sale letter for local inspection.

## Install and try

1. Copy the `TradingManagerExport` folder into your Forever client's `Interface/AddOns` folder. This prototype targets interface 16001.
2. Log in and enable **Trading Manager Export** in AddOns. Go to a mailbox and manually open one sold-auction letter without collecting its money.
3. Enter `/tmexport`. A successful capture prints a local confirmation. Log out or run `/reload` so WoW writes the file.
4. Inspect `_forever_/WTF/Account/<account>/SavedVariables/TradingManagerExport.lua` locally. Keep this file private. The source folder does not need it.

## What it captures

Each successful capture replaces the previous sample. The record contains the client build, capture time, invoice type and item name. Quantity and copper amounts are included when the client exposes them. A missing key means unavailable. Zero is preserved. Bid, buyout, deposit, fee and mailbox money are independent raw fields. Pending mail can legitimately report zero attached money.

The command reads two mailbox UI API calls for the currently opened letter. It does not collect money, send or delete mail, operate the auction house, record player names, or transmit data. No Trading Manager importer is included. In-game verification on the Forever client remains pending.

Independent prototype, unaffiliated with Blizzard Entertainment. See the [Blizzard addon policy](https://eu.forums.blizzard.com/en/wow/t/wow-user-interface-add-on-development-policy/1642).
