# UI kit and appearance

The playbook does not make one UI kit mandatory. This file uses **Tabler** as its worked example, because
`check-standard` already has checks for it. A project can use Tabler, a shared component package, or a kit that it
chooses (see "Using your own UI kit" below). The appearance rules apply to all kits: admin defaults, personal changes,
and an approved palette with a contrast check.

## Which kit

| App part | Kit |
|---|---|
| Web sites | Tabler (the default) or your own kit |
| Desktop apps | Tabler inside Tauri, a shared `shared/ui` package, or your own kit |

The project profile (`.ai/decisions/project-profile.md`) records the choice on its **UI kit** row. It records the version
and the source on the **UI kit version and source** row.

## Using your own UI kit

To use a kit that is not Tabler (for example Bootstrap, Material UI, shadcn/ui, or the design system of your
organization), do these steps:

1. **Record it in the project profile.** On the `UI kit` row, write the name of the kit (for example `shadcn/ui`). On
   the `UI kit version and source` row, give its version and the source of the files. The source is a package version,
   or a repo and a commit or tag. `check-standard` reads the `UI kit` row. If the kit is not Tabler, the Tabler checks
   do not run, and the report shows `tabler.assets` as SKIP with the name of the kit.
2. **Record the decision** in the `.ai/decisions/` folder of the project: which kit, why, and who approved it. Do this
   as for all other departures from the default of the standard.
3. **Serve the kit from the project.** The `assets.no-cdn` check still applies. Copy the built files or install the
   package. Then serve them yourself.
4. **Keep the appearance rules.** These are admin defaults, personal changes in local storage, reset to defaults, and
   light, dark and follow-the-system modes. Measure the contrast of each primary colour of your kit in the two modes.
   It must be 4.5:1, as in the measurement of the Tabler table below. List the colours in this file.
5. **Approved colours for the checker.** `standards/versions.json` has `approvedPrimaryColours` and
   `removedPrimaryColours`. The `colours.primary` check compares them with each `theme-primary` value in the code. Put
   the colour names of your kit there. If your kit does not use `theme-primary`, you can keep the lists as they are.
6. **Add checks for your kit (optional).** Follow `scripts/README-check-standard.md`, "Adding a check":
   - Add a block near the Tabler checks in section 7 of `scripts/check-standard.ps1`. For example, check that the files
     of the kit are present and agree with the version in the profile.
   - Give each check an id, for example `uikit.assets`.
   - Add a test in `scripts/tests/run-tests.ps1`.
   - Add the id to the table in `scripts/retrofit-plan.ps1`. Then a retrofit plan knows how to fix it.
7. **Organization-wide choice.** If all apps in an organization use the kit, write this in the file of that
   organization (`org-a.md`, `org-b.md` or your own). Put its version in `versions.json`. Then the quarterly review
   keeps it current.

## Getting Tabler

- Source: the official repository, `tabler/tabler`, or the fork of it that your organization has. Pin the version (1.7
  in `versions.json`).
- Each project copies the built files (`tabler.min.css`, `tabler-themes.min.css`, `tabler-theme.min.js`, and the icons
  that it uses) into its own folder (for example `public/assets/`). The project serves them itself. **No CDN.**
- Pin the version. In the project profile, record the Tabler version and the repo and commit or tag of the files. A
  change to a newer Tabler is a deliberate change, with a review each quarter.
- The bundled scripts of Tabler are allowed. Keep the JavaScript of the project to a minimum.

## Appearance: who controls what

- **An admin sets the defaults** for the app: colour mode, primary colour, base palette, font, corner radius, menu
  layout. The server keeps the defaults (a site setting in the database for web apps; app config for desktop apps).
- **Each person can change their own** look. That browser or app keeps the personal choices only in local storage.
  Thus, the choices do not go with a person to a different computer. This is accepted.
- **Reset to defaults** is always available.
- Light, dark and "follow the system" are always available.

## Colours and fonts

- People choose from an **approved palette** only. Each approved colour must pass 4.5:1 contrast for text in light mode
  and in dark mode. No free colour picker.

### Approved primary colours (Tabler)

These values are measured against the colours of Tabler 1.7. In light mode, the measurement uses a white page and white
button text. In dark mode, it uses the lightest dark surface (`--tblr-gray-800`, #262626).

| Name | Light mode and buttons | Contrast on white | Dark-mode text and links | Contrast on #262626 |
|---|---|---|---|---|
| blue (default) | `#066fd1` | 5.00:1 | `#4493dc` | 4.65:1 |
| indigo | `#4263eb` | 4.98:1 | `#718af0` | 4.75:1 |
| purple | `#ae3ec9` | 4.85:1 | `#c26ed6` | 4.68:1 |
| red | `#d63939` | 4.66:1 | `#e06a6a` | 4.64:1 |
| pink | `#d6336c` | 4.62:1 | `#e06691` | 4.67:1 |
| inverted | `#374151` | 10.31:1 | Tabler's own inverted dark style | — |

No single colour passes 4.5:1 on white and on a dark surface, and Tabler uses the same primary in the two modes. Thus,
each approved colour has two values. Buttons keep the light-mode value with white text in the two modes. In dark mode,
text and links in the primary colour use the dark-mode value: the base colour mixed with 25% white. To set it, override
the primary text colour of Tabler under `[data-bs-theme=dark]`.

**Removed** (fail 4.5:1 with white text or on a white page): azure (3.05:1), orange (3.04:1), yellow (2.13:1),
lime (2.44:1), green (2.74:1), teal (3.12:1), cyan (3.04:1). Never offer these colours. Semantic colours (success,
warning, danger) are separate from the primary choice, and this list does not apply to them.

To add a colour to this list, measure its two values in the same way and record them here.
- **Fonts:** an approved list. Desktop apps can bundle font files. Web sites can use Google Fonts. **Exception:** each
  Org A page that a student uses serves its fonts itself (see `org-a.md`).

## An appearance panel in Tabler

A Tabler appearance panel sets the `data-bs-*` attributes of Tabler on the page: colour mode, primary colour, base
palette, font, corner radius, menu layout and style. It keeps each choice in local storage and offers Reset to Defaults.
At startup, `tabler-theme.min.js` applies the saved choices again, so the window does not flash the wrong theme. Offer
only the approved colours above. Add the dark-mode text override. Read the defaults from the admin settings; do not
write them into the code.
