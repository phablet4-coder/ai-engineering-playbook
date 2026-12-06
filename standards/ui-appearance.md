# UI kit and appearance

The playbook doesn't require any particular UI kit. This file uses **Tabler** as its worked example because
`check-standard` already has checks for it. A project can use Tabler, a shared component package, or a kit of its own
choosing (see "Using your own UI kit" below). The appearance rules (admin defaults, personal changes, an approved and
contrast-checked palette) apply whatever the kit.

## Which kit

| App part | Kit |
|---|---|
| Web sites | Tabler by default, or your own kit |
| Desktop apps | Tabler inside Tauri, a shared `shared/ui` package, or your own kit |

The project profile (`.ai/decisions/project-profile.md`) records the choice on its **UI kit** row, with the version and
the source on the **UI kit version and source** row.

## Using your own UI kit

To use a kit other than Tabler (for example Bootstrap, Material UI, shadcn/ui, or your organization's own design
system), wire it in like this:

1. **Record it in the project profile.** On the `UI kit` row, name the kit (for example `shadcn/ui`). On the
   `UI kit version and source` row, give its version and where the files come from (a package version, or a repo and
   commit or tag). `check-standard` reads the `UI kit` row: any kit other than Tabler turns the Tabler checks off, and
   the report shows `tabler.assets` as SKIP with the kit's name.
2. **Record the decision** in the project's `.ai/decisions/` (which kit, why, and who approved it), as for any other
   departure from the standard's default.
3. **Serve the kit from the project.** The `assets.no-cdn` check still applies: copy the built files or install the
   package, and serve them yourself.
4. **Keep the appearance rules.** Admin defaults, personal changes in local storage, reset to defaults, light, dark and
   follow-the-system modes. Measure each primary colour your kit offers for 4.5:1 contrast in both modes, the way the
   Tabler table below was measured, and list them in this file.
5. **Approved colours for the checker.** `standards/versions.json` holds `approvedPrimaryColours` and
   `removedPrimaryColours`, which the `colours.primary` check compares with every `theme-primary` value in the code.
   Put your kit's colour names there, or leave the lists as they are if your kit doesn't use `theme-primary`.
6. **Add checks for your kit (optional).** Follow `scripts/README-check-standard.md`, "Adding a check": add a block next
   to the Tabler checks in section 7 of `scripts/check-standard.ps1` (for example, the kit's files are present and
   match the version in the profile), give each check an id such as `uikit.assets`, add a test in
   `scripts/tests/run-tests.ps1`, and add the id to the table in `scripts/retrofit-plan.ps1` so a retrofit plan knows
   how to fix it.
7. **Organization-wide choice.** If every app in an organization uses the kit, say so in that organization's file
   (`org-a.md`, `org-b.md` or your own), and put its version in `versions.json` so the quarterly review keeps it current.

## Getting Tabler

- Source: the official repository, `tabler/tabler`, or your organization's fork of it. Pin the version (1.7 in
  `versions.json`).
- Each project copies the built files (`tabler.min.css`, `tabler-themes.min.css`, `tabler-theme.min.js`, plus any
  icons it uses) into its own folder (for example `public/assets/`) and serves them itself. **No CDN.**
- Pin the version: record the Tabler version and the repo and commit or tag the files came from in the project
  profile. Moving to a newer Tabler is a deliberate change, reviewed quarterly.
- Tabler's own bundled scripts are allowed. The project's own JavaScript stays minimal.

## Appearance: who controls what

- **An admin sets the defaults** for the app: colour mode, primary colour, base palette, font, corner radius, menu layout.
  Defaults are saved on the server (a site setting in the database for web apps; app config for desktop apps).
- **Each person can change their own** look. Personal choices are saved in that browser or app only (local storage), so
  they don't follow a person to another computer. That's accepted.
- **Reset to defaults** is always available.
- Light, dark and "follow the system" are always offered.

## Colours and fonts

- People choose from an **approved palette** only. Every approved colour must pass 4.5:1 contrast for text in both light
  and dark mode. No free colour picker.

### Approved primary colours (Tabler)

Measured against Tabler 1.7's own colours: white page and white button text in light mode, and the lightest dark surface
(`--tblr-gray-800`, #262626) in dark mode.

| Name | Light mode and buttons | Contrast on white | Dark-mode text and links | Contrast on #262626 |
|---|---|---|---|---|
| blue (default) | `#066fd1` | 5.00:1 | `#4493dc` | 4.65:1 |
| indigo | `#4263eb` | 4.98:1 | `#718af0` | 4.75:1 |
| purple | `#ae3ec9` | 4.85:1 | `#c26ed6` | 4.68:1 |
| red | `#d63939` | 4.66:1 | `#e06a6a` | 4.64:1 |
| pink | `#d6336c` | 4.62:1 | `#e06691` | 4.67:1 |
| inverted | `#374151` | 10.31:1 | Tabler's own inverted dark style | — |

No single colour passes 4.5:1 on both white and a dark surface, and Tabler uses the same primary in both modes. So each
approved colour has two values. Buttons keep the light-mode value with white text in both modes. In dark mode, text and
links in the primary colour use the dark-mode value (the base colour mixed with 25% white), set by overriding Tabler's
primary text colour under `[data-bs-theme=dark]`.

**Removed** (fail 4.5:1 with white text or on a white page): azure (3.05:1), orange (3.04:1), yellow (2.13:1),
lime (2.44:1), green (2.74:1), teal (3.12:1), cyan (3.04:1). These are never offered. Semantic colours (success, warning,
danger) are separate from the primary choice and are not affected.

Adding a colour to this list means measuring both values the same way and recording them here.
- **Fonts:** an approved list. Desktop apps may bundle font files. Web sites may use Google Fonts, **except** any Org A
  page a student uses, which serves its fonts itself (see `org-a.md`).

## An appearance panel in Tabler

A Tabler appearance panel sets Tabler's `data-bs-*` attributes on the page (colour mode, primary colour, base palette,
font, corner radius, menu layout and style), saves each choice in local storage, and offers Reset to Defaults.
`tabler-theme.min.js` reapplies the saved choices at startup, so the window doesn't flash the wrong theme. Offer only the
approved colours above, add the dark-mode text override, and read the defaults from the admin settings rather than
writing them into the code.
