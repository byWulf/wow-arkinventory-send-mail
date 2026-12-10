# ArkInventory Send Mail

Mail a whole [ArkInventory](https://www.curseforge.com/wow/addons/ark-inventory) bar to another character with two clicks.

While the mailbox is open, every bar of the ArkInventory bag window gets a small letter button next to its label. Click it, pick a recipient, and everything ArkInventory currently shows on that bar is mailed to that character, 12 items per mail, until the bar is empty. Typical use: a bar like "To the AH" that collects everything you want to sell, mailed to your auction character in one go.

## Why not ArkInventory's own mail action?

ArkInventory can already mail items by itself: you give a category the action "Mail" with a fixed recipient, and it sends those items when you open the mailbox or press a keybinding. This addon is different:

- **Whole bars with several categories.** A bar can hold several categories; one click mails everything on it, without setting up an action for each category.
- **Pick the recipient comfortably when you send.** Choose from your recent recipients, alts, friends and guild, or type a name. The last recipient is always at the top, so the usual case is two clicks.
- **Nothing to set up.** No action settings, test mode or quality limit to change first, no keybinding to remember. The button shows up at the mailbox, with how many stacks it will send.

## Supported game versions

| Version | Interface |
|---|---|
| WoW Forever | 16001 |

Classic Era and other versions are not supported.

## Requirements

- ArkInventory

## Installation

Install it from [CurseForge](https://www.curseforge.com/wow/addons/arkinventory-send-mail), e.g. with the CurseForge app.

For a manual installation, note that the folder in your AddOns directory **must** be named `ArkInventorySendMail`, otherwise WoW will not load the addon:

```bash
cd "C:/Program Files (x86)/World of Warcraft/_forever_/Interface/AddOns"
git clone https://github.com/byWulf/wow-arkinventory-send-mail.git ArkInventorySendMail
```

Alternatively, download the ZIP from the [releases](https://github.com/byWulf/wow-arkinventory-send-mail/releases) and extract it into `Interface/AddOns`.

Then `/reload` in game.

## Usage

1. Open a mailbox and your bags. Every bar of the ArkInventory bag window now shows a letter button at the right of its label. If you have bar labels turned off, they are shown while the mailbox is open and hidden again when you close it.
2. Hover the button to see how many stacks on that bar can be mailed and who the bar went to last time.
3. Click the button. A recipient menu opens:
   - At the top, the character this bar was mailed to last time and the character you mailed anything to last, ready to click.
   - **Recipient name**: type any name and press Enter.
   - **Recent**, **Alts**, **Friends**, **Guild**: click to see the names in that list, click **‹** to go back.
4. Click a name. The addon mails every item on the bar, 12 per mail, with the bar name as the subject, and prints a summary in the chat.

What gets mailed is exactly what ArkInventory shows on that bar at that moment, so the priorities of your other categories and bars apply as usual. Stacks that ArkInventory merges into one (compressed stacks) are mailed completely. Soulbound items are skipped.

The lists:

- **Recent**: characters you mailed a bar to with this addon, newest first.
- **Alts**: your characters of the same faction that ArkInventory knows.
- **Friends** and **Guild**: from your friends list and guild roster.

Mailing stops if you close the mailbox, a mail fails or you run out of money for the postage; the chat message says how many stacks were already sent.

The addon is in English and German (other client languages show English). There are no settings and no slash commands.

## License

MIT, see [LICENSE](LICENSE).
