<p align="center"> <img width="100" alt="icon" src="https://github.com/user-attachments/assets/2280bdcb-48e5-4a7a-91fc-04b37280ffe4" /> </p>

<p align="center"> A macOS Finder extension that brings handy context menu commands from Windows to Finder. </p>

<br>

## Commands

Right-click files, folders or the empty area of a Finder window:

| Command | What it does |
|---|---|
| **New ▸** | Creates a folder, an empty file, a text, Markdown or rich text document, or a copy of one of your templates. New items start in rename mode, like Finder's New Folder. |
| **Cut** and **Paste Cut Items** | Moves files with cut and paste. Copying anything else cancels the cut, like on Windows. |
| **Paste as Alias** | Pastes copied or cut items as aliases. |
| **Copy To ▸** and **Move To ▸** | Copies or moves items to a sidebar favorite, a drive, a recently chosen folder or any folder you pick. |
| **Extract To ▸** | Unpacks zip, 7z, rar and tar archives into the archive's folder or any other folder. |
| **Add to Sidebar** | Adds folders to the Favorites in Finder's sidebar. |
| **What's Using This?** | Shows which apps have files open in the selection or on a drive, lets you quit them, and ejects drives once they are free. |
| **Open in …** | Opens items or the current folder in your code editor (VS Code, Cursor, Windsurf, Zed, Sublime Text, Nova, BBEdit, CotEditor or TextMate). |
| **Copy SHA-256 Checksum** | Copies the checksums of the selected files. |
| **Refresh** | Makes Finder read the folder again. |
| **Copy Path to Clipboard** | Copies the full paths of the selected items. |

Each command only shows up where it can do something. Extract To, for example, only appears for archives.

Copies and moves ask before replacing anything, just like Finder, and replaced items go to the Trash. Long copies, moves, extractions and checksums show their progress in a small panel, where you can also stop them.

### Templates

Choose **New ▸ Open Templates Folder** and put any file or folder there. It shows up in **New ▸** right away.

## Installation

1. Place `Context Tweaks.app` in `/Applications`.
2. Enable **Context Tweaks Finder Extension** under **System Settings → General → Login Items & Extensions → Finder Extensions**.

macOS may ask for these permissions the first time you use a command:

- **Accessibility**, so new files can start in rename mode. Without it, new files are just selected.
- **Files on removable volumes**, before Context Tweaks can work with files on external drives.

## Supported Languages

English, German, Japanese, Korean, Spanish, Spanish (Mexico), Russian, Ukrainian, Portuguese (Brazil), Polish, and Dutch.
