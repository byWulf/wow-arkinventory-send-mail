# AGENTS.md

## Language

All documentation in this repository (README, AGENTS.md, code comments, commit messages) is written in **English**.

## Project

WoW addon `ArkInventorySendMail` ("ArkInventory Send Mail"): while the mailbox is open, every bar of the ArkInventory bag window gets a mail button; it opens a recipient menu and mails every item on that bar to the chosen character.

- `ArkInventorySendMail.toc`: addon manifest, interface `16001` (WoW Forever only, Classic Era is not supported), requires `ArkInventory`, SavedVariables `ArkInventorySendMailDB` (`bars[barName] = recipient`, `recents[name] = time`, `last`, `restoreStyle`)
- `ArkInventorySendMail.lua`:
  - **Mailbox detection:** `PLAYER_INTERACTION_MANAGER_FRAME_SHOW/HIDE` with `Enum.PlayerInteractionType.MailInfo` (like TSM and ArkInventory on Forever; `MAIL_SHOW` alone is not reliable there). `MAIL_CLOSED` and `PLAYER_ENTERING_WORLD` also close.
  - **Buttons:** post-hook of `ArkInventory.Frame_Bar_Label` (runs whenever a bar label is laid out), bag location only. Bar frames carry `ARK_Data.loc_id` / `ARK_Data.bar_id` and `frame.Header`; the header's right anchor is shrunk and the button sits to its right. If the bag style hides bar names, `codex.style.bar.name.show` is set to true while the mailbox is open and restored on close (`DB.restoreStyle` survives a disconnect, restored on `PLAYER_LOGIN`). Redraw with `ArkInventory.Frame_Main_Generate(loc, Draw.Recalculate)`.
  - **Bar contents:** `ArkInventory.Codex.GetLocation(bag).workpad.bar[bar_id].item`, compressed stacks expanded via `workpad.compress[stack_id].item`; window ids are mapped with `ArkInventory.API.getBlizzardBagIdFromWindowId`. This is what ArkInventory currently shows, so category priorities apply. Bound items are skipped.
  - **Sending:** like the default UI: `PickupContainerItem` + `ClickSendMailItemButton`, `SendMail(recipient, barName, "")`, 12 attachments per mail, next batch after `MAIL_SEND_SUCCESS` and `BAG_UPDATE_DELAYED` (1.5 s fallback). Stops on `MAIL_FAILED`, closing the mailbox or missing postage money.
  - **Menu:** own frame (no third-party UI code or assets). Direct entries first (last recipient of this bar, last recipient overall), then categories Recent / Alts (ArkInventory's `db.player.data`, same faction) / Friends / Guild. Names on WoW Forever are "Name Surname" (`RegionalUniqueNamesEnabled`); ArkInventory stores "Name-Surname", `NormalizeName` converts. Font: the one ArkInventory is set to (`ArkInventory.db.option.font.face` via LibSharedMedia).
  - **Locale:** English and German (`L` table at the top).
- `README.md`: user documentation

Do not copy code, textures or fonts from other addons (e.g. TradeSkillMaster, whose license forbids it); the menu only resembles TSM's recipient picker.

## Installed copies

The addon is installed as a plain copy (not a clone) in:

- `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\ArkInventorySendMail`

After changing the `.toc` or `.lua`, copy them there. The folder name must stay `ArkInventorySendMail`.

## Testing

There is no automated test setup. Changes are verified in game with `/reload` at a mailbox: buttons appear only while the mailbox is open, the menu lists the recipients, and a bar is mailed completely.

## Releasing

Published on CurseForge as project `1865572` (https://www.curseforge.com/wow/addons/arkinventory-send-mail) and as GitHub releases. Releases are built by `.github/workflows/release.yml` with the BigWigs packager (`.pkgmeta` sets the folder name, leaves out `AGENTS.md`/`CLAUDE.md` and declares ArkInventory, CurseForge slug `ark-inventory`, as required dependency):

1. Commit and push the changes to `main`.
2. Tag and push: `git tag -a vX.Y.Z -m "X.Y.Z"` and `git push origin vX.Y.Z` (semantic versioning).
3. The workflow packages the addon, replaces `@project-version@` in the TOC with the tag, uploads the zip to CurseForge (project ID from `X-Curse-Project-ID` in the TOC, game version from the interface, WoW Forever) and creates the GitHub release. The changelog is generated from the commit messages since the previous tag.

The CurseForge upload needs the repository secret `CF_API_TOKEN` (a CurseForge author API token). "Run workflow" on the Actions tab builds the package as an artifact without uploading. Never edit `## Version` in the TOC by hand; installed dev copies show `@project-version@`.
