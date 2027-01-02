# Thrifty Jenkins

Find flips, whisper every seller an offer, manage the replies, relist what you bought.

## Install

1. Download the zip of the [latest release](https://github.com/raghavshxrma/Thrifty-Jenkins/releases/latest), extract it and double-click `Install.cmd`.
2. Approve the Windows prompt and pick your auction houses by number.
3. Restart WoW once, then type `/thrifty` or open the auction house.

The installer copies the addon into `_forever_\Interface\AddOns\ThriftyJenkins` and starts a Windows
service called "Thrifty Jenkins market data". Run `Install.cmd` again to change auction houses.
`Uninstall.cmd` removes the service.

Later versions install themselves, see [Updates](#updates). Versions before 1.1.0 cannot do that: run the new `Install.cmd` once.

## Use

| Tab | What you do |
| --- | --- |
| Deals | Click an item. Its sellers load from the live auction house. Click **Whisper all**. Or check several items and click **Whisper checked items**. |
| Chats | A messenger with bubbles, search, drafts and delivery status. Each reply is read for a yes, a no or a price, and the next step is one button. |
| Sell | Bought items are priced 1 silver below the lowest live listing of others, but not below what you paid plus the cut. The live listings are shown below the item. Every copy has its own row with its own price. **You paid** only counts the copies you still have. Type your own price in gold, silver and copper if you like. Click **List** once per copy. On the right is everything you have listed, with what you bought it for, your price, the profit after the cut, and the profit of all of it together. |
| Undercuts | Every item you have listed, with your price and the lowest price of others. Open one to see who asks less than you. The bar at the left is red while you are undercut, orange when someone has your price, and green when you are the cheapest. **Cancel** takes one of yours down. |
| History | Profit today, this week and in total, return and win rate, over a graph of your profit per day for 7, 14 or 30 days. Below it are your best flip and item, the items that earn you the most, and your last sales. Click a day in the graph to list what you sold that day, with what you paid, the profit, and whether it sold on the auction house or to a buyer in a trade. Click the tab again to pick the **Ledger**: every purchase, listing and sale line by line. **Sold** has only the sales, with the deposits you lost on each item before it sold. **Sales** adds them up for each item: copies sold, average profit on each, lost deposits and total profit. **All my characters** counts for both. |
| Settings | The cogwheel at the top right. Six sections: Deal limits, Offers, Messages, Appearance, General and Beta, which has [phone alerts](#phone-alerts-beta). The version and its release date are at the bottom left. |

- Offers start at **First offer %** of the lowest ask and go lower until they meet your minimum profit, minimum return and budget. An item
  is hidden only if that takes the offer below **Lowest offer %**. Lowering a minimum never hides a deal.
- **Offer each** beside the sellers is what every checked one is offered. Below it are the lowest ask now, your profit if you sell at that price, and
  the most to pay so that you still meet your minimums. Type 70 in **% of lowest ask** to offer 70% of it, or empty that box for the suggested offer.
  A chat takes **Your limit** and **Profit** from there. **Profit** in the list above, and what counts as a deal, use a more careful
  resale price, from recent sales and the second lowest ask.
- Hover over the **?** above the list to see how many deals it shows and how many items each kind of setting hides. Items without recent sales or
  with too much supply are not counted.
- **Scan** above the list updates **Lowest ask** for every item in it, deals or favorites, with what the auction house shows now. It looks up 100
  items at a time and does not load sellers, so it is much quicker than clicking each item. Your own listings count too. Items with random
  suffixes are left out, and an item that is not found keeps its old price. When the scan ends the list is sorted again, and items that are no longer
  a deal drop off. You can keep clicking items while it runs. New prices from the service or a login replace the scanned ones.
- **Mid tier BoE** and **High tier BoE** in Settings, Deal limits, list every rare (blue) or epic (purple) weapon, armor piece, shield, trinket,
  ring and necklace, also when it is over budget, sells slowly, makes no profit or its type is off. Those that are not a deal come after the deals
  with a gray offer and no checkbox, so **Whisper checked items** never includes them. Click one to see its sellers and why it is not a deal.
- **Craftable mid tier BoE** and **Craftable high tier BoE** below them do the same for rare and epic gear that a profession can make. While they
  are off, that gear never shows up in Deals or Favorites, not even a good deal. Starred items stay saved and come back when you turn them on.
  Gear counts as crafted if the item lists say so or if its recipe is on the auction house.
- Click the star in front of an item to add it to your favorites. Click the **Deals** tab while it is open to switch between all deals and **Favorites**, which
  shows every starred item whatever your limits. All of them can be checked, and **Whisper checked items** then ignores your limits and your gold too.
  It only skips favorites without an offer and those that would lose money. Favorites are shared by all your characters on the account.
- A glowing yellow **!** under **New Listings** means that someone new lists the item since you last whispered its sellers. Such items are at the top of the
  list, however it is sorted. Hover over it to see who,
  and for how much. Click it to load the sellers with only the new ones checked, at the top, so **Whisper all** goes to just them. They have
  **No, new seller** under **Wspr before**. It goes away when you whisper them, when their
  listing is gone, or with a right click. Only items whose sellers you whispered before can get one. They are checked one at a time, each every 5
  minutes, at the auction house while the window is open, and right after **Scan**. Known flippers, and sellers still on the whisper cooldown, do not count.
- The number on the **Deals** or **Favorites** tab is how many items of that list have new sellers.
- **Auto scan** above Favorites runs one search for all favorites every 15 seconds at the auction house while the window is open, also on
  other tabs, as long as the first tab is on Favorites. If more of an item are
  listed than before, it gets the **!** at once, also if you never whispered about it. Then its sellers are read, and the mark goes away again if it is
  nobody new. In between it also reads the sellers of items it does not know yet, and of two others each time, because a sale and a new listing can
  cancel out. Lowest asks are updated too. Hover over the checkbox to see how long the last search took. Whatever you click goes first. Like **Scan**,
  it replaces the results of your own search in the game's auction window. It is off until you check it.
- Click a column title to sort. Click again to reverse, and a third time for the usual order.
- 3D low, 7D low and 7D avg use the lowest ask of each hour. Gray means the service does not know that many days yet.
- Type in **Search items** above the list to find an item in Deals or Favorites by its name. Every word has to match, in any order. Escape or the
  **x** clears it. Items stay checked while you search for the next one, and **Whisper checked items** whispers all of them, also those the
  search hides. **Scan** and the checkbox in the title row only cover the items the search found.
- Deals whose price is falling (last 2 days against the days before) rank lower the steeper the drop. From 10% down, 7D avg is red.
- The button on the screen opens Chats. A red circle on its corner counts the chats with something new. Drag it to move it, or hide it in Settings, General.
- **Find Portal**: click the **Chats** tab while it is open to pick it. **Port to Org**, **Port to UC** and **Port to TB** post once in Trade chat that you want
  to buy a port there. 10 seconds later a window asks whether to look for mages, unless someone invited you by then. **Yes** lists the mages of level 40
  to 60 in the zone you are in, level 60 first. Pick one and where you want to go, and **Ask for an invite** whispers them. Each click whispers one mage.
  Their answer shows beside the list, and in Chats under **External**. The Alliance gets Stormwind, Ironforge and Darnassus. WoW allows a search every 5
  seconds and shows at most 50 players.
- Hover over an item in any list for its last 7 days. At the top is the lowest ask now, compared with its 7 day average, then what it sold for, its
  lowest price, sales a day and how many are listed. Below, three charts share one time axis: the lowest ask of every hour as a line with a dot for
  each sale price, the units sold, and the units listed. The bottom line has the last sale and the profit at the ask and at your offer. Sales are
  estimates. Dots of items that sell a lot are averages of 3 hours, and the highest few prices may be cut off at the top.
- At the auction house, resting on an item in a list for a moment also checks its lowest ask right then, and updates its row. The hours in the
  charts come with the downloaded prices, so they change after a reload. Stackable items and items with random suffixes are not checked.
- The graph opens to the left of the window, or away from the row under your cursor when there is no room beside the window. An item whose
  history the service has not downloaded yet shows its lowest asks of the last 24 hours instead. At the auction house
  it also appears beside item tooltips, bags included. It can be turned off in Settings.
- **Market** at the end of a deal opens its market snapshot, like in the original addon: the same graph, every listed price with its units,
  and the estimated sales of the week. Hover over a sales bar for the prices of that hour. Listings and separate sale prices come from the
  item's own page, which the service downloads for the busiest deals first and again after 6 hours. Until then the page shows the two lowest
  asks and hourly averages.
- Each message in Settings has buttons for the parameters it can use: {item}, {offer}, {ask} and {seller}. Click one to insert it, hover over it
  to see what it stands for. None are required.
- **Appearance** in Settings has ten themes (Ledger, Midnight, Goblin, Warchief, Stormwind, Arcane, Frost, High contrast, Parchment, Daylight),
  an accent color that can follow your class, row spacing and window opacity. Changes apply at once, also to reply alerts and graphs.
- Click the auction house name at the top to pick another one that your service downloads.
- Lists have a scrollbar you can drag. The mouse wheel works too.
- **Reset hidden items** and **Clear do-not-contact list** in Settings, General, ask for a second click.
- **Known flippers** in Settings, General, is for sellers who resell too. Type a name, or several with commas, and press Enter. Their listings are
  left out of the sellers of every item, in Deals and Favorites, and they are never whispered. The two arrows above a chat add that
  player without typing. **Remove** brings them back. The item itself stays
  in the list, and their price still counts for **Lowest ask**, because you would compete with it. The list is shared by all your characters.
- **Window size** in Appearance makes the window, reply alerts and graphs smaller or larger, from 50% to 200%. It stops at the largest size
  that fits your screen.
- **Close my bags when the auction house opens** in Settings, General, closes the bags that WoW, BetterBags or EllesmereUI open with it. It is off
  by default. You can open them again yourself.
- The small coin button on screen opens the window on Chats, and closes it again. Drag it anywhere; it stays there. Hide or show it in Settings.
- WoW only reads addon files while loading. New prices appear after a login, or after a click on the round arrow at the top
  right. The auction house and the age of its prices are in the middle at the top. Click there to switch to another house.
- The checkbox above the list checks or unchecks every deal, also those you have to scroll to. **Whisper checked items** then works through
  them, best deals first, using live prices. It never offers more than the list showed when you clicked, and skips items that are no longer a
  good deal. Keep the auction house open. If you stop it, the items it has not finished stay checked.
- The checkbox above the list of sellers checks or unchecks all of them, except those who cannot be whispered now.
- **Wspr before** in the list of sellers shows when you last whispered that seller about that item, your offer, and whether they were
  online. An offline seller did not get the whisper and can be tried again. It is remembered for 90 days, for all your characters on the account.
  **Declined** is Yes if they said no to your offer for that item and No if they did not, or never answered.
  **Status** is about the whisper cooldown, which counts whispers about any item.
- A seller who said no to your offer is skipped for that item for 90 days after your last whisper about it, also at a higher offer. Other items are
  not affected. It is lifted when they name a price without a no, or say yes to a new offer. You can still make one from Chats. Someone
  who answers that the item is already sold is not skipped.
- **Potential profit** on the Sell tab is what you make if everything you have listed sells at your price, after the 5% cut and what you paid. Items
  without a purchase show no profit and are not counted. Your listings are read when you open the auction house and stay visible after you leave.
  When one sells, its row fades, with **Sold** as its price and the profit in green. Such rows do
  not count towards Potential profit any more. After an hour the gold is in your mailbox, and a green check mark shows that it is ready to collect.
- When you take the gold from the mailbox, the row moves from **All Items** to **Collected**, which has the sales you collected today on this
  character. **Profit collected today** adds them up. An item that sold yesterday counts today if you take its gold today. **Today** on the History tab goes by the day the sale arrived and also takes off lost deposits, so the two can differ.
- Empty the three price boxes on the Sell tab to go back to the suggested price. Tab moves to the next box.
- **Undercuts** lists the auctions of your character, the undercut ones first. Click one to open the sellers below it, each with their price and how
  much less that is, and then those who ask exactly the same as you. The number on the tab is how many are undercut. The same price does not count as that. At the auction house it is checked again every minute while the window is open, on any
  tab, and right away with **Scan now**. Untick **Scan every minute** to only scan by hand. Items are looked up one at a time, so many listings take a
  moment, and whatever you click goes first. Listings of your other characters do not count as undercuts.
- **Cancel** in a row of Undercuts takes that auction down, without the game's own auction window. The button first asks **Sure?**, and a second click within
  6 seconds cancels it. The item comes back in your mailbox, and the deposit is lost. With several at the same price, each time cancels one of them.
  WoW needs a click for every auction, so they cannot all be cancelled at once.
- Whispers go out 2 seconds apart, once per seller every 6 hours. Change the 6 hours with **Whisper cooldown** in Settings, for
  example `30m`, `12h` or `0` for no wait. Offline sellers can be retried.
- When a seller says no or asks for more, the reply notification has a button for each message: Offer again, Accept, Counter and No thanks.
  Hover over one to read the message before sending it.
- Chats lists only sellers who have replied. Offers without a reply stay out of the list, also when you search.
  The last 500 offers without a reply and the last 200 chats with one are kept. When someone answers an offer that is no longer kept, up to a week
  later, their chat still gets the item and your price back.
- **External** in Chats is for everyone who whispers you without an offer from you, about one of your auctions or anything else. When a whisper
  links or names an item you have listed, or offers a price close to one of your listings, the chat is marked **Buyer** and shows your price,
  what the auction house would pay you after its cut, their offer, what you paid and your profit. The chat stays with that item until they
  link or name another one. A link to something you bought but have not listed works too, without a listing price. Your auctions are read when you open the
  auction house. These chats are also under **All**. Block someone to keep them out.
- The dot beside a seller's name, in the list and in the chat, is green while they are online and gray when they are not or it is not known. It is
  checked every 15 seconds for the chats on screen. For that the addon sends them a tiny addon message, which players do not see, and WoW
  answers if they are offline. That answer is kept out of your chat window.
- Their zone comes from a `/who` lookup. WoW allows that only after a click, one every few seconds, so it cannot update by itself: any click on the
  Chats page looks up the next chat on screen whose zone is older than 15 seconds, the open one first. Click the zone to look again at once.
- **Listing sold** in orange replaces the prices above a chat, and the last message in the list, once the seller's listing is gone from the auction
  house or they say it sold. The chats on screen are checked every 2 minutes while the auction house and the Chats page are open, and clicking
  an item in Deals checks its sellers too. WoW does not say why a listing is gone, so it can also have expired or been taken down. Unread messages are shown first. Deals you
  agreed on and sellers who said yes keep their prices, because they may have taken it down for you.
- When a seller says yes or names a price, a bar above the messages has a button to accept or counter. Warnings about COD mail show there too.
- Close a chat with the x on its row. **Clean up** below the list closes every chat marked Declined or Listing sold, and **Close old** everything
  without activity for 24 hours. Nothing is sent. Unread replies, agreed deals and pinned chats stay open. **Closed** below the list shows your closed chats, where you can reopen them, and a new reply brings one back.
- The round buttons above a chat are, from left to right: declined, pin, known flipper, invite to group, close or reopen, and block. Hover over
  one to see what it does. A button that is on has a colored ring.
- The thumb down marks a seller as **Declined** when their answer means no without saying so. It counts like a written no: they are skipped for that
  item, other items are not affected, and nothing is sent. Click it again to take it back. It is also on when the addon read a no by itself.
- The pin keeps a chat in the **Pinned** tab until you click it again or close the chat. Pinning a closed chat opens it again.
- When you trade with a seller you whispered, their chat opens beside the trade window, with the agreed price and your profit. It says whether the
  item and the gold in the trade match that price, and you can reply from there.
- When you trade an item to another player for gold, it is recorded as a sale at that price, without the 5% cut. It counts in History, the Ledger and
  **Profit collected today**, with the buyer's name. Only items you bought or listed count, and only when they give nothing but gold. Different items in
  one trade share the gold by what you paid for them.
- COD mail and trades are compared with what you agreed. A mismatch prints a warning.
- Sales, expired and cancelled auctions are recorded when you open your mailbox. Open it before other addons empty it, or at least once every 30 days.
- A sale is matched to your oldest unsold purchase of that item. Sales without a purchase are listed but not counted as profit.
- Resale values are estimates from public listings, not guarantees.

## Service

Settings are in `%ProgramData%\ThriftyJenkins\config.ini`, and the log is `service.log` beside it.
It checks for new snapshots every 10 minutes (`poll=` in seconds); the source publishes about once an hour.
When the PC wakes up it checks right away, and while there is no network yet it tries again every 15 seconds for up to 5 minutes.
Every check is logged, including those that find no new prices.
After a new snapshot it also fetches the past week of prices, sales and listed counts for every item with missing hours, about one item
per second, likely deals first. That covers the first install and any time the PC was off or asleep, even for an hour. It keeps going until
nothing is missing, also after a restart, and picks up new snapshots in between. For a whole auction house that takes 2 to 3 hours, with
the likely deals done in the first 40 minutes or so. The source keeps one week, so that is as far back as it goes.
When nothing is missing, it refreshes the current listings of up to 200 likely deals per snapshot, those over 6 hours old.
`backfill=` in `config.ini` sets how many items it fetches between checks for new prices (200); 0 turns all of this off.
It runs as LocalService and can write only to its own folders and the addon's folder.

### Updates

Every 10 minutes the service looks for a new [release](https://github.com/raghavshxrma/Thrifty-Jenkins/releases), checks the download
against its SHA-256 and installs it: first the addon, then the service, which starts again within a minute or so. New prices are always
fetched first. While WoW is open it waits, and installs the update soon after you close it, usually within 15 seconds. Prices and settings are kept.
If you installed before January 2, 2027, run the new `Install.cmd` once: until then Windows can take up to 15 minutes to start the service again
after several updates in a short time.

To stay on the version you have, uncheck **Enable Auto-Update** in Settings, General. It is on by default. The service sees a change once WoW
saves it, when you log out or reload. If you play on several game accounts, unchecking it on one is enough, and it has to be checked on all of
them to update again. `updates=off` in `config.ini` also turns updates off, whatever the addon says. `service.log` says what was installed, or why not.

### Phone alerts (beta)

The service can send a message to your phone when a listing sells, also while WoW is closed. It is off until you set it up in Settings, Beta:

1. **Phone app.** Install the free [ntfy](https://ntfy.sh) app from the App Store or Google Play. It needs no account. Open it once and allow its notifications.
2. **Channel.** Check **Send a message to my phone when a listing sells**. In the app, tap **+**, type the channel name exactly as the addon shows it, and
   subscribe. Anyone who knows the name can read the messages, so keep it private.
3. **Blizzard key.** Log in at [develop.battle.net](https://develop.battle.net). Blizzard may ask for the Battle.net Authenticator. Click **API Access**, then
   **Create Client**. Give it a name nobody else uses, `https://localhost` as the redirect URL, no service URL, and "Personal auction alerts" as the intended
   use. Open the new client, and copy its ID and its secret into the addon. Press Enter after each.
4. **Turn it on.** Open the auction house once, so the addon knows your listings, then click **Save and reload**. Within a few minutes the first message says how
   many of them were found, or what is wrong.

The same steps are in Settings, Beta, one at a time.

Blizzard publishes all auctions about once an hour. The service looks for your auction numbers there: one that was listed and is gone before its time
ran out was sold. So:

- An alert comes up to about an hour after the sale, and only while the PC is on. After a pause it catches up, except for auctions that have run out since.
- An auction that sells before the next list, or in its last hour, may not be reported.
- WoW saves your listings when you log out or reload, so new ones are watched from then on.
- While WoW is open nothing is sent, unless you check **Also while WoW is open**. An auction you cancel can then be reported as sold.
- Only the auction houses you picked at installation are watched.
- Item names, prices and profits pass through ntfy.sh. The channel and the key are saved in the addon's SavedVariables file, so do not share that file.

## Development

`python tests/run.py <folder with lupa> [snapshot.lua]` runs the addon against a fake WoW client.
Add `--shots <folder>` to write the layout of every page; `tests/draw.ps1` turns one into a picture.
Add `--addon <folder>` to test another copy of the addon.
`luacheck addon` finds misspelled names. A new WoW function has to be added to `.luacheckrc`.
`service/Package.ps1 -Output dist -Version 2026.1226.5` makes the files of a release, and `tests/update.ps1 -Package dist` updates an old installation with them
in a temporary folder. `python tests/alerts.py <ThriftyJenkinsService.exe>` tests phone alerts against a small copy of Blizzard's auction list and of ntfy.
All three need Windows, but no administrator rights.

GitHub Actions runs all of this for every pull request and push to `main`. **Every push to `main` that passes
the checks is released**, and every installed service picks it up. There is no version to raise: `.github/version.sh` makes it from the git history.
`2026.1226.5` is the 5th commit of December 26, 2026 (UTC), so a commit always gets the same version. Commits pushed together make one release,
with the version of the last. `ThriftyJenkins.toc` stays at `0.0.0`. An installation from source therefore updates itself to the latest release,
unless `config.ini` has `updates=off`.

Colors live only in `Theme.lua`. To add a theme, add a row to `S.themes`; the tests check that its text can be read.
