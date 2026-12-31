# ghostWriter Markdown for Mac design system

## Indentation and generated documents

Use literal tabs for source indentation, including Swift, shell scripts, embedded JavaScript and built-in CSS. Use one tab per level. Preserve significant whitespace in string literals, regular expressions and test data.

Use conservative tab indentation for generated documents. Keep inline HTML together and indent generated blocks at their boundaries. Preserve whitespace inside code, authored HTML and custom stylesheets. The generated table of contents starts with a plain-text summary followed by a separate h2 inside details. Both use the same localized title.

Use tabs for generated plain text nesting, code offsets and Markdown continuation lines. Preserve spaces between table columns and Markdown hard breaks. Markdown copies preserve the original bytes. Editor indentation commands honor the writer's selected indentation preference.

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

## Writing surface

Use the active light or dark editor palette for the Markdown Editor and its scroll background. Both start with ghostWriter. Parchment, Forest, Midnight and High Contrast each provide catalog colors for text, background and insertion point in all four appearance variants. Keep the status bar, surrounding window, Markdown Reference and Render on their own existing styles.

Store custom colors as opaque sRGB values separately for light and dark. Use the native color pickers and preview the draft before saving. Report text contrast below 4.5:1 and insertion point contrast below 3:1 while allowing the user to keep their choices.

Apply the editor font at its base point size multiplied by editor zoom. Default to the system monospaced font at the preferred body size. The shared Fonts panel selects an installed face and base size for the Custom choice. Fall back to system monospaced if the face is unavailable. Keep font changes local to the editor and defer them during marked text composition. Restore Editor Appearance Defaults resets both palettes and the font while preserving app appearance and zoom.

### Markdown syntax coloring

Keep Enable Markdown Syntax Coloring off by default. Use the six Syntax color assets for headings, emphasis, links and images, code, quotations and structural markers. Resolve each color against the current editor background. Require 4.5:1 for normal themes and 7:1 for High Contrast. Omit an override that fails contrast so the writer’s own text color remains visible.

Apply foreground colors through the TextKit 2 rendering layer. Preserve literal syntax, native selection and spelling feedback. Keep the source, clipboard, exports, cursor, undo history and accessibility structure independent of coloring. Reuse line analysis and update fence boundaries on character edits.

## Components

- Use GhostType, GhostSpace and GhostSize for typography, spacing and dimensions.
- Use ghostList with a distinct pane name and ghostRow for list content. Keep direct access to native children and their contextual actions.
- Use ghostToolbar and ghostToolbarAction for labeled symbol buttons. Use the native toolbar display preferences.
- Use ghostSheet, ghostHeading and SheetButtons for sheet structure and standard actions. Keep destructive confirmation separate.
- Use ghostField for native fields, ghostControl for filled tints, ghostPrimary for default actions and ghostSecondary for ordinary buttons.
- Use ghostSettingsPane in each native Settings tab. Avoid scroll areas. Allow translated labels and large type to determine the required size.
- Apply editor zoom to the native font. Preserve the native input system, undo stack, selection and marked text.

## Toolbar actions

Use native macOS controls and familiar SF Symbols. Reuse the iOS symbol for an equivalent action when it fits Mac conventions. Keep the layout appropriate to each platform. Choose symbols from GhostToolbarSymbol in IconStyles.swift for both SwiftUI and AppKit. Use the shared medium-weight symbol treatment and let native controls manage selection, focus, and disabled states.

Keep the Library toolbar focused on sidebar navigation, New Library Document, and New Folder. New Document in the editor creates a standalone document. Both creation commands use the pencil symbol, so keep their distinct names. Import remains in File.

Place the editor toolbar below the title. Start with icons and text so actions like Outline, Insert, Render, and Export are clear. Keep the native display choices and allow people to rearrange items. Preserve the toolbar and item identifiers across updates so AppKit can restore the saved layout. Never reset the display mode when switching tabs or opening another document.

Give every action a descriptive text label, including in icon-only mode. Match the corresponding menu command and use the same name for accessibility and toolbar customization. Keep commands available in menus when the toolbar is hidden or the window is narrow. Use the plain plus for Insert, the downward tray arrow for Save, and the upward tray arrow for Export. Leave the Render window toolbar-free.

## Verification

Run BackgroundChecks/run-checks.sh from the repository root. It checks authored color pairs in the asset catalog, local document operations and cursor persistence. Ordinary text requires at least 4.5:1. Meaningful boundaries and large text require at least 3:1.

The debug ComponentGallery preview is for authorized visual review. Check enabled, disabled, selected and keyboard focus states, icon legibility, clipping, zoom, increased contrast and reduced transparency. Check all windows and sheets with Same as System, Light Mode and Dark Mode. Catalog checks cannot establish rendered contrast or assistive technology behavior.

## Library and editor windows

Keep the Library as an independent two-column window. Single selection browses the list. The native list primary action and Open commands request an editor. Keep the system Window menu entry for the Library available when the window is closed.

Use one AppKit window and one editing session for each open document. Only editor windows share the editor tabbing identifier. New windows is the default under General. Tabs uses the most recently active editor. Opening a document that is already in an editor brings that editor forward.

Use the shared theme and native toolbar action styles in each editor. The native Markdown Editor text area is the window's initial first responder. Preserve the AppKit text view across tab changes, renames, moves, zoom and appearance updates. Keep sheets and actions tied to the originating window.

During authorized review, check the Library and multiple editors together, including inactive selection, tab and standalone window toolbars, title truncation, long filenames and Settings. Verify that the active editor owns Save, Find, Export and Undo and that closing a tab leaves the other documents open.

## Settings and headings

Use ghostSettingsPane to provide one main heading below the native toolbar in each tab. Add section headings only for related sets of controls. Give individual controls direct native labels. Avoid consecutive headings that repeat the same information. Use ghostHeading for every authored heading. Its only heading semantic is .accessibilityAddTraits(.isHeader). Never use .accessibilityHeading(_:) or rely on typography alone.

- Use native pop-up buttons for mutually exclusive choices, checkboxes for independent preferences and DisclosureGroup for expandable sets of related options.
- Keep controls individually navigable and preserve native keyboard behavior. Use layout stacks and spacing for visual organization without adding accessibility groups.
- Keep Settings panes free of scroll areas. Use title case for control labels, GhostSpace for row and section spacing, and the shared Settings colors and control styles.

Keep the native File menu Close command available in Settings, the Library, editor windows and tabs. Add document actions after the standard save group.

## About and Support

Use the app menu for About ghostWriter Markdown and Support ghostWriter. About reads the app icon, version, build and copyright from the running app. Its Support button opens the same window as the app menu. Each window starts its text content with a semantic heading and uses the shared information window style.
