---
name: goofy-ui
description: Apply Goofy Mendeleev's shared visual and interaction rules when planning, building or reviewing iPhone screens, controls, popups, gestures or themes. Use for new features and changes to existing SwiftUI views.
---

# Goofy UI

Apply these rules to the authorised iOS surface. A specific user instruction takes precedence. Where existing views disagree, follow this guide. Leave unrelated screens, desktop code and saved preferences alone.

## Before designing

Identify the primary action, secondary actions and the nearest matching component. Reuse its conforming parts. Consult these sources from the repository root.

- Established Mac and Windows desktop styling in `apps/web-legacy/styles.css` pairs Inter with JetBrains Mono and uses square edges. Skip its pill styles and the rounded panels in the separate Windows preview.
- `native/ios/App/GoofyNativeApp.swift` defines `GoofyTheme`. Use its named colours.
- In `native/ios/App/DashboardViews.swift`, study `centeredPopup` and the water meter's exclusive gestures. Existing sheet routes and fixed small fonts are exceptions to avoid copying.

## Keep the design consistent across themes

Build light mode only on iPhone for now. Future themes may change colour values. Keep component shapes, spacing, type hierarchy, action placement, gestures and presentation consistent.

- Use zero corner radius on app-owned panels, buttons, fields, tabs, selection highlights and popups. Use straight dividers and thin rectangular borders. Avoid pills, floating cards, glass and decorative shadows. Meaningful shapes such as a water drop or a chart marker can retain their silhouette.
- Use `paper` for white surfaces, `ink` for primary text, `soft` or `muted` for supporting text and `line` for dividers. Use `accent` with white text for strong emphasis or selection. Keep ordinary actions neutral.
- Reserve colour for information. Use `water` (#256FB2) for hydration. Keep the surrounding popup and buttons neutral. Pair any status colour with a label, symbol or value. Add a named colour only when its meaning is clear.
- Use scalable system sans-serif for titles, labels and prose. Use semibold headings, regular body text and monospaced digits for changing totals, times and aligned measurements. Let labels wrap. Match neighbouring margins and row spacing. Keep touch targets at least 44 × 44 pt even around small icons.

## Build screens from components

Compose every screen and popup from named SwiftUI components for distinct UI parts. Reuse shared controls, rows, headers and popup frames. Keep feature-specific components local until another screen needs them. Pass data and actions into components and keep shared styling and interaction behaviour in one place across themes.

## Fit the available space first

Keep screens and popups stationary whenever their content fits. Show the primary information and actions together. Put secondary details behind a discoverable tap or hold. Avoid scrolling or bouncing when everything fits.

Allow scrolling only for unavoidable overflow, such as long histories, larger text or a keyboard reducing the available height. Scroll only the affected region where practical. Never shrink text or targets, clip content or hide essential actions to force a fit.

## Choose how a feature opens

| User intent | Presentation |
| --- | --- |
| Perform a frequent, reversible action | Tap the item and show the updated state in place. |
| Inspect details, choose an option or make a short edit | Open a square popup centred over a dimmed screen. |
| Work through a long form or multi-step flow | Navigate to a full screen with a clear way back. |
| Complete a required system flow such as sharing or granting permission | Keep the system UI and identify the exception in review. |

Avoid app-owned bottom sheets, drawers, drag handles and slide-up transitions. Check SwiftUI defaults on iPhone, including popovers that adapt to sheets. Use a brief fade or no animation and respect Reduce Motion.

Give each popup a title and visible Close or Cancel control. Keep it inside the safe area above the keyboard. Scroll only overflowing content while keeping actions reachable. Block background touches and hide the background from VoiceOver. Move focus into the popup, support accessibility escape and restore focus on return. Allow backdrop dismissal only when it cannot lose edits.

## Make gestures predictable

Tap performs the primary action. Hold reveals secondary controls or details. Recognise them exclusively so releasing a hold never fires a tap. Match the dashboard's 0.55-second hold where applicable. Preserve scrolling and cancellation. Provide a discoverable hint or alternate control and named VoiceOver actions. Never make an essential action hold-only or delete on hold.

For example, tapping the water meter logs water once. Holding opens history without logging. Closing history returns to the same dashboard state.

## Review before handoff

- Identify reused and new components. Check that short content stays stationary and explain any necessary scrolling.

- Inspect changed views for rounded defaults, capsules, sheets, presentation detents, hard-coded colours and fixed text sizes. Explain any necessary system exceptions.
- When testing is authorised, inspect the feature beside the dashboard on a small iPhone at default and large Dynamic Type sizes. Check light appearance, contrast, keyboard clearance and popup placement.
- Verify tap, hold, cancellation, dismissal, unsaved edits and VoiceOver focus. Record what was actually checked and any gaps. This guide grants no permission to change or test other features.
