# FlipSide

A World of Warcraft Forever addon that mirrors two layouts from left to right, without editing the addons that own them.

- **World map:** the quest log sits on the left of the map instead of the right. FlipSide records the anchors Blizzard gives the quest log and the map canvas and applies them mirrored, so the layout holds when the map re-lays itself out (log opened or closed, full screen or windowed).
- **Baganator bags (category view):** each row fills from the right. The first category sits at the far right and the empty space ends up on the left. Section headers such as "Equipment" stay on the left unless you turn on `headers`.

## Requirements

- The WoW Forever client (Interface 16001).
- Baganator for the bag half. FlipSide loads after Baganator, OpenMap and Leatrix Maps when they're installed.

## Install

Put this folder in `World of Warcraft/_forever_/Interface/AddOns/` and name it exactly `FlipSide`. GitHub's "Download ZIP" unpacks to `FlipSide-main`; rename it, because WoW only loads a folder whose name matches the `.toc` file inside it.

## Use

- `/flipside` shows what's on.
- `/flipside map` and `/flipside bags` turn each half on or off.
- `/flipside headers` also moves Baganator's section headers to the right.
- `/flipside dump` prints the map's anchors. They're also saved to `FlipSide.lua` in your SavedVariables folder at logout, for debugging.

## How it works

The map half reads the anchors Blizzard sets on the quest log, the map's scroll container and the container's spacer, then sets the mirrored versions.

Baganator's packing code is private, so FlipSide works after it. It post-hooks each category view's `LayoutManager:Display()` and the container resize that follows, then moves each visible category block and its label to `x' = W - x - width`. Only the x offset of the TOPLEFT anchor changes, because Baganator re-sets TOPLEFT without clearing its other points.
