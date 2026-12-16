# ghostWriter Markdown for Mac design system

## Applying the theme

Apply ghostTheme to each scene root with the same AppSettings instance. Appearance defaults to Same as System. Light Mode and Dark Mode override the application appearance and the SwiftUI presentation. The editor uses dynamic AppKit colors from the same catalog. A change in appearance or text zoom must never edit Markdown or change exported typography.

Keep native controls and apply the shared modifiers. Put reusable style decisions in DesignSystem and Support before using them in a feature. Keep menu items, selection, focus rings, text input and destructive actions under native control.

## Palette

| Resource | Use |
|---|---|
| PageBackground | Window and sheet surfaces |
| PanelBackground | Lists, settings and toolbars |
| EditorBackground | Markdown text surface |
| GhostText | Text and editor ink |
| GhostMuted | Secondary text outside selected rows |
| GhostAccent | Unfilled actions and insertion point |
| ControlFill | Filled controls with white text |
| GhostBorder | Meaningful boundaries on page, panel and editor surfaces |
| GhostFocus | Focus accents where supported |
| GhostLink | Document links |
| AccentSoft | Supporting surface for accent text |
| CodeBackground | Code blocks |

Use the four catalog variants for light, dark and their increased contrast counterparts. Keep text on opaque surfaces. Avoid using GhostBorder or ControlFill as a meaningful boundary on AccentSoft or CodeBackground. Those pairs fall below 3:1 in standard dark appearance. Keep the system selection treatment readable in both active and inactive windows.

## Components

- Use GhostType, GhostSpace and GhostSize for typography, spacing and dimensions.
- Use ghostList with a distinct pane name and ghostRow for list content. Keep direct access to native children and their contextual actions.
- Use ghostToolbar and ghostToolbarAction for labeled symbol buttons. Use the native toolbar display preferences.
- Use ghostSheet, ghostHeading and SheetButtons for sheet structure and standard actions. Keep destructive confirmation separate.
- Use ghostField for native fields, ghostControl for filled tints, ghostPrimary for default actions and ghostSecondary for ordinary buttons.
- Use ghostSettingsPane in each native Settings tab. Avoid scroll areas. Allow translated labels and large type to determine the required size.
- Apply editor zoom to the native font. Preserve the native input system, undo stack, selection and marked text.

## Verification

Run BackgroundChecks/run-checks.sh from the repository root. It checks authored color pairs in the asset catalog, local document operations and cursor persistence. Ordinary text requires at least 4.5:1. Meaningful boundaries and large text require at least 3:1.

The debug ComponentGallery preview is for authorized visual review. Check enabled, disabled, selected and keyboard focus states, icon legibility, clipping, zoom, increased contrast and reduced transparency. Check all windows and sheets with Same as System, Light Mode and Dark Mode. Catalog checks cannot establish rendered contrast or assistive technology behavior.
