# mirror11-tools

Tools for the **Lululemon Mirror 1.1** (NXP i.MX8M Mini) running Linux with
[Lemon Glass Panes](https://github.com/git-nimrod/glass-panes) (the Lemon Glass VPY image / LemonadeMirror).

| Folder | What it is |
| --- | --- |
| [`camera/`](camera/) | Fix for the camera never starting: the chip is an OV5645 and its power pin is inverted. Makes presence and swipe gestures work. |
| [`recovery/`](recovery/) | A RAM-only Wi-Fi SSH recovery on its own eMMC partition, for repairing or reflashing Linux without opening the mirror. |

Both change the boot partition or the eMMC layout. Read each folder's README first, keep a full eMMC backup and
your PROG1/UMS route, and treat them as experimental: each has been run on one mirror only.

Glass Panes changes from the same work went upstream as pull requests:
[#44](https://github.com/git-nimrod/glass-panes/pull/44) (screen orientation from Home Assistant) and
[#45](https://github.com/git-nimrod/glass-panes/pull/45) (wide landscape panes).

Reports from other Mirror 1.1 owners, working or not, are welcome as issues here.

## License

MIT, see [LICENSE](LICENSE).
